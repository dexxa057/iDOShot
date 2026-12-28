import AppKit
import SwiftUI
import Carbon
import iDOShotCore

public final class PinnedImageManager {
    public static let shared = PinnedImageManager()
    private var controllers: [UUID: PinnedImageWindowController] = [:]

    private init() {}

    public func pinImage(
        _ cgImage: CGImage,
        on screen: NSScreen? = nil,
        initialScreenRect: CGRect? = nil,
        onEdit: ((CGImage) -> Void)? = nil,
        onOCR: ((CGImage) -> Void)? = nil
    ) {
        let controller = PinnedImageWindowController(
            cgImage: cgImage,
            screen: screen,
            initialLocalRect: initialScreenRect,
            onEdit: onEdit,
            onOCR: onOCR
        )
        let id = controller.pinID
        controller.onClose = { [weak self] in
            self?.controllers.removeValue(forKey: id)
        }
        controllers[id] = controller
        controller.showWindow(nil)
        ToastHUDController.playCaptureFeedbackSound()
    }

    public func closeAllPins() {
        for (_, c) in controllers {
            c.close()
        }
        controllers.removeAll()
    }
}

public final class PinnedImageWindowController: NSWindowController {
    public let pinID = UUID()
    public var onClose: (() -> Void)?

    private let cgImage: CGImage
    private let onEdit: ((CGImage) -> Void)?
    private let onOCR: ((CGImage) -> Void)?
    private var zoomScale: CGFloat = 1.0
    private var pinOpacity: CGFloat = 1.0
    private let basePointSize: CGSize

    public init(
        cgImage: CGImage,
        screen: NSScreen?,
        initialLocalRect: CGRect?,
        onEdit: ((CGImage) -> Void)?,
        onOCR: ((CGImage) -> Void)?
    ) {
        self.cgImage = cgImage
        self.onEdit = onEdit
        self.onOCR = onOCR

        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let scale = targetScreen?.backingScaleFactor ?? 2.0
        let ptSize = CGSize(
            width: max(80, CGFloat(cgImage.width) / scale),
            height: max(60, CGFloat(cgImage.height) / scale)
        )
        self.basePointSize = ptSize

        let screenOrigin = targetScreen?.frame.origin ?? .zero
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1200, height: 800)
        let frame: NSRect
        if let initialLocalRect, initialLocalRect.width >= 40 {
            frame = NSRect(
                x: screenOrigin.x + initialLocalRect.origin.x,
                y: screenOrigin.y + initialLocalRect.origin.y,
                width: ptSize.width,
                height: ptSize.height
            )
        } else {
            frame = NSRect(
                x: visible.midX - ptSize.width * 0.5,
                y: visible.midY - ptSize.height * 0.5,
                width: ptSize.width,
                height: ptSize.height
            )
        }

        let panel = FloatingPinPanel(
            contentRect: frame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.aspectRatio = ptSize
        panel.minSize = NSSize(width: 72, height: max(48, 72 * (ptSize.height / max(1, ptSize.width))))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        super.init(window: panel)

        let pinView = PinnedContentView(
            cgImage: cgImage,
            showBorder: PreferencesStore.shared.showFloatingPinBorder
        )
        pinView.ownerController = self
        panel.contentView = pinView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    fileprivate func adjustZoom(delta: CGFloat) {
        guard let win = window else { return }
        zoomScale = max(0.25, min(4.0, zoomScale + delta))
        let newW = basePointSize.width * zoomScale
        let newH = basePointSize.height * zoomScale
        let center = CGPoint(x: win.frame.midX, y: win.frame.midY)
        let newFrame = NSRect(x: center.x - newW * 0.5, y: center.y - newH * 0.5, width: newW, height: newH)
        win.setFrame(newFrame, display: true, animate: false)
    }

    fileprivate func adjustOpacity(delta: CGFloat) {
        pinOpacity = max(0.18, min(1.0, pinOpacity + delta))
        window?.alphaValue = pinOpacity
    }

    fileprivate func setExactOpacity(_ value: CGFloat) {
        pinOpacity = max(0.18, min(1.0, value))
        window?.alphaValue = pinOpacity
    }

    fileprivate func copyImage() {
        ClipboardMonitor.shared.markInternalWrite()
        ToastHUDController.copyImageToPasteboard(cgImage)
        ToastHUDController.shared.show(title: "Épingle copiée", symbolName: "doc.on.doc.fill")
    }

    fileprivate func saveImage() {
        CaptureOverlayView.presentSavePanel(for: cgImage, suggestedPrefix: "iDOShot-Pin")
    }

    fileprivate func openInEditor() {
        let img = cgImage
        let cb = onEdit
        closePin()
        cb?(img)
    }

    fileprivate func runOCR() {
        onOCR?(cgImage)
    }

    public func closePin() {
        window?.orderOut(nil)
        close()
        onClose?()
    }
}

private final class FloatingPinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class PinnedContentView: NSView {
    weak var ownerController: PinnedImageWindowController?
    private let cgImage: CGImage
    private let showBorder: Bool
    private var isHovered = false
    private var trackingRef: NSTrackingArea?
    private var toolbarHosting: NSHostingView<AnyView>?

