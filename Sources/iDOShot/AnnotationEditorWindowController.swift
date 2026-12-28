import AppKit
import SwiftUI
import Carbon
import iDOShotCore

public final class EditorViewModel: ObservableObject {
    @Published public var selectedTool: AnnotationTool = .arrow
    @Published public var selectedColor: AnnotationColor = .crimson
    @Published public var strokeWidth: CGFloat = 6
    @Published public var fontSize: CGFloat = 28
    @Published public var isFilled: Bool = false
    @Published public var isDashed: Bool = false
    @Published public var doubleHeadedArrow: Bool = false
    @Published public var isBubbleText: Bool = true
    @Published public var filterIntensity: CGFloat = 18
    @Published public var backdropStyle: StudioBackdropStyle
    @Published public var isCroppingMode: Bool = false
    @Published public var canUndo: Bool = false
    @Published public var canRedo: Bool = false
    @Published public var selectedItemID: UUID?
    @Published public var isRunningAI: Bool = false
    @Published public var renderVersion: Int = 0

    public var document: AnnotationDocument

    public init(image: CGImage, initialRedactions: [RedactionRegion] = [], preloadedDocument: AnnotationDocument? = nil) {
        let defaultBackdrop = PreferencesStore.shared.defaultBackdrop
        let defaultPad = CGFloat(PreferencesStore.shared.backdropPadding)
        let doc = preloadedDocument ?? AnnotationDocument(baseImage: image, backdropStyle: defaultBackdrop, backdropPadding: defaultPad)
        self.document = doc
        self.backdropStyle = doc.backdropStyle

        if !initialRedactions.isEmpty {
            let blurItems = initialRedactions.filter(\.isEnabled).map { reg in
                AnnotationItem(
                    tool: .pixelate,
                    startPoint: reg.pixelRect.origin,
                    endPoint: CGPoint(x: reg.pixelRect.maxX, y: reg.pixelRect.maxY),
                    filterIntensity: 18
                )
            }
            doc.addItems(blurItems)
        }
        syncFlags()
    }

    public func replaceBaseImage(_ newImage: CGImage) {
        self.document = AnnotationDocument(
            baseImage: newImage,
            backdropStyle: backdropStyle,
            backdropPadding: document.backdropPadding
        )
        selectedItemID = nil
        syncFlags()
    }

    public func syncFlags() {
        canUndo = document.canUndo
        canRedo = document.canRedo
        backdropStyle = document.backdropStyle
        renderVersion &+= 1
    }

    public func undo() {
        if document.undo() {
            selectedItemID = nil
            syncFlags()
        }
    }

    public func redo() {
        if document.redo() {
            selectedItemID = nil
            syncFlags()
        }
    }

    public func deleteSelected() {
        guard let id = selectedItemID else { return }
        document.removeItem(id: id)
        selectedItemID = nil
        syncFlags()
    }

    public func clearAll() {
        document.clearAnnotations()
        selectedItemID = nil
        syncFlags()
    }

    public func setBackdrop(_ style: StudioBackdropStyle) {
        document.setBackdrop(style)
        syncFlags()
    }

    public func resetCrop() {
        document.setCrop(nil)
        isCroppingMode = false
        syncFlags()
    }

    public func applySmartRedaction() {
        guard !isRunningAI else { return }
        isRunningAI = true
        let img = document.baseImage
        Task.detached {
            let regions = VisionEngine.detectSensitiveRegions(in: img)
            await MainActor.run {
                self.isRunningAI = false
                if regions.isEmpty {
                    ToastHUDController.shared.show(
                        title: "Aucune donnée sensible détectée",
                        subtitle: "Utilisez l'outil Flou ou Pixeliser manuellement si besoin",
                        symbolName: "checkmark.shield.fill",
                        accentColor: .green
                    )
                } else {
                    let items = regions.map { r in
                        AnnotationItem(
                            tool: .pixelate,
                            startPoint: r.pixelRect.origin,
                            endPoint: CGPoint(x: r.pixelRect.maxX, y: r.pixelRect.maxY),
                            filterIntensity: 18
                        )
                    }
                    self.document.addItems(items)
                    self.syncFlags()
                    ToastHUDController.shared.show(
                        title: "\(items.count) zone(s) masquée(s)",
                        subtitle: "Visages & informations sensibles floutés en local",
                        symbolName: "eye.slash.fill",
                        accentColor: .purple
                    )
                }
            }
        }
    }

