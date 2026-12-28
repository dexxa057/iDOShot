import AppKit
import SwiftUI
import CoreImage
import CoreMedia
import ScreenCaptureKit
import UniformTypeIdentifiers
import iDOShotCore

@MainActor
public final class RecordingHUDViewModel: ObservableObject {
    @Published public var elapsedText: String = "00:00"
    @Published public var isPaused: Bool = false
    @Published public var isFinalizing: Bool = false
    public let format: RecordingFormat

    public init(format: RecordingFormat) {
        self.format = format
    }
}

public final class RecordingOverlayController: NSObject, SCStreamOutput, @unchecked Sendable {
    public static let shared = RecordingOverlayController()

    private var borderPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var scStream: SCStream?
    private var mp4Recorder: MP4VideoRecorder?
    private var gifFrames: [CGImage] = []
    private let gifLock = NSLock()
    private let streamQueue = DispatchQueue(label: "com.idoshot.scstream.output", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var format: RecordingFormat = .mp4
    private var targetWidth: Int = 0
    private var targetHeight: Int = 0
    private var gifMaxFrames: Int = 360
    private var viewModel: RecordingHUDViewModel?
    private var uiTimer: Timer?
    private var recordingStartDate: Date?
    private var accumulatedPausedTime: TimeInterval = 0
    private var pauseStartDate: Date?
    private var isPausedFlag = false
    public private(set) var isRecordingActive = false

    private override init() {
        super.init()
    }

    @MainActor
    public func startRecording(
        format: RecordingFormat,
        screen: NSScreen,
        localAppKitRect: CGRect
    ) {
        guard !isRecordingActive else {
            stopAndSaveRecording()
            return
        }

        guard let displayID = ScreenCaptureService.displayID(for: screen) else { return }
        let scale = screen.backingScaleFactor
        let rawW = Int(round(localAppKitRect.width * scale))
        let rawH = Int(round(localAppKitRect.height * scale))
        let even = RecordingGeometry.evenDimensions(width: rawW, height: rawH)

        self.format = format
        self.targetWidth = even.width
        self.targetHeight = even.height
        self.isPausedFlag = false
        self.accumulatedPausedTime = 0
        self.pauseStartDate = nil
        self.gifFrames.removeAll()
        self.isRecordingActive = true

        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("iDOShot-Rec-\(UUID().uuidString).\(format.fileExtension)")

        let fps = format == .mp4 ? PreferencesStore.shared.recordingFPS : PreferencesStore.shared.gifFPS
        if format == .mp4 {
            do {
                self.mp4Recorder = try MP4VideoRecorder(
                    outputURL: tempURL,
                    width: even.width,
                    height: even.height,
                    fps: fps
                )
            } catch {
                self.isRecordingActive = false
                ToastHUDController.shared.show(
                    title: "Erreur d'initialisation MP4",
                    subtitle: error.localizedDescription,
                    symbolName: "exclamationmark.triangle.fill",
                    accentColor: .red
                )
                return
            }
        }

        let vm = RecordingHUDViewModel(format: format)
        self.viewModel = vm
        presentRecordingPanels(screen: screen, localRect: localAppKitRect, viewModel: vm)

        // Start ScreenCaptureKit hardware stream
        let displayLocalQuartzRect = CGRect(
            x: localAppKitRect.origin.x,
            y: screen.frame.height - localAppKitRect.maxY,
            width: localAppKitRect.width,
            height: localAppKitRect.height
        )

        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
                    throw NSError(domain: "iDOShot.Record", code: 404, userInfo: [NSLocalizedDescriptionKey: "Écran introuvable."])
                }
                let ownPID = ProcessInfo.processInfo.processIdentifier
                let ownApps = content.applications.filter { $0.processID == ownPID }
                let filter = SCContentFilter(display: scDisplay, excludingApplications: ownApps, exceptingWindows: [])

                let config = SCStreamConfiguration()
                config.sourceRect = displayLocalQuartzRect
                config.width = even.width
                config.height = even.height
                config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = true
                config.capturesAudio = false

                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.streamQueue)
                try await stream.startCapture()

