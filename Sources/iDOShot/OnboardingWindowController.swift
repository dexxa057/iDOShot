import AppKit
import SwiftUI
import iDOShotCore

public final class OnboardingWindowController: NSWindowController {
    public static let shared = OnboardingWindowController()

    private init() {
        let rect = NSRect(x: 0, y: 0, width: 640, height: 475)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Bienvenue dans iDOShot"
        window.titlebarAppearsTransparent = true
        window.center()
        window.isReleasedWhenClosed = false

        super.init(window: window)
        let hosting = NSHostingView(rootView: OnboardingView(onContinue: { [weak self] in
            PreferencesStore.shared.didCompleteOnboarding = true
            self?.close()
            MainHubWindowController.shared.present()
        }))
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

private struct OnboardingView: View {
    let onContinue: () -> Void
    @State private var hasPermission = PermissionsManager.shared.hasScreenRecordingPermission

    var body: some View {
        VStack(spacing: 18) {
            Spacer().frame(height: 12)

            Image(systemName: "camera.aperture")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))

            VStack(spacing: 6) {
                Text("Bienvenue dans iDOShot")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text("100 % GRATUIT • ZÉRO CLOUD • LICENCE MIT")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.green)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: hasPermission ? "checkmark.circle.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 24))
                        .foregroundStyle(hasPermission ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enregistrement de l'écran (100 % local)")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Permet de capturer vos fenêtres, extraire le texte OCR et enregistrer vos vidéos/GIF sur ce Mac.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !hasPermission {
                        Button("Autoriser") {
                            _ = PermissionsManager.shared.requestScreenRecordingPermission()
                            PermissionsManager.shared.openScreenRecordingSettings()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                hasPermission = PermissionsManager.shared.hasScreenRecordingPermission
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Raccourcis globaux prêts à l'emploi (AZERTY & QWERTY) :")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("• ⌃⇧S : Capturer & annoter  • ⌃⇧C : Capture rapide   • ⌃⇧O : Extraire texte")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("• ⌃⇧T : Traduire sur image  • ⌃⇧A : Points clés IA   • ⌃⇧F : Plein écran")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("• ⌃⇧E : Épingler à l'écran  • ⌃⇧P : Pipette couleur  • ⌃⇧R : Mesure pixels")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("• ⌃⇧L : Capture défilante   • ⌃⇧G : Vidéo MP4 / GIF  • ⌃⇧V : Presse-papiers")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack {
                if !hasPermission {
                    Button("Relancer iDOShot") {
                        PermissionsManager.shared.relaunchApplication()
                    }
                }
                Spacer()
                Button(action: onContinue) {
                    Text("Ouvrir iDOShot Studio")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 640, height: 475)
    }
}
