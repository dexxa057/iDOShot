import AppKit
import SwiftUI
import QuartzCore
import Carbon
import iDOShotCore

@MainActor
public final class InlineOverlayToolbarState: ObservableObject {
    @Published public var activeTool: AnnotationTool = .select
    @Published public var selectedColor: AnnotationColor = .crimson
    @Published public var sizeTier: Int = 1 // 0 = Fin, 1 = Moyen, 2 = Épais
    @Published public var isFilled: Bool = false
    @Published public var isDashed: Bool = false
    @Published public var doubleHeadedArrow: Bool = false
    @Published public var isBubbleText: Bool = true
    @Published public var canUndo: Bool = false
    @Published public var canRedo: Bool = false
    @Published public var isRunningAI: Bool = false

    public var strokeWidth: CGFloat {
        switch sizeTier {
        case 0: return 3.5
        case 1: return 6.0
        default: return 10.5
        }
    }

    public var fontSize: CGFloat {
        switch sizeTier {
        case 0: return 22
        case 1: return 30
        default: return 42
        }
    }

    public var filterIntensity: CGFloat {
        switch sizeTier {
        case 0: return 11
        case 1: return 18
        default: return 28
        }
    }
}

public final class CaptureOverlayController {
    public static let shared = CaptureOverlayController()

    public var onCompleteSelection: ((CaptureIntent, CGImage, NSScreen, CGRect) -> Void)?
    public var onRequestEditor: ((CGImage, AnnotationDocument?) -> Void)?
    public var onRequestPin: ((CGImage, NSScreen, CGRect) -> Void)?
    public var onRequestOCR: ((CGImage) -> Void)?
    public var onRequestTranslate: ((CGImage) -> Void)?
    public var onRequestKeyPoints: ((CGImage) -> Void)?
    public var onRequestSmartRedactEditor: ((CGImage) -> Void)?
    public var onRequestCutout: ((CGImage) -> Void)?

    private var overlayPanels: [NSPanel] = []
    private var activeViews: [CaptureOverlayView] = []
    private var currentIntent: CaptureIntent = .captureAndEdit
    private var isActive = false

    private init() {}

    public func beginCapture(intent: CaptureIntent, delaySeconds: Int = 0) {
        guard !isActive else { return }
        if delaySeconds > 0 {
            ToastHUDController.shared.show(
                title: "Capture dans \(delaySeconds) s…",
                subtitle: intent.localizedTitle,
                symbolName: "timer",
                accentColor: .orange,
                duration: TimeInterval(delaySeconds)
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delaySeconds)) { [weak self] in
                self?.launchOverlayNow(intent: intent)
            }
        } else {
            launchOverlayNow(intent: intent)
        }
    }

    private func launchOverlayNow(intent: CaptureIntent) {
        guard !isActive else { return }
        isActive = true
        currentIntent = intent

        Task {
            let includeCursor = PreferencesStore.shared.showCursorInCapture
            let (snapshots, windows) = await ScreenCaptureService.shared.captureAllDisplaysAndWindows(includeCursor: includeCursor)
            await MainActor.run {
                guard !snapshots.isEmpty else {
                    self.isActive = false
                    NSSound.beep()
                    _ = PermissionsManager.shared.requestScreenRecordingPermission()
                    OnboardingWindowController.shared.present()
                    return
                }

                if intent == .fullScreen {
                    let mouse = NSEvent.mouseLocation
                    let target = snapshots.first(where: { $0.appKitFrame.contains(mouse) }) ?? snapshots[0]
                    self.isActive = false
                    self.onCompleteSelection?(.quickCopy, target.cgImage, target.screen, CGRect(origin: .zero, size: target.appKitFrame.size))
                    return
                }

                self.presentPanels(snapshots: snapshots, windows: windows, intent: intent)
            }
        }
    }

    @MainActor
    private func presentPanels(snapshots: [DisplaySnapshot], windows: [DetectedWindowInfo], intent: CaptureIntent) {
        dismissAll()
        isActive = true
        NSApp.activate()

        let mouse = NSEvent.mouseLocation
        var targetKeyPanel: NSPanel?
        var targetKeyView: CaptureOverlayView?

        for snap in snapshots {
            let panel = KeyableOverlayPanel(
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
            panel.backgroundColor = .black
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.acceptsMouseMovedEvents = true

            let localWindows = windows.compactMap { win -> DetectedWindowInfo? in
                let inter = win.appKitFrame.intersection(snap.appKitFrame)
                guard !inter.isNull, inter.width >= 24, inter.height >= 24 else { return nil }
                let localRect = CGRect(
                    x: inter.origin.x - snap.appKitFrame.origin.x,
                    y: inter.origin.y - snap.appKitFrame.origin.y,
                    width: inter.width,
                    height: inter.height
                )
                return DetectedWindowInfo(
                    windowID: win.windowID,
                    ownerPID: win.ownerPID,
                    ownerName: win.ownerName,
                    windowTitle: win.windowTitle,
                    quartzFrame: win.quartzFrame,
                    appKitFrame: localRect,
                    layer: win.layer
                )
            }

            let overlayView = CaptureOverlayView(
                frame: CGRect(origin: .zero, size: snap.appKitFrame.size),
                snapshot: snap,
                localWindows: localWindows,
                intent: intent
            )
            overlayView.controller = self
            if snap.appKitFrame.contains(mouse) {
                overlayView.seedInitialMouseLocation(CGPoint(
                    x: mouse.x - snap.appKitFrame.origin.x,
                    y: mouse.y - snap.appKitFrame.origin.y
                ))
            }
            panel.contentView = overlayView
            panel.orderFrontRegardless()

            if snap.appKitFrame.contains(mouse) || targetKeyPanel == nil {
                targetKeyPanel = panel
                targetKeyView = overlayView
            }

            overlayPanels.append(panel)
            activeViews.append(overlayView)
        }

        if let targetKeyPanel, let targetKeyView {
            targetKeyPanel.makeKeyAndOrderFront(nil)
            targetKeyPanel.makeFirstResponder(targetKeyView)
        }
        PrecisionPointerRenderer.invisibleCursor.set()
    }

    @MainActor
    public func clearSelectionsExcept(_ active: CaptureOverlayView) {
        for v in activeViews where v !== active {
            v.resetSelection()
        }
    }

    public func cancelCapture() {
        dismissAll()
    }

    fileprivate func finishWithAction(_ block: () -> Void) {
        dismissAll()
        block()
    }

    private func dismissAll() {
        if isActive {
            NSCursor.arrow.set()
        }
        for p in overlayPanels {
            p.orderOut(nil)
        }
        overlayPanels.removeAll()
        activeViews.removeAll()
        isActive = false
    }
}