                await MainActor.run {
                    self.scStream = stream
                    self.recordingStartDate = Date()
                    self.startUITimer()
                }
            } catch {
                await MainActor.run {
                    self.cleanupPanelsAndState()
                    ToastHUDController.shared.show(
                        title: "Impossible de démarrer l'enregistrement",
                        subtitle: error.localizedDescription,
                        symbolName: "video.slash.fill",
                        accentColor: .red
                    )
                }
            }
        }
    }

    @MainActor
    private func presentRecordingPanels(screen: NSScreen, localRect: CGRect, viewModel: RecordingHUDViewModel) {
        let globalRect = CGRect(
            x: screen.frame.origin.x + localRect.origin.x,
            y: screen.frame.origin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )

        let bPanel = NSPanel(
            contentRect: globalRect.insetBy(dx: -3, dy: -3),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        bPanel.level = .statusBar
        bPanel.hidesOnDeactivate = false
        bPanel.isOpaque = false
        bPanel.backgroundColor = .clear
        bPanel.ignoresMouseEvents = true
        bPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        bPanel.contentView = DashedRegionFrameView(color: .systemRed)
        bPanel.orderFrontRegardless()
        self.borderPanel = bPanel

        let hudView = RecordingControlPillView(
            viewModel: viewModel,
            onTogglePause: { [weak self] in self?.togglePause() },
            onStop: { [weak self] in self?.stopAndSaveRecording() },
            onCancel: { [weak self] in self?.cancelRecording() }
        )
        let hosting = NSHostingView(rootView: hudView)
        let sz = hosting.fittingSize
        let pillW = max(280, sz.width)
        let pillH = max(44, sz.height)

        var pillX = max(screen.visibleFrame.minX + 12, min(globalRect.midX - pillW * 0.5, screen.visibleFrame.maxX - pillW - 12))
        var pillY = globalRect.minY - pillH - 14
        if pillY < screen.visibleFrame.minY + 12 {
            pillY = min(screen.visibleFrame.maxY - pillH - 12, globalRect.maxY + 14)
            if globalRect.height >= screen.frame.height * 0.9 {
                pillY = screen.visibleFrame.maxY - pillH - 18
                pillX = screen.visibleFrame.maxX - pillW - 18
            }
        }

        let hPanel = NSPanel(
            contentRect: NSRect(x: pillX, y: pillY, width: pillW, height: pillH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hPanel.level = .statusBar
        hPanel.hidesOnDeactivate = false
        hPanel.isOpaque = false
        hPanel.backgroundColor = .clear
        hPanel.hasShadow = true
        hPanel.isMovableByWindowBackground = true
        hPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hPanel.contentView = hosting
        hPanel.orderFrontRegardless()
        self.hudPanel = hPanel
    }

    @MainActor
    private func startUITimer() {
        uiTimer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateElapsedLabel()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        uiTimer = t
    }

    @MainActor
    private func updateElapsedLabel() {
        guard let start = recordingStartDate, !isPausedFlag else { return }
        let sec = max(0, Int(Date().timeIntervalSince(start) - accumulatedPausedTime))
        viewModel?.elapsedText = String(format: "%02d:%02d", sec / 60, sec % 60)
    }

    @MainActor
    public func togglePause() {
        guard isRecordingActive else { return }
        isPausedFlag.toggle()
        viewModel?.isPaused = isPausedFlag
        if isPausedFlag {
            pauseStartDate = Date()
            mp4Recorder?.pause()
        } else {
            if let p = pauseStartDate {
                accumulatedPausedTime += Date().timeIntervalSince(p)
            }
            pauseStartDate = nil
            mp4Recorder?.resume()
        }
    }

    @MainActor
    public func stopAndSaveRecording() {
        guard isRecordingActive, viewModel?.isFinalizing != true else { return }
        viewModel?.isFinalizing = true
        uiTimer?.invalidate()
        uiTimer = nil

        let activeStream = scStream
        let activeMP4 = mp4Recorder
        let activeFormat = format
        let w = targetWidth
        let h = targetHeight
        let gifFPS = PreferencesStore.shared.gifFPS

        Task {
            if let activeStream {
                try? await activeStream.stopCapture()
            }

            do {
                let finalTempURL: URL
                if activeFormat == .mp4, let activeMP4 {
                    finalTempURL = try await activeMP4.finish()
                } else {
                    let capturedGIF = self.drainCapturedGIFFrames()

                    let outURL = URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("iDOShot-GIF-\(UUID().uuidString).gif")
                    try GIFEncoder.encode(frames: capturedGIF, fps: gifFPS, to: outURL)
                    finalTempURL = outURL
                }

                // Save to user's output directory & local library
                let outDir = PreferencesStore.shared.defaultOutputFolderURL
                try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd-HH.mm.ss"
                let destURL = outDir.appendingPathComponent("iDOShot-\(formatter.string(from: Date())).\(activeFormat.fileExtension)")
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: finalTempURL, to: destURL)

                if PreferencesStore.shared.shouldPersistToLibrary {
                    _ = try? LibraryStore.shared.registerMediaFile(
                        at: destURL,
                        kind: activeFormat == .gif ? .recordingGIF : .recordingVideo,
                        pixelWidth: w,
                        pixelHeight: h
                    )
                }

                await MainActor.run {
                    ClipboardMonitor.shared.markInternalWrite()
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([destURL as NSURL])

                    self.cleanupPanelsAndState()
                    ToastHUDController.playCaptureFeedbackSound()
                    ToastHUDController.shared.show(
                        title: "\(activeFormat.localizedName) enregistré & copié !",
                        subtitle: destURL.lastPathComponent,
                        symbolName: "checkmark.seal.fill",
                        accentColor: .green,
                        duration: 3.0
                    )
                    NSWorkspace.shared.activateFileViewerSelecting([destURL])
                }
            } catch {
                await MainActor.run {
                    self.cleanupPanelsAndState()
                    ToastHUDController.shared.show(
                        title: "Échec de l'enregistrement",
                        subtitle: error.localizedDescription,
                        symbolName: "exclamationmark.triangle.fill",
                        accentColor: .red
                    )
                }
            }
        }
    }

    @MainActor
    public func cancelRecording() {
        let activeStream = scStream
        let tempMP4URL = mp4Recorder?.outputURL
        cleanupPanelsAndState()
        Task {
            try? await activeStream?.stopCapture()
            if let tempMP4URL {
                try? FileManager.default.removeItem(at: tempMP4URL)
            }
        }
    }

    private func drainCapturedGIFFrames() -> [CGImage] {
        gifLock.withLock {
            let copy = gifFrames
            gifFrames.removeAll()
            return copy
        }
    }

    @MainActor
    private func cleanupPanelsAndState() {
        uiTimer?.invalidate()
        uiTimer = nil
        borderPanel?.orderOut(nil)
        borderPanel = nil
        hudPanel?.orderOut(nil)
        hudPanel = nil
        scStream = nil
        mp4Recorder = nil
        gifLock.lock()
        gifFrames.removeAll()
        gifLock.unlock()
        viewModel = nil
        isRecordingActive = false
    }

    // MARK: - SCStreamOutput

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, !isPausedFlag else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw),
              status == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }

        if format == .mp4 {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let secs = pts.isNumeric ? CMTimeGetSeconds(pts) : ProcessInfo.processInfo.systemUptime
            mp4Recorder?.appendFrame(cgImage, timestamp: secs)
        } else {
            gifLock.lock()
            if gifFrames.count < gifMaxFrames {
                // Downscale ultra-large Retina GIF frames slightly to keep GIF responsive and crisp
                let scaled = Self.downsampleForGIFIfNeeded(cgImage, maxDimension: 1200)
                gifFrames.append(scaled)
            }
            let reachedCap = gifFrames.count >= gifMaxFrames
            gifLock.unlock()

            if reachedCap {
                Task { @MainActor in
                    self.stopAndSaveRecording()
                }
            }
        }
    }

    private static func downsampleForGIFIfNeeded(_ img: CGImage, maxDimension: Int) -> CGImage {
        let maxSide = max(img.width, img.height)
        guard maxSide > maxDimension else { return img }
        let ratio = Double(maxDimension) / Double(maxSide)
        let newW = max(16, Int(round(Double(img.width) * ratio)))
        let newH = max(16, Int(round(Double(img.height) * ratio)))
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return img
        }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? img
    }
}

private struct RecordingControlPillView: View {
    @ObservedObject var viewModel: RecordingHUDViewModel
    let onTogglePause: () -> Void
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Circle()
                    .fill(viewModel.isPaused ? Color.orange : Color.red)
                    .frame(width: 10, height: 10)
                Text(viewModel.format == .mp4 ? "REC MP4" : "REC GIF")
                    .font(.system(size: 11.5, weight: .bold))
                Text(viewModel.elapsedText)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
            }

            Divider().frame(height: 18)

            if viewModel.isFinalizing {
                ProgressView()
                    .controlSize(.small)
                Text("Finalisation…")
                    .font(.system(size: 12, weight: .medium))
            } else {
                Button(action: onTogglePause) {
                    Image(systemName: viewModel.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help(viewModel.isPaused ? "Reprendre" : "Mettre en pause")

                Button(action: onStop) {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill")
                        Text("Arrêter")
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.red, in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Annuler et supprimer")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
    }
}
