import AppKit
import SwiftUI
import iDOShotCore

#if canImport(Translation)
import Translation
#endif

public final class TranslationWindowController: NSWindowController {
    public static var activeController: TranslationWindowController?
    public var onPinTranslatedImage: ((CGImage) -> Void)?
    public var onRetryCapture: (() -> Void)?

    public static func analyzeAndPresent(
        image: CGImage,
        initialOCR: OCRAnalysisResult? = nil,
        onPin: ((CGImage) -> Void)? = nil,
        onRetryCapture: (() -> Void)? = nil
    ) {
        let presentBlock = {
            let controller = TranslationWindowController(image: image, initialOCR: initialOCR)
            controller.onPinTranslatedImage = onPin
            controller.onRetryCapture = onRetryCapture
            activeController = controller
            controller.presentFrontmost()
        }
        if Thread.isMainThread {
            presentBlock()
        } else {
            DispatchQueue.main.async(execute: presentBlock)
        }
    }

    public init(image: CGImage, initialOCR: OCRAnalysisResult? = nil) {
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        let screen = targetScreen?.visibleFrame ?? NSRect(x: 80, y: 80, width: 1280, height: 820)
        let winW = min(1080, screen.width * 0.94)
        let winH = min(700, screen.height * 0.90)
        let rect = NSRect(x: screen.midX - winW * 0.5, y: screen.midY - winH * 0.5, width: winW, height: winH)

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Traduction Native sur l'Image"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 920, height: 540)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let rootView = TranslationStudioRootView(
            baseImage: image,
            initialOCR: initialOCR,
            onPinImage: { [weak self] img in
                self?.onPinTranslatedImage?(img)
            },
            onRetryCapture: { [weak self] in
                let retry = self?.onRetryCapture
                self?.close()
                retry?()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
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

private enum TranslationViewMode: String, CaseIterable {
    case overlaid = "Sur l'image"
    case sideBySideImage = "Avant / Après"
    case text = "Texte éditable"
}

private struct TranslationStudioRootView: View {
    let baseImage: CGImage
    let initialOCR: OCRAnalysisResult?
    let onPinImage: (CGImage) -> Void
    let onRetryCapture: () -> Void

    private static let emptyOCR = OCRAnalysisResult(
        blocks: [],
        barcodes: [],
        plainText: "",
        markdownOutput: "",
        tsvTableOutput: nil
    )

    @State private var ocrResult: OCRAnalysisResult
    @State private var editableSourceText: String
    @State private var sourceCode: String
    @State private var targetCode: String
    @State private var viewMode: TranslationViewMode = .overlaid
    @State private var showOriginalPeeking: Bool = false
    @State private var isTranslating: Bool = true
    @State private var progressStageLabel: String = "Reconnaissance du texte sur la capture…"
    @State private var overlaidImage: CGImage
    @State private var translatedText: String = ""
    @State private var entities: [DetectedSmartEntity] = []
    @State private var latencyMs: Int = 0
    @State private var statusMessage: String?
    @State private var privacyMode: Bool = PreferencesStore.shared.privacyModeEnabled
    @State private var triggerDownloadTick: Int = 0

    init(
        baseImage: CGImage,
        initialOCR: OCRAnalysisResult?,
        onPinImage: @escaping (CGImage) -> Void,
        onRetryCapture: @escaping () -> Void
    ) {
        self.baseImage = baseImage
        self.initialOCR = initialOCR
        self.onPinImage = onPinImage
        self.onRetryCapture = onRetryCapture

        let seedOCR = initialOCR ?? Self.emptyOCR
        let detectedSrc = seedOCR.plainText.isEmpty
            ? "en"
            : IntelligenceEngine.detectDominantLanguageCode(for: seedOCR.plainText)
        let suggestedDst = IntelligenceEngine.suggestedTargetLanguageCode(forSource: detectedSrc)

        self._ocrResult = State(initialValue: seedOCR)
        self._editableSourceText = State(initialValue: seedOCR.plainText)
        self._sourceCode = State(initialValue: detectedSrc)
        self._targetCode = State(initialValue: suggestedDst)
        self._overlaidImage = State(initialValue: baseImage)
    }

    var body: some View {
        VStack(spacing: 12) {
            // Top Control Header
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Picker("Source", selection: Binding(
                        get: { sourceCode },
                        set: { newSrc in
                            sourceCode = newSrc
                            if newSrc == targetCode {
                                targetCode = newSrc == "fr" ? "en" : "fr"
                            }
                            runLocalTranslation(usingCurrentOCR: ocrResult)
                        }
                    )) {
                        ForEach(SupportedTranslationLanguage.catalog) { lang in
                            Text(lang.localizedName).tag(lang.code)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 148)
                    .fixedSize(horizontal: true, vertical: false)

                    Button {
                        let oldSrc = sourceCode
                        sourceCode = targetCode
                        targetCode = oldSrc
                        runLocalTranslation(usingCurrentOCR: ocrResult)
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Inverser les langues")

                    Picker("Traduire vers", selection: Binding(
                        get: { targetCode },
                        set: { newDst in
                            targetCode = newDst
                            if newDst == sourceCode {
                                sourceCode = newDst == "fr" ? "en" : "fr"
                            }
                            runLocalTranslation(usingCurrentOCR: ocrResult)
                        }
                    )) {
                        ForEach(SupportedTranslationLanguage.catalog) { lang in
                            Text(lang.localizedName).tag(lang.code)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 148)
                    .fixedSize(horizontal: true, vertical: false)
                }

                Picker("Affichage", selection: $viewMode) {
                    ForEach(TranslationViewMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 8)

                if privacyMode {
                    Label("Mode Confidentialité", systemImage: "lock.shield.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                } else {
                    Label("Traduction Locale\(latencyMs > 0 ? " • \(latencyMs) ms" : "")", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.cyan.opacity(0.13), in: Capsule())
                }
            }
            .padding(.top, 26)
            .padding(.horizontal, 18)

            if let msg = statusMessage {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text(msg)
                        .font(.system(size: 12))
                    Spacer()
                    Button("Nouvelle capture") {
                        onRetryCapture()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .padding(.horizontal, 18)
            }

            // Main Visual Area
            Group {
                switch viewMode {
                case .overlaid:
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.18))
                        Image(decorative: showOriginalPeeking ? baseImage : overlaidImage, scale: 1.0)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .padding(12)

                        Button {
                            showOriginalPeeking.toggle()
                        } label: {
                            Label(showOriginalPeeking ? "Affichage : Original" : "Comparer avec l'original", systemImage: "eye")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(18)
                    }

                case .sideBySideImage:
                    HStack(spacing: 12) {
                        VStack(spacing: 6) {
                            Text("Original (\(sourceCode.uppercased()))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Image(decorative: baseImage, scale: 1.0)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(8)
                                .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                        }
                        VStack(spacing: 6) {
                            Text("Traduction superposée (\(targetCode.uppercased()))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.cyan)
                            Image(decorative: overlaidImage, scale: 1.0)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(8)
                                .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }

                case .text:
                    HSplitView {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Texte source reconnu / éditable")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Retraduire ce texte") {
                                    translateEditedSourceText()
                                }
                                .controlSize(.small)
                                .disabled(editableSourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTranslating)
                            }
                            TextEditor(text: $editableSourceText)
                                .font(.system(size: 13))
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .padding(.trailing, 6)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Traduction éditable")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.cyan)
                            TextEditor(text: $translatedText)
                                .font(.system(size: 13))
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .padding(.leading, 6)
                    }
                }
            }
            .overlay {
                if isTranslating {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(.ultraThinMaterial.opacity(0.78))
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.regular)
                            Text(progressStageLabel)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 16)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)

            if !entities.isEmpty {
                SmartEntitiesStripView(entities: entities)
                    .padding(.horizontal, 18)
            }

            // Bottom Action Bar
            HStack(spacing: 10) {
                Toggle("Mode Confidentialité", isOn: $privacyMode)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: privacyMode) { _, val in
                        PreferencesStore.shared.privacyModeEnabled = val
                    }

                Spacer(minLength: 8)

                Button {
                    onPinImage(overlaidImage)
                } label: {
                    Label("Épingler l'image traduite", systemImage: "pin.fill")
                }
                .fixedSize(horizontal: true, vertical: false)

                Button {
                    CaptureOverlayView.presentSavePanel(for: overlaidImage, suggestedPrefix: "iDOShot-Traduction")
                } label: {
                    Label("Enregistrer PNG…", systemImage: "square.and.arrow.down")
                }
                .fixedSize(horizontal: true, vertical: false)

                Button {
                    ClipboardMonitor.shared.markInternalWrite()
                    ToastHUDController.copyTextToPasteboard(translatedText)
                    ToastHUDController.shared.show(title: "Texte traduit copié")
                } label: {
                    Label("Copier le texte", systemImage: "doc.plaintext")
                }
                .fixedSize(horizontal: true, vertical: false)
                .disabled(translatedText.isEmpty)

                Button {
                    ClipboardMonitor.shared.markInternalWrite()
                    ToastHUDController.copyImageToPasteboard(overlaidImage)
                    if !privacyMode && PreferencesStore.shared.shouldPersistToLibrary {
                        _ = try? LibraryStore.shared.saveImage(overlaidImage, format: .png, recognizedText: translatedText)
                    }
                    ToastHUDController.playCaptureFeedbackSound()
                    ToastHUDController.shared.show(
                        title: "Image traduite copiée !",
                        subtitle: "\(overlaidImage.width) × \(overlaidImage.height) px",
                        symbolName: "doc.on.doc.fill"
                    )
                } label: {
                    Label("Copier l'image traduite", systemImage: "doc.on.doc.fill")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .modifier(SystemTranslationDownloadBridge(
            triggerTick: triggerDownloadTick,
            sourceCode: sourceCode,
            targetCode: targetCode,
            baseImage: baseImage,
            ocrResult: ocrResult,
            onCompleted: { outcome in
                applyOutcome(outcome)
            },
            onFailed: { message in
                self.isTranslating = false
                self.statusMessage = message
            }
        ))
        .onAppear {
            startInitialPipeline()
        }
    }

    private func startInitialPipeline() {
        if let existing = initialOCR {
            if existing.blocks.isEmpty {
                presentEmptyOCRState()
            } else {
                runLocalTranslation(usingCurrentOCR: existing)
            }
            return
        }

        isTranslating = true
        statusMessage = nil
        progressStageLabel = "Reconnaissance du texte sur la capture…"
        let img = baseImage

        Task.detached(priority: .userInitiated) {
            let ocr = VisionEngine.analyzeTextAndBarcodes(in: img, includeBarcodes: false)
            if ocr.blocks.isEmpty {
                await MainActor.run {
                    self.ocrResult = ocr
                    self.presentEmptyOCRState()
                }
                return
            }

            let detectedSrc = IntelligenceEngine.detectDominantLanguageCode(for: ocr.plainText)
            let suggestedDst = IntelligenceEngine.suggestedTargetLanguageCode(forSource: detectedSrc)

            await MainActor.run {
                self.ocrResult = ocr
                self.editableSourceText = ocr.plainText
                self.sourceCode = detectedSrc
                self.targetCode = suggestedDst
                self.progressStageLabel = "Traduction locale (\(detectedSrc.uppercased()) → \(suggestedDst.uppercased())) et superposition…"
            }

            do {
                let outcome = try await IntelligenceEngine.translateCapturedImage(
                    img,
                    ocrResult: ocr,
                    sourceLanguageOverride: detectedSrc,
                    targetLanguageCode: suggestedDst
                )
                await MainActor.run {
                    self.handleOutcomeOrDownload(outcome, target: suggestedDst)
                }
            } catch {
                await MainActor.run {
                    self.isTranslating = false
                    self.statusMessage = "Erreur de traduction : \(error.localizedDescription)"
                }
            }
        }
    }

    private func presentEmptyOCRState() {
        isTranslating = false
        viewMode = .text
        statusMessage = "Aucun texte lisible n'a été détecté dans cette zone. Encadrez le texte de plus près ou collez du texte ci-dessous."
    }

    private func translateEditedSourceText() {
        let trimmed = editableSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let syntheticBlock = OCRTextBlock(
            text: trimmed,
            confidence: 1.0,
            pixelRect: CGRect(x: 12, y: 12, width: max(40, baseImage.width - 24), height: max(28, baseImage.height - 24))
        )
        let syntheticOCR = OCRAnalysisResult(
            blocks: [syntheticBlock],
            barcodes: [],
            plainText: trimmed,
            markdownOutput: trimmed,
            tsvTableOutput: nil
        )
        ocrResult = syntheticOCR
        runLocalTranslation(usingCurrentOCR: syntheticOCR)
    }

    private func runLocalTranslation(usingCurrentOCR ocr: OCRAnalysisResult) {
        guard !ocr.blocks.isEmpty else {
            presentEmptyOCRState()
            return
        }
        isTranslating = true
        statusMessage = nil
        let source = sourceCode
        let target = targetCode
        progressStageLabel = "Traduction locale (\(source.uppercased()) → \(target.uppercased()))…"
        let img = baseImage

        Task.detached(priority: .userInitiated) {
            do {
                let outcome = try await IntelligenceEngine.translateCapturedImage(
                    img,
                    ocrResult: ocr,
                    sourceLanguageOverride: source,
                    targetLanguageCode: target
                )
                await MainActor.run {
                    self.handleOutcomeOrDownload(outcome, target: target)
                }
            } catch {
                await MainActor.run {
                    self.isTranslating = false
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleOutcomeOrDownload(_ outcome: ImageTranslationOutcome, target: String) {
        if outcome.requiresSystemLanguageDownload {
            if #available(macOS 15.0, *) {
                self.statusMessage = "Préparation / téléchargement du pack de langue macOS (\(self.sourceCode.uppercased()) → \(target.uppercased()))…"
                self.triggerDownloadTick &+= 1
            } else {
                self.isTranslating = false
                self.statusMessage = "La traduction personnalisée sur l'image nécessite macOS 15 ou supérieur."
            }
        } else {
            self.applyOutcome(outcome)
        }
    }

    private func applyOutcome(_ outcome: ImageTranslationOutcome) {
        self.isTranslating = false
        self.statusMessage = nil
        self.sourceCode = outcome.sourceLanguageCode
        self.overlaidImage = outcome.overlaidImage
        self.translatedText = outcome.fullTranslatedText
        self.entities = outcome.detectedEntities
        self.latencyMs = outcome.processingMilliseconds
    }
}

/// Bridges SwiftUI `.translationTask` on macOS 15+ whenever a language pack needs initial installation by macOS.
private struct SystemTranslationDownloadBridge: ViewModifier {
    let triggerTick: Int
    let sourceCode: String
    let targetCode: String
    let baseImage: CGImage
    let ocrResult: OCRAnalysisResult
    let onCompleted: (ImageTranslationOutcome) -> Void
    let onFailed: (String) -> Void

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            content.modifier(MacOS15TranslationTaskModifier(
                triggerTick: triggerTick,
                sourceCode: sourceCode,
                targetCode: targetCode,
                baseImage: baseImage,
                ocrResult: ocrResult,
                onCompleted: onCompleted,
                onFailed: onFailed
            ))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(Translation)
@available(macOS 15.0, *)
private struct MacOS15TranslationTaskModifier: ViewModifier {
    let triggerTick: Int
    let sourceCode: String
    let targetCode: String
    let baseImage: CGImage
    let ocrResult: OCRAnalysisResult
    let onCompleted: (ImageTranslationOutcome) -> Void
    let onFailed: (String) -> Void

    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onChange(of: triggerTick) { _, newVal in
                guard newVal > 0 else { return }
                var cfg = TranslationSession.Configuration(
                    source: Locale.Language(identifier: sourceCode),
                    target: Locale.Language(identifier: targetCode)
                )
                cfg.invalidate()
                configuration = cfg
            }
            .translationTask(configuration) { session in
                let start = DispatchTime.now()
                do {
                    try await session.prepareTranslation()
                    let semanticBlocks = IntelligenceEngine.coalesceBlocksIntoLayoutParagraphs(ocrResult.blocks)
                    let requests = semanticBlocks.enumerated().map { idx, block in
                        TranslationSession.Request(sourceText: block.text, clientIdentifier: "\(idx)")
                    }
                    let responses = try await session.translations(from: requests)
                    var map: [Int: String] = [:]
                    for r in responses {
                        if let cid = r.clientIdentifier, let idx = Int(cid) {
                            map[idx] = r.targetText
                        }
                    }
                    let translatedBlocks = semanticBlocks.enumerated().map { idx, b in
                        TranslatedTextBlock(originalBlock: b, translatedText: map[idx] ?? b.text)
                    }
                    let outcome = IntelligenceEngine.finalizeTranslationOutcome(
                        baseImage: baseImage,
                        sourceCode: sourceCode,
                        targetCode: targetCode,
                        translatedBlocks: translatedBlocks,
                        fullOriginalText: semanticBlocks.map(\.text).joined(separator: "\n\n"),
                        startTime: start,
                        requiresDownload: false
                    )
                    await MainActor.run {
                        onCompleted(outcome)
                    }
                } catch {
                    await MainActor.run {
                        onFailed("Pack de langue (\(sourceCode.uppercased()) → \(targetCode.uppercased())) non installé ou annulé. Vous pouvez changer la langue source en haut à gauche.")
                    }
                }
            }
    }
}
#endif
