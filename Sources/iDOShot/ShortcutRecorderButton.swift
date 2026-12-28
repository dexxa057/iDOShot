import SwiftUI
import AppKit
import Carbon
import iDOShotCore

public struct ShortcutRecorderButton: View {
    public let slot: ShortcutSlot
    @Binding public var chord: ShortcutChord
    public let isConflicting: Bool
    public let onChanged: (ShortcutChord) -> Void

    @State private var isRecording = false
    @State private var keyMonitor: Any?

    public init(
        slot: ShortcutSlot,
        chord: Binding<ShortcutChord>,
        isConflicting: Bool = false,
        onChanged: @escaping (ShortcutChord) -> Void
    ) {
        self.slot = slot
        self._chord = chord
        self.isConflicting = isConflicting
        self.onChanged = onChanged
    }

    public var body: some View {
        HStack(spacing: 8) {
            Button {
                toggleRecording()
            } label: {
                HStack(spacing: 6) {
                    if isRecording {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                        Text("Appuyez sur un raccourci…")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    } else {
                        Text(chord.displayString)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(chord.isEnabled ? Color.primary : Color.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minWidth: 126)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isConflicting ? Color.orange : (isRecording ? Color.accentColor : Color.primary.opacity(0.14)),
                            lineWidth: isRecording || isConflicting ? 1.5 : 1
                        )
                )
            }
            .buttonStyle(.plain)

            Button {
                var toggled = chord
                toggled.isEnabled.toggle()
                chord = toggled
                onChanged(toggled)
            } label: {
                Image(systemName: chord.isEnabled ? "power.circle.fill" : "power.circle")
                    .font(.system(size: 15))
                    .foregroundStyle(chord.isEnabled ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(chord.isEnabled ? "Désactiver ce raccourci" : "Activer ce raccourci")
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        GlobalHotKeyManager.shared.isSuspended = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            handleRecordedEvent(event)
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if isRecording {
            isRecording = false
            GlobalHotKeyManager.shared.isSuspended = false
        }
    }

    private func handleRecordedEvent(_ event: NSEvent) {
        let code = event.keyCode
        if code == UInt16(kVK_Escape) {
            stopRecording()
            return
        }
        if code == UInt16(kVK_Delete) && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            var disabled = chord
            disabled.isEnabled = false
            chord = disabled
            onChanged(disabled)
            stopRecording()
            return
        }

        let mods = ShortcutChord.carbonModifiers(from: event.modifierFlags)
        let candidate = ShortcutChord(keyCode: code, carbonModifiers: mods, isEnabled: true)
        guard candidate.hasRequiredModifier else {
            NSSound.beep()
            return
        }
        chord = candidate
        onChanged(candidate)
        stopRecording()
    }
}
