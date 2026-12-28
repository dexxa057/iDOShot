import AppKit
import SwiftUI
import UniformTypeIdentifiers
import iDOShotCore

public final class OCRResultWindowController: NSWindowController {
    public static var activeController: OCRResultWindowController?

    public static func analyzeAndPresent(image: CGImage, copyImmediately: Bool = true) {
        let presentBlock = {
            let controller = OCRResultWindowController(image: image, initialResult: nil, copyImmediately: copyImmediately)
            activeController = controller
            controller.presentFrontmost()
        }
        if Thread.isMainThread {
            presentBlock()
        } else {
            DispatchQueue.main.async(execute: presentBlock)
        }
    }

    public init(
        image: CGImage,
        initialResult: OCRAnalysisResult? = nil,
        entities: [DetectedSmartEntity] = [],
        elapsedMs: Int = 0,
        copyImmediately: Bool = false
    ) {
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        let screen = targetScreen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1200, height: 800)
        let winW = min(920, screen.width * 0.90)
        let winH = min(620, screen.height * 0.88)
        let rect = NSRect(x: screen.midX - winW * 0.5, y: screen.midY - winH * 0.5, width: winW, height: winH)

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Reconnaissance OCR & QR Locale"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 820, height: 480)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let hosting = NSHostingView(rootView: OCRStudioView(
            cgImage: image,
            initialResult: initialResult,
            initialEntities: entities,
            initialElapsedMs: elapsedMs,
            copyImmediately: copyImmediately
        ))
        hosting.sizingOptions = []
        window.contentView = hosting
    }

    public func presentFrontmost() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }
}

private enum OCROutputTab: String, CaseIterable {
    case plain = "Texte brut"
    case markdown = "Markdown"
    case table = "Tableau (Numbers)"
}

private struct OCRStudioView: View {
    let cgImage: CGImage
    let initialResult: OCRAnalysisResult?
    let copyImmediately: Bool

    private static let emptyResult = OCRAnalysisResult(
        blocks: [],
        barcodes: [],
        plainText: "",
        markdownOutput: "",
        tsvTableOutput: nil
    )

    @State private var result: OCRAnalysisResult
    @State private var entities: [DetectedSmartEntity]
    @State private var elapsedMs: Int
    @State private var isAnalyzing: Bool
    @State private var selectedTab: OCROutputTab = .plain
    @State private var editableText: String
    @State private var editableMarkdown: String
    @State private var highlightedBlockID: UUID?

    init(
        cgImage: CGImage,
        initialResult: OCRAnalysisResult?,
        initialEntities: [DetectedSmartEntity],
        initialElapsedMs: Int,
        copyImmediately: Bool
    ) {
        self.cgImage = cgImage
        self.initialResult = initialResult
        self.copyImmediately = copyImmediately
        let seed = initialResult ?? Self.emptyResult
        self._result = State(initialValue: seed)
        self._entities = State(initialValue: initialEntities)
        self._elapsedMs = State(initialValue: initialElapsedMs)
        self._isAnalyzing = State(initialValue: initialResult == nil)
        self._editableText = State(initialValue: seed.plainText)
        self._editableMarkdown = State(initialValue: seed.markdownOutput)
    }

    private var activeContent: String {
        switch selectedTab {
        case .plain: return editableText
        case .markdown: return editableMarkdown
        case .table: return result.tsvTableOutput ?? editableText
        }
    }

    var body: some View {
        HSplitView {
            // Left Pane: Image + Interactive OCR Regions
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(isAnalyzing ? "Analyse en cours…" : "\(result.blocks.count) zone(s) de texte", systemImage: "viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Apple Vision Local\(elapsedMs > 0 ? " • \(elapsedMs) ms" : "")")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.cyan.opacity(0.12), in: Capsule())
                }

                GeometryReader { geo in
                    let imgW = max(1, CGFloat(cgImage.width))
                    let imgH = max(1, CGFloat(cgImage.height))
                    let scale = min(geo.size.width / imgW, geo.size.height / imgH)
                    let drawW = imgW * scale
                    let drawH = imgH * scale
                    let offsetX = (geo.size.width - drawW) * 0.5
                    let offsetY = (geo.size.height - drawH) * 0.5

                    ZStack(alignment: .topLeading) {
                        Image(decorative: cgImage, scale: 1.0)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: drawW, height: drawH)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)

