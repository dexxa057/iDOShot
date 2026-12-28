import Foundation
import CoreGraphics
import UniformTypeIdentifiers

public enum CaptureIntent: String, CaseIterable, Codable, Sendable {
    case captureAndEdit
    case quickCopy
    case fullScreen
    case pinToScreen
    case quickOCR
    case translateCapture
    case extractKeyPoints
    case colorPicker
    case pixelRuler
    case scrollCapture
    case recordVideo
    case recordGIF

    public var localizedTitle: String {
        switch self {
        case .captureAndEdit: return "Capturer et annoter"
        case .quickCopy: return "Capture rapide"
        case .fullScreen: return "Plein écran"
        case .pinToScreen: return "Épingler à l’écran"
        case .quickOCR: return "Extraire le texte"
        case .translateCapture: return "Traduire une capture"
        case .extractKeyPoints: return "Dégager les points clés"
        case .colorPicker: return "Pipette"
        case .pixelRuler: return "Mesure multi-segments"
        case .scrollCapture: return "Capture défilante"
        case .recordVideo: return "Enregistrement vidéo"
        case .recordGIF: return "Enregistrement GIF"
        }
    }

    public var localizedHint: String {
        switch self {
        case .captureAndEdit:
            return "Glissez pour tracer une zone ou cliquez sur une fenêtre • Échap pour annuler"
        case .quickCopy:
            return "Glissez une zone ou cliquez sur une fenêtre pour copier instantanément"
        case .fullScreen:
            return "Capture immédiate de l'écran actif"
        case .pinToScreen:
            return "Sélectionnez la zone à épingler au premier plan"
        case .quickOCR:
            return "Sélectionnez la zone contenant le texte ou code QR à extraire"
        case .translateCapture:
            return "Sélectionnez la zone à traduire en direct avec superposition sur l'image"
        case .extractKeyPoints:
            return "Sélectionnez un article, e-mail ou document pour en dégager synthèse, points clés et actions"
        case .colorPicker:
            return "Cliquez pour copier HEX • ⌥Clic RGB • ⇧Clic SwiftUI • Échap pour quitter"
        case .pixelRuler:
            return "Cliquez pour poser des points • ⇧ Verrouiller l'axe • Entrée Terminer • ⌫ Annuler point"
        case .scrollCapture:
            return "Tracez la zone défilante (sans barre latérale fixe), puis faites défiler"
        case .recordVideo:
            return "Sélectionnez la zone à enregistrer en MP4 60 fps"
        case .recordGIF:
            return "Sélectionnez la zone à enregistrer en GIF animé"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .captureAndEdit: return "viewfinder"
        case .quickCopy: return "rectangle.dashed"
        case .fullScreen: return "display"
        case .pinToScreen: return "pin"
        case .quickOCR: return "text.viewfinder"
        case .translateCapture: return "character.bubble"
        case .extractKeyPoints: return "sparkles"
        case .colorPicker: return "eyedropper"
        case .pixelRuler: return "ruler"
        case .scrollCapture: return "arrow.up.and.down.text.horizontal"
        case .recordVideo: return "video"
        case .recordGIF: return "film.stack"
        }
    }
}

public enum ExportImageFormat: String, CaseIterable, Codable, Sendable {
    case png
    case jpeg
    case heic

    public var localizedName: String {
        switch self {
        case .png: return "PNG (Sans perte)"
        case .jpeg: return "JPEG (Compact)"
        case .heic: return "HEIC (Haute efficacité)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .heic: return "heic"
        }
    }

    public var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        }
    }
}

public enum AppearanceTheme: String, CaseIterable, Codable, Sendable {
    case system
    case light
    case dark

    public var localizedName: String {
        switch self {
        case .system: return "Système"
        case .light: return "Clair"
        case .dark: return "Sombre"
        }
    }
}

public enum SurfaceMaterial: String, CaseIterable, Codable, Sendable {
    case frostedGlass
    case midnightObsidian
    case crystalLight

