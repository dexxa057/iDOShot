import AppKit
import iDOShotCore

public final class MenuBarController: NSObject {
    public var onSelectIntent: ((CaptureIntent, Int) -> Void)?
    public var onOpenHubSection: ((HubSection) -> Void)?
    public var onOpenPreferences: (() -> Void)?
    public var onCheckForUpdates: (() -> Void)?
    public var onCloseAllPins: (() -> Void)?

    private var statusItem: NSStatusItem?

    public override init() {
        super.init()
        setupStatusItem()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildMenu),
            name: .iDOShotShortcutsDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildMenu),
            name: .iDOShotPreferencesDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildMenu),
            name: .iDOShotUpdateAvailabilityDidChange,
            object: nil
        )
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            updateStatusIcon(on: btn)
            btn.toolTip = "iDOShot — Capture, Traduction & IA Locale"
        }
        self.statusItem = item
        rebuildMenu()
    }

    private func updateStatusIcon(on button: NSStatusBarButton) {
        let symbol = PreferencesStore.shared.privacyModeEnabled ? "lock.viewfinder" : "camera.viewfinder"
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "iDOShot")
            ?? NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "iDOShot")
        img?.isTemplate = true
        button.image = img
    }

    @objc public func rebuildMenu() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.rebuildMenu() }
            return
        }
        if let btn = statusItem?.button {
            updateStatusIcon(on: btn)
        }

        let menu = NSMenu()

        // Prominent 1-click update banner item whenever a new GitHub Release is available
        if let pendingRelease = MainActor.assumeIsolated({ UpdateCoordinator.shared.availableRelease }) {
            let updateNow = NSMenuItem(
                title: "Installer la mise à jour v\(pendingRelease.version)…",
                action: #selector(actCheckUpdates),
                keyEquivalent: ""
            )
            updateNow.target = self
            updateNow.image = templateSymbol("arrow.down.circle.fill")
            menu.addItem(updateNow)
            menu.addItem(.separator())
        }

        // Primary Capture & Local AI Block
        addItem(to: menu, title: "Capturer et annoter", symbol: "viewfinder", slot: .captureAndEdit, action: #selector(actCaptureEdit))
        addItem(to: menu, title: "Capture rapide", symbol: "rectangle.dashed", slot: .quickCopy, action: #selector(actQuickCopy))
        addItem(to: menu, title: "Extraire le texte", symbol: "text.viewfinder", slot: .quickOCR, action: #selector(actOCR))
        addItem(to: menu, title: "Traduire une capture", symbol: "character.bubble", slot: .translateCapture, action: #selector(actTranslate))
        addItem(to: menu, title: "Dégager les points clés", symbol: "sparkles", slot: .extractKeyPoints, action: #selector(actKeyPoints))
        addItem(to: menu, title: "Plein écran", symbol: "display", slot: .fullScreen, action: #selector(actFullScreen))

        let delayMenu = NSMenu()
        addSubItem(to: delayMenu, title: "Dans 3 secondes", symbol: "3.circle", action: #selector(actDelay3))
        addSubItem(to: delayMenu, title: "Dans 5 secondes", symbol: "5.circle", action: #selector(actDelay5))
        addSubItem(to: delayMenu, title: "Dans 10 secondes", symbol: "10.circle", action: #selector(actDelay10))
        let delayParent = NSMenuItem(title: "Capture différée", action: nil, keyEquivalent: "")
        delayParent.image = templateSymbol("timer")
        delayParent.submenu = delayMenu
        menu.addItem(delayParent)

        addItem(to: menu, title: "Épingler à l’écran", symbol: "pin", slot: .pinToScreen, action: #selector(actPin))

        // Section: Outils
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Outils"))
        addItem(to: menu, title: "Pipette", symbol: "eyedropper", slot: .colorPicker, action: #selector(actColorPicker))
        addItem(to: menu, title: "Mesure multi-segments", symbol: "ruler", slot: .pixelRuler, action: #selector(actPixelRuler))
        addItem(to: menu, title: "Capture défilante", symbol: "arrow.up.and.down.text.horizontal", slot: .scrollCapture, action: #selector(actScrollCapture))
        addItem(to: menu, title: "Enregistrement vidéo", symbol: "video", slot: .recordScreen, action: #selector(actRecordMP4))
        addItem(to: menu, title: "Enregistrement GIF", symbol: "film.stack", slot: nil, action: #selector(actRecordGIF))

        // Section: Bibliothèque
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Bibliothèque"))
        addItem(to: menu, title: "Bibliothèque", symbol: "photo.on.rectangle.angled", slot: .openHub, action: #selector(actOpenLibrary))
        addItem(to: menu, title: "Historique du presse-papiers", symbol: "list.clipboard", slot: .openClipboard, action: #selector(actOpenClipboard))

        // Privacy & App Management
        menu.addItem(.separator())
        let privacyItem = NSMenuItem(title: "Mode confidentialité", action: #selector(actTogglePrivacyMode), keyEquivalent: "")
        privacyItem.target = self
        privacyItem.image = templateSymbol("lock.shield")
        privacyItem.state = PreferencesStore.shared.privacyModeEnabled ? .on : .off
        menu.addItem(privacyItem)

        let closePins = NSMenuItem(title: "Fermer les épingles", action: #selector(actClosePins), keyEquivalent: "")
        closePins.target = self
        closePins.image = templateSymbol("pin.slash")
        menu.addItem(closePins)

        menu.addItem(.separator())

        let prefs = NSMenuItem(title: "Réglages…", action: #selector(actPrefs), keyEquivalent: ",")
        prefs.target = self
        prefs.image = templateSymbol("gearshape")
        menu.addItem(prefs)

        let checkUpdates = NSMenuItem(title: "Vérifier les mises à jour…", action: #selector(actCheckUpdates), keyEquivalent: "")
        checkUpdates.target = self
        checkUpdates.image = templateSymbol("arrow.triangle.2.circlepath")
        menu.addItem(checkUpdates)

        let mainWin = NSMenuItem(title: "Afficher la fenêtre principale", action: #selector(actOpenMainHub), keyEquivalent: "")
        mainWin.target = self
        mainWin.image = templateSymbol("macwindow")
        menu.addItem(mainWin)

        let quit = NSMenuItem(title: "Quitter iDOShot", action: #selector(actQuit), keyEquivalent: "q")
        quit.target = self
        quit.image = templateSymbol("power")
        menu.addItem(quit)

        statusItem?.menu = menu
    }

    private func templateSymbol(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        img?.isTemplate = true
        return img
    }

    private func addItem(to menu: NSMenu, title: String, symbol: String, slot: ShortcutSlot?, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = templateSymbol(symbol)
        if let slot {
            let chord = PreferencesStore.shared.shortcut(for: slot)
            if chord.isEnabled {
                item.keyEquivalent = chord.menuKeyEquivalent
                item.keyEquivalentModifierMask = chord.modifierFlags
            }
        }
        menu.addItem(item)
    }

    private func addSubItem(to menu: NSMenu, title: String, symbol: String, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = templateSymbol(symbol)
        menu.addItem(item)
    }

    @objc private func actCaptureEdit() { onSelectIntent?(.captureAndEdit, 0) }
    @objc private func actQuickCopy() { onSelectIntent?(.quickCopy, 0) }
    @objc private func actOCR() { onSelectIntent?(.quickOCR, 0) }
    @objc private func actTranslate() { onSelectIntent?(.translateCapture, 0) }
    @objc private func actKeyPoints() { onSelectIntent?(.extractKeyPoints, 0) }
    @objc private func actFullScreen() { onSelectIntent?(.fullScreen, 0) }
    @objc private func actDelay3() { onSelectIntent?(.captureAndEdit, 3) }
    @objc private func actDelay5() { onSelectIntent?(.captureAndEdit, 5) }
    @objc private func actDelay10() { onSelectIntent?(.captureAndEdit, 10) }
    @objc private func actPin() { onSelectIntent?(.pinToScreen, 0) }
    @objc private func actColorPicker() { onSelectIntent?(.colorPicker, 0) }
    @objc private func actPixelRuler() { onSelectIntent?(.pixelRuler, 0) }
    @objc private func actScrollCapture() { onSelectIntent?(.scrollCapture, 0) }
    @objc private func actRecordMP4() { onSelectIntent?(.recordVideo, 0) }
    @objc private func actRecordGIF() { onSelectIntent?(.recordGIF, 0) }
    @objc private func actOpenLibrary() { onOpenHubSection?(.library) }
    @objc private func actOpenClipboard() { onOpenHubSection?(.clipboard) }
    @objc private func actOpenMainHub() { onOpenHubSection?(.quickActions) }
    @objc private func actClosePins() { onCloseAllPins?() }
    @objc private func actPrefs() { onOpenPreferences?() }
    @objc private func actCheckUpdates() { onCheckForUpdates?() }
    @objc private func actTogglePrivacyMode() {
        PreferencesStore.shared.privacyModeEnabled.toggle()
        let active = PreferencesStore.shared.privacyModeEnabled
        ToastHUDController.shared.show(
            title: active ? "Mode Confidentialité activé" : "Mode Confidentialité désactivé",
            subtitle: active ? "Aucune sauvegarde disque ni copie automatique" : "Bibliothèque & presse-papiers actifs",
            symbolName: active ? "lock.shield.fill" : "shield.slash",
            accentColor: active ? .orange : .cyan
        )
    }
    @objc private func actQuit() { NSApp.terminate(nil) }
}
