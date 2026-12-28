import SwiftUI
import AppKit
import iDOShotCore

public struct SmartEntitiesStripView: View {
    public let entities: [DetectedSmartEntity]

    public init(entities: [DetectedSmartEntity]) {
        self.entities = entities
    }

    public var body: some View {
        if !entities.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.rays")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.cyan)
                    Text("Détection intelligente (\(entities.count))")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(entities) { entity in
                            entityPill(entity)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func entityPill(_ entity: DetectedSmartEntity) -> some View {
        HStack(spacing: 7) {
            if entity.kind == .hexColor, let col = parseHexColor(entity.actionablePayload) {
                Circle()
                    .fill(col)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
            } else {
                Image(systemName: entity.kind.sfSymbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.cyan)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(entity.kind.localizedName)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(entity.displayValue)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }

            Button(entity.kind.primaryActionTitle) {
                performAction(for: entity)
            }
            .controlSize(.mini)
            .buttonStyle(.borderedProminent)

            Button {
                ClipboardMonitor.shared.markInternalWrite()
                ToastHUDController.copyTextToPasteboard(entity.displayValue)
                ToastHUDController.shared.show(title: "Copié", subtitle: entity.displayValue)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.plain)
            .help("Copier « \(entity.displayValue) »")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    private func performAction(for entity: DetectedSmartEntity) {
        switch entity.kind {
        case .url, .email, .phone:
            if let url = URL(string: entity.actionablePayload) {
                NSWorkspace.shared.open(url)
            }
        case .address:
            let encoded = entity.actionablePayload.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "maps://?q=\(encoded)") {
                NSWorkspace.shared.open(url)
            }
        case .date:
            if let calURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                NSWorkspace.shared.open(calURL)
            }
            ClipboardMonitor.shared.markInternalWrite()
            ToastHUDController.copyTextToPasteboard(entity.displayValue)
            ToastHUDController.shared.show(title: "Date copiée & Calendrier ouvert", subtitle: entity.displayValue)
        case .amount, .hexColor:
            ClipboardMonitor.shared.markInternalWrite()
            ToastHUDController.copyTextToPasteboard(entity.actionablePayload)
            ToastHUDController.shared.show(title: "Valeur copiée : \(entity.actionablePayload)")
        }
    }

    private func parseHexColor(_ hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}
