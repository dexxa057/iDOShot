import Foundation

public extension Notification.Name {
    static let iDOShotPreferencesDidChange = Notification.Name("com.idoshot.macos.preferencesDidChange")
    static let iDOShotShortcutsDidChange = Notification.Name("com.idoshot.macos.shortcutsDidChange")
}

public final class PreferencesStore: @unchecked Sendable {
    public static let shared = PreferencesStore()

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var cachedShortcuts: [ShortcutSlot: ShortcutChord]?

    private enum Keys {
        static let theme = "idoshot.theme"
        static let surfaceMaterial = "idoshot.surfaceMaterial"
        static let exportFormat = "idoshot.exportFormat"
        static let jpegQuality = "idoshot.jpegQuality"
        static let defaultBackdrop = "idoshot.defaultBackdrop"
        static let backdropPadding = "idoshot.backdropPadding"
        static let showCursorInCapture = "idoshot.showCursorInCapture"
        static let playCaptureSound = "idoshot.playCaptureSound"
        static let showCopyToast = "idoshot.showCopyToast"
        static let autoCopyAfterCapture = "idoshot.autoCopyAfterCapture"
        static let autoSaveToLibrary = "idoshot.autoSaveToLibrary"
        static let showFloatingPinBorder = "idoshot.showFloatingPinBorder"
        static let privacyModeEnabled = "idoshot.privacyModeEnabled"
        static let enableClipboardHistory = "idoshot.enableClipboardHistory"
        static let clipboardMaxItems = "idoshot.clipboardMaxItems"
        static let clipboardRetentionDays = "idoshot.clipboardRetentionDays"
        static let libraryRetentionDays = "idoshot.libraryRetentionDays"
        static let defaultOutputFolderPath = "idoshot.defaultOutputFolderPath"
        static let captureDelaySeconds = "idoshot.captureDelaySeconds"
        static let recordingFPS = "idoshot.recordingFPS"
        static let gifFPS = "idoshot.gifFPS"
        static let shortcuts = "idoshot.shortcuts"
        static let excludedClipboardBundleIDs = "idoshot.excludedClipboardBundleIDs"
        static let didCompleteOnboarding = "idoshot.didCompleteOnboarding"
        static let autoCheckUpdatesOnLaunch = "idoshot.autoCheckUpdatesOnLaunch"
        static let skippedUpdateVersion = "idoshot.skippedUpdateVersion"
        static let lastUpdateCheckTimestamp = "idoshot.lastUpdateCheckTimestamp"
        static let gitHubRepositorySlug = "idoshot.gitHubRepositorySlug"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var theme: AppearanceTheme {
        get {
            guard let raw = defaults.string(forKey: Keys.theme),
                  let val = AppearanceTheme(rawValue: raw) else { return .system }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.theme)
            notifyChange()
        }
    }