    public var localizedName: String {
        switch self {
        case .frostedGlass: return "Verre givré"
        case .midnightObsidian: return "Obsidienne"
        case .crystalLight: return "Cristal clair"
        }
    }
}

public enum StudioBackdropStyle: String, CaseIterable, Codable, Sendable {
    case none
    case auroraOcean
    case sunsetCoral
    case midnightSlate
    case emeraldMist
    case cleanPaper

    public var localizedName: String {
        switch self {
        case .none: return "Aucun (Brut 1:1)"
        case .auroraOcean: return "Océan Boréal"
        case .sunsetCoral: return "Corail Crépuscule"
        case .midnightSlate: return "Ardoise Nuit"
        case .emeraldMist: return "Brume Émeraude"
        case .cleanPaper: return "Ivoire Studio"
        }
    }

    public var gradientRGBStops: [(CGFloat, CGFloat, CGFloat)] {
        switch self {
        case .none:
            return [(0, 0, 0), (0, 0, 0)]
        case .auroraOcean:
            return [(0.09, 0.22, 0.68), (0.07, 0.72, 0.92)]
        case .sunsetCoral:
            return [(0.95, 0.31, 0.43), (0.99, 0.68, 0.25)]
        case .midnightSlate:
            return [(0.09, 0.11, 0.17), (0.20, 0.25, 0.36)]
        case .emeraldMist:
            return [(0.05, 0.49, 0.44), (0.24, 0.84, 0.62)]
        case .cleanPaper:
            return [(0.95, 0.96, 0.98), (0.87, 0.89, 0.94)]
        }
    }
}

public struct DetectedWindowInfo: Identifiable, Equatable, Sendable {
    public let windowID: UInt32
    public let ownerPID: Int32
    public let ownerName: String
    public let windowTitle: String
    public let quartzFrame: CGRect
    public let appKitFrame: CGRect
    public let layer: Int

    public var id: UInt32 { windowID }

    public init(
        windowID: UInt32,
        ownerPID: Int32,
        ownerName: String,
        windowTitle: String,
        quartzFrame: CGRect,
        appKitFrame: CGRect,
        layer: Int = 0
    ) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.windowTitle = windowTitle
        self.quartzFrame = quartzFrame
        self.appKitFrame = appKitFrame
        self.layer = layer
    }

    public var displayLabel: String {
        let trimmed = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == ownerName {
            return ownerName
        }
        return "\(ownerName) — \(trimmed)"
    }
}

public enum SelectionHandle: CaseIterable, Equatable, Sendable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

public enum ScreenGeometry {
    /// Converts a Quartz global rectangle (origin at top-left of primary screen, Y downwards)
    /// into AppKit global screen coordinates (origin at bottom-left of primary screen, Y upwards).
    public static func quartzToAppKit(_ quartzRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let appKitY = primaryScreenHeight - quartzRect.origin.y - quartzRect.size.height
        return CGRect(
            x: quartzRect.origin.x,
            y: appKitY,
            width: quartzRect.size.width,
            height: quartzRect.size.height
        )
    }

    /// Converts an AppKit global rectangle into Quartz global coordinates.
    public static func appKitToQuartz(_ appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let quartzY = primaryScreenHeight - appKitRect.origin.y - appKitRect.size.height
        return CGRect(
            x: appKitRect.origin.x,
            y: quartzY,
            width: appKitRect.size.width,
            height: appKitRect.size.height
        )
    }

    /// Converts a local AppKit view selection rectangle (bottom-left origin inside `screenBounds.size`)
    /// into top-left pixel coordinates inside a captured `CGImage` of dimensions `(imageWidth, imageHeight)`.
    public static func viewRectToImagePixelRect(
        viewRect: CGRect,
        viewSize: CGSize,
        imageWidth: Int,
        imageHeight: Int
    ) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0, imageWidth > 0, imageHeight > 0 else {
            return .zero
        }
        let std = viewRect.standardized
        let scaleX = CGFloat(imageWidth) / viewSize.width
        let scaleY = CGFloat(imageHeight) / viewSize.height

