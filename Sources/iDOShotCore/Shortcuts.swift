import Foundation
import AppKit
import Carbon

public enum ShortcutSlot: String, CaseIterable, Codable, Hashable, Sendable {
    case captureAndEdit = "capture_and_edit"
    case quickCopy = "quick_copy"
    case quickOCR = "quick_ocr"
    case translateCapture = "translate_capture"
    case extractKeyPoints = "extract_key_points"
    case fullScreen = "full_screen"
    case pinToScreen = "pin_to_screen"
    case colorPicker = "color_picker"
    case pixelRuler = "pixel_ruler"
    case scrollCapture = "scroll_capture"
    case recordScreen = "record_screen"
    case openHub = "open_hub"
    case openClipboard = "open_clipboard"

    public var localizedTitle: String {
        switch self {
        case .captureAndEdit: return "Capturer et annoter"
        case .quickCopy: return "Capture rapide"
        case .quickOCR: return "Extraire le texte"
        case .translateCapture: return "Traduire une capture"
        case .extractKeyPoints: return "Dégager les points clés"
        case .fullScreen: return "Plein écran"
        case .pinToScreen: return "Épingler à l’écran"
        case .colorPicker: return "Pipette"
        case .pixelRuler: return "Mesure multi-segments"
        case .scrollCapture: return "Capture défilante"
        case .recordScreen: return "Enregistrement vidéo"
        case .openHub: return "Bibliothèque"
        case .openClipboard: return "Historique du presse-papiers"
        }
    }

    public var localizedSubtitle: String {
        switch self {
        case .captureAndEdit: return "Sélection de zone ou fenêtre avec barre d'édition directe autour du cadre"
        case .quickCopy: return "Copie immédiate de la zone sélectionnée dans le presse-papiers"
        case .quickOCR: return "Reconnaissance de texte Apple Vision, tableaux Numbers et codes QR"
        case .translateCapture: return "Traduction native hors-ligne avec superposition directe sur l'image"
        case .extractKeyPoints: return "Synthèse courte, points clés et actions à effectuer via IA locale"
        case .fullScreen: return "Capture instantanée de l'écran actif complet"
        case .pinToScreen: return "Épingle la capture en vignette flottante avec zoom et opacité"
        case .colorPicker: return "Loupe pixel Retina avec copie HEX, RGB, HSL ou SwiftUI"
        case .pixelRuler: return "Mesure simple et multi-segments en pixels et points"
        case .scrollCapture: return "Assemble automatiquement une longue page pendant le défilement"
        case .recordScreen: return "Démarre ou arrête un enregistrement vidéo MP4 60 fps"
        case .openHub: return "Ouvre directement la Bibliothèque locale de captures indexées OCR"
        case .openClipboard: return "Ouvre directement l'Historique local du presse-papiers"
        }
    }

    public var hotKeyID: UInt32 {
        switch self {
        case .captureAndEdit: return 101
        case .quickCopy: return 102
        case .pinToScreen: return 103
        case .quickOCR: return 104
        case .colorPicker: return 105
        case .pixelRuler: return 106
        case .scrollCapture: return 107
        case .recordScreen: return 108
        case .openHub: return 109
        case .translateCapture: return 110
        case .extractKeyPoints: return 111
        case .fullScreen: return 112
        case .openClipboard: return 113
        }
    }
}

