import Foundation
import AppKit
import iDOShotCore

public final class ClipboardMonitor {
    public static let shared = ClipboardMonitor()

    private var timer: Timer?
    private var lastChangeCount: Int
    private var suppressedChangeCount: Int?

    private init() {
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    public func start() {
        stop()
        lastChangeCount = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            self?.pollPasteboard()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func markInternalWrite() {
        suppressedChangeCount = NSPasteboard.general.changeCount
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func pollPasteboard() {
        guard PreferencesStore.shared.enableClipboardHistory,
              !PreferencesStore.shared.privacyModeEnabled else { return }
        LibraryStore.shared.maxClipboardItems = PreferencesStore.shared.clipboardMaxItems
        let pb = NSPasteboard.general
        let current = pb.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current
        if suppressedChangeCount == current { return }

        let typeStrings = (pb.types ?? []).map(\.rawValue)
        let frontApp = NSWorkspace.shared.frontmostApplication
        let excluded = PreferencesStore.shared.excludedClipboardBundleIDs

        if LibraryStore.shouldIgnorePasteboard(
            types: typeStrings,
            frontmostBundleID: frontApp?.bundleIdentifier,
            excludedBundleIDs: excluded
        ) {
            return
        }

        if let str = pb.string(forType: .string), !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LibraryStore.shared.recordClipboardText(
                str,
                sourceAppName: frontApp?.localizedName,
                sourceBundleID: frontApp?.bundleIdentifier
            )
            return
        }

        if let img = NSImage(pasteboard: pb),
           let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            LibraryStore.shared.recordClipboardImage(
                cg,
                sourceAppName: frontApp?.localizedName,
                sourceBundleID: frontApp?.bundleIdentifier
            )
        }
    }
}