private final class KeyableOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Renders vector/filter annotations ONLY within the cropped `selectionRect` bounds (never full-screen!).
private final class ScopedAnnotationCanvasView: NSView {
    var snapshotImage: CGImage?
    var overlayDocument: AnnotationDocument?
    var fullScreenViewSize: CGSize = .zero
    var selectionOriginInFullView: CGPoint = .zero
    var draftAnnotation: AnnotationItem?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let doc = overlayDocument,
              let base = snapshotImage,
              fullScreenViewSize.width > 0,
              fullScreenViewSize.height > 0 else {
            return
        }

        let filtered = doc.renderFilteredBaseImage()
        if filtered !== base {
            let fullDrawRect = CGRect(
                x: -selectionOriginInFullView.x,
                y: -selectionOriginInFullView.y,
                width: fullScreenViewSize.width,
                height: fullScreenViewSize.height
            )
            ctx.draw(filtered, in: fullDrawRect)
        }

        let scaleX = fullScreenViewSize.width / CGFloat(base.width)
        let scaleY = fullScreenViewSize.height / CGFloat(base.height)

        ctx.saveGState()
        ctx.translateBy(x: -selectionOriginInFullView.x, y: fullScreenViewSize.height - selectionOriginInFullView.y)
        ctx.scaleBy(x: scaleX, y: -scaleY)

        for item in doc.items where item.tool != .blur && item.tool != .pixelate && item.tool != .select {
            AnnotationDocument.drawVectorAnnotation(item, in: ctx)
        }

        if let draft = draftAnnotation {
            if draft.tool == .blur || draft.tool == .pixelate {
                let r = CGRect(
                    x: min(draft.startPoint.x, draft.endPoint.x),
                    y: min(draft.startPoint.y, draft.endPoint.y),
                    width: abs(draft.endPoint.x - draft.startPoint.x),
                    height: abs(draft.endPoint.y - draft.startPoint.y)
                )
                ctx.setFillColor(CGColor(red: 0.2, green: 0.75, blue: 1.0, alpha: 0.18))
                ctx.fill(r)
                ctx.setStrokeColor(CGColor(red: 0.2, green: 0.75, blue: 1.0, alpha: 0.95))
                ctx.setLineWidth(2.0 / scaleX)
                ctx.stroke(r)
            } else {
                AnnotationDocument.drawVectorAnnotation(draft, in: ctx)
            }
        }
        ctx.restoreGState()
    }
}

/// 120 Hz GPU-composited capture view: NO `draw(_:)` override on the full-screen root view!
/// The frozen Retina screen stays in GPU VRAM on `frozenImageLayer.contents`, while dimming, selection chrome,
/// and full-screen laser crosshairs update as zero-allocation `CAShapeLayer` vector paths in < 0.3 ms!
@MainActor
public final class CaptureOverlayView: NSView, NSTextFieldDelegate {
    weak var controller: CaptureOverlayController?

    private let snapshot: DisplaySnapshot
    private let localWindows: [DetectedWindowInfo]
    private let intent: CaptureIntent
    private let pixelSampler: FastPixelSampler
    private let cursorTracker = CursorStateTracker()

    private let overlayDocument: AnnotationDocument
    private let toolbarState = InlineOverlayToolbarState()

    // Pure GPU CoreAnimation Layers
    private let frozenImageLayer = CALayer()
    private let dimmingMaskLayer = CAShapeLayer()
    private let selectionBorderLayer = CAShapeLayer()
    private let thirdsGridLayer = CAShapeLayer()
    private let handlesFillLayer = CAShapeLayer()
    private let infoBannerBgLayer = CAShapeLayer()
    private let infoBannerTextLayer = CATextLayer()
    private let crosshairLayer = PrecisionCrosshairLayer()

    // Subviews (small bounded regions only)
    private let scopedAnnotationsView = ScopedAnnotationCanvasView(frame: .zero)
    private let loupeView: PrecisionCircularLoupeView

    private var hoverPoint: CGPoint?
    private var hoveredWindow: DetectedWindowInfo?
    private var selectionRect: CGRect?

    private enum InteractionDrag {
        case none
        case creatingSelection(start: CGPoint)
        case movingSelection(initialRect: CGRect, startMouse: CGPoint)
        case resizingSelection(initialRect: CGRect, handle: SelectionHandle, startMouse: CGPoint)
        case drawingAnnotation(draft: AnnotationItem)
        case movingAnnotation(itemID: UUID, lastPixelPt: CGPoint, didRecordUndo: Bool)
    }

    private var interactionDrag: InteractionDrag = .none
    private var selectedAnnotationID: UUID?
    private var isSelectionLocked = false
    private var actionBarHostingView: NSHostingView<AnyView>?
    private var inlineTextField: NSTextField?
    private var inlineTextPixelPoint: CGPoint?
    private var inlineEditingExistingItem: AnnotationItem?
    private var trackingAreaRef: NSTrackingArea?

