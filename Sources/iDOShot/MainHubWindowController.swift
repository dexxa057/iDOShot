import AppKit
import SwiftUI
import UniformTypeIdentifiers
import iDOShotCore

public enum HubSection: String, CaseIterable, Identifiable {
    case quickActions = "Captures & Outils"
    case aiWorkbench = "Atelier IA Local"
    case library = "Bibliothèque"
    case clipboard = "Presse-papiers"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .quickActions: return "camera.viewfinder"
        case .aiWorkbench: return "sparkles.rectangle.stack"
        case .library: return "photo.on.rectangle.angled"
        case .clipboard: return "doc.on.clipboard"
        }
    }
}

public extension Notification.Name {
    static let iDOShotNavigateHubSection = Notification.Name("com.idoshot.macos.navigateHubSection")
}

public final class MainHubWindowController: NSWindowController {
    public static let shared = MainHubWindowController()

    public var onTriggerIntent: ((CaptureIntent, Int) -> Void)?
    public var onOpenImageInEditor: ((CGImage) -> Void)?
    public var onPinImage: ((CGImage) -> Void)?
    public var onRunOCR: ((CGImage) -> Void)?
    public var onRunTranslate: ((CGImage) -> Void)?
    public var onRunKeyPoints: ((CGImage) -> Void)?
    public var onOpenPreferences: (() -> Void)?