        let pxX = std.minX * scaleX
        let pxY = (viewSize.height - std.maxY) * scaleY
        let pxW = std.width * scaleX
        let pxH = std.height * scaleY

        let bounds = CGRect(x: 0, y: 0, width: CGFloat(imageWidth), height: CGFloat(imageHeight))
        let raw = CGRect(
            x: floor(pxX),
            y: floor(pxY),
            width: max(1, round(pxW)),
            height: max(1, round(pxH))
        )
        return raw.intersection(bounds)
    }

    /// Crops a `CGImage` using a local AppKit view selection rectangle.
    public static func cropCGImage(
        _ image: CGImage,
        viewSelection: CGRect,
        viewSize: CGSize
    ) -> CGImage? {
        let pixelRect = viewRectToImagePixelRect(
            viewRect: viewSelection,
            viewSize: viewSize,
            imageWidth: image.width,
            imageHeight: image.height
        )
        guard !pixelRect.isNull, pixelRect.width >= 1, pixelRect.height >= 1 else {
            return nil
        }
        return image.cropping(to: pixelRect)
    }

    /// Normalizes rectangle between two drag points, optionally constraining to a square/aspect ratio.
    public static func normalizedSelection(
        from start: CGPoint,
        to current: CGPoint,
        constrainSquare: Bool = false,
        clampedTo bounds: CGRect? = nil
    ) -> CGRect {
        var dx = current.x - start.x
        var dy = current.y - start.y

        if constrainSquare {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }

        var rect = CGRect(
            x: min(start.x, start.x + dx),
            y: min(start.y, start.y + dy),
            width: abs(dx),
            height: abs(dy)
        )
        if let bounds {
            rect = rect.intersection(bounds)
            if rect.isNull { return .zero }
        }
        return rect
    }

    /// Applies resizing to an existing AppKit selection rectangle via one of its 8 handles.
    public static func resizeRect(
        _ initial: CGRect,
        handle: SelectionHandle,
        delta: CGSize,
        minSize: CGFloat = 8,
        clampedTo bounds: CGRect? = nil
    ) -> CGRect {
        var minX = initial.minX
        var maxX = initial.maxX
        var minY = initial.minY
        var maxY = initial.maxY

        switch handle {
        case .topLeft:
            minX += delta.width
            maxY += delta.height
        case .top:
            maxY += delta.height
        case .topRight:
            maxX += delta.width
            maxY += delta.height
        case .right:
            maxX += delta.width
        case .bottomRight:
            maxX += delta.width
            minY += delta.height
        case .bottom:
            minY += delta.height
        case .bottomLeft:
            minX += delta.width
            minY += delta.height
        case .left:
            minX += delta.width
        }

        var result = CGRect(
            x: min(minX, maxX),
            y: min(minY, maxY),
            width: max(minSize, abs(maxX - minX)),
            height: max(minSize, abs(maxY - minY))
        )

        if let bounds {
            result.origin.x = max(bounds.minX, min(result.origin.x, bounds.maxX - result.width))
            result.origin.y = max(bounds.minY, min(result.origin.y, bounds.maxY - result.height))
            result.size.width = min(result.width, bounds.width)
            result.size.height = min(result.height, bounds.height)
        }
        return result
    }

    /// Hit-tests topmost window under an AppKit screen point from an ordered front-to-back window list.
    public static func hitTestWindow(
        at appKitGlobalPoint: CGPoint,
        windows: [DetectedWindowInfo]
    ) -> DetectedWindowInfo? {
        for win in windows where win.layer == 0 {
            if win.appKitFrame.width >= 24,
               win.appKitFrame.height >= 24,
               win.appKitFrame.contains(appKitGlobalPoint) {
                return win
            }
        }
        return nil
    }
}