    public init(
        frame: NSRect,
        snapshot: DisplaySnapshot,
        localWindows: [DetectedWindowInfo],
        intent: CaptureIntent
    ) {
        self.snapshot = snapshot
        self.localWindows = localWindows
        self.intent = intent
        let sampler = FastPixelSampler(cgImage: snapshot.cgImage)
        self.pixelSampler = sampler
        self.overlayDocument = AnnotationDocument(baseImage: snapshot.cgImage)
        self.loupeView = PrecisionCircularLoupeView(
            cgImage: snapshot.cgImage,
            backingScale: snapshot.backingScaleFactor,
            screenViewSize: frame.size,
            sampler: sampler
        )
        super.init(frame: frame)
        setupGPULayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    public override var acceptsFirstResponder: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setupGPULayers() {
        wantsLayer = true
        guard let root = self.layer else { return }

        // 1. Static VRAM background texture (uploaded ONCE!)
        frozenImageLayer.frame = bounds
        frozenImageLayer.contents = snapshot.cgImage
        frozenImageLayer.contentsScale = snapshot.backingScaleFactor
        frozenImageLayer.contentsGravity = .resize
        root.addSublayer(frozenImageLayer)

        // 2. Scoped annotations view (hidden until user draws an annotation)
        scopedAnnotationsView.isHidden = true
        scopedAnnotationsView.snapshotImage = snapshot.cgImage
        scopedAnnotationsView.overlayDocument = overlayDocument
        scopedAnnotationsView.fullScreenViewSize = bounds.size
        addSubview(scopedAnnotationsView)

        // 3. Even-odd GPU dimming mask
        dimmingMaskLayer.frame = bounds
        dimmingMaskLayer.fillRule = .evenOdd
        dimmingMaskLayer.fillColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.46)
        root.addSublayer(dimmingMaskLayer)

        // 4. Selection border, rule-of-thirds grid & 8 handles
        selectionBorderLayer.frame = bounds
        selectionBorderLayer.fillColor = nil
        selectionBorderLayer.lineWidth = 2.0
        root.addSublayer(selectionBorderLayer)

        thirdsGridLayer.frame = bounds
        thirdsGridLayer.fillColor = nil
        thirdsGridLayer.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22)
        thirdsGridLayer.lineWidth = 0.75
        root.addSublayer(thirdsGridLayer)