    init(cgImage: CGImage, showBorder: Bool) {
        self.cgImage = cgImage
        self.showBorder = showBorder
        super.init(frame: .zero)
        self.wantsLayer = true
        setupHoverToolbar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override var acceptsFirstResponder: Bool { true }

    private func setupHoverToolbar() {
        let pill = HStack(spacing: 6) {
            Button { [weak self] in self?.ownerController?.copyImage() } label: {
                Image(systemName: "doc.on.doc")
            }
            .help("Copier (⌘C)")

            Button { [weak self] in self?.ownerController?.openInEditor() } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .help("Éditer")

            Button { [weak self] in self?.ownerController?.runOCR() } label: {
                Image(systemName: "text.viewfinder")
            }
            .help("Extraire le texte OCR")

            Button { [weak self] in
                guard let c = self?.ownerController, let win = c.window else { return }
                c.setExactOpacity(win.alphaValue < 0.9 ? 1.0 : 0.55)
            } label: {
                Image(systemName: "circle.lefthalf.filled")
            }
            .help("Basculer transparence 55% / 100% (ou ⌥ + Molette)")

            Button { [weak self] in self?.ownerController?.closePin() } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
            .help("Fermer l'épingle (Échap)")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))

        let hosting = NSHostingView(rootView: AnyView(pill))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        hosting.isHidden = true
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        ])
        toolbarHosting = hosting
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingRef { removeTrackingArea(trackingRef) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        toolbarHosting?.isHidden = false
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        toolbarHosting?.isHidden = true
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            ownerController?.adjustOpacity(delta: event.scrollingDeltaY * 0.01)
        } else {
            ownerController?.adjustZoom(delta: event.scrollingDeltaY * 0.012)
        }
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Escape:
            ownerController?.closePin()
        case kVK_ANSI_C where event.modifierFlags.contains(.command):
            ownerController?.copyImage()
        case kVK_ANSI_S where event.modifierFlags.contains(.command):
            ownerController?.saveImage()
        default:
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copier l'image", action: #selector(ctxCopy), keyEquivalent: "c").target = self
        menu.addItem(withTitle: "Éditer dans le Studio…", action: #selector(ctxEdit), keyEquivalent: "e").target = self
        menu.addItem(withTitle: "Extraire le texte (OCR)", action: #selector(ctxOCR), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Enregistrer sous…", action: #selector(ctxSave), keyEquivalent: "s").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Opacité 100 %", action: #selector(ctxOpacity100), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Opacité 50 % (Comparaison)", action: #selector(ctxOpacity50), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Fermer l'épingle", action: #selector(ctxClose), keyEquivalent: "").target = self
        return menu
    }

    @objc private func ctxCopy() { ownerController?.copyImage() }
    @objc private func ctxEdit() { ownerController?.openInEditor() }
    @objc private func ctxOCR() { ownerController?.runOCR() }
    @objc private func ctxSave() { ownerController?.saveImage() }
    @objc private func ctxOpacity100() { ownerController?.setExactOpacity(1.0) }
    @objc private func ctxOpacity50() { ownerController?.setExactOpacity(0.5) }
    @objc private func ctxClose() { ownerController?.closePin() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let corner: CGFloat = 10
        let path = CGPath(roundedRect: bounds, cornerWidth: corner, cornerHeight: corner, transform: nil)

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: bounds)
        ctx.restoreGState()

        if showBorder || isHovered {
            ctx.saveGState()
            ctx.setStrokeColor(isHovered
                ? CGColor(red: 0.08, green: 0.65, blue: 1.0, alpha: 0.95)
                : CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.35))
            ctx.setLineWidth(isHovered ? 2.0 : 1.0)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
}
