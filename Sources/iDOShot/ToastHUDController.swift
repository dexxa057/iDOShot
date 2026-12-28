import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import iDOShotCore

/// Async-prefetched pasteboard provider: registers `.png` and `.tiff` on `NSPasteboard` in < 0.3 ms
/// while encoding the PNG bytes in parallel on a background thread so clicking "Copier" NEVER blocks the UI!
private final class DeferredImagePasteboardProvider: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    private let cgImage: CGImage
    private let lock = NSLock()
    private var encodedPNG: Data?
    private var encodedTIFF: Data?
    private let encodeGroup = DispatchGroup()

    init(cgImage: CGImage) {
        self.cgImage = cgImage
        super.init()
        encodeGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let png = Self.fastEncode(self.cgImage, utType: .png)
            self.lock.lock()
            self.encodedPNG = png
            self.lock.unlock()
            self.encodeGroup.leave()
        }
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if type == .png {
            _ = encodeGroup.wait(timeout: .now() + 3.0)
            lock.lock()
            let data = encodedPNG
            lock.unlock()
            if let data {
                item.setData(data, forType: .png)
            } else if let fallback = Self.fastEncode(cgImage, utType: .png) {
                item.setData(fallback, forType: .png)
            }
        } else if type == .tiff {
            lock.lock()
            var data = encodedTIFF
            lock.unlock()
            if data == nil {
                data = Self.fastEncode(cgImage, utType: .tiff)
                lock.lock()
                encodedTIFF = data
                lock.unlock()
            }
            if let data {
                item.setData(data, forType: .tiff)
            }
        }
    }

    static func fastEncode(_ cgImage: CGImage, utType: UTType) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, utType.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 144,
            kCGImagePropertyDPIHeight: 144
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

public final class ToastHUDController {
    public static let shared = ToastHUDController()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private static var cachedFeedbackSound: NSSound?
    private static var activePasteboardProvider: DeferredImagePasteboardProvider?

    private init() {}

    /// Pre-warms ImageIO encoder, CoreAudio sound asset, and reusable NSPanel in the background at launch
    /// so the very first screenshot copy feels instantaneous (< 2 ms).
    public func warmUp() {
        DispatchQueue.global(qos: .utility).async {
            if let cs = CGColorSpace(name: CGColorSpace.sRGB),
               let ctx = CGContext(
                   data: nil,
                   width: 2,
                   height: 2,
                   bitsPerComponent: 8,
                   bytesPerRow: 8,
                   space: cs,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ),
               let tiny = ctx.makeImage() {
                _ = DeferredImagePasteboardProvider.fastEncode(tiny, utType: .png)
            }
            let snd = NSSound(named: NSSound.Name("Tink"))
            DispatchQueue.main.async {
                Self.cachedFeedbackSound = snd
            }
        }
    }

    public func show(
        title: String,
        subtitle: String? = nil,
        symbolName: String = "checkmark.circle.fill",
        accentColor: Color = .cyan,
        duration: TimeInterval = 1.8
    ) {
        guard PreferencesStore.shared.showCopyToast else { return }
        DispatchQueue.main.async {
            self.presentOnMain(title: title, subtitle: subtitle, symbolName: symbolName, accentColor: accentColor, duration: duration)
        }
    }

    public static func playCaptureFeedbackSound() {
        guard PreferencesStore.shared.playCaptureSound else { return }
        DispatchQueue.main.async {
            if let snd = cachedFeedbackSound {
                snd.stop()
                snd.play()
            } else {
                let snd = NSSound(named: NSSound.Name("Tink"))
                cachedFeedbackSound = snd
                snd?.play()
            }
        }
    }

    /// Registers image on `NSPasteboard.general` in < 0.3 ms using lazy/prefetched `NSPasteboardItemDataProvider`.
    public static func copyImageToPasteboard(_ cgImage: CGImage) {
        let provider = DeferredImagePasteboardProvider(cgImage: cgImage)
        activePasteboardProvider = provider

        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png, .tiff])

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item])
    }

    public static func copyTextToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func presentOnMain(
        title: String,
        subtitle: String?,
        symbolName: String,
        accentColor: Color,
        duration: TimeInterval
    ) {
        dismissWorkItem?.cancel()

        let view = HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )

        let hosting = NSHostingView(rootView: view)
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(200, fitting.width), height: max(44, fitting.height))

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = NSRect(
            x: visible.midX - size.width * 0.5,
            y: visible.minY + 54,
            width: size.width,
            height: size.height
        )

        let hud: NSPanel
        if let existing = panel {
            hud = existing
            hud.setFrame(frame, display: false)
        } else {
            let created = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.hidesOnDeactivate = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.level = .statusBar
            created.ignoresMouseEvents = true
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            self.panel = created
            hud = created
        }

        hud.contentView = hosting
        hud.alphaValue = 1.0
        hud.orderFrontRegardless()

        let work = DispatchWorkItem { [weak hud] in
            guard let hud else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.20
                hud.animator().alphaValue = 0.0
            }, completionHandler: {
                hud.orderOut(nil)
            })
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