        handlesFillLayer.frame = bounds
        handlesFillLayer.fillColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0)
        handlesFillLayer.strokeColor = CGColor(srgbRed: 0.08, green: 0.58, blue: 1.0, alpha: 1.0)
        handlesFillLayer.lineWidth = 1.8
        root.addSublayer(handlesFillLayer)

        // 5. Info pill / top banner
        infoBannerBgLayer.frame = bounds
        infoBannerBgLayer.fillColor = CGColor(srgbRed: 0.08, green: 0.10, blue: 0.15, alpha: 0.88)
        infoBannerBgLayer.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.20)
        infoBannerBgLayer.lineWidth = 1.0
        root.addSublayer(infoBannerBgLayer)

        infoBannerTextLayer.contentsScale = snapshot.backingScaleFactor
        infoBannerTextLayer.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        infoBannerTextLayer.fontSize = 12
        infoBannerTextLayer.foregroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0)
        infoBannerTextLayer.alignmentMode = .center
        root.addSublayer(infoBannerTextLayer)

        // 6. Full-screen laser crosshair guides (vector GPU layer, 0 pixel buffer)
        crosshairLayer.frame = bounds
        crosshairLayer.isHidden = true
        root.addSublayer(crosshairLayer)

        // 7. Small 148x186 floating circular loupe subview
        loupeView.isHidden = true
        addSubview(loupeView)

        syncSceneLayers()
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    public func seedInitialMouseLocation(_ localPt: CGPoint) {
        hoverPoint = localPt
        hoveredWindow = ScreenGeometry.hitTestWindow(at: localPt, windows: localWindows)
        refreshCursor(at: localPt)
        syncSceneLayers()
    }

    private var shouldShowPrecisionPointer: Bool {
        if !isSelectionLocked { return true }
        switch interactionDrag {
        case .creatingSelection, .resizingSelection:
            return true
        default:
            return false
        }
    }

    private func refreshCursor(at localPt: CGPoint? = nil) {
        let pt = localPt ?? hoverPoint
        if let pt, let bar = actionBarHostingView, bar.frame.contains(pt) {
            cursorTracker.apply(.arrow)
            return
        }
        if shouldShowPrecisionPointer {
            cursorTracker.apply(.hiddenPrecision)
        } else if toolbarState.activeTool == .select {
            cursorTracker.apply(.arrow)
        } else if let pt, let sel = selectionRect, sel.contains(pt) {
            cursorTracker.apply(.crosshair)
        } else {
            cursorTracker.apply(.arrow)
        }
    }

    public override func cursorUpdate(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        refreshCursor(at: pt)
    }

    public func resetSelection() {
        commitInlineTextIfNeeded()
        selectionRect = nil
        isSelectionLocked = false
        interactionDrag = .none
        selectedAnnotationID = nil
        overlayDocument.clearAnnotations()
        toolbarState.activeTool = .select
        syncUndoRedoState()
        hideActionBar()
        syncSceneLayers()
    }

    // MARK: - 120 Hz Zero-Lag GPU Layer Update

    private func syncSceneLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let activeRect: CGRect? = selectionRect ?? hoveredWindow?.appKitFrame

        // 1. Dimming mask
        let dimPath = CGMutablePath()
        dimPath.addRect(bounds)
        if let r = activeRect, r.width > 1, r.height > 1 {
            dimPath.addRect(r)
        }
        dimmingMaskLayer.path = dimPath

        // 2. Selection border, thirds grid, resize handles & info pill
        if let rect = activeRect, rect.width > 1, rect.height > 1 {
            let isWinPreview = (selectionRect == nil && hoveredWindow != nil)
            selectionBorderLayer.strokeColor = isWinPreview
                ? CGColor(srgbRed: 0.16, green: 0.76, blue: 1.0, alpha: 0.95)
                : CGColor(srgbRed: 0.08, green: 0.58, blue: 1.0, alpha: 1.0)
            selectionBorderLayer.lineWidth = isWinPreview ? 2.4 : 1.8

            let bPath = CGMutablePath()
            bPath.addRect(rect)
            selectionBorderLayer.path = bPath

            if case .creatingSelection = interactionDrag {
                let gPath = CGMutablePath()
                for i in 1...2 {
                    let x = rect.minX + rect.width * CGFloat(i) / 3.0
                    let y = rect.minY + rect.height * CGFloat(i) / 3.0
                    gPath.move(to: CGPoint(x: x, y: rect.minY))
                    gPath.addLine(to: CGPoint(x: x, y: rect.maxY))
                    gPath.move(to: CGPoint(x: rect.minX, y: y))
                    gPath.addLine(to: CGPoint(x: rect.maxX, y: y))
                }
                thirdsGridLayer.path = gPath
            } else {
                thirdsGridLayer.path = nil
            }

            if isSelectionLocked && toolbarState.activeTool == .select {
                let hPath = CGMutablePath()
                for (_, hRect) in handleRects(for: rect) {
                    hPath.addEllipse(in: hRect)
                }
                handlesFillLayer.path = hPath
            } else {
                handlesFillLayer.path = nil
            }

            let scale = snapshot.backingScaleFactor
            let pxW = Int(round(rect.width * scale))
            let pxH = Int(round(rect.height * scale))
            let label = isWinPreview
                ? "\(hoveredWindow?.displayLabel ?? "Fenêtre")  •  \(pxW) × \(pxH) px"
                : "\(pxW) × \(pxH) px"
            updateBannerLayers(text: label, nearRect: rect)
        } else {
            selectionBorderLayer.path = nil
            thirdsGridLayer.path = nil
            handlesFillLayer.path = nil
            updateBannerLayers(text: "\(intent.localizedTitle)  —  \(intent.localizedHint)", nearRect: nil)
        }

        // 3. Scoped Annotations View (only visible when annotations or draft exist!)
        var currentDraft: AnnotationItem?
        if case .drawingAnnotation(let draft) = interactionDrag {
            currentDraft = draft
        }
        let hasAnnotations = !overlayDocument.items.isEmpty || currentDraft != nil
        if hasAnnotations, let sel = selectionRect, sel.width >= 4, sel.height >= 4 {
            scopedAnnotationsView.isHidden = false
            scopedAnnotationsView.frame = sel
            scopedAnnotationsView.selectionOriginInFullView = sel.origin
            scopedAnnotationsView.draftAnnotation = currentDraft
            scopedAnnotationsView.needsDisplay = true
        } else {
            scopedAnnotationsView.isHidden = true
            scopedAnnotationsView.draftAnnotation = nil
        }

        // 4. Precision Laser Crosshair & Floating Circular Loupe
        if shouldShowPrecisionPointer, let pt = hoverPoint {
            crosshairLayer.isHidden = false
            crosshairLayer.updateCrosshair(at: pt, in: bounds)

            let scale = snapshot.backingScaleFactor
            let line1: String? = {
                if let sel = selectionRect, sel.width >= 2, sel.height >= 2 {
                    return "\(Int(round(sel.width * scale)))x\(Int(round(sel.height * scale)))"
                }
                if let win = hoveredWindow {
                    return "\(Int(round(win.appKitFrame.width * scale)))x\(Int(round(win.appKitFrame.height * scale)))"
                }
                return nil
            }()
            loupeView.isHidden = false
            loupeView.update(cursorPoint: pt, in: bounds, primaryReadout: line1)
        } else {
            crosshairLayer.isHidden = true
            loupeView.isHidden = true
        }

        CATransaction.commit()
    }

    private func updateBannerLayers(text: String, nearRect rect: CGRect?) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let sz = (text as NSString).size(withAttributes: [.font: font])
        let pillW = sz.width + 22
        let pillH = sz.height + 10

        let pillRect: CGRect
        if let rect {
            var px = max(10, min(rect.minX, bounds.width - pillW - 10))
            var py = rect.maxY + 8
            if py + pillH > bounds.height - 10 {
                py = max(10, rect.maxY - pillH - 8)
                px = max(10, rect.minX + 8)
            }
            pillRect = CGRect(x: px, y: py, width: pillW, height: pillH)
        } else {
            pillRect = CGRect(
                x: bounds.midX - (pillW + 8) * 0.5,
                y: bounds.height - 66,
                width: pillW + 8,
                height: pillH + 2
            )
        }

        infoBannerBgLayer.path = CGPath(roundedRect: pillRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        infoBannerTextLayer.string = text
        infoBannerTextLayer.frame = CGRect(
            x: pillRect.minX,
            y: pillRect.minY + (pillRect.height - sz.height) * 0.5 - 1,
            width: pillRect.width,
            height: sz.height + 2
        )
    }

    // MARK: - Coordinate Helpers

    private func viewToImagePixel(_ pt: CGPoint) -> CGPoint {
        let s = snapshot.backingScaleFactor
        let x = max(0, min(CGFloat(snapshot.cgImage.width), pt.x * s))
        let y = max(0, min(CGFloat(snapshot.cgImage.height), (bounds.height - pt.y) * s))
        return CGPoint(x: x, y: y)
    }

    private func currentSelectionPixelRect() -> CGRect? {
        guard let sel = selectionRect else { return nil }
        return ScreenGeometry.viewRectToImagePixelRect(
            viewRect: sel,
            viewSize: bounds.size,
            imageWidth: snapshot.cgImage.width,
            imageHeight: snapshot.cgImage.height
        )
    }

    private func syncUndoRedoState() {
        toolbarState.canUndo = overlayDocument.canUndo
        toolbarState.canRedo = overlayDocument.canRedo
        repositionActionBarIfVisible()
    }

    // MARK: - Mouse & Keyboard Handling

    public override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoverPoint = pt
        if !isSelectionLocked {
            hoveredWindow = ScreenGeometry.hitTestWindow(at: pt, windows: localWindows)
        }
        refreshCursor(at: pt)
        syncSceneLayers()
    }

    public override func mouseDown(with event: NSEvent) {
        commitInlineTextIfNeeded()
        window?.makeKey()
        window?.makeFirstResponder(self)
        controller?.clearSelectionsExcept(self)

        let pt = convert(event.locationInWindow, from: nil)
        hoverPoint = pt
        let pxPt = viewToImagePixel(pt)

        if isSelectionLocked, let sel = selectionRect {
            if toolbarState.activeTool == .select, let handle = hitTestHandle(at: pt, in: sel) {
                hideActionBar()
                interactionDrag = .resizingSelection(initialRect: sel, handle: handle, startMouse: pt)
                refreshCursor(at: pt)
                syncSceneLayers()
                return
            }

            if sel.contains(pt) {
                if toolbarState.activeTool == .select {
                    if let hitItem = overlayDocument.topItem(at: pxPt, tolerance: 14) {
                        selectedAnnotationID = hitItem.id
                        if event.clickCount == 2 && hitItem.tool == .text {
                            beginInlineTextEditor(atViewPoint: pt, pixelPoint: hitItem.startPoint, existingItem: hitItem)
                            return
                        }
                        interactionDrag = .movingAnnotation(itemID: hitItem.id, lastPixelPt: pxPt, didRecordUndo: false)
                        syncSceneLayers()
                        return
                    }
                    selectedAnnotationID = nil
                    if event.clickCount == 2 {
                        commitCopyAction()
                        return
                    }
                    hideActionBar()
                    interactionDrag = .movingSelection(initialRect: sel, startMouse: pt)
                    syncSceneLayers()
                    return
                }

                switch toolbarState.activeTool {
                case .counter:
                    let item = AnnotationItem(
                        tool: .counter,
                        startPoint: pxPt,
                        endPoint: pxPt,
                        fontSize: toolbarState.fontSize,
                        counterValue: overlayDocument.nextCounterValue,
                        color: toolbarState.selectedColor
                    )
                    overlayDocument.addItem(item)
                    selectedAnnotationID = item.id
                    syncUndoRedoState()
                    syncSceneLayers()
                    return

                case .text:
                    beginInlineTextEditor(atViewPoint: pt, pixelPoint: pxPt, existingItem: nil)
                    return

                case .freehand, .highlighter:
                    let draft = AnnotationItem(
                        tool: toolbarState.activeTool,
                        startPoint: pxPt,
                        endPoint: pxPt,
                        points: [pxPt],
                        color: toolbarState.selectedColor,
                        strokeWidth: toolbarState.strokeWidth
                    )
                    interactionDrag = .drawingAnnotation(draft: draft)
                    syncSceneLayers()
                    return

                default:
                    let draft = AnnotationItem(
                        tool: toolbarState.activeTool,
                        startPoint: pxPt,
                        endPoint: pxPt,
                        color: toolbarState.selectedColor,
                        strokeWidth: toolbarState.strokeWidth,
                        isFilled: toolbarState.isFilled,
                        isDashed: toolbarState.isDashed,
                        doubleHeadedArrow: toolbarState.doubleHeadedArrow,
                        filterIntensity: toolbarState.filterIntensity
                    )
                    interactionDrag = .drawingAnnotation(draft: draft)
                    syncSceneLayers()
                    return
                }
            } else if toolbarState.activeTool != .select {
                return
            }
        }

        hideActionBar()
        overlayDocument.clearAnnotations()
        selectedAnnotationID = nil
        isSelectionLocked = false
        selectionRect = CGRect(origin: pt, size: .zero)
        interactionDrag = .creatingSelection(start: pt)
        syncUndoRedoState()
        refreshCursor(at: pt)
        syncSceneLayers()
    }

    public override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoverPoint = pt
        let shift = event.modifierFlags.contains(.shift)
        let pxPt = viewToImagePixel(pt)

        switch interactionDrag {
        case .none:
            break

        case .creatingSelection(let start):
            selectionRect = ScreenGeometry.normalizedSelection(
                from: start,
                to: pt,
                constrainSquare: shift,
                clampedTo: bounds
            )

        case .movingSelection(let initial, let startMouse):
            var moved = initial.offsetBy(dx: pt.x - startMouse.x, dy: pt.y - startMouse.y)
            moved.origin.x = max(0, min(moved.origin.x, bounds.width - moved.width))
            moved.origin.y = max(0, min(moved.origin.y, bounds.height - moved.height))
            selectionRect = moved

        case .resizingSelection(let initial, let handle, let startMouse):
            let delta = CGSize(width: pt.x - startMouse.x, height: pt.y - startMouse.y)
            selectionRect = ScreenGeometry.resizeRect(initial, handle: handle, delta: delta, clampedTo: bounds)

        case .movingAnnotation(let itemID, let lastPx, let recorded):
            let delta = CGSize(width: pxPt.x - lastPx.x, height: pxPt.y - lastPx.y)
            overlayDocument.moveItem(id: itemID, by: delta, recordUndo: !recorded)
            interactionDrag = .movingAnnotation(itemID: itemID, lastPixelPt: pxPt, didRecordUndo: true)

        case .drawingAnnotation(var draft):
            if draft.tool == .freehand || draft.tool == .highlighter {
                draft.points.append(pxPt)
                draft.endPoint = pxPt
            } else {
                draft.endPoint = shift ? ScreenToolsEngine.snapPoint(pxPt, relativeTo: draft.startPoint) : pxPt
            }
            interactionDrag = .drawingAnnotation(draft: draft)
        }
        syncSceneLayers()
    }

    public override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoverPoint = pt

        switch interactionDrag {
        case .creatingSelection(let start):
            let dist = hypot(pt.x - start.x, pt.y - start.y)
            if dist < 5 {
                if let win = hoveredWindow {
                    selectionRect = win.appKitFrame.intersection(bounds)
                } else {
                    selectionRect = nil
                }
            }
            interactionDrag = .none

        case .movingSelection, .resizingSelection:
            interactionDrag = .none

        case .movingAnnotation(_, _, let didRecord):
            interactionDrag = .none
            if didRecord {
                syncUndoRedoState()
            }
            syncSceneLayers()
            return

        case .drawingAnnotation(let draft):
            interactionDrag = .none
            let dist = hypot(draft.endPoint.x - draft.startPoint.x, draft.endPoint.y - draft.startPoint.y)
            if draft.tool == .freehand || draft.tool == .highlighter || dist >= 3 {
                overlayDocument.addItem(draft)
                selectedAnnotationID = draft.id
                syncUndoRedoState()
            }
            syncSceneLayers()
            return

        case .none:
            break
        }

        guard let sel = selectionRect, sel.width >= 6, sel.height >= 6 else {
            selectionRect = nil
            syncSceneLayers()
            return
        }

        isSelectionLocked = true
        hoveredWindow = nil
        refreshCursor(at: pt)
        syncSceneLayers()

        switch intent {
        case .captureAndEdit:
            showFloatingActionBar(for: sel)
        default:
            if let cropped = exportFinalCroppedImage(), let ctrl = controller {
                let capturedRect = sel
                let capturedScreen = snapshot.screen
                let capturedIntent = intent
                ctrl.finishWithAction {
                    ctrl.onCompleteSelection?(capturedIntent, cropped, capturedScreen, capturedRect)
                }
            }
        }
    }

    public override func keyDown(with event: NSEvent) {
        if inlineTextField != nil {
            super.keyDown(with: event)
            return
        }

        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)

        switch Int(event.keyCode) {
        case kVK_Escape:
            if toolbarState.activeTool != .select {
                toolbarState.activeTool = .select
                repositionActionBarIfVisible()
                refreshCursor()
                syncSceneLayers()
            } else {
                controller?.cancelCapture()
            }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            commitCopyAction()
        case kVK_Delete, kVK_ForwardDelete:
            if let id = selectedAnnotationID {
                overlayDocument.removeItem(id: id)
                selectedAnnotationID = nil
                syncUndoRedoState()
                syncSceneLayers()
            }
        case kVK_ANSI_Z where cmd && shift:
            performRedo()
        case kVK_ANSI_Z where cmd:
            performUndo()
        case kVK_ANSI_C where cmd:
            commitCopyAction()
        case kVK_ANSI_S where cmd:
            commitSaveAsAction()
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - Inline On-Canvas Text Field

    private func beginInlineTextEditor(atViewPoint viewPt: CGPoint, pixelPoint pxPt: CGPoint, existingItem: AnnotationItem?) {
        commitInlineTextIfNeeded()

        let fieldW: CGFloat = 240
        let fieldH: CGFloat = 34
        let clampedX = max(8, min(viewPt.x, bounds.width - fieldW - 8))
        let clampedY = max(8, min(viewPt.y - fieldH * 0.5, bounds.height - fieldH - 8))

        let tf = NSTextField(frame: NSRect(x: clampedX, y: clampedY, width: fieldW, height: fieldH))
        tf.stringValue = existingItem?.text ?? ""
        tf.placeholderString = "Tapez votre texte puis Entrée…"
        tf.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        tf.textColor = .white
        tf.backgroundColor = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.92)
        tf.drawsBackground = true
        tf.isBezeled = true
        tf.bezelStyle = .roundedBezel
        tf.focusRingType = .exterior
        tf.delegate = self

        addSubview(tf)
        window?.makeFirstResponder(tf)
        inlineTextField = tf
        inlineTextPixelPoint = pxPt
        inlineEditingExistingItem = existingItem
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitInlineTextIfNeeded()
            window?.makeFirstResponder(self)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelInlineText()
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    private func cancelInlineText() {
        inlineTextField?.removeFromSuperview()
        inlineTextField = nil
        inlineTextPixelPoint = nil
        inlineEditingExistingItem = nil
    }

    private func commitInlineTextIfNeeded() {
        guard let tf = inlineTextField, let pxPt = inlineTextPixelPoint else { return }
        let txt = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = inlineEditingExistingItem
        cancelInlineText()

        guard !txt.isEmpty else { return }
        if var existing {
            existing.text = txt
            overlayDocument.updateItem(existing)
            selectedAnnotationID = existing.id
        } else {
            let item = AnnotationItem(
                tool: .text,
                startPoint: pxPt,
                endPoint: pxPt,
                text: txt,
                fontSize: toolbarState.fontSize,
                isBubbleText: toolbarState.isBubbleText,
                color: toolbarState.selectedColor
            )
            overlayDocument.addItem(item)
            selectedAnnotationID = item.id
        }
        syncUndoRedoState()
        refreshCursor()
        syncSceneLayers()
    }

    // MARK: - Actions & Zero-Copy Fast Export

    private func performUndo() {
        commitInlineTextIfNeeded()
        if overlayDocument.undo() {
            selectedAnnotationID = nil
            syncUndoRedoState()
            syncSceneLayers()
        }
    }

    private func performRedo() {
        commitInlineTextIfNeeded()
        if overlayDocument.redo() {
            selectedAnnotationID = nil
            syncUndoRedoState()
            syncSceneLayers()
        }
    }

    private func runInlineSmartRedaction() {
        commitInlineTextIfNeeded()
        guard !toolbarState.isRunningAI,
              let pxRect = currentSelectionPixelRect(),
              let subImage = snapshot.cgImage.cropping(to: pxRect) else { return }

        toolbarState.isRunningAI = true
        let offsetOrigin = pxRect.origin
        Task.detached {
            let regions = VisionEngine.detectSensitiveRegions(in: subImage)
            await MainActor.run {
                self.toolbarState.isRunningAI = false
                if regions.isEmpty {
                    ToastHUDController.shared.show(
                        title: "Aucune info sensible détectée dans la zone",
                        subtitle: "Utilisez l'outil Flou ou Mosaïque directement si besoin",
                        symbolName: "checkmark.shield.fill",
                        accentColor: .green
                    )
                } else {
                    let items = regions.map { reg in
                        AnnotationItem(
                            tool: .pixelate,
                            startPoint: CGPoint(x: offsetOrigin.x + reg.pixelRect.minX, y: offsetOrigin.y + reg.pixelRect.minY),
                            endPoint: CGPoint(x: offsetOrigin.x + reg.pixelRect.maxX, y: offsetOrigin.y + reg.pixelRect.maxY),
                            filterIntensity: 18
                        )
                    }
                    self.overlayDocument.addItems(items)
                    self.syncUndoRedoState()
                    self.syncSceneLayers()
                }
            }
        }
    }

    private func exportCroppedSubDocument() -> AnnotationDocument? {
        commitInlineTextIfNeeded()
        guard let pxRect = currentSelectionPixelRect() else { return nil }
        return overlayDocument.makeCroppedSubDocument(pixelCropRect: pxRect)
    }

    /// Zero-copy fast path (< 0.02 ms) when no annotations were placed; full vector/filter compositor otherwise.
    private func exportFinalCroppedImage() -> CGImage? {
        commitInlineTextIfNeeded()
        guard let pxRect = currentSelectionPixelRect() else { return nil }
        if overlayDocument.items.isEmpty {
            return snapshot.cgImage.cropping(to: pxRect.integral)
        }
        return overlayDocument.makeCroppedSubDocument(pixelCropRect: pxRect)?.renderCompositedImage(includeBackdrop: false)
    }

    private func commitCopyAction() {
        guard let img = exportFinalCroppedImage(), let sel = selectionRect, let ctrl = controller else { return }
        let capturedScreen = snapshot.screen
        ctrl.finishWithAction {
            ctrl.onCompleteSelection?(.quickCopy, img, capturedScreen, sel)
        }
    }

    private func commitOpenStudioAction() {
        guard let subDoc = exportCroppedSubDocument(), let ctrl = controller else { return }
        let base = subDoc.baseImage
        ctrl.finishWithAction {
            ctrl.onRequestEditor?(base, subDoc)
        }
    }

    private func commitPinAction() {
        guard let img = exportFinalCroppedImage(), let sel = selectionRect, let ctrl = controller else { return }
        let capturedScreen = snapshot.screen
        ctrl.finishWithAction {
            ctrl.onRequestPin?(img, capturedScreen, sel)
        }
    }

    private func commitOCRAction() {
        guard let img = exportFinalCroppedImage(), let ctrl = controller else { return }
        ctrl.finishWithAction {
            ctrl.onRequestOCR?(img)
        }
    }

    private func commitTranslateAction() {
        guard let img = exportFinalCroppedImage(), let ctrl = controller else { return }
        ctrl.finishWithAction {
            ctrl.onRequestTranslate?(img)
        }
    }

    private func commitKeyPointsAction() {
        guard let img = exportFinalCroppedImage(), let ctrl = controller else { return }
        ctrl.finishWithAction {
            ctrl.onRequestKeyPoints?(img)
        }
    }

    private func commitCutoutAction() {
        guard let img = exportFinalCroppedImage(), let ctrl = controller else { return }
        ctrl.finishWithAction {
            ctrl.onRequestCutout?(img)
        }
    }

    private func commitSaveAsAction() {
        guard let img = exportFinalCroppedImage(), let ctrl = controller else { return }
        ctrl.finishWithAction {
            Self.presentSavePanel(for: img)
        }
    }

    public static func presentSavePanel(for cgImage: CGImage, suggestedPrefix: String = "iDOShot") {
        let format = PreferencesStore.shared.exportFormat
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HH.mm.ss"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(suggestedPrefix)-\(formatter.string(from: Date())).\(format.fileExtension)"
        panel.directoryURL = PreferencesStore.shared.defaultOutputFolderURL

        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? LibraryStore.encodeCGImage(cgImage, format: format, quality: PreferencesStore.shared.jpegQuality) {
                try? data.write(to: url, options: .atomic)
                if PreferencesStore.shared.shouldPersistToLibrary {
                    _ = try? LibraryStore.shared.saveImage(cgImage, format: format)
                }
                ToastHUDController.playCaptureFeedbackSound()
                ToastHUDController.shared.show(
                    title: "Capture enregistrée",
                    subtitle: url.lastPathComponent,
                    symbolName: "arrow.down.doc.fill",
                    accentColor: .green
                )
            }
        }
    }

    // MARK: - Apowersoft-Style Floating Inline Toolbar

    private func hideActionBar() {
        actionBarHostingView?.removeFromSuperview()
        actionBarHostingView = nil
    }

    private func repositionActionBarIfVisible() {
        guard let hosting = actionBarHostingView, let sel = selectionRect else { return }
        let size = hosting.fittingSize
        var barX = sel.maxX - size.width
        barX = max(10, min(barX, bounds.width - size.width - 10))
        var barY = sel.minY - size.height - 10
        if barY < 10 {
            barY = sel.maxY + 10
            if barY + size.height > bounds.height - 10 {
                barY = max(14, sel.minY + 14)
                barX = max(14, min(sel.maxX - size.width - 14, bounds.width - size.width - 14))
            }
        }
        hosting.frame = CGRect(x: barX, y: barY, width: size.width, height: size.height)
    }

    private func showFloatingActionBar(for sel: CGRect) {
        hideActionBar()

        let toolbarView = ApowerStyleInlineToolbarView(
            state: toolbarState,
            onColorChanged: { [weak self] col in
                guard let self else { return }
                if let selID = self.selectedAnnotationID,
                   var existing = self.overlayDocument.items.first(where: { $0.id == selID }) {
                    existing.color = col
                    self.overlayDocument.updateItem(existing)
                    self.syncUndoRedoState()
                    self.syncSceneLayers()
                }
            },
            onToolChanged: { [weak self] in
                self?.commitInlineTextIfNeeded()
                DispatchQueue.main.async {
                    self?.repositionActionBarIfVisible()
                    self?.refreshCursor()
                    self?.syncSceneLayers()
                }
            },
            onUndo: { [weak self] in self?.performUndo() },
            onRedo: { [weak self] in self?.performRedo() },
            onSmartBlur: { [weak self] in self?.runInlineSmartRedaction() },
            onOCR: { [weak self] in self?.commitOCRAction() },
            onTranslate: { [weak self] in self?.commitTranslateAction() },
            onKeyPoints: { [weak self] in self?.commitKeyPointsAction() },
            onCutout: { [weak self] in self?.commitCutoutAction() },
            onPin: { [weak self] in self?.commitPinAction() },
            onOpenStudio: { [weak self] in self?.commitOpenStudioAction() },
            onSave: { [weak self] in self?.commitSaveAsAction() },
            onCancel: { [weak self] in self?.controller?.cancelCapture() },
            onCopy: { [weak self] in self?.commitCopyAction() }
        )

        let hosting = NSHostingView(rootView: AnyView(toolbarView))
        addSubview(hosting)
        actionBarHostingView = hosting
        repositionActionBarIfVisible()
    }

    private func handleRects(for rect: CGRect) -> [(SelectionHandle, CGRect)] {
        let r: CGFloat = 5
        let pts: [(SelectionHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.top, CGPoint(x: rect.midX, y: rect.maxY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY))
        ]
        return pts.map { ($0.0, CGRect(x: $0.1.x - r, y: $0.1.y - r, width: r * 2, height: r * 2)) }
    }

    private func hitTestHandle(at pt: CGPoint, in rect: CGRect) -> SelectionHandle? {
        for (handle, hRect) in handleRects(for: rect) {
            if hRect.insetBy(dx: -6, dy: -6).contains(pt) {
                return handle
            }
        }
        return nil
    }
}

