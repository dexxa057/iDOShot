import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit
import iDOShotCore

public struct DisplaySnapshot {
    public let screen: NSScreen
    public let displayID: CGDirectDisplayID
    public let appKitFrame: CGRect
    public let backingScaleFactor: CGFloat
    public let cgImage: CGImage
}

public final class ScreenCaptureService {
    public static let shared = ScreenCaptureService()

    private init() {}

    public static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map {
            CGDirectDisplayID($0.uint32Value)
        }
    }

    /// Captures crisp full-resolution snapshots of every connected screen alongside visible window geometry.
    @MainActor
    public func captureAllDisplaysAndWindows(includeCursor: Bool = false) async -> (snapshots: [DisplaySnapshot], windows: [DetectedWindowInfo]) {
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 900
        let windows = Self.discoverVisibleWindows(primaryScreenHeight: primaryHeight)

        // Always query SCShareableContent directly; if TCC Screen Recording is not granted for this binary,
        // `shareableContent` will be nil and we return empty so Onboarding prompts the user clearly
        // instead of capturing an empty desktop wallpaper without browser/app windows!
        guard let shareableContent = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return ([], [])
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }

        var results: [DisplaySnapshot] = []
        for screen in screens {
            guard let dID = Self.displayID(for: screen),
                  let scDisplay = shareableContent.displays.first(where: { $0.displayID == dID }) else {
                continue
            }
            let frame = screen.frame
            let scale = screen.backingScaleFactor
            let pixelW = max(1, Int(round(frame.width * scale)))
            let pixelH = max(1, Int(round(frame.height * scale)))

            let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = pixelW
            config.height = pixelH
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.colorSpaceName = CGColorSpace.sRGB
            config.showsCursor = includeCursor
            config.scalesToFit = true
            config.capturesAudio = false

            if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                results.append(DisplaySnapshot(
                    screen: screen,
                    displayID: dID,
                    appKitFrame: frame,
                    backingScaleFactor: scale,
                    cgImage: cgImage
                ))
            }
        }

        return (results, windows)
    }

    /// Captures a specific region on a given screen in real-time (used for scrolling capture & video/GIF recording),
    /// automatically excluding iDOShot's own HUD/border windows!
    public func captureLiveRegion(
        on screen: NSScreen,
        localAppKitRect: CGRect,
        showsCursor: Bool = false
    ) async -> CGImage? {
        guard let dID = Self.displayID(for: screen) else { return nil }
        let scale = screen.backingScaleFactor
        let fullW = max(1, Int(round(screen.frame.width * scale)))
        let fullH = max(1, Int(round(screen.frame.height * scale)))

        var fullImage: CGImage?
        if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
           let scDisplay = content.displays.first(where: { $0.displayID == dID }) {
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownApps = content.applications.filter { $0.processID == ownPID }
            let filter = SCContentFilter(display: scDisplay, excludingApplications: ownApps, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = fullW
            config.height = fullH
            config.showsCursor = showsCursor
            config.capturesAudio = false
            fullImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }

        if fullImage == nil {
            fullImage = CGDisplayCreateImage(dID)
        }

        guard let fullImage else { return nil }
        return ScreenGeometry.cropCGImage(fullImage, viewSelection: localAppKitRect, viewSize: screen.frame.size)
    }

    public static func discoverVisibleWindows(primaryScreenHeight: CGFloat) -> [DetectedWindowInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var list: [DetectedWindowInfo] = []
        for dict in infoList {
            guard let pid = dict[kCGWindowOwnerPID as String] as? Int32,
                  pid != ownPID,
                  let winID = dict[kCGWindowNumber as String] as? UInt32,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: CGFloat],
                  let qx = boundsDict["X"],
                  let qy = boundsDict["Y"],
                  let qw = boundsDict["Width"],
                  let qh = boundsDict["Height"] else {
                continue
            }
            let layer = (dict[kCGWindowLayer as String] as? Int) ?? 0
            let alpha = (dict[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard layer == 0, alpha > 0.05, qw >= 36, qh >= 36 else { continue }

            let ownerName = (dict[kCGWindowOwnerName as String] as? String) ?? "Application"
            let title = (dict[kCGWindowName as String] as? String) ?? ""
            let quartzRect = CGRect(x: qx, y: qy, width: qw, height: qh)
            let appKitRect = ScreenGeometry.quartzToAppKit(quartzRect, primaryScreenHeight: primaryScreenHeight)

            list.append(DetectedWindowInfo(
                windowID: winID,
                ownerPID: pid,
                ownerName: ownerName,
                windowTitle: title,
                quartzFrame: quartzRect,
                appKitFrame: appKitRect,
                layer: layer
            ))
        }
        return list
    }
}