public struct ShortcutChord: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var carbonModifiers: UInt32
    public var isEnabled: Bool

    public init(keyCode: UInt16, carbonModifiers: UInt32, isEnabled: Bool = true) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.isEnabled = isEnabled
    }

    public static func defaultChord(for slot: ShortcutSlot) -> ShortcutChord {
        let mods = UInt32(controlKey | shiftKey)
        switch slot {
        case .captureAndEdit:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "S", fallback: UInt16(kVK_ANSI_S)), carbonModifiers: mods) // ⌃⇧S
        case .quickCopy:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "C", fallback: UInt16(kVK_ANSI_C)), carbonModifiers: mods) // ⌃⇧C
        case .quickOCR:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "O", fallback: UInt16(kVK_ANSI_O)), carbonModifiers: mods) // ⌃⇧O
        case .translateCapture:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "T", fallback: UInt16(kVK_ANSI_T)), carbonModifiers: mods) // ⌃⇧T
        case .extractKeyPoints:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "A", fallback: UInt16(kVK_ANSI_A)), carbonModifiers: mods) // ⌃⇧A (AZERTY & QWERTY aware!)
        case .fullScreen:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "F", fallback: UInt16(kVK_ANSI_F)), carbonModifiers: mods) // ⌃⇧F
        case .pinToScreen:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "E", fallback: UInt16(kVK_ANSI_E)), carbonModifiers: mods) // ⌃⇧E
        case .colorPicker:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "P", fallback: UInt16(kVK_ANSI_P)), carbonModifiers: mods) // ⌃⇧P
        case .pixelRuler:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "R", fallback: UInt16(kVK_ANSI_R)), carbonModifiers: mods) // ⌃⇧R
        case .scrollCapture:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "L", fallback: UInt16(kVK_ANSI_L)), carbonModifiers: mods) // ⌃⇧L
        case .recordScreen:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "G", fallback: UInt16(kVK_ANSI_G)), carbonModifiers: mods) // ⌃⇧G
        case .openHub:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "D", fallback: UInt16(kVK_ANSI_D)), carbonModifiers: mods) // ⌃⇧D
        case .openClipboard:
            return ShortcutChord(keyCode: physicalKeyCode(forLetter: "V", fallback: UInt16(kVK_ANSI_V)), carbonModifiers: mods) // ⌃⇧V
        }
    }

    /// Resolves the physical virtual keycode that prints `letter` on the active keyboard layout (e.g. AZERTY `A` = keyCode 12 vs QWERTY `A` = keyCode 0).
    public static func physicalKeyCode(forLetter letter: String, fallback: UInt16) -> UInt16 {
        let target = letter.uppercased()
        for code: UInt16 in 0...50 {
            if let translated = translateKeyWithCurrentLayout(keyCode: code),
               translated.uppercased() == target {
                return code
            }
        }
        return fallback
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    public var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { flags.insert(.control) }
        if (carbonModifiers & UInt32(optionKey)) != 0 { flags.insert(.option) }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { flags.insert(.shift) }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { flags.insert(.command) }
        return flags
    }

    public var hasRequiredModifier: Bool {
        let mask = UInt32(controlKey | optionKey | cmdKey)
        if (carbonModifiers & mask) != 0 { return true }
        return Self.functionKeyNames[keyCode] != nil
    }

    public var displayString: String {
        guard isEnabled else { return "Désactivé" }
        var pieces = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { pieces += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { pieces += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { pieces += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { pieces += "⌘" }
        pieces += Self.keyLabel(for: keyCode)
        return pieces
    }

    public var menuKeyEquivalent: String {
        Self.keyLabel(for: keyCode).lowercased()
    }

    public static func findConflicts(in map: [ShortcutSlot: ShortcutChord]) -> Set<ShortcutSlot> {
        var seen: [String: [ShortcutSlot]] = [:]
        for (slot, chord) in map where chord.isEnabled {
            let sig = "\(chord.keyCode)-\(chord.carbonModifiers)"
            seen[sig, default: []].append(slot)
        }
        var conflicts = Set<ShortcutSlot>()
        for slots in seen.values where slots.count > 1 {
            conflicts.formUnion(slots)
        }
        return conflicts
    }

    public static func keyLabel(for keyCode: UInt16) -> String {
        if let special = specialKeyNames[keyCode] { return special }
        if let fn = functionKeyNames[keyCode] { return fn }

        if let translated = translateKeyWithCurrentLayout(keyCode: keyCode), !translated.isEmpty {
            return translated.uppercased()
        }
        return fallbackKeyNames[keyCode] ?? "K\(keyCode)"
    }

    private static func translateKeyWithCurrentLayout(keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = unsafeBitCast(rawPtr, to: CFData.self)
        guard let bytePtr = CFDataGetBytePtr(data) else { return nil }
        let layoutPtr = UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)

        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var actualLength: Int = 0

        let status = UCKeyTranslate(
            layoutPtr,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &actualLength,
            &chars
        )
        guard status == noErr, actualLength > 0 else { return nil }
        let str = String(utf16CodeUnits: chars, count: actualLength).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }

    private static let specialKeyNames: [UInt16: String] = [
        UInt16(kVK_Space): "Espace",
        UInt16(kVK_Return): "↩",
        UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Delete): "⌫",
        UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓"
    ]

    private static let functionKeyNames: [UInt16: String] = [
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3", UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6", UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9", UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13", UInt16(kVK_F14): "F14", UInt16(kVK_F15): "F15", UInt16(kVK_F16): "F16",
        UInt16(kVK_F17): "F17", UInt16(kVK_F18): "F18", UInt16(kVK_F19): "F19", UInt16(kVK_F20): "F20"
    ]

    private static let fallbackKeyNames: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_C): "C", UInt16(kVK_ANSI_D): "D",
        UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_F): "F", UInt16(kVK_ANSI_G): "G", UInt16(kVK_ANSI_H): "H",
        UInt16(kVK_ANSI_I): "I", UInt16(kVK_ANSI_J): "J", UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_O): "O", UInt16(kVK_ANSI_P): "P",
        UInt16(kVK_ANSI_Q): "Q", UInt16(kVK_ANSI_R): "R", UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_T): "T",
        UInt16(kVK_ANSI_U): "U", UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_ANSI_0): "0", UInt16(kVK_ANSI_1): "1", UInt16(kVK_ANSI_2): "2", UInt16(kVK_ANSI_3): "3",
        UInt16(kVK_ANSI_4): "4", UInt16(kVK_ANSI_5): "5", UInt16(kVK_ANSI_6): "6", UInt16(kVK_ANSI_7): "7",
        UInt16(kVK_ANSI_8): "8", UInt16(kVK_ANSI_9): "9"
    ]
}