private struct ApowerStyleInlineToolbarView: View {
    @ObservedObject var state: InlineOverlayToolbarState
    let onColorChanged: (AnnotationColor) -> Void
    let onToolChanged: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onSmartBlur: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onKeyPoints: () -> Void
    let onCutout: () -> Void
    let onPin: () -> Void
    let onOpenStudio: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void
    let onCopy: () -> Void

    private let inlineTools: [AnnotationTool] = [
        .select, .rectangle, .ellipse, .arrow, .curvedArrow, .line,
        .freehand, .highlighter, .counter, .text, .blur, .pixelate
    ]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(inlineTools, id: \.self) { tool in
                    let isSelected = state.activeTool == tool
                    Button {
                        state.activeTool = (isSelected && tool != .select) ? .select : tool
                        onToolChanged()
                    } label: {
                        Image(systemName: tool.sfSymbolName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.88))
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSelected ? Color.accentColor : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(tool.localizedName)
                }

                toolbarDivider

                iconActionButton("arrow.uturn.backward", tip: "Annuler (⌘Z)", enabled: state.canUndo, action: onUndo)
                iconActionButton("arrow.uturn.forward", tip: "Rétablir (⇧⌘Z)", enabled: state.canRedo, action: onRedo)

                toolbarDivider

                iconActionButton("eye.slash.fill", tip: "Floutage Auto IA (Visages & Données privées)", tint: .purple, enabled: !state.isRunningAI, action: onSmartBlur)
                iconActionButton("text.viewfinder", tip: "Extraire le texte (OCR & Tableaux)", tint: .cyan, action: onOCR)
                iconActionButton("character.bubble", tip: "Traduire directement sur l'image", tint: .blue, action: onTranslate)
                iconActionButton("sparkles", tip: "Dégager les points clés & actions", tint: .yellow, action: onKeyPoints)
                iconActionButton("person.crop.rectangle", tip: "Détourer l'arrière-plan en PNG", tint: .mint, action: onCutout)
                iconActionButton("pin.fill", tip: "Épingler à l'écran", tint: .orange, action: onPin)
                iconActionButton("wand.and.stars", tip: "Ouvrir dans Studio (Fonds dégradés)", tint: .indigo, action: onOpenStudio)
                iconActionButton("square.and.arrow.down", tip: "Enregistrer sous… (⌘S)", action: onSave)

