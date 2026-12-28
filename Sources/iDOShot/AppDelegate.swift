import AppKit
import SwiftUI
import iDOShotCore

public final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    private var menuBarController: MenuBarController?
    private var activeEditors: [AnnotationEditorWindowController] = []

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Self.applyAppearanceTheme(PreferencesStore.shared.theme)

        LibraryStore.shared.pruneExpiredLibraryItems(retentionDays: PreferencesStore.shared.libraryRetentionDays)
        ToastHUDController.shared.warmUp()
        VisionEngine.warmUp()
        ClipboardMonitor.shared.start()
        Task { @MainActor in
            UpdateCoordinator.shared.startAutomaticChecksIfEnabled()
        }

        wireControllers()

        let menuBar = MenuBarController()
        menuBar.onSelectIntent = { [weak self] intent, delay in
            self?.triggerIntent(intent, delaySeconds: delay)
        }
        menuBar.onOpenHubSection = { section in
            MainHubWindowController.shared.present(section: section)
        }
        menuBar.onOpenPreferences = {
            PreferencesWindowController.shared.present()
        }
        menuBar.onCheckForUpdates = {
            Task { @MainActor in
                UpdateCoordinator.shared.checkForUpdatesInteractive()
            }
        }
        menuBar.onCloseAllPins = {
            PinnedImageManager.shared.closeAllPins()
        }
        self.menuBarController = menuBar

        GlobalHotKeyManager.shared.onTriggerSlot = { [weak self] slot in
            self?.handleGlobalHotKey(slot)
        }
        GlobalHotKeyManager.shared.start()

        if !PreferencesStore.shared.didCompleteOnboarding || !PermissionsManager.shared.hasScreenRecordingPermission {
            OnboardingWindowController.shared.present()
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainHubWindowController.shared.present()
        }
        return true
    }

    public static func applyAppearanceTheme(_ theme: AppearanceTheme) {
        switch theme {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func handleGlobalHotKey(_ slot: ShortcutSlot) {
        switch slot {
        case .captureAndEdit:
            triggerIntent(.captureAndEdit)
        case .quickCopy:
            triggerIntent(.quickCopy)
        case .pinToScreen:
            triggerIntent(.pinToScreen)
        case .quickOCR:
            triggerIntent(.quickOCR)
        case .translateCapture:
            triggerIntent(.translateCapture)
        case .extractKeyPoints:
            triggerIntent(.extractKeyPoints)
        case .fullScreen:
            triggerIntent(.fullScreen)
        case .colorPicker:
            triggerIntent(.colorPicker)
        case .pixelRuler:
            triggerIntent(.pixelRuler)
        case .scrollCapture:
            triggerIntent(.scrollCapture)
        case .recordScreen:
            if RecordingOverlayController.shared.isRecordingActive {
                Task { @MainActor in
                    RecordingOverlayController.shared.stopAndSaveRecording()
                }
            } else {
                triggerIntent(.recordVideo)
            }
        case .openHub:
            MainHubWindowController.shared.present(section: .library)
        case .openClipboard:
            MainHubWindowController.shared.present(section: .clipboard)
        }
    }

    private func wireControllers() {
        let overlay = CaptureOverlayController.shared

        overlay.onCompleteSelection = { [weak self] intent, image, screen, localRect in
            self?.handleCompletedCapture(intent: intent, image: image, screen: screen, localRect: localRect)
        }
        overlay.onRequestEditor = { [weak self] image, existingDoc in
            self?.openStudioEditor(image: image, preloadedDocument: existingDoc)
        }
        overlay.onRequestPin = { [weak self] image, screen, localRect in
            self?.pinImage(image, screen: screen, localRect: localRect)
        }
        overlay.onRequestOCR = { image in
            OCRResultWindowController.analyzeAndPresent(image: image, copyImmediately: true)
        }
        overlay.onRequestTranslate = { [weak self] image in
            TranslationWindowController.analyzeAndPresent(
                image: image,
                onPin: { [weak self] translatedImg in
                    self?.pinImage(translatedImg, screen: nil, localRect: nil)
                },
                onRetryCapture: { [weak self] in
                    self?.triggerIntent(.translateCapture)
                }
            )
        }
        overlay.onRequestKeyPoints = { image in
            KeyPointsWindowController.analyzeAndPresent(image: image)
        }
        overlay.onRequestSmartRedactEditor = { [weak self] image in
            let delegate = self
            Task.detached {
                let regions = VisionEngine.detectSensitiveRegions(in: image)
                await MainActor.run {
                    delegate?.openStudioEditor(image: image, initialRedactions: regions)
                }
            }
        }
        overlay.onRequestCutout = { image in
            Task.detached {
                do {
                    let cutout = try VisionEngine.removeBackground(from: image)
                    await MainActor.run {
                        ClipboardMonitor.shared.markInternalWrite()
                        ToastHUDController.copyImageToPasteboard(cutout)
                        if PreferencesStore.shared.shouldPersistToLibrary {
                            _ = try? LibraryStore.shared.saveImage(cutout, kind: .cutout, format: .png)
                        }
                        ToastHUDController.playCaptureFeedbackSound()
                        ToastHUDController.shared.show(
                            title: "Sujet détouré & copié !",
                            subtitle: "PNG transparent dans le presse-papiers",
                            symbolName: "sparkles",
                            accentColor: .mint
                        )
                    }
                } catch {
                    await MainActor.run {
                        ToastHUDController.shared.show(
                            title: "Aucun sujet isolable",
                            subtitle: error.localizedDescription,
                            symbolName: "exclamationmark.triangle.fill",
                            accentColor: .orange
                        )
                    }
                }
            }
        }

        ScrollCaptureOverlayController.shared.onOpenInEditor = { [weak self] stitched in
            self?.openStudioEditor(image: stitched)
        }

        let hub = MainHubWindowController.shared
        hub.onTriggerIntent = { [weak self] intent, delay in
            self?.triggerIntent(intent, delaySeconds: delay)
        }
        hub.onOpenImageInEditor = { [weak self] img in
            self?.openStudioEditor(image: img)
        }
        hub.onPinImage = { [weak self] img in
            self?.pinImage(img, screen: nil, localRect: nil)
        }
        hub.onRunOCR = { img in
            OCRResultWindowController.analyzeAndPresent(image: img, copyImmediately: true)
        }
        hub.onRunTranslate = { [weak self] img in
            TranslationWindowController.analyzeAndPresent(
                image: img,
                onPin: { [weak self] translated in
                    self?.pinImage(translated, screen: nil, localRect: nil)
                },
                onRetryCapture: { [weak self] in
                    self?.triggerIntent(.translateCapture)
                }
            )
        }
        hub.onRunKeyPoints = { img in
            KeyPointsWindowController.analyzeAndPresent(image: img)
        }
        hub.onOpenPreferences = {
            PreferencesWindowController.shared.present()
        }
    }

    public func triggerIntent(_ intent: CaptureIntent, delaySeconds: Int = 0) {
        switch intent {
        case .colorPicker:
            ScreenToolsOverlayController.shared.begin(mode: .colorPicker)
        case .pixelRuler:
            ScreenToolsOverlayController.shared.begin(mode: .pixelRuler)
        default:
            CaptureOverlayController.shared.beginCapture(intent: intent, delaySeconds: delaySeconds)
        }
    }

    private func handleCompletedCapture(
        intent: CaptureIntent,
        image: CGImage,
        screen: NSScreen,
        localRect: CGRect
    ) {
        switch intent {
        case .quickCopy, .fullScreen, .captureAndEdit:
            ClipboardMonitor.shared.markInternalWrite()
            ToastHUDController.copyImageToPasteboard(image)
            ToastHUDController.playCaptureFeedbackSound()
            ToastHUDController.shared.show(
                title: "Capture copiée dans le presse-papiers",
                subtitle: "\(image.width) × \(image.height) px",
                symbolName: "doc.on.doc.fill"
            )
            saveAndIndexInBackground(image: image, kind: .screenshot)

        case .pinToScreen:
            pinImage(image, screen: screen, localRect: localRect)
            saveAndIndexInBackground(image: image, kind: .screenshot)

        case .quickOCR:
            OCRResultWindowController.analyzeAndPresent(image: image, copyImmediately: true)

        case .translateCapture:
            TranslationWindowController.analyzeAndPresent(
                image: image,
                onPin: { [weak self] translated in
                    self?.pinImage(translated, screen: screen, localRect: localRect)
                },
                onRetryCapture: { [weak self] in
                    self?.triggerIntent(.translateCapture)
                }
            )

        case .extractKeyPoints:
            KeyPointsWindowController.analyzeAndPresent(image: image)

        case .scrollCapture:
            Task { @MainActor in
                ScrollCaptureOverlayController.shared.start(initialImage: image, screen: screen, localRect: localRect)
            }

        case .recordVideo:
            Task { @MainActor in
                RecordingOverlayController.shared.startRecording(format: .mp4, screen: screen, localAppKitRect: localRect)
            }

        case .recordGIF:
            Task { @MainActor in
                RecordingOverlayController.shared.startRecording(format: .gif, screen: screen, localAppKitRect: localRect)
            }

        case .colorPicker, .pixelRuler:
            break
        }
    }

    private func saveAndIndexInBackground(image: CGImage, kind: LibraryItemKind) {
        guard PreferencesStore.shared.shouldPersistToLibrary else { return }
        let fmt = PreferencesStore.shared.exportFormat
        let quality = PreferencesStore.shared.jpegQuality
        Task.detached(priority: .utility) {
            guard let item = try? LibraryStore.shared.saveImage(image, kind: kind, format: fmt, jpegQuality: quality) else {
                return
            }
            let ocr = VisionEngine.analyzeTextAndBarcodes(in: image)
            if !ocr.plainText.isEmpty {
                LibraryStore.shared.updateRecognizedText(ocr.plainText, for: item.id)
            }
        }
    }

    private func pinImage(_ image: CGImage, screen: NSScreen?, localRect: CGRect?) {
        PinnedImageManager.shared.pinImage(
            image,
            on: screen,
            initialScreenRect: localRect,
            onEdit: { [weak self] img in self?.openStudioEditor(image: img) },
            onOCR: { img in OCRResultWindowController.analyzeAndPresent(image: img, copyImmediately: true) }
        )
    }

    private func openStudioEditor(
        image: CGImage,
        initialRedactions: [RedactionRegion] = [],
        preloadedDocument: AnnotationDocument? = nil
    ) {
        let editor = AnnotationEditorWindowController(
            image: image,
            initialRedactions: initialRedactions,
            preloadedDocument: preloadedDocument
        )
        editor.onPinResult = { [weak self] out in
            self?.pinImage(out, screen: nil, localRect: nil)
        }
        editor.onOCRResult = { out in
            OCRResultWindowController.analyzeAndPresent(image: out, copyImmediately: true)
        }
        activeEditors.append(editor)
        editor.present()
    }
}
