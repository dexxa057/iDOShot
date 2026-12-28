import AppKit
import SwiftUI
import UniformTypeIdentifiers
import iDOShotCore

public final class KeyPointsWindowController: NSWindowController {
    public static var activeController: KeyPointsWindowController?

    public static func analyzeAndPresent(image: CGImage, initialText: String? = nil) {
        let presentBlock = {
            let controller = KeyPointsWindowController(image: image, initialRecognizedText: initialText)
            activeController = controller
            controller.presentFrontmost()
        }
        if Thread.isMainThread {
            presentBlock()
        } else {
            DispatchQueue.main.async(execute: presentBlock)
        }
    }

    public init(image: CGImage, initialRecognizedText: String? = nil) {
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        let screen = targetScreen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1200, height: 800)
        let winW = min(880, screen.width * 0.90)
        let winH = min(620, screen.height * 0.88)
        let rect = NSRect(x: screen.midX - winW * 0.5, y: screen.midY - winH * 0.5, width: winW, height: winH)

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Dégager les points clés (IA Locale)"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 700, height: 480)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let hosting = NSHostingView(rootView: KeyPointsRootView(image: image, initialRecognizedText: initialRecognizedText))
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

private struct KeyPointsRootView: View {
    let image: CGImage
    let initialRecognizedText: String?

    @State private var summary: SmartSummaryResult?
    @State private var isGenerating: Bool = true
    @State private var stageMessage: String = "Extraction du texte sur la capture…"
    @State private var emptyMessage: String?
    @State private var checkedActions: Set<Int> = []
    @State private var privacyMode: Bool = PreferencesStore.shared.privacyModeEnabled

    var body: some View {
        VStack(spacing: 14) {
            // Header
            HStack(spacing: 14) {
                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 84, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Résumé Intelligent & Points Clés")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    if let s = summary {
                        HStack(spacing: 8) {
                            Label("\(s.engineSource.rawValue) • \(s.processingMilliseconds) ms", systemImage: "cpu.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.mint)
                            if privacyMode {
                                Label("Mode Confidentialité actif", systemImage: "lock.shield.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    } else if let emptyMessage {
                        Text(emptyMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                    } else {
                        Text("Analyse en cours sur votre Mac (aucune donnée envoyée en ligne)…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.top, 28)
            .padding(.horizontal, 20)

            Divider()

            if isGenerating {
                Spacer()
                ProgressView(stageMessage)
                Spacer()
            } else if let emptyMessage {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundStyle(.orange)
                    Text(emptyMessage)
                        .font(.system(size: 14, weight: .semibold))
                    Text("Sélectionnez un paragraphe d'article, un e-mail ou un document contenant du texte lisible.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else if let s = summary {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // 1. Short Synthesis
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Synthèse courte", systemImage: "quote.opening")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.cyan)
                            Text(s.synthesis)
                                .font(.system(size: 13.5))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(14)
                        .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        // 2. Key Points
                        if !s.keyPoints.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Points clés (\(s.keyPoints.count))", systemImage: "sparkles")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.primary)

                                ForEach(Array(s.keyPoints.enumerated()), id: \.offset) { idx, point in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 20)
                                            .background(Color.accentColor, in: Circle())
                                        Text(point)
                                            .font(.system(size: 13))
                                            .textSelection(.enabled)
                                        Spacer()
                                    }
                                }
                            }
                            .padding(14)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        // 3. Action Items
                        if !s.actionItems.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Actions à effectuer (\(s.actionItems.count))", systemImage: "checklist")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.orange)

                                ForEach(Array(s.actionItems.enumerated()), id: \.offset) { idx, task in
                                    Button {
                                        if checkedActions.contains(idx) {
                                            checkedActions.remove(idx)
                                        } else {
                                            checkedActions.insert(idx)
                                        }
                                    } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            Image(systemName: checkedActions.contains(idx) ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(checkedActions.contains(idx) ? .green : .orange)
                                            Text(task)
                                                .font(.system(size: 13))
                                                .strikethrough(checkedActions.contains(idx))
                                                .foregroundStyle(.primary)
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(14)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        // 4. Smart Entities
                        if !s.detectedEntities.isEmpty {
                            SmartEntitiesStripView(entities: s.detectedEntities)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
            }

            Divider()

            // Footer
            HStack(spacing: 10) {
                Toggle("Mode Confidentialité", isOn: $privacyMode)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .onChange(of: privacyMode) { _, val in
                        PreferencesStore.shared.privacyModeEnabled = val
                    }

                Spacer()

                if let s = summary {
                    Button {
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = "iDOShot-Synthese.md"
                        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
                        if panel.runModal() == .OK, let url = panel.url {
                            try? s.formattedMarkdown.write(to: url, atomically: true, encoding: .utf8)
                            ToastHUDController.shared.show(title: "Synthèse exportée", subtitle: url.lastPathComponent)
                        }
                    } label: {
                        Label("Exporter .md…", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        ClipboardMonitor.shared.markInternalWrite()
                        ToastHUDController.copyTextToPasteboard(s.formattedMarkdown)
                        ToastHUDController.shared.show(title: "Synthèse & points clés copiés")
                    } label: {
                        Label("Copier la synthèse", systemImage: "doc.on.doc.fill")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
        }
        .onAppear {
            runSummary()
        }
    }

    private func runSummary() {
        isGenerating = true
        emptyMessage = nil
        let seedText = initialRecognizedText
        let img = image
        let priv = privacyMode

        Task.detached(priority: .userInitiated) {
            let txt: String
            if let seedText {
                txt = seedText
            } else {
                let ocr = VisionEngine.analyzeTextAndBarcodes(in: img, includeBarcodes: false)
                txt = ocr.plainText
            }

            if txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                await MainActor.run {
                    self.emptyMessage = "Aucun texte détecté dans la zone sélectionnée."
                    self.isGenerating = false
                }
                return
            }

            await MainActor.run {
                self.stageMessage = "Génération locale des points clés et actions…"
            }

            let res = await IntelligenceEngine.generateSmartSummary(for: txt)
            if !priv && PreferencesStore.shared.shouldPersistToLibrary {
                _ = try? LibraryStore.shared.saveImage(img, format: PreferencesStore.shared.exportFormat, recognizedText: txt)
            }
            await MainActor.run {
                self.summary = res
                self.isGenerating = false
            }
        }
    }
}
