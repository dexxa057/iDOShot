import AppKit
import SwiftUI
import QuartzCore
import Carbon
import iDOShotCore

public enum ScreenToolOverlayMode {
    case colorPicker
    case pixelRuler
}

public final class ScreenToolsOverlayController {
    public static let shared = ScreenToolsOverlayController()

    private var panels: [NSPanel] = []
    private var isActive = false

    private init() {}

    public func begin(mode: ScreenToolOverlayMode) {
        guard !isActive else { return }
        isActive = true

        Task {
            let (snapshots, _) = await ScreenCaptureService.shared.captureAllDisplaysAndWindows(includeCursor: false)
            await MainActor.run {
                guard !snapshots.isEmpty else {
                    self.isActive = false
                    PermissionsManager.shared.requestScreenRecordingPermission()
                    return
                }
                self.present(snapshots: snapshots, mode: mode)
            }
        }
    }

    @MainActor
    private func present(snapshots: [DisplaySnapshot], mode: ScreenToolOverlayMode) {
        dismiss()
        isActive = true
        NSApp.activate()
        let mouse = NSEvent.mouseLocation

        for snap in snapshots {
            let panel = ToolOverlayPanel(
                contentRect: snap.appKitFrame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .screenSaver
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.isOpaque = true
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let view = ScreenToolInteractiveView(
                frame: CGRect(origin: .zero, size: snap.appKitFrame.size),
                snapshot: snap,
                mode: mode
            )
            if snap.appKitFrame.contains(mouse) {
                view.seedInitialHover(CGPoint(
                    x: mouse.x - snap.appKitFrame.origin.x,
                    y: mouse.y - snap.appKitFrame.origin.y
                ))
            }
            view.onFinish = { [weak self] in
                self?.dismiss()
            }
            panel.contentView = view
            panel.orderFrontRegardless()
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view)
            panels.append(panel)
        }
        PrecisionPointerRenderer.invisibleCursor.set()
    }

    public func dismiss() {
        if isActive {
            NSCursor.arrow.set()
        }
        for p in panels {
            p.orderOut(nil)
        }
        panels.removeAll()
        isActive = false
    }
}

private final class ToolOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 120 Hz GPU-composited Pipette & Multi-segment Ruler view (zero full-screen bitmap redraw!).
@MainActor
private final class ScreenToolInteractiveView: NSView {
    let snapshot: DisplaySnapshot
    let mode: ScreenToolOverlayMode
    var onFinish: (() -> Void)?

    private let sampler: FastPixelSampler
    private let cursorTracker = CursorStateTracker()

    private let frozenImageLayer = CALayer()
    private let rulerLinesLayer = CAShapeLayer()
    private let rulerLiveLayer = CAShapeLayer()
    private let rulerDotsLayer = CAShapeLayer()
    private let topBannerBgLayer = CAShapeLayer()
    private let topBannerTextLayer = CATextLayer()
    private let crosshairLayer = PrecisionCrosshairLayer()
    private let loupeView: PrecisionCircularLoupeView

    private var hoverPoint: CGPoint?
    private var shiftHeld = false
    private var measurementSession: MeasurementSession
    private var trackingRef: NSTrackingArea?