    public var surfaceMaterial: SurfaceMaterial {
        get {
            guard let raw = defaults.string(forKey: Keys.surfaceMaterial),
                  let val = SurfaceMaterial(rawValue: raw) else { return .frostedGlass }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.surfaceMaterial)
            notifyChange()
        }
    }

    public var exportFormat: ExportImageFormat {
        get {
            guard let raw = defaults.string(forKey: Keys.exportFormat),
                  let val = ExportImageFormat(rawValue: raw) else { return .png }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.exportFormat)
            notifyChange()
        }
    }

    public var jpegQuality: Double {
        get {
            if defaults.object(forKey: Keys.jpegQuality) == nil { return 0.92 }
            return max(0.3, min(1.0, defaults.double(forKey: Keys.jpegQuality)))
        }
        set {
            defaults.set(max(0.3, min(1.0, newValue)), forKey: Keys.jpegQuality)
            notifyChange()
        }
    }

    public var defaultBackdrop: StudioBackdropStyle {
        get {
            guard let raw = defaults.string(forKey: Keys.defaultBackdrop),
                  let val = StudioBackdropStyle(rawValue: raw) else { return .none }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.defaultBackdrop)
            notifyChange()
        }
    }

    public var backdropPadding: Int {
        get {
            if defaults.object(forKey: Keys.backdropPadding) == nil { return 48 }
            return max(16, min(160, defaults.integer(forKey: Keys.backdropPadding)))
        }
        set {
            defaults.set(max(16, min(160, newValue)), forKey: Keys.backdropPadding)
            notifyChange()
        }
    }

    public var showCursorInCapture: Bool {
        get {
            if defaults.object(forKey: Keys.showCursorInCapture) == nil { return false }
            return defaults.bool(forKey: Keys.showCursorInCapture)
        }
        set {
            defaults.set(newValue, forKey: Keys.showCursorInCapture)
            notifyChange()
        }
    }

    public var playCaptureSound: Bool {
        get {
            if defaults.object(forKey: Keys.playCaptureSound) == nil { return true }
            return defaults.bool(forKey: Keys.playCaptureSound)
        }
        set {
            defaults.set(newValue, forKey: Keys.playCaptureSound)
            notifyChange()
        }
    }

    public var showCopyToast: Bool {
        get {
            if defaults.object(forKey: Keys.showCopyToast) == nil { return true }
            return defaults.bool(forKey: Keys.showCopyToast)
        }
        set {
            defaults.set(newValue, forKey: Keys.showCopyToast)
            notifyChange()
        }
    }

    public var autoCopyAfterCapture: Bool {
        get {
            if defaults.object(forKey: Keys.autoCopyAfterCapture) == nil { return true }
            return defaults.bool(forKey: Keys.autoCopyAfterCapture)
        }
        set {
            defaults.set(newValue, forKey: Keys.autoCopyAfterCapture)
            notifyChange()
        }
    }

    public var autoSaveToLibrary: Bool {
        get {
            if defaults.object(forKey: Keys.autoSaveToLibrary) == nil { return true }
            return defaults.bool(forKey: Keys.autoSaveToLibrary)
        }
        set {
            defaults.set(newValue, forKey: Keys.autoSaveToLibrary)
            notifyChange()
        }
    }

    public var showFloatingPinBorder: Bool {
        get {
            if defaults.object(forKey: Keys.showFloatingPinBorder) == nil { return true }
            return defaults.bool(forKey: Keys.showFloatingPinBorder)
        }
        set {
            defaults.set(newValue, forKey: Keys.showFloatingPinBorder)
            notifyChange()
        }
    }

    /// Mode Confidentialité : lorsqu'il est actif, aucune capture, traduction ou synthèse n'est enregistrée sur disque
    /// dans la Bibliothèque locale ni copiée automatiquement dans le presse-papiers, et l'écoute du presse-papiers est suspendue.
    public var privacyModeEnabled: Bool {
        get { defaults.bool(forKey: Keys.privacyModeEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.privacyModeEnabled)
            notifyChange()
        }
    }

    public var shouldPersistToLibrary: Bool {
        autoSaveToLibrary && !privacyModeEnabled
    }

    public var clipboardMaxItems: Int {
        get {
            if defaults.object(forKey: Keys.clipboardMaxItems) == nil { return 500 }
            return max(50, min(5_000, defaults.integer(forKey: Keys.clipboardMaxItems)))
        }
        set {
            defaults.set(max(50, min(5_000, newValue)), forKey: Keys.clipboardMaxItems)
            notifyChange()
        }
    }

    public var enableClipboardHistory: Bool {
        get {
            if defaults.object(forKey: Keys.enableClipboardHistory) == nil { return true }
            return defaults.bool(forKey: Keys.enableClipboardHistory)
        }
        set {
            defaults.set(newValue, forKey: Keys.enableClipboardHistory)
            notifyChange()
        }
    }

    public var clipboardRetentionDays: Int {
        get {
            if defaults.object(forKey: Keys.clipboardRetentionDays) == nil { return 30 }
            return max(1, min(365, defaults.integer(forKey: Keys.clipboardRetentionDays)))
        }
        set {
            defaults.set(max(1, min(365, newValue)), forKey: Keys.clipboardRetentionDays)
            notifyChange()
        }
    }

    public var libraryRetentionDays: Int {
        get {
            if defaults.object(forKey: Keys.libraryRetentionDays) == nil { return 0 } // 0 = illimité
            return max(0, min(3650, defaults.integer(forKey: Keys.libraryRetentionDays)))
        }
        set {
            defaults.set(max(0, min(3650, newValue)), forKey: Keys.libraryRetentionDays)
            notifyChange()
        }
    }

    public var defaultOutputFolderURL: URL {
        get {
            if let path = defaults.string(forKey: Keys.defaultOutputFolderPath), !path.isEmpty {
                return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            }
            return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("iDOShot", isDirectory: true)
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
        }
        set {
            defaults.set(newValue.path, forKey: Keys.defaultOutputFolderPath)
            notifyChange()
        }
    }

    public var captureDelaySeconds: Int {
        get {
            if defaults.object(forKey: Keys.captureDelaySeconds) == nil { return 0 }
            return max(0, min(10, defaults.integer(forKey: Keys.captureDelaySeconds)))
        }
        set {
            defaults.set(max(0, min(10, newValue)), forKey: Keys.captureDelaySeconds)
            notifyChange()
        }
    }

    public var recordingFPS: Int {
        get {
            if defaults.object(forKey: Keys.recordingFPS) == nil { return 60 }
            let val = defaults.integer(forKey: Keys.recordingFPS)
            return [24, 30, 60].contains(val) ? val : 60
        }
        set {
            let clamped = [24, 30, 60].contains(newValue) ? newValue : 60
            defaults.set(clamped, forKey: Keys.recordingFPS)
            notifyChange()
        }
    }

    public var gifFPS: Int {
        get {
            if defaults.object(forKey: Keys.gifFPS) == nil { return 12 }
            return max(5, min(24, defaults.integer(forKey: Keys.gifFPS)))
        }
        set {
            defaults.set(max(5, min(24, newValue)), forKey: Keys.gifFPS)
            notifyChange()
        }
    }

    public var didCompleteOnboarding: Bool {
        get { defaults.bool(forKey: Keys.didCompleteOnboarding) }
        set { defaults.set(newValue, forKey: Keys.didCompleteOnboarding) }
    }

    public var autoCheckUpdatesOnLaunch: Bool {
        get {
            if defaults.object(forKey: Keys.autoCheckUpdatesOnLaunch) == nil { return true }
            return defaults.bool(forKey: Keys.autoCheckUpdatesOnLaunch)
        }
        set {
            defaults.set(newValue, forKey: Keys.autoCheckUpdatesOnLaunch)
            notifyChange()
        }
    }

    public var skippedUpdateVersion: String? {
        get { defaults.string(forKey: Keys.skippedUpdateVersion) }
        set {
            if let newValue, !newValue.isEmpty {
                defaults.set(newValue, forKey: Keys.skippedUpdateVersion)
            } else {
                defaults.removeObject(forKey: Keys.skippedUpdateVersion)
            }
            notifyChange()
        }
    }

    public var lastUpdateCheckDate: Date? {
        get {
            let ts = defaults.double(forKey: Keys.lastUpdateCheckTimestamp)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }
        set {
            if let newValue {
                defaults.set(newValue.timeIntervalSince1970, forKey: Keys.lastUpdateCheckTimestamp)
            } else {
                defaults.removeObject(forKey: Keys.lastUpdateCheckTimestamp)
            }
            notifyChange()
        }
    }

    public var gitHubRepositorySlug: String {
        get {
            if let raw = defaults.string(forKey: Keys.gitHubRepositorySlug),
               !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let parsed = UpdateEngine.parseRepositorySlug(raw)
                return "\(parsed.owner)/\(parsed.repo)"
            }
            return UpdateEngine.defaultRepositorySlug
        }
        set {
            let parsed = UpdateEngine.parseRepositorySlug(newValue)
            defaults.set("\(parsed.owner)/\(parsed.repo)", forKey: Keys.gitHubRepositorySlug)
            notifyChange()
        }
    }

    public var excludedClipboardBundleIDs: [String] {
        get {
            if let existing = defaults.stringArray(forKey: Keys.excludedClipboardBundleIDs) {
                return existing
            }
            return [
                "com.apple.keychainaccess",
                "com.apple.Passwords",
                "com.1password.1password",
                "com.agilebits.onepassword7",
                "com.bitwarden.desktop"
            ]
        }
        set {
            let normalized = Array(Set(newValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
            defaults.set(normalized, forKey: Keys.excludedClipboardBundleIDs)
            notifyChange()
        }
    }

    public func allShortcutsSnapshot() -> [ShortcutSlot: ShortcutChord] {
        lock.lock()
        if let existing = cachedShortcuts {
            lock.unlock()
            return existing
        }
        lock.unlock()

        var decoded: [String: ShortcutChord] = [:]
        if let data = defaults.data(forKey: Keys.shortcuts),
           let map = try? JSONDecoder().decode([String: ShortcutChord].self, from: data) {
            decoded = map
        }

        var result: [ShortcutSlot: ShortcutChord] = [:]
        for slot in ShortcutSlot.allCases {
            result[slot] = decoded[slot.rawValue] ?? ShortcutChord.defaultChord(for: slot)
        }

        lock.lock()
        cachedShortcuts = result
        lock.unlock()
        return result
    }

    public func shortcut(for slot: ShortcutSlot) -> ShortcutChord {
        allShortcutsSnapshot()[slot] ?? ShortcutChord.defaultChord(for: slot)
    }

    public func setShortcut(_ chord: ShortcutChord, for slot: ShortcutSlot) {
        var current = allShortcutsSnapshot()
        current[slot] = chord
        persistShortcuts(current)
    }

    public func resetShortcuts() {
        var current: [ShortcutSlot: ShortcutChord] = [:]
        for slot in ShortcutSlot.allCases {
            current[slot] = ShortcutChord.defaultChord(for: slot)
        }
        persistShortcuts(current)
    }

    private func persistShortcuts(_ map: [ShortcutSlot: ShortcutChord]) {
        var raw: [String: ShortcutChord] = [:]
        for (slot, chord) in map {
            raw[slot.rawValue] = chord
        }
        if let data = try? JSONEncoder().encode(raw) {
            defaults.set(data, forKey: Keys.shortcuts)
        }
        lock.lock()
        cachedShortcuts = map
        lock.unlock()
        NotificationCenter.default.post(name: .iDOShotShortcutsDidChange, object: self)
        notifyChange()
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: .iDOShotPreferencesDidChange, object: self)
    }
}