    public func applyForegroundCutout() {
        guard !isRunningAI else { return }
        isRunningAI = true
        let source = document.renderCompositedImage(includeBackdrop: false) ?? document.baseImage
        Task.detached {
            do {
                let cutout = try VisionEngine.removeBackground(from: source)
                await MainActor.run {
                    self.isRunningAI = false
                    self.replaceBaseImage(cutout)
                    ToastHUDController.shared.show(
                        title: "Arrière-plan détouré",
                        subtitle: "PNG transparent prêt à copier ou enregistrer",
                        symbolName: "sparkles",
                        accentColor: .mint
                    )
                }
            } catch {
                await MainActor.run {
                    self.isRunningAI = false
                    ToastHUDController.shared.show(
                        title: "Détourage indisponible",
                        subtitle: error.localizedDescription,
                        symbolName: "exclamationmark.triangle.fill",
                        accentColor: .orange
                    )
                }
            }
        }
    }
}

public final class AnnotationEditorWindowController: NSWindowController {
    private let viewModel: EditorViewModel
    public var onPinResult: ((CGImage) -> Void)?
    public var onOCRResult: ((CGImage) -> Void)?

    public init(image: CGImage, initialRedactions: [RedactionRegion] = [], preloadedDocument: AnnotationDocument? = nil) {
        self.viewModel = EditorViewModel(image: image, initialRedactions: initialRedactions, preloadedDocument: preloadedDocument)

        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        let screenFrame = targetScreen?.visibleFrame ?? NSRect(x: 80, y: 80, width: 1280, height: 820)
        let winW = min(max(980, CGFloat(image.width) / 2 + 160), screenFrame.width * 0.90)
        let winH = min(max(660, CGFloat(image.height) / 2 + 200), screenFrame.height * 0.88)
        let rect = NSRect(
            x: screenFrame.midX - winW * 0.5,
            y: screenFrame.midY - winH * 0.5,
            width: winW,
            height: winH
        )

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot Studio — Éditeur"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 940, height: 560)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)

        let rootView = StudioEditorRootView(
            viewModel: viewModel,
            onCopyAndClose: { [weak self] in self?.copyFinalAndClose() },
            onCopyKeepOpen: { [weak self] in self?.copyFinal() },
            onSave: { [weak self] in self?.saveFinal() },
            onPin: { [weak self] in self?.pinFinal() },
            onOCR: { [weak self] in self?.ocrFinal() }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        window.contentView = hosting
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    public func present() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    private func renderOutput() -> CGImage? {
        viewModel.document.renderCompositedImage(includeBackdrop: true)
    }

    private func copyFinal() {
        guard let out = renderOutput() else { return }
        ClipboardMonitor.shared.markInternalWrite()
        ToastHUDController.copyImageToPasteboard(out)
        if PreferencesStore.shared.shouldPersistToLibrary {
            _ = try? LibraryStore.shared.saveImage(out, format: PreferencesStore.shared.exportFormat)
        }
        ToastHUDController.playCaptureFeedbackSound()
        ToastHUDController.shared.show(
            title: "Image copiée dans le presse-papiers",
            subtitle: "\(out.width) × \(out.height) px",
            symbolName: "doc.on.doc.fill"
        )
    }

    private func copyFinalAndClose() {
        copyFinal()
        close()
    }

    private func saveFinal() {
        guard let out = renderOutput() else { return }
        CaptureOverlayView.presentSavePanel(for: out, suggestedPrefix: "iDOShot-Studio")
    }

    private func pinFinal() {
        guard let out = renderOutput() else { return }
        let cb = onPinResult
        close()
        cb?(out)
    }

    private func ocrFinal() {
        guard let out = viewModel.document.renderCompositedImage(includeBackdrop: false) else { return }
        onOCRResult?(out)
    }
}

private struct StudioEditorRootView: View {
    @ObservedObject var viewModel: EditorViewModel
    let onCopyAndClose: () -> Void
    let onCopyKeepOpen: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Primary Tools Bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AnnotationTool.allCases, id: \.self) { tool in
                        Button {
                            viewModel.isCroppingMode = false
                            viewModel.selectedTool = tool
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: tool.sfSymbolName)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(tool.localizedName)
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(!viewModel.isCroppingMode && viewModel.selectedTool == tool
                                        ? Color.accentColor.opacity(0.22)
                                        : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(!viewModel.isCroppingMode && viewModel.selectedTool == tool
                                        ? Color.accentColor
                                        : Color.clear, lineWidth: 1.2)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().frame(height: 28).padding(.horizontal, 4)

                    Button {
                        viewModel.isCroppingMode.toggle()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "crop")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Recadrer")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(viewModel.isCroppingMode ? Color.orange.opacity(0.22) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)

                    if viewModel.document.cropRect != nil {
                        Button("Rétablir taille") {
                            viewModel.resetCrop()
                        }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 34)
                .padding(.bottom, 8)
            }
            .background(.ultraThinMaterial)

            Divider()

            // Row 2: Style, Backdrop & Local AI Actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    // Palette
                    HStack(spacing: 5) {
                        ForEach(AnnotationColor.palette, id: \.self) { col in
                            Circle()
                                .fill(Color(nsColor: col.nsColor))
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .strokeBorder(viewModel.selectedColor == col ? Color.primary : Color.white.opacity(0.35),
                                                      lineWidth: viewModel.selectedColor == col ? 2.2 : 1)
                                )
                                .onTapGesture {
                                    viewModel.selectedColor = col
                                    if let selID = viewModel.selectedItemID,
                                       var item = viewModel.document.items.first(where: { $0.id == selID }) {
                                        item.color = col
                                        viewModel.document.updateItem(item)
                                        viewModel.syncFlags()
                                    }
                                }
                        }
                    }

                    Divider().frame(height: 18)

                    if viewModel.selectedTool == .blur || viewModel.selectedTool == .pixelate {
                        HStack(spacing: 6) {
                            Text("Intensité")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                            Slider(value: $viewModel.filterIntensity, in: 6...42)
                                .frame(width: 90)
                        }
                    } else if viewModel.selectedTool == .text || viewModel.selectedTool == .counter {
                        HStack(spacing: 6) {
                            Text("Taille")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                            Slider(value: $viewModel.fontSize, in: 16...64)
                                .frame(width: 90)
                            if viewModel.selectedTool == .text {
                                Toggle("Bulle", isOn: $viewModel.isBubbleText)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                                    .fixedSize()
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text("Trait")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                            Slider(value: $viewModel.strokeWidth, in: 2...20)
                                .frame(width: 82)
                            if viewModel.selectedTool == .rectangle || viewModel.selectedTool == .ellipse {
                                Toggle("Plein", isOn: $viewModel.isFilled)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                                    .fixedSize()
                            }
                            if viewModel.selectedTool == .arrow {
                                Toggle("Double", isOn: $viewModel.doubleHeadedArrow)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                                    .fixedSize()
                            }
                            Toggle("Pointillé", isOn: $viewModel.isDashed)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11.5))
                                .fixedSize()
                        }
                    }