    init(frame: NSRect, snapshot: DisplaySnapshot, mode: ScreenToolOverlayMode) {
        self.snapshot = snapshot
        self.mode = mode
        let fastSampler = FastPixelSampler(cgImage: snapshot.cgImage)
        self.sampler = fastSampler
        self.measurementSession = MeasurementSession(scaleFactor: snapshot.backingScaleFactor)
        self.loupeView = PrecisionCircularLoupeView(
            cgImage: snapshot.cgImage,
            backingScale: snapshot.backingScaleFactor,
            screenViewSize: frame.size,
            sampler: fastSampler
        )
        super.init(frame: frame)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setupLayers() {
        wantsLayer = true
        guard let root = self.layer else { return }

        frozenImageLayer.frame = bounds
        frozenImageLayer.contents = snapshot.cgImage
        frozenImageLayer.contentsScale = snapshot.backingScaleFactor
        frozenImageLayer.contentsGravity = .resize
        root.addSublayer(frozenImageLayer)

        rulerLinesLayer.frame = bounds
        rulerLinesLayer.fillColor = nil
        rulerLinesLayer.strokeColor = CGColor(srgbRed: 0.04, green: 0.78, blue: 1.0, alpha: 1.0)
        rulerLinesLayer.lineWidth = 2.2
        root.addSublayer(rulerLinesLayer)

        rulerLiveLayer.frame = bounds
        rulerLiveLayer.fillColor = nil
        rulerLiveLayer.strokeColor = CGColor(srgbRed: 1.0, green: 0.74, blue: 0.14, alpha: 0.95)
        rulerLiveLayer.lineWidth = 2.0
        root.addSublayer(rulerLiveLayer)

        rulerDotsLayer.frame = bounds
        rulerDotsLayer.fillColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        rulerDotsLayer.strokeColor = CGColor(srgbRed: 0.04, green: 0.78, blue: 1.0, alpha: 1.0)
        rulerDotsLayer.lineWidth = 2.0
        root.addSublayer(rulerDotsLayer)

        topBannerBgLayer.frame = bounds
        topBannerBgLayer.fillColor = CGColor(srgbRed: 0.07, green: 0.09, blue: 0.14, alpha: 0.88)
        topBannerBgLayer.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22)
        topBannerBgLayer.lineWidth = 1.0
        root.addSublayer(topBannerBgLayer)

        topBannerTextLayer.contentsScale = snapshot.backingScaleFactor
        topBannerTextLayer.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        topBannerTextLayer.fontSize = 12.5
        topBannerTextLayer.foregroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        topBannerTextLayer.alignmentMode = .center
        root.addSublayer(topBannerTextLayer)

        crosshairLayer.frame = bounds
        crosshairLayer.isHidden = true
        root.addSublayer(crosshairLayer)

        loupeView.isHidden = true
        addSubview(loupeView)

        syncToolLayers()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingRef { removeTrackingArea(trackingRef) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingRef = area
    }

    func seedInitialHover(_ pt: CGPoint) {
        hoverPoint = pt
        cursorTracker.apply(.hiddenPrecision)
        syncToolLayers()
    }

    override func cursorUpdate(with event: NSEvent) {
        cursorTracker.apply(.hiddenPrecision)
    }

    private func viewToTopLeftPixel(_ pt: CGPoint) -> CGPoint {
        let s = snapshot.backingScaleFactor
        let x = max(0, min(CGFloat(snapshot.cgImage.width - 1), round(pt.x * s)))
        let y = max(0, min(CGFloat(snapshot.cgImage.height - 1), round((bounds.height - pt.y) * s)))
        return CGPoint(x: x, y: y)
    }

    private func topLeftPixelToView(_ px: CGPoint) -> CGPoint {
        let s = snapshot.backingScaleFactor
        return CGPoint(x: px.x / s, y: bounds.height - (px.y / s))
    }

    override func mouseMoved(with event: NSEvent) {
        hoverPoint = convert(event.locationInWindow, from: nil)
        shiftHeld = event.modifierFlags.contains(.shift)
        cursorTracker.apply(.hiddenPrecision)
        syncToolLayers()
    }

    override func flagsChanged(with event: NSEvent) {
        shiftHeld = event.modifierFlags.contains(.shift)
        syncToolLayers()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        hoverPoint = pt
        let px = viewToTopLeftPixel(pt)

        switch mode {
        case .colorPicker:
            let sample = sampler.sample(pixelX: Int(px.x), pixelY: Int(px.y))
            let format: ColorCopyFormat
            if event.modifierFlags.contains(.option) {
                format = .rgb
            } else if event.modifierFlags.contains(.shift) {
                format = .swiftUI
            } else if event.modifierFlags.contains(.control) {
                format = .hsl
            } else {
                format = .hex
            }

            let value = sample.formatted(format)
            ClipboardMonitor.shared.markInternalWrite()
            ToastHUDController.copyTextToPasteboard(value)
            if !PreferencesStore.shared.privacyModeEnabled {
                _ = LibraryStore.shared.recordClipboardText(value, sourceAppName: "iDOShot Pipette")
            }
            onFinish?()
            ToastHUDController.playCaptureFeedbackSound()
            ToastHUDController.shared.show(
                title: "Couleur copiée : \(value)",
                subtitle: "\(sample.hexString) • \(sample.rgbString)",
                symbolName: "eyedropper.full",
                accentColor: Color(
                    red: Double(sample.red) / 255.0,
                    green: Double(sample.green) / 255.0,
                    blue: Double(sample.blue) / 255.0
                )
            )

        case .pixelRuler:
            measurementSession.addPoint(px, snapOrthogonal: event.modifierFlags.contains(.shift))
            syncToolLayers()
        }
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = 1.0 / snapshot.backingScaleFactor
        switch Int(event.keyCode) {
        case kVK_Escape:
            onFinish?()
        case kVK_LeftArrow:
            nudgeHover(dx: -step, dy: 0)
        case kVK_RightArrow:
            nudgeHover(dx: step, dy: 0)
        case kVK_UpArrow:
            nudgeHover(dx: 0, dy: step)
        case kVK_DownArrow:
            nudgeHover(dx: 0, dy: -step)
        case kVK_Delete, kVK_ForwardDelete:
            if mode == .pixelRuler {
                measurementSession.undoLastPoint()
                syncToolLayers()
            }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if mode == .pixelRuler {
                finishRuler(copyAnnotatedImage: event.modifierFlags.contains(.option))
            }
        case kVK_ANSI_C where event.modifierFlags.contains(.command):
            if mode == .pixelRuler {
                finishRuler(copyAnnotatedImage: false)
            }
        default:
            super.keyDown(with: event)
        }
    }

    private func nudgeHover(dx: CGFloat, dy: CGFloat) {
        guard let cur = hoverPoint else { return }
        hoverPoint = CGPoint(
            x: max(0, min(bounds.width, cur.x + dx)),
            y: max(0, min(bounds.height, cur.y + dy))
        )
        syncToolLayers()
    }

    private func finishRuler(copyAnnotatedImage: Bool) {
        guard !measurementSession.segments.isEmpty else {
            onFinish?()
            return
        }
        ClipboardMonitor.shared.markInternalWrite()
        let totalPx = measurementSession.totalPixelLength
        let totalPt = measurementSession.totalPointLength

        if copyAnnotatedImage,
           let annotated = ScreenToolsEngine.renderMeasurementImage(session: measurementSession, over: snapshot.cgImage) {
            onFinish?()
            ToastHUDController.copyImageToPasteboard(annotated)
            ToastHUDController.playCaptureFeedbackSound()
            ToastHUDController.shared.show(
                title: "Image cotée copiée",
                subtitle: String(format: "Total : %.0f px (%.0f pt)", totalPx, totalPt),
                symbolName: "ruler.fill"
            )
        } else {
            let report = measurementSession.formattedReport
            onFinish?()
            ToastHUDController.copyTextToPasteboard(report)
            ToastHUDController.playCaptureFeedbackSound()
            ToastHUDController.shared.show(
                title: "Mesures copiées dans le presse-papiers",
                subtitle: String(format: "Total : %.1f px (%.1f pt)", totalPx, totalPt),
                symbolName: "ruler.fill"
            )
        }
    }

    private func syncToolLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        switch mode {
        case .colorPicker:
            updateTopBanner("Pipette — Clic : HEX • ⌥Clic : RGB • ⇧Clic : SwiftUI • Flèches : ±1 px • Échap : Quitter")
            if let pt = hoverPoint {
                crosshairLayer.isHidden = false
                crosshairLayer.updateCrosshair(at: pt, in: bounds)
                loupeView.isHidden = false
                loupeView.update(cursorPoint: pt, in: bounds)
            }

        case .pixelRuler:
            let totalTxt = measurementSession.segments.isEmpty
                ? "Règle Multi-Segments — Cliquez pour poser des points • ⇧ Verrouiller 45°/90° • ⌫ Annuler • Entrée Copier • ⌥Entrée Copier image"
                : String(format: "Total (%d seg.) : %.1f px (%.1f pt)  •  Entrée : Copier données  •  ⌥Entrée : Copier image  •  ⌫ : Annuler point",
                         measurementSession.segments.count, measurementSession.totalPixelLength, measurementSession.totalPointLength)
            updateTopBanner(totalTxt)

            let segPath = CGMutablePath()
            for seg in measurementSession.segments {
                segPath.move(to: topLeftPixelToView(seg.startPixel))
                segPath.addLine(to: topLeftPixelToView(seg.endPixel))
            }
            rulerLinesLayer.path = segPath

            let dotsPath = CGMutablePath()
            for px in measurementSession.points {
                let p = topLeftPixelToView(px)
                dotsPath.addEllipse(in: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9))
            }
            rulerDotsLayer.path = dotsPath

            var liveReadout: String?
            if let pt = hoverPoint {
                let hoverPx = viewToTopLeftPixel(pt)
                if let live = measurementSession.liveSegment(to: hoverPx, snapOrthogonal: shiftHeld) {
                    let livePath = CGMutablePath()
                    livePath.move(to: topLeftPixelToView(live.startPixel))
                    livePath.addLine(to: topLeftPixelToView(live.endPixel))
                    rulerLiveLayer.path = livePath
                    liveReadout = String(format: "%.0f px (%.0f°)", live.pixelLength, live.angleDegrees)
                } else {
                    rulerLiveLayer.path = nil
                }

                crosshairLayer.isHidden = false
                crosshairLayer.updateCrosshair(at: pt, in: bounds)
                loupeView.isHidden = false
                loupeView.update(cursorPoint: pt, in: bounds, primaryReadout: liveReadout)
            }
        }

        CATransaction.commit()
    }

    private func updateTopBanner(_ text: String) {
        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let sz = (text as NSString).size(withAttributes: [.font: font])
        let rect = CGRect(
            x: bounds.midX - (sz.width + 28) * 0.5,
            y: bounds.height - 64,
            width: sz.width + 28,
            height: sz.height + 14
        )
        topBannerBgLayer.path = CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil)
        topBannerTextLayer.string = text
        topBannerTextLayer.frame = CGRect(
            x: rect.minX,
            y: rect.minY + (rect.height - sz.height) * 0.5 - 1,
            width: rect.width,
            height: sz.height + 2
        )
    }
}
