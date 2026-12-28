import AppKit
import SwiftUI
import iDOShotCore

public final class PreferencesWindowController: NSWindowController {
    public static let shared = PreferencesWindowController()

    private init() {
        let rect = NSRect(x: 0, y: 0, width: 760, height: 580)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Préférences"
        window.center()
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let hosting = NSHostingView(rootView: PreferencesRootView())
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
}

private struct PreferencesRootView: View {
    @State private var theme: AppearanceTheme = PreferencesStore.shared.theme
    @State private var exportFormat: ExportImageFormat = PreferencesStore.shared.exportFormat
    @State private var defaultBackdrop: StudioBackdropStyle = PreferencesStore.shared.defaultBackdrop
    @State private var playCaptureSound: Bool = PreferencesStore.shared.playCaptureSound
    @State private var showCopyToast: Bool = PreferencesStore.shared.showCopyToast
    @State private var autoSaveToLibrary: Bool = PreferencesStore.shared.autoSaveToLibrary
    @State private var privacyModeEnabled: Bool = PreferencesStore.shared.privacyModeEnabled
    @State private var showCursorInCapture: Bool = PreferencesStore.shared.showCursorInCapture
    @State private var enableClipboardHistory: Bool = PreferencesStore.shared.enableClipboardHistory
    @State private var clipboardMaxItems: Int = PreferencesStore.shared.clipboardMaxItems
    @State private var recordingFPS: Int = PreferencesStore.shared.recordingFPS
    @State private var gifFPS: Int = PreferencesStore.shared.gifFPS
    @State private var outputFolderURL: URL = PreferencesStore.shared.defaultOutputFolderURL
    @State private var launchAtLogin: Bool = PermissionsManager.shared.isLaunchAtLoginEnabled
    @State private var autoCheckUpdates: Bool = PreferencesStore.shared.autoCheckUpdatesOnLaunch
    @State private var hasScreenPermission: Bool = PermissionsManager.shared.hasScreenRecordingPermission
    @State private var shortcuts: [ShortcutSlot: ShortcutChord] = PreferencesStore.shared.allShortcutsSnapshot()

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("Général", systemImage: "slider.horizontal.3") }

            shortcutsTab
                .tabItem { Label("Raccourcis", systemImage: "command") }

            exportAndRecordingTab
                .tabItem { Label("Export & Vidéo", systemImage: "photo.on.rectangle") }