                    Divider().frame(height: 18)

                    HStack(spacing: 6) {
                        Text("Fond :")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize()

                        Picker("Fond Studio", selection: Binding(
                            get: { viewModel.backdropStyle },
                            set: { viewModel.setBackdrop($0) }
                        )) {
                            ForEach(StudioBackdropStyle.allCases, id: \.self) { style in
                                Text(style.localizedName).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(minWidth: 180)
                        .fixedSize(horizontal: true, vertical: false)
                        .font(.system(size: 11.5))
                    }

                    Spacer(minLength: 12)

                    // AI Local Tools
                    Button {
                        viewModel.applySmartRedaction()
                    } label: {
                        Label("Floutage IA", systemImage: "eye.slash.fill")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .disabled(viewModel.isRunningAI)

                    Button {
                        viewModel.applyForegroundCutout()
                    } label: {
                        Label("Détourer IA", systemImage: "sparkles")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .disabled(viewModel.isRunningAI)

                    Button(action: onOCR) {
                        Label("OCR", systemImage: "text.viewfinder")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Main Interactive Canvas
            InteractiveAnnotationCanvasRepresentable(viewModel: viewModel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))

            Divider()

            // Bottom Action Bar
            HStack(spacing: 10) {
                Button { viewModel.undo() } label: {
                    Label("Annuler", systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!viewModel.canUndo)

                Button { viewModel.redo() } label: {
                    Label("Rétablir", systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo)

                if viewModel.selectedItemID != nil {
                    Button(role: .destructive) {
                        viewModel.deleteSelected()
                    } label: {
                        Label("Supprimer élément", systemImage: "trash")
                    }
                }

                Button("Tout effacer") {
                    viewModel.clearAll()
                }
                .disabled(viewModel.document.items.isEmpty)

                Spacer()

                Button(action: onPin) {
                    Label("Épingler", systemImage: "pin.fill")
                }

                Button(action: onSave) {
                    Label("Enregistrer…", systemImage: "square.and.arrow.down")
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button(action: onCopyKeepOpen) {
                    Label("Copier", systemImage: "doc.on.doc")
                }
                .keyboardShortcut("c", modifiers: [.command])

                Button(action: onCopyAndClose) {
                    Label("Copier & Fermer", systemImage: "checkmark.circle.fill")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }
}

private struct InteractiveAnnotationCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var viewModel: EditorViewModel

    func makeNSView(context: Context) -> InteractiveAnnotationCanvasView {
        let v = InteractiveAnnotationCanvasView(viewModel: viewModel)
        return v
    }

    func updateNSView(_ nsView: InteractiveAnnotationCanvasView, context: Context) {
        nsView.viewModel = viewModel
        nsView.needsDisplay = true
    }
}

private final class InteractiveAnnotationCanvasView: NSView {
    var viewModel: EditorViewModel
    private var draftItem: AnnotationItem?
    private var cropDraftStart: CGPoint?
    private var cropDraftCurrent: CGPoint?
    private var dragMoveLastPixelPoint: CGPoint?
    private var recordedUndoForCurrentMove = false

    init(viewModel: EditorViewModel) {
        self.viewModel = viewModel
        super.init(frame: .zero)
        self.wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override var acceptsFirstResponder: Bool { true }

    private func computeImageDisplayRect(for renderedImage: CGImage) -> CGRect {
        let pad: CGFloat = 24
        let availW = max(64, bounds.width - pad * 2)
        let availH = max(64, bounds.height - pad * 2)
        let imgW = CGFloat(renderedImage.width)
        let imgH = CGFloat(renderedImage.height)
        let scale = min(1.0, min(availW / imgW, availH / imgH))
        let drawW = imgW * scale
        let drawH = imgH * scale
        return CGRect(
            x: (bounds.width - drawW) * 0.5,
            y: (bounds.height - drawH) * 0.5,
            width: drawW,
            height: drawH
        )
    }

    /// Maps view point (bottom-left) to `baseImage` pixel point (top-left).
    private func viewPointToBaseImagePixel(_ pt: CGPoint) -> CGPoint? {
        let doc = viewModel.document
        guard let preview = doc.renderCompositedImage(includeBackdrop: false) else { return nil }
        let displayRect = computeImageDisplayRect(for: preview)
        let activeCrop = doc.activeCanvasRect

        let normX = (pt.x - displayRect.minX) / max(1, displayRect.width)
        let normYTop = 1.0 - ((pt.y - displayRect.minY) / max(1, displayRect.height))
        let pxX = activeCrop.minX + max(0, min(1, normX)) * activeCrop.width
        let pxY = activeCrop.minY + max(0, min(1, normYTop)) * activeCrop.height
        return CGPoint(x: pxX, y: pxY)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPt = convert(event.locationInWindow, from: nil)
        guard let pxPt = viewPointToBaseImagePixel(viewPt) else { return }

        if viewModel.isCroppingMode {
            cropDraftStart = pxPt
            cropDraftCurrent = pxPt
            needsDisplay = true
            return
        }

        switch viewModel.selectedTool {
        case .select:
            if let hit = viewModel.document.topItem(at: pxPt, tolerance: 16) {
                viewModel.selectedItemID = hit.id
                dragMoveLastPixelPoint = pxPt
                recordedUndoForCurrentMove = false
                if event.clickCount == 2 && hit.tool == .text {
                    promptTextEdit(existing: hit)
                }
            } else {
                viewModel.selectedItemID = nil
                dragMoveLastPixelPoint = nil
            }
            needsDisplay = true

        case .counter:
            let item = AnnotationItem(
                tool: .counter,
                startPoint: pxPt,
                endPoint: pxPt,
                fontSize: viewModel.fontSize,
                counterValue: viewModel.document.nextCounterValue,
                color: viewModel.selectedColor
            )
            viewModel.document.addItem(item)
            viewModel.selectedItemID = item.id
            viewModel.syncFlags()

        case .text:
            promptNewTextAnnotation(at: pxPt)

        case .freehand, .highlighter:
            draftItem = AnnotationItem(
                tool: viewModel.selectedTool,
                startPoint: pxPt,
                endPoint: pxPt,
                points: [pxPt],
                color: viewModel.selectedColor,
                strokeWidth: viewModel.strokeWidth
            )

        default:
            draftItem = AnnotationItem(
                tool: viewModel.selectedTool,
                startPoint: pxPt,
                endPoint: pxPt,
                color: viewModel.selectedColor,
                strokeWidth: viewModel.strokeWidth,
                isFilled: viewModel.isFilled,
                isDashed: viewModel.isDashed,
                doubleHeadedArrow: viewModel.doubleHeadedArrow,
                filterIntensity: viewModel.filterIntensity
            )
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        guard let pxPt = viewPointToBaseImagePixel(viewPt) else { return }

        if viewModel.isCroppingMode {
            cropDraftCurrent = pxPt
            needsDisplay = true
            return
        }

        if viewModel.selectedTool == .select,
           let selID = viewModel.selectedItemID,
           let last = dragMoveLastPixelPoint {
            let delta = CGSize(width: pxPt.x - last.x, height: pxPt.y - last.y)
            viewModel.document.moveItem(id: selID, by: delta, recordUndo: !recordedUndoForCurrentMove)
            recordedUndoForCurrentMove = true
            dragMoveLastPixelPoint = pxPt
            needsDisplay = true
            return
        }

        guard var draft = draftItem else { return }
        if draft.tool == .freehand || draft.tool == .highlighter {
            draft.points.append(pxPt)
            draft.endPoint = pxPt
        } else {
            draft.endPoint = event.modifierFlags.contains(.shift)
                ? ScreenToolsEngine.snapPoint(pxPt, relativeTo: draft.startPoint)
                : pxPt
        }
        draftItem = draft
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if viewModel.isCroppingMode {
            if let s = cropDraftStart, let c = cropDraftCurrent {
                let rect = CGRect(
                    x: min(s.x, c.x),
                    y: min(s.y, c.y),
                    width: abs(c.x - s.x),
                    height: abs(c.y - s.y)
                )
                if rect.width >= 16 && rect.height >= 16 {
                    viewModel.document.setCrop(rect)
                    viewModel.isCroppingMode = false
                    viewModel.syncFlags()
                }
            }
            cropDraftStart = nil
            cropDraftCurrent = nil
            needsDisplay = true
            return
        }

        if recordedUndoForCurrentMove {
            recordedUndoForCurrentMove = false
            dragMoveLastPixelPoint = nil
            viewModel.syncFlags()
            return
        }

        if let draft = draftItem {
            draftItem = nil
            let dist = hypot(draft.endPoint.x - draft.startPoint.x, draft.endPoint.y - draft.startPoint.y)
            if draft.tool == .freehand || draft.tool == .highlighter || dist >= 3 {
                viewModel.document.addItem(draft)
                viewModel.selectedItemID = draft.id
                viewModel.syncFlags()
            }
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Delete || Int(event.keyCode) == kVK_ForwardDelete {
            viewModel.deleteSelected()
        } else {
            super.keyDown(with: event)
        }
    }

    private func promptNewTextAnnotation(at pxPt: CGPoint) {
        let alert = NSAlert()
        alert.messageText = "Ajouter un texte / une bulle"
        alert.informativeText = "Saisissez le texte à afficher sur la capture :"
        alert.addButton(withTitle: "Ajouter")
        alert.addButton(withTitle: "Annuler")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        input.placeholderString = "Annotation…"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        if alert.runModal() == .alertFirstButtonReturn {
            let txt = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !txt.isEmpty else { return }
            let item = AnnotationItem(
                tool: .text,
                startPoint: pxPt,
                endPoint: pxPt,
                text: txt,
                fontSize: viewModel.fontSize,
                isBubbleText: viewModel.isBubbleText,
                color: viewModel.selectedColor
            )
            viewModel.document.addItem(item)
            viewModel.selectedItemID = item.id
            viewModel.syncFlags()
        }
    }

    private func promptTextEdit(existing: AnnotationItem) {
        let alert = NSAlert()
        alert.messageText = "Modifier le texte"
        alert.addButton(withTitle: "Enregistrer")
        alert.addButton(withTitle: "Annuler")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        input.stringValue = existing.text
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        if alert.runModal() == .alertFirstButtonReturn {
            var updated = existing
            updated.text = input.stringValue
            viewModel.document.updateItem(updated)
            viewModel.syncFlags()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Render current composited preview (including live draft item if dragging)
        let doc = viewModel.document
        let useBackdrop = !viewModel.isCroppingMode && draftItem == nil
        guard let preview = doc.renderCompositedImage(includeBackdrop: useBackdrop) else { return }
        let drawRect = computeImageDisplayRect(for: preview)

        // Subtle checkerboard for transparent cutouts
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 20, color: CGColor(gray: 0, alpha: 0.28))
        ctx.setFillColor(CGColor(gray: 0.14, alpha: 1))
        ctx.fill(drawRect)
        ctx.restoreGState()

        ctx.interpolationQuality = .high
        ctx.draw(preview, in: drawRect)

        // Overlay live draft vector preview or selection box when not showing backdrop
        let activeCrop = doc.activeCanvasRect
        if !useBackdrop || viewModel.selectedItemID != nil {
            let scaleX = drawRect.width / max(1, activeCrop.width)
            let scaleY = drawRect.height / max(1, activeCrop.height)

            if let draft = draftItem {
                ctx.saveGState()
                ctx.translateBy(x: drawRect.minX, y: drawRect.maxY)
                ctx.scaleBy(x: scaleX, y: -scaleY)
                ctx.translateBy(x: -activeCrop.minX, y: -activeCrop.minY)
                if draft.tool == .blur || draft.tool == .pixelate {
                    let r = CGRect(
                        x: min(draft.startPoint.x, draft.endPoint.x),
                        y: min(draft.startPoint.y, draft.endPoint.y),
                        width: abs(draft.endPoint.x - draft.startPoint.x),
                        height: abs(draft.endPoint.y - draft.startPoint.y)
                    )
                    ctx.setStrokeColor(CGColor(red: 0.2, green: 0.75, blue: 1, alpha: 0.9))
                    ctx.setLineWidth(2.0 / scaleX)
                    ctx.stroke(r)
                } else {
                    AnnotationDocument.drawVectorAnnotation(draft, in: ctx)
                }
                ctx.restoreGState()
            }

            if viewModel.isCroppingMode, let s = cropDraftStart, let c = cropDraftCurrent {
                ctx.saveGState()
                ctx.translateBy(x: drawRect.minX, y: drawRect.maxY)
                ctx.scaleBy(x: scaleX, y: -scaleY)
                ctx.translateBy(x: -activeCrop.minX, y: -activeCrop.minY)
                let r = CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(c.x - s.x), height: abs(c.y - s.y))
                ctx.setStrokeColor(CGColor(red: 1.0, green: 0.62, blue: 0.04, alpha: 1.0))
                ctx.setLineWidth(2.5 / scaleX)
                ctx.stroke(r)
                ctx.restoreGState()
            }
        }
    }
}