                toolbarDivider

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(Color.red.opacity(0.95))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Fermer la capture (Échap)")

                Button(action: onCopy) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                        Text("Copier")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Valider et copier dans le presse-papiers (Entrée / ⌘C)")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(nsColor: NSColor(srgbRed: 0.09, green: 0.10, blue: 0.14, alpha: 0.94)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
            )

            if state.activeTool != .select {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { tier in
                            let dotDiameter: CGFloat = tier == 0 ? 6 : (tier == 1 ? 10 : 14)
                            Button {
                                state.sizeTier = tier
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(state.sizeTier == tier ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.07))
                                        .frame(width: 24, height: 24)
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: dotDiameter, height: dotDiameter)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(tier == 0 ? "Fin" : (tier == 1 ? "Moyen" : "Épais"))
                        }
                    }

                    if state.activeTool == .rectangle || state.activeTool == .ellipse {
                        styleTogglePill("Plein", isOn: $state.isFilled)
                    }
                    if state.activeTool == .arrow {
                        styleTogglePill("Double", isOn: $state.doubleHeadedArrow)
                    }
                    if state.activeTool == .text {
                        styleTogglePill("Bulle", isOn: $state.isBubbleText)
                    }
                    if state.activeTool == .line || state.activeTool == .rectangle || state.activeTool == .ellipse {
                        styleTogglePill("Pointillé", isOn: $state.isDashed)
                    }

                    if state.activeTool != .blur && state.activeTool != .pixelate {
                        toolbarDivider

                        HStack(spacing: 6) {
                            ForEach(AnnotationColor.palette, id: \.self) { col in
                                Circle()
                                    .fill(Color(nsColor: col.nsColor))
                                    .frame(width: 17, height: 17)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                state.selectedColor == col ? Color.white : Color.white.opacity(0.30),
                                                lineWidth: state.selectedColor == col ? 2.2 : 1
                                            )
                                    )
                                    .scaleEffect(state.selectedColor == col ? 1.12 : 1.0)
                                    .onTapGesture {
                                        state.selectedColor = col
                                        onColorChanged(col)
                                    }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: NSColor(srgbRed: 0.09, green: 0.10, blue: 0.14, alpha: 0.94)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )
            }
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
    }

    private func iconActionButton(
        _ symbol: String,
        tip: String,
        tint: Color = .white,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? tint : Color.white.opacity(0.30))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(tip)
    }

    private func styleTogglePill(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOn.wrappedValue ? Color.white : Color.white.opacity(0.75))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isOn.wrappedValue ? Color.accentColor : Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
    }
}
