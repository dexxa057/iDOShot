import AppKit
import SwiftUI
import iDOShotCore

@MainActor
public final class ScrollCaptureViewModel: ObservableObject {
    @Published public var previewImage: CGImage?
    @Published public var stitchedHeight: Int = 0
    @Published public var stitchedSegments: Int = 0
    @Published public var statusText: String = "Faites défiler doucement la zone…"
}

public final class ScrollCaptureOverlayController: @unchecked Sendable {
    public static let shared = ScrollCaptureOverlayController()

    public var onOpenInEditor: ((CGImage) -> Void)?

    private var borderPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var captureTimer: Timer?
    private var stitchSession: ScrollStitchSession?
    private var viewModel: ScrollCaptureViewModel?
    private var activeScreen: NSScreen?
    private var localSelectionRect: CGRect = .zero
    private var isCapturingFrame = false
    private var isRunning = false

    private init() {}

    @MainActor
    public func start(initialImage: CGImage, screen: NSScreen, localRect: CGRect) {
        stopPanels()
        isRunning = true
        activeScreen = screen
        localSelectionRect = localRect

        let session = ScrollStitchSession(width: initialImage.width, maxTotalHeight: 28_000)
        _ = session.appendFrame(initialImage)
        self.stitchSession = session

        let vm = ScrollCaptureViewModel()
        vm.previewImage = session.makeStitchedImage()
        vm.stitchedHeight = session.currentHeight
        vm.stitchedSegments = session.frameCount
        self.viewModel = vm

        let globalRect = CGRect(
            x: screen.frame.origin.x + localRect.origin.x,
            y: screen.frame.origin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )

        // Click-through glowing border around scroll area
        let borderFrame = globalRect.insetBy(dx: -3, dy: -3)
        let bPanel = NSPanel(
            contentRect: borderFrame,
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
        bPanel.contentView = DashedRegionFrameView(color: .systemCyan)
        bPanel.orderFrontRegardless()
        self.borderPanel = bPanel

        // Floating live preview + finish HUD outside the region
        let hudW: CGFloat = 272
        let hudH: CGFloat = 336
        var hudX = globalRect.maxX + 16
        if hudX + hudW > screen.visibleFrame.maxX - 8 {
            hudX = max(screen.visibleFrame.minX + 8, globalRect.minX - hudW - 16)
        }
        let hudY = max(screen.visibleFrame.minY + 16, min(globalRect.maxY - hudH, screen.visibleFrame.maxY - hudH - 16))
        let hPanel = NSPanel(
            contentRect: NSRect(x: hudX, y: hudY, width: hudW, height: hudH),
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

        let hudView = ScrollCaptureHUDView(
            viewModel: vm,
            onCopyFinish: { [weak self] in self?.finishAndCopy() },
            onEditFinish: { [weak self] in self?.finishAndEdit() },
            onSaveFinish: { [weak self] in self?.finishAndSave() },
            onCancel: { [weak self] in self?.cancel() }
        )
        hPanel.contentView = NSHostingView(rootView: hudView)
        hPanel.orderFrontRegardless()
        self.hudPanel = hPanel

        let timer = Timer(timeInterval: 0.14, repeats: true) { [weak self] _ in
            self?.sampleNextScrollFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.captureTimer = timer
    }

    private func sampleNextScrollFrame() {
        guard isRunning, !isCapturingFrame,
              let screen = activeScreen,
              let session = stitchSession else { return }
        isCapturingFrame = true
        let rect = localSelectionRect

        Task {
            let frame = await ScreenCaptureService.shared.captureLiveRegion(on: screen, localAppKitRect: rect)
            await MainActor.run {
                self.isCapturingFrame = false
                guard self.isRunning, let frame else { return }
                let outcome = session.appendFrame(frame)
                switch outcome {
                case .appended(_, let totalH):
                    self.viewModel?.stitchedHeight = totalH
                    self.viewModel?.stitchedSegments = session.frameCount
                    self.viewModel?.previewImage = session.makeStitchedImage()
                    self.viewModel?.statusText = "Assemblage en direct (\(totalH) px)"
                case .reachedHeightLimit(let totalH):
                    self.viewModel?.stitchedHeight = totalH
                    self.viewModel?.previewImage = session.makeStitchedImage()
                    self.viewModel?.statusText = "Hauteur maximale atteinte !"
                case .noMovement, .initialFrame, .LowConfidence:
                    break
                }
            }
        }
    }

    @MainActor
    public func finishAndCopy() {
        guard let result = stitchSession?.makeStitchedImage() else {
            cancel()
            return
        }
        stopPanels()
        ClipboardMonitor.shared.markInternalWrite()
        ToastHUDController.copyImageToPasteboard(result)
        if PreferencesStore.shared.shouldPersistToLibrary {
            _ = try? LibraryStore.shared.saveImage(result, kind: .scrollCapture, format: PreferencesStore.shared.exportFormat)
        }
        ToastHUDController.playCaptureFeedbackSound()
        ToastHUDController.shared.show(
            title: "Capture défilante copiée !",
            subtitle: "\(result.width) × \(result.height) px",
            symbolName: "arrow.up.and.down.text.horizontal"
        )
    }

    @MainActor
    public func finishAndEdit() {
        guard let result = stitchSession?.makeStitchedImage() else {
            cancel()
            return
        }
        let cb = onOpenInEditor
        stopPanels()
        cb?(result)
    }

    @MainActor
    public func finishAndSave() {
        guard let result = stitchSession?.makeStitchedImage() else {
            cancel()
            return
        }
        stopPanels()
        CaptureOverlayView.presentSavePanel(for: result, suggestedPrefix: "iDOShot-Scroll")
    }

    @MainActor
    public func cancel() {
        stopPanels()
    }

    @MainActor
    private func stopPanels() {
        isRunning = false
        captureTimer?.invalidate()
        captureTimer = nil
        borderPanel?.orderOut(nil)
        borderPanel = nil
        hudPanel?.orderOut(nil)
        hudPanel = nil
        stitchSession = nil
        viewModel = nil
    }
}

public final class DashedRegionFrameView: NSView {
    private let borderColor: NSColor

    public init(color: NSColor) {
        self.borderColor = color
        super.init(frame: .zero)
        self.wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inset = bounds.insetBy(dx: 1.5, dy: 1.5)
        ctx.saveGState()
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineDash(phase: 0, lengths: [8, 5])
        ctx.stroke(inset)
        ctx.restoreGState()
    }
}

private struct ScrollCaptureHUDView: View {
    @ObservedObject var viewModel: ScrollCaptureViewModel
    let onCopyFinish: () -> Void
    let onEditFinish: () -> Void
    let onSaveFinish: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Circle()
                    .fill(Color.cyan)
                    .frame(width: 8, height: 8)
                Text("Capture Défilante")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Text(viewModel.statusText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.22))
                if let img = viewModel.previewImage {
                    Image(decorative: img, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .padding(6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text("\(viewModel.stitchedSegments) trame(s) • \(viewModel.stitchedHeight) px")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Button(action: onEditFinish) {
                    Image(systemName: "slider.horizontal.3")
                }
                .help("Éditer dans le Studio")

                Button(action: onSaveFinish) {
                    Image(systemName: "square.and.arrow.down")
                }
                .help("Enregistrer sous…")

                Button(action: onCopyFinish) {
                    Label("Terminer & Copier", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
    }
}