                        ForEach(result.blocks) { block in
                            let bx = offsetX + block.pixelRect.minX * scale
                            let by = offsetY + block.pixelRect.minY * scale
                            let bw = max(8, block.pixelRect.width * scale)
                            let bh = max(8, block.pixelRect.height * scale)
                            let isSelected = highlightedBlockID == block.id

                            RoundedRectangle(cornerRadius: 3)
                                .fill(isSelected ? Color.cyan.opacity(0.28) : Color.accentColor.opacity(0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .strokeBorder(isSelected ? Color.cyan : Color.accentColor.opacity(0.65), lineWidth: isSelected ? 2 : 1)
                                )
                                .frame(width: bw, height: bh)
                                .position(x: bx + bw * 0.5, y: by + bh * 0.5)
                                .onTapGesture {
                                    highlightedBlockID = block.id
                                    ClipboardMonitor.shared.markInternalWrite()
                                    ToastHUDController.copyTextToPasteboard(block.text)
                                    ToastHUDController.shared.show(
                                        title: "Bloc copié",
                                        subtitle: block.text,
                                        symbolName: "doc.on.clipboard.fill"
                                    )
                                }
                                .help("Cliquer pour copier : \(block.text)")
                        }
                    }
                }
                .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !result.barcodes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Codes QR & Codes-barres détectés")
                            .font(.system(size: 12, weight: .semibold))
                        ForEach(result.barcodes) { code in
                            HStack {
                                Image(systemName: "qrcode")
                                    .foregroundStyle(.mint)
                                Text(code.payload)
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1)
                                Spacer()
                                if let url = URL(string: code.payload), url.scheme?.hasPrefix("http") == true {
                                    Button("Ouvrir") {
                                        NSWorkspace.shared.open(url)
                                    }
                                    .controlSize(.small)
                                }
                                Button("Copier") {
                                    ClipboardMonitor.shared.markInternalWrite()
                                    ToastHUDController.copyTextToPasteboard(code.payload)
                                    ToastHUDController.shared.show(title: "Code QR copié", subtitle: code.payload)
                                }
                                .controlSize(.small)
                            }
                            .padding(8)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(16)
            .padding(.top, 22)
            .frame(minWidth: 340)

            // Right Pane: Editable Recognized Output
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("Format", selection: $selectedTab) {
                        Text(OCROutputTab.plain.rawValue).tag(OCROutputTab.plain)
                        Text(OCROutputTab.markdown.rawValue).tag(OCROutputTab.markdown)
                        if result.tsvTableOutput != nil {
                            Text(OCROutputTab.table.rawValue).tag(OCROutputTab.table)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer()
                }

                if isAnalyzing {
                    Spacer()
                    HStack {
                        Spacer()
                        ProgressView("Reconnaissance Apple Vision en cours…")
                        Spacer()
                    }
                    Spacer()
                } else if result.isEmpty && editableText.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "text.magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(.orange)
                        Text("Aucun texte ni code QR détecté dans cette zone")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Essayez de sélectionner une zone plus nette ou plus contrastée.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else if selectedTab == .plain {
                    TextEditor(text: $editableText)
                        .font(.system(size: 13, design: .default))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                } else if selectedTab == .markdown {
                    TextEditor(text: $editableMarkdown)
                        .font(.system(size: 12.5, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    ScrollView {
                        Text(result.tsvTableOutput ?? "")
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }

                if !entities.isEmpty {
                    SmartEntitiesStripView(entities: entities)
                }

                HStack {
                    Text("\(activeContent.count) caractères")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        exportTextFile()
                    } label: {
                        Label("Exporter…", systemImage: "square.and.arrow.down")
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(activeContent.isEmpty)

                    Button {
                        ClipboardMonitor.shared.markInternalWrite()
                        ToastHUDController.copyTextToPasteboard(activeContent)
                        ToastHUDController.shared.show(
                            title: selectedTab == .table ? "Tableau copié (collez dans Numbers / Excel)" : "Texte copié",
                            symbolName: "doc.on.doc.fill"
                        )
                    } label: {
                        Label(selectedTab == .table ? "Copier pour Numbers" : "Tout copier", systemImage: "doc.on.doc.fill")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(activeContent.isEmpty)
                }
            }
            .padding(16)
            .padding(.top, 22)
            .frame(minWidth: 340)
        }
        .onAppear {
            runOCRIfNeeded()
        }
    }

    private func runOCRIfNeeded() {
        guard initialResult == nil else { return }
        let img = cgImage
        let shouldCopy = copyImmediately

        Task.detached(priority: .userInitiated) {
            let start = DispatchTime.now()
            let textPass = VisionEngine.analyzeTextAndBarcodes(in: img, includeBarcodes: false)
            let finalAnalysis = textPass.isEmpty
                ? VisionEngine.analyzeTextAndBarcodes(in: img, includeBarcodes: true)
                : textPass
            let ms = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            let detectedEntities = IntelligenceEngine.detectSmartEntities(in: finalAnalysis.plainText)
            let privacyMode = PreferencesStore.shared.privacyModeEnabled

            await MainActor.run {
                self.result = finalAnalysis
                self.entities = detectedEntities
                self.elapsedMs = ms
                self.editableText = finalAnalysis.plainText
                self.editableMarkdown = finalAnalysis.markdownOutput
                self.isAnalyzing = false

                if shouldCopy && !privacyMode && !finalAnalysis.plainText.isEmpty {
                    ClipboardMonitor.shared.markInternalWrite()
                    ToastHUDController.copyTextToPasteboard(finalAnalysis.plainText)
                    ToastHUDController.playCaptureFeedbackSound()
                    ToastHUDController.shared.show(
                        title: "Texte OCR copié (\(finalAnalysis.plainText.count) caractères)",
                        subtitle: finalAnalysis.tsvTableOutput != nil ? "Tableau détecté (\(ms) ms)" : "Apple Vision local • \(ms) ms",
                        symbolName: "doc.text.viewfinder",
                        accentColor: .cyan
                    )
                }

                if !finalAnalysis.isEmpty && PreferencesStore.shared.shouldPersistToLibrary {
                    _ = try? LibraryStore.shared.saveImage(
                        img,
                        format: PreferencesStore.shared.exportFormat,
                        recognizedText: finalAnalysis.plainText
                    )
                }
            }
        }
    }

    private func exportTextFile() {
        let panel = NSSavePanel()
        let ext = selectedTab == .markdown ? "md" : (selectedTab == .table ? "tsv" : "txt")
        panel.nameFieldStringValue = "iDOShot-OCR.\(ext)"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            try? activeContent.write(to: url, atomically: true, encoding: .utf8)
            ToastHUDController.shared.show(title: "Fichier OCR enregistré", subtitle: url.lastPathComponent)
        }
    }
}