            aboutTab
                .tabItem { Label("À propos", systemImage: "sparkles") }
        }
        .padding(16)
        .frame(width: 760, height: 580)
    }

    private var generalTab: some View {
        Form {
            Section("Système & Permissions") {
                HStack {
                    Image(systemName: hasScreenPermission ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundStyle(hasScreenPermission ? .green : .orange)
                    Text(hasScreenPermission ? "Enregistrement de l'écran autorisé" : "Autorisation Enregistrement de l'écran requise")
                    Spacer()
                    Button("Ouvrir Réglages Système") {
                        PermissionsManager.shared.openScreenRecordingSettings()
                    }
                    Button("Actualiser") {
                        hasScreenPermission = PermissionsManager.shared.hasScreenRecordingPermission
                    }
                }

                Toggle("Lancer iDOShot à l'ouverture de session", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, val in
                        PermissionsManager.shared.setLaunchAtLogin(val)
                    }

                HStack {
                    Toggle("Vérifier automatiquement les mises à jour sur GitHub au lancement", isOn: $autoCheckUpdates)
                        .onChange(of: autoCheckUpdates) { _, val in
                            PreferencesStore.shared.autoCheckUpdatesOnLaunch = val
                        }
                    Spacer()
                    Button("Vérifier maintenant…") {
                        UpdateCoordinator.shared.checkForUpdatesInteractive()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Picker("Apparence", selection: $theme) {
                    ForEach(AppearanceTheme.allCases, id: \.self) { t in
                        Text(t.localizedName).tag(t)
                    }
                }
                .onChange(of: theme) { _, val in
                    PreferencesStore.shared.theme = val
                    AppDelegate.applyAppearanceTheme(val)
                }
            }

            Section("Confidentialité & Historique Local") {
                Toggle("Mode Confidentialité (ne rien enregistrer sur disque ni copier automatiquement)", isOn: $privacyModeEnabled)
                    .onChange(of: privacyModeEnabled) { _, v in PreferencesStore.shared.privacyModeEnabled = v }

                Toggle("Jouer un son discret lors de la capture", isOn: $playCaptureSound)
                    .onChange(of: playCaptureSound) { _, v in PreferencesStore.shared.playCaptureSound = v }

                Toggle("Afficher la notification flottante de copie", isOn: $showCopyToast)
                    .onChange(of: showCopyToast) { _, v in PreferencesStore.shared.showCopyToast = v }

                Toggle("Inclure le curseur souris dans les captures", isOn: $showCursorInCapture)
                    .onChange(of: showCursorInCapture) { _, v in PreferencesStore.shared.showCursorInCapture = v }

                Toggle("Conserver automatiquement les captures dans la Bibliothèque locale", isOn: $autoSaveToLibrary)
                    .onChange(of: autoSaveToLibrary) { _, v in PreferencesStore.shared.autoSaveToLibrary = v }

                Toggle("Activer l'historique local du presse-papiers", isOn: $enableClipboardHistory)
                    .onChange(of: enableClipboardHistory) { _, v in PreferencesStore.shared.enableClipboardHistory = v }

                Picker("Capacité maximale du presse-papiers", selection: $clipboardMaxItems) {
                    Text("200 éléments").tag(200)
                    Text("500 éléments (Recommandé)").tag(500)
                    Text("1 000 éléments").tag(1000)
                    Text("2 500 éléments").tag(2500)
                }
                .onChange(of: clipboardMaxItems) { _, v in
                    PreferencesStore.shared.clipboardMaxItems = v
                    LibraryStore.shared.maxClipboardItems = v
                }

                Text("Note confidentialité : les éléments marqués confidentiels/temporaires (ConcealedType) et les copies depuis Trousseau, Mots de passe Apple, Bitwarden ou 1Password sont ignorés par défaut. Activez le Mode Confidentialité pour suspendre totalement l'enregistrement.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var shortcutsTab: some View {
        let conflicts = ShortcutChord.findConflicts(in: shortcuts)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cliquez sur un raccourci pour enregistrer votre combinaison (compatible AZERTY & QWERTY).")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Réinitialiser par défaut") {
                    PreferencesStore.shared.resetShortcuts()
                    shortcuts = PreferencesStore.shared.allShortcutsSnapshot()
                }
            }

            List(ShortcutSlot.allCases, id: \.self) { slot in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(slot.localizedTitle)
                                .font(.system(size: 13, weight: .semibold))
                            let isActive = GlobalHotKeyManager.shared.isSlotRegistered(slot)
                            let chord = shortcuts[slot] ?? ShortcutChord.defaultChord(for: slot)
                            if chord.isEnabled {
                                Text(isActive ? "Actif" : "Conflit")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(isActive ? .green : .orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background((isActive ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                            }
                        }
                        Text(slot.localizedSubtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ShortcutRecorderButton(
                        slot: slot,
                        chord: Binding(
                            get: { shortcuts[slot] ?? ShortcutChord.defaultChord(for: slot) },
                            set: { shortcuts[slot] = $0 }
                        ),
                        isConflicting: conflicts.contains(slot),
                        onChanged: { updated in
                            shortcuts[slot] = updated
                            PreferencesStore.shared.setShortcut(updated, for: slot)
                        }
                    )
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
    }

    private var exportAndRecordingTab: some View {
        Form {
            Section("Format d'Image & Studio") {
                Picker("Format d'image par défaut", selection: $exportFormat) {
                    ForEach(ExportImageFormat.allCases, id: \.self) { f in
                        Text(f.localizedName).tag(f)
                    }
                }
                .onChange(of: exportFormat) { _, v in PreferencesStore.shared.exportFormat = v }

                Picker("Fond Studio par défaut dans l'éditeur", selection: $defaultBackdrop) {
                    ForEach(StudioBackdropStyle.allCases, id: \.self) { s in
                        Text(s.localizedName).tag(s)
                    }
                }
                .onChange(of: defaultBackdrop) { _, v in PreferencesStore.shared.defaultBackdrop = v }

                HStack {
                    VStack(alignment: .leading) {
                        Text("Dossier d'enregistrement")
                        Text(outputFolderURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Choisir…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            outputFolderURL = url
                            PreferencesStore.shared.defaultOutputFolderURL = url
                        }
                    }
                }
            }

            Section("Enregistrement Vidéo MP4 & GIF") {
                Picker("Fluidité Vidéo MP4 (H.264)", selection: $recordingFPS) {
                    Text("24 fps").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps (Ultra fluide)").tag(60)
                }
                .onChange(of: recordingFPS) { _, v in PreferencesStore.shared.recordingFPS = v }

                Stepper("Cadence GIF Animé : \(gifFPS) images/s", value: $gifFPS, in: 6...24)
                    .onChange(of: gifFPS) { _, v in PreferencesStore.shared.gifFPS = v }
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "camera.aperture")
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))

            Text("iDOShot")
                .font(.system(size: 24, weight: .bold, design: .rounded))

            Text("Version \(UpdateEngine.currentInstalledVersion().description) — Suite Native macOS de Capture, Traduction sur Image & IA Locale")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            Button {
                UpdateCoordinator.shared.checkForUpdatesInteractive()
            } label: {
                Label("Vérifier les mises à jour sur GitHub…", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)

            Text("100 % GRATUIT • SANS ABONNEMENT • SANS TÉLÉMÉTRIE • LICENCE MIT")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.green)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.green.opacity(0.12), in: Capsule())

            Text("Conçu dans la même lignée que FreeTab : léger (~3 Mo), instantané (120 Hz), propulsé uniquement par les technologies natives Apple (ScreenCaptureKit, Vision, CoreImage, AVFoundation).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Spacer()
        }
    }
}
