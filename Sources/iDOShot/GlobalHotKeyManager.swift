import Foundation
import AppKit
import Carbon
import iDOShotCore

public final class GlobalHotKeyManager {
    public static let shared = GlobalHotKeyManager()

    public var onTriggerSlot: ((ShortcutSlot) -> Void)?
    public private(set) var activeSlots: Set<ShortcutSlot> = []

    public var isSuspended: Bool = false {
        didSet {
            if isSuspended {
                unregisterAll()
            } else {
                reloadShortcuts()
            }
        }
    }

    private var eventHandlerRef: EventHandlerRef?
    private var registeredRefs: [ShortcutSlot: EventHotKeyRef] = [:]
    private let signature: OSType = 0x69444F53 // 'iDOS'

    private init() {
        installCarbonHandler()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleShortcutsChanged),
            name: .iDOShotShortcutsDidChange,
            object: nil
        )
    }

    public func start() {
        reloadShortcuts()
    }

    public func isSlotRegistered(_ slot: ShortcutSlot) -> Bool {
        activeSlots.contains(slot)
    }

    public func reloadShortcuts() {
        unregisterAll()
        guard !isSuspended else { return }

        let target = GetEventDispatcherTarget()
        let snapshot = PreferencesStore.shared.allShortcutsSnapshot()
        for slot in ShortcutSlot.allCases {
            guard let chord = snapshot[slot], chord.isEnabled, chord.hasRequiredModifier else {
                continue
            }
            let hotKeyID = EventHotKeyID(signature: signature, id: slot.hotKeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(chord.keyCode),
                chord.carbonModifiers,
                hotKeyID,
                target,
                0,
                &ref
            )
            if status == noErr, let ref {
                registeredRefs[slot] = ref
                activeSlots.insert(slot)
            }
        }
    }

    private func unregisterAll() {
        for (_, ref) in registeredRefs {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        activeSlots.removeAll()
    }

    @objc private func handleShortcutsChanged() {
        reloadShortcuts()
    }

    private func installCarbonHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr, hkID.signature == manager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                if let slot = ShortcutSlot.allCases.first(where: { $0.hotKeyID == hkID.id }) {
                    DispatchQueue.main.async {
                        manager.onTriggerSlot?(slot)
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }
}