    private init() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1280, height: 820)
        let rect = NSRect(x: screen.midX - 520, y: screen.midY - 340, width: 1040, height: 680)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Studio Hub"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 880, height: 560)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let view = MainHubRootView(controller: self)
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        window.contentView = hosting
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    public func present(section: HubSection? = nil) {
        if let section {
            NotificationCenter.default.post(name: .iDOShotNavigateHubSection, object: section)
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

private struct MainHubRootView: View {
    let controller: MainHubWindowController

    @State private var selectedSection: HubSection = .quickActions
    @State private var delaySeconds: Int = 0
    @State private var libraryItems: [iDOShotCore.LibraryItem] = LibraryStore.shared.allItems()
    @State private var clipboardEntries: [ClipboardEntry] = LibraryStore.shared.allClipboardEntries()
    @State private var librarySearch: String = ""
    @State private var libraryKindFilter: LibraryItemKind?
    @State private var libraryFavoritesOnly: Bool = false
    @State private var clipboardSearch: String = ""
    @State private var clipboardKindFilter: ClipboardEntryKind?
    @State private var clipboardFavoritesOnly: Bool = false
    @State private var workbenchImage: CGImage?
    @State private var isProcessingWorkbench = false

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("iDOShot")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        Text("100 % GRATUIT • MIT")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                List(HubSection.allCases, selection: $selectedSection) { section in
                    Label(section.rawValue, systemImage: section.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .tag(section)
                }
                .listStyle(.sidebar)

                Divider()

                Button {
                    controller.onOpenPreferences?()
                } label: {
                    Label("Préférences & Raccourcis…", systemImage: "gearshape.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
            .navigationSplitViewColumnWidth(min: 232, ideal: 246, max: 275)
        } detail: {
            Group {
                switch selectedSection {
                case .quickActions:
                    quickActionsPane
                case .aiWorkbench:
                    aiWorkbenchPane
                case .library:
                    libraryPane
                case .clipboard:
                    clipboardPane
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(NotificationCenter.default.publisher(for: .iDOShotLibraryDidChange)) { _ in
            refreshLibrary()
        }
        .onReceive(NotificationCenter.default.publisher(for: .iDOShotClipboardDidChange)) { _ in
            refreshClipboard()
        }
        .onReceive(NotificationCenter.default.publisher(for: .iDOShotNavigateHubSection)) { note in
            if let section = note.object as? HubSection {
                selectedSection = section
                refreshLibrary()
                refreshClipboard()
            }
        }
    }

    // MARK: - Quick Actions

    private var quickActionsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Modes de Capture & Outils d'Écran")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text("Exécution 100 % native 120 Hz via ScreenCaptureKit & Apple Vision — zéro filigrane, zéro quota.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Picker("Retardateur", selection: $delaySeconds) {
                            Text("Immédiat").tag(0)
                            Text("3 s").tag(3)
                            Text("5 s").tag(5)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }

                let cards: [(CaptureIntent, Color, ShortcutSlot?)] = [
                    (.captureAndEdit, .blue, .captureAndEdit),
                    (.quickCopy, .cyan, .quickCopy),
                    (.quickOCR, .mint, .quickOCR),
                    (.translateCapture, .indigo, .translateCapture),
                    (.extractKeyPoints, .yellow, .extractKeyPoints),
                    (.fullScreen, .teal, .fullScreen),
                    (.pinToScreen, .orange, .pinToScreen),
                    (.colorPicker, .pink, .colorPicker),
                    (.pixelRuler, .green, .pixelRuler),
                    (.scrollCapture, .purple, .scrollCapture),
                    (.recordVideo, .red, .recordScreen),
                    (.recordGIF, .orange, nil)
                ]

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                    ForEach(cards, id: \.0) { (intent, tint, slot) in
                        Button {
                            controller.window?.orderOut(nil)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                controller.onTriggerIntent?(intent, delaySeconds)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Image(systemName: intent.sfSymbolName)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(tint)
                                        .frame(width: 36, height: 36)
                                        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    Spacer()
                                    if let slot {
                                        Text(PreferencesStore.shared.shortcut(for: slot).displayString)
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.primary.opacity(0.07), in: Capsule())
                                    }
                                }
                                Text(intent.localizedTitle)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(intent.localizedHint)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
        }
    }

    // MARK: - Local AI Image Workbench

    private var aiWorkbenchPane: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Atelier d'Image IA 100 % Local")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("Importez ou collez n'importe quelle image pour extraire son texte, flouter les infos privées ou détourer le sujet.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    pasteImageIntoWorkbench()
                } label: {
                    Label("Coller du presse-papiers", systemImage: "doc.on.clipboard")
                }
                Button {
                    chooseImageFileForWorkbench()
                } label: {
                    Label("Choisir une image…", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [8, 5]))
                            .foregroundStyle(Color.secondary.opacity(0.35))
                    )

                if let img = workbenchImage {
                    Image(decorative: img, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary)
                        Text("Déposez une image PNG, JPG, HEIC ou cliquez sur « Coller »")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
                handleDropIntoWorkbench(providers: providers)
            }

            if let img = workbenchImage {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Text("\(img.width) × \(img.height) px")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize()

                        Divider().frame(height: 18)

                        Button {
                            controller.onRunOCR?(img)
                        } label: {
                            Label("Extraire texte", systemImage: "text.viewfinder")
                        }
                        .fixedSize()

                        Button {
                            controller.onRunTranslate?(img)
                        } label: {
                            Label("Traduire sur l'image", systemImage: "character.bubble")
                        }
                        .fixedSize()

                        Button {
                            controller.onRunKeyPoints?(img)
                        } label: {
                            Label("Points clés IA", systemImage: "sparkles")
                        }
                        .fixedSize()

                        Button {
                            runWorkbenchSmartRedaction(img)
                        } label: {
                            Label("Floutage IA", systemImage: "eye.slash.fill")
                        }
                        .fixedSize()
                        .disabled(isProcessingWorkbench)

                        Button {
                            runWorkbenchCutout(img)
                        } label: {
                            Label("Détourer l'arrière-plan", systemImage: "sparkles")
                        }
                        .fixedSize()
                        .disabled(isProcessingWorkbench)

                        Button {
                            controller.onOpenImageInEditor?(img)
                        } label: {
                            Label("Ouvrir dans Studio", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(.borderedProminent)
                        .fixedSize()
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(24)
    }

    // MARK: - Local Library Pane

    private var libraryPane: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                TextField("Rechercher par titre ou texte OCR dans vos captures…", text: $librarySearch)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: librarySearch) { _, _ in refreshLibrary() }

                Picker("Type", selection: $libraryKindFilter) {
                    Text("Tous les types").tag(Optional<LibraryItemKind>.none)
                    ForEach(LibraryItemKind.allCases, id: \.self) { k in
                        Text(k.localizedBadge).tag(Optional(k))
                    }
                }
                .labelsHidden()
                .frame(minWidth: 165)
                .fixedSize(horizontal: true, vertical: false)
                .onChange(of: libraryKindFilter) { _, _ in refreshLibrary() }

                Toggle("Favoris", isOn: $libraryFavoritesOnly)
                    .toggleStyle(.button)
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: libraryFavoritesOnly) { _, _ in refreshLibrary() }
            }

            if libraryItems.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "photo.stack")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("Aucune capture trouvée")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Vos captures, détourages, vidéos MP4 et GIF s'enregistrent ici 100 % en local.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14)], spacing: 14) {
                        ForEach(libraryItems) { item in
                            libraryCard(for: item)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(20)
    }

    private func libraryCard(for item: iDOShotCore.LibraryItem) -> some View {
        let url = LibraryStore.shared.fileURL(for: item)
        let nsImage = NSImage(contentsOf: url)

        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.18))
                    .frame(height: 126)

                if let nsImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 120)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: item.kind == .recordingVideo ? "film" : "sparkles.tv")
                            .font(.system(size: 28))
                            .foregroundStyle(.cyan)
                        Text(item.kind.localizedBadge)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 126)
                }

                Button {
                    LibraryStore.shared.toggleFavorite(itemID: item.id)
                } label: {
                    Image(systemName: item.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(item.isFavorite ? .yellow : .white)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
            }

            Text(item.title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)

            Text("\(item.kind.localizedBadge) • \(item.pixelWidth)×\(item.pixelHeight)")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    if let cg = nsImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        ClipboardMonitor.shared.markInternalWrite()
                        ToastHUDController.copyImageToPasteboard(cg)
                        ToastHUDController.shared.show(title: "Image copiée")
                    } else {
                        ClipboardMonitor.shared.markInternalWrite()
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([url as NSURL])
                        ToastHUDController.shared.show(title: "Fichier copié")
                    }
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .help("Copier")

                if let cg = nsImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    Button {
                        controller.onOpenImageInEditor?(cg)
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .help("Éditer")

                    Button {
                        controller.onPinImage?(cg)
                    } label: {
                        Image(systemName: "pin")
                    }
                    .help("Épingler")

                    Button {
                        controller.onRunOCR?(cg)
                    } label: {
                        Image(systemName: "text.viewfinder")
                    }
                    .help("OCR")
                }

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Image(systemName: "folder")
                }
                .help("Afficher dans le Finder")

                Spacer()

                Button(role: .destructive) {
                    LibraryStore.shared.deleteItem(itemID: item.id)
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .help("Supprimer")
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Clipboard Pane

    private var clipboardPane: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                TextField("Rechercher texte, liens ou applications…", text: $clipboardSearch)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: clipboardSearch) { _, _ in refreshClipboard() }

                Picker("Filtre", selection: $clipboardKindFilter) {
                    Text("Tout afficher").tag(Optional<ClipboardEntryKind>.none)
                    ForEach(ClipboardEntryKind.allCases, id: \.self) { k in
                        Text(k.localizedName).tag(Optional(k))
                    }
                }
                .labelsHidden()
                .frame(minWidth: 145)
                .fixedSize(horizontal: true, vertical: false)
                .onChange(of: clipboardKindFilter) { _, _ in refreshClipboard() }

                Toggle("Favoris", isOn: $clipboardFavoritesOnly)
                    .toggleStyle(.button)
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: clipboardFavoritesOnly) { _, _ in refreshClipboard() }

                Button("Vider (hors favoris)") {
                    LibraryStore.shared.clearClipboardHistory(keepFavorites: true)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            if clipboardEntries.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Historique du presse-papiers vide")
                        .font(.system(size: 14, weight: .semibold))
                    Text("100 % illimité et local — aucun blocage VIP après 3 jours.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                List(clipboardEntries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.kind == .link ? "link" : (entry.kind == .image ? "photo" : "doc.plaintext"))
                            .foregroundStyle(.cyan)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.previewTitle)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(2)
                            Text("\(entry.sourceAppName ?? "macOS") • \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            LibraryStore.shared.toggleClipboardFavorite(entryID: entry.id)
                        } label: {
                            Image(systemName: entry.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(entry.isFavorite ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)

                        Button("Recopier") {
                            ClipboardMonitor.shared.markInternalWrite()
                            if let txt = entry.textContent {
                                ToastHUDController.copyTextToPasteboard(txt)
                                ToastHUDController.shared.show(title: "Texte recopié")
                            } else if let url = LibraryStore.shared.clipboardImageURL(for: entry),
                                      let nsImg = NSImage(contentsOf: url),
                                      let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                                ToastHUDController.copyImageToPasteboard(cg)
                                ToastHUDController.shared.show(title: "Image recopiée")
                            }
                        }
                        .controlSize(.small)

                        Button {
                            LibraryStore.shared.deleteClipboardEntry(entryID: entry.id)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
        }
        .padding(20)
    }

    // MARK: - Helpers

    private func refreshLibrary() {
        libraryItems = LibraryStore.shared.searchItems(
            query: librarySearch,
            kindFilter: libraryKindFilter,
            favoritesOnly: libraryFavoritesOnly
        )
    }

    private func refreshClipboard() {
        clipboardEntries = LibraryStore.shared.searchClipboard(
            query: clipboardSearch,
            kindFilter: clipboardKindFilter,
            favoritesOnly: clipboardFavoritesOnly
        )
    }

    private func pasteImageIntoWorkbench() {
        if let nsImg = NSImage(pasteboard: NSPasteboard.general),
           let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            workbenchImage = cg
        } else {
            ToastHUDController.shared.show(
                title: "Aucune image dans le presse-papiers",
                symbolName: "exclamationmark.circle",
                accentColor: .orange
            )
        }
    }

    private func chooseImageFileForWorkbench() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK,
           let url = panel.url,
           let nsImg = NSImage(contentsOf: url),
           let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            workbenchImage = cg
        }
    }

    private func handleDropIntoWorkbench(providers: [NSItemProvider]) -> Bool {
        guard let first = providers.first else { return false }
        if first.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            first.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil),
                   let nsImg = NSImage(contentsOf: url),
                   let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    DispatchQueue.main.async { self.workbenchImage = cg }
                }
            }
            return true
        }
        return false
    }

    private func runWorkbenchSmartRedaction(_ img: CGImage) {
        isProcessingWorkbench = true
        Task.detached {
            let regions = VisionEngine.detectSensitiveRegions(in: img)
            await MainActor.run {
                self.isProcessingWorkbench = false
                let editor = AnnotationEditorWindowController(image: img, initialRedactions: regions)
                editor.present()
            }
        }
    }

    private func runWorkbenchCutout(_ img: CGImage) {
        isProcessingWorkbench = true
        Task.detached {
            do {
                let out = try VisionEngine.removeBackground(from: img)
                await MainActor.run {
                    self.isProcessingWorkbench = false
                    self.workbenchImage = out
                    ClipboardMonitor.shared.markInternalWrite()
                    ToastHUDController.copyImageToPasteboard(out)
                    _ = try? LibraryStore.shared.saveImage(out, kind: .cutout, format: .png)
                    ToastHUDController.shared.show(
                        title: "Sujet détouré & copié en PNG transparent !",
                        symbolName: "sparkles",
                        accentColor: .mint
                    )
                }
            } catch {
                await MainActor.run {
                    self.isProcessingWorkbench = false
                    ToastHUDController.shared.show(
                        title: "Détourage impossible",
                        subtitle: error.localizedDescription,
                        symbolName: "exclamationmark.triangle.fill",
                        accentColor: .orange
                    )
                }
            }
        }
    }
}
