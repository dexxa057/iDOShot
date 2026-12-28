import Foundation
import AppKit
import CoreGraphics
import CoreImage

public enum AnnotationTool: String, CaseIterable, Codable, Sendable {
    case select
    case arrow
    case curvedArrow
    case rectangle
    case ellipse
    case line
    case freehand
    case highlighter
    case text
    case counter
    case blur
    case pixelate

    public var localizedName: String {
        switch self {
        case .select: return "Sélectionner"
        case .arrow: return "Flèche"
        case .curvedArrow: return "Flèche courbe"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Cercle / Ellipse"
        case .line: return "Ligne"
        case .freehand: return "Crayon"
        case .highlighter: return "Surligneur"
        case .text: return "Texte / Bulle"
        case .counter: return "Numéros 1•2•3"
        case .blur: return "Flou lisse"
        case .pixelate: return "Pixeliser"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .curvedArrow: return "arrow.turn.right.up"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .freehand: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .counter: return "1.circle.fill"
        case .blur: return "drop.halffull"
        case .pixelate: return "squareshape.split.3x3"
        }
    }
}

public struct AnnotationColor: Codable, Equatable, Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1.0) {
        self.red = max(0, min(1, red))
        self.green = max(0, min(1, green))
        self.blue = max(0, min(1, blue))
        self.alpha = max(0, min(1, alpha))
    }

    public init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }

    public var cgColor: CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public var hexString: String {
        String(
            format: "#%02X%02X%02X",
            Int(round(red * 255)),
            Int(round(green * 255)),
            Int(round(blue * 255))
        )
    }

    public static let crimson = AnnotationColor(hex: 0xFF3B30)
    public static let orange = AnnotationColor(hex: 0xFF9500)
    public static let amber = AnnotationColor(hex: 0xFFCC00)
    public static let emerald = AnnotationColor(hex: 0x34C759)
    public static let cyan = AnnotationColor(hex: 0x32ADE6)
    public static let royalBlue = AnnotationColor(hex: 0x0A84FF)
    public static let purple = AnnotationColor(hex: 0xAF52DE)
    public static let white = AnnotationColor(hex: 0xFFFFFF)
    public static let obsidian = AnnotationColor(hex: 0x1C1C1E)

    public static let palette: [AnnotationColor] = [
        .crimson, .orange, .amber, .emerald, .cyan, .royalBlue, .purple, .white, .obsidian
    ]
}

/// Stored in top-left image pixel coordinates (`0...baseImage.width`, `0...baseImage.height`).
public struct AnnotationItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var tool: AnnotationTool
    public var startPoint: CGPoint
    public var endPoint: CGPoint
    public var controlPoint: CGPoint?
    public var points: [CGPoint]
    public var text: String
    public var fontSize: CGFloat
    public var isBubbleText: Bool
    public var counterValue: Int
    public var color: AnnotationColor
    public var strokeWidth: CGFloat
    public var isFilled: Bool
    public var isDashed: Bool
    public var doubleHeadedArrow: Bool
    public var filterIntensity: CGFloat

    public init(
        id: UUID = UUID(),
        tool: AnnotationTool,
        startPoint: CGPoint,
        endPoint: CGPoint,
        controlPoint: CGPoint? = nil,
        points: [CGPoint] = [],
        text: String = "",
        fontSize: CGFloat = 28,
        isBubbleText: Bool = true,
        counterValue: Int = 1,
        color: AnnotationColor = .crimson,
        strokeWidth: CGFloat = 6,
        isFilled: Bool = false,
        isDashed: Bool = false,
        doubleHeadedArrow: Bool = false,
        filterIntensity: CGFloat = 18
    ) {
        self.id = id
        self.tool = tool
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.controlPoint = controlPoint
        self.points = points
        self.text = text
        self.fontSize = fontSize
        self.isBubbleText = isBubbleText
        self.counterValue = counterValue
        self.color = color
        self.strokeWidth = strokeWidth
        self.isFilled = isFilled
        self.isDashed = isDashed
        self.doubleHeadedArrow = doubleHeadedArrow
        self.filterIntensity = filterIntensity
    }

    public var boundingBox: CGRect {
        switch tool {
        case .freehand, .highlighter:
            guard let first = points.first else {
                return CGRect(origin: startPoint, size: .zero)
            }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            let pad = strokeWidth + 6
            return CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)

        case .counter:
            let radius = max(18, fontSize * 0.72)
            return CGRect(x: startPoint.x - radius, y: startPoint.y - radius, width: radius * 2, height: radius * 2)

        case .text:
            let display = text.isEmpty ? "Texte" : text
            let lines = display.components(separatedBy: "\n")
            let maxChars = CGFloat(lines.map(\.count).max() ?? 5)
            let estWidth = max(fontSize * 2.2, maxChars * fontSize * 0.62 + (isBubbleText ? fontSize * 1.1 : 12))
            let estHeight = CGFloat(max(1, lines.count)) * (fontSize * 1.32) + (isBubbleText ? fontSize * 0.7 : 8)
            return CGRect(x: startPoint.x, y: startPoint.y, width: estWidth, height: estHeight)

        case .curvedArrow:
            var rect = CGRect(
                x: min(startPoint.x, endPoint.x),
                y: min(startPoint.y, endPoint.y),
                width: abs(endPoint.x - startPoint.x),
                height: abs(endPoint.y - startPoint.y)
            )
            if let cp = controlPoint {
                rect = rect.union(CGRect(x: cp.x, y: cp.y, width: 1, height: 1))
            }
            return rect.insetBy(dx: -(strokeWidth * 3), dy: -(strokeWidth * 3))

        default:
            let rect = CGRect(
                x: min(startPoint.x, endPoint.x),
                y: min(startPoint.y, endPoint.y),
                width: abs(endPoint.x - startPoint.x),
                height: abs(endPoint.y - startPoint.y)
            )
            return rect.insetBy(dx: -max(4, strokeWidth), dy: -max(4, strokeWidth))
        }
    }

    public func hitTest(_ point: CGPoint, tolerance: CGFloat = 12) -> Bool {
        switch tool {
        case .line, .arrow:
            return Self.distanceFromPoint(point, toSegmentFrom: startPoint, to: endPoint) <= max(tolerance, strokeWidth * 1.5)
        case .freehand, .highlighter:
            guard points.count > 1 else {
                return hypot(point.x - startPoint.x, point.y - startPoint.y) <= tolerance
            }
            for i in 0..<(points.count - 1) {
                if Self.distanceFromPoint(point, toSegmentFrom: points[i], to: points[i + 1]) <= max(tolerance, strokeWidth * 1.5) {
                    return true
                }
            }
            return false
        default:
            return boundingBox.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    public mutating func translate(by delta: CGSize) {
        startPoint.x += delta.width
        startPoint.y += delta.height
        endPoint.x += delta.width
        endPoint.y += delta.height
        if let cp = controlPoint {
            controlPoint = CGPoint(x: cp.x + delta.width, y: cp.y + delta.height)
        }
        if !points.isEmpty {
            points = points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
        }
    }

    public var effectiveControlPoint: CGPoint {
        if let controlPoint { return controlPoint }
        let mid = CGPoint(x: (startPoint.x + endPoint.x) * 0.5, y: (startPoint.y + endPoint.y) * 0.5)
        let dx = endPoint.x - startPoint.x
        let dy = endPoint.y - startPoint.y
        let len = max(1, hypot(dx, dy))
        let offset = min(90, len * 0.28)
        return CGPoint(x: mid.x - (dy / len) * offset, y: mid.y + (dx / len) * offset)
    }

    private static func distanceFromPoint(_ p: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0.0001 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }
}

private struct DocumentSnapshot: Equatable {
    var items: [AnnotationItem]
    var cropRect: CGRect?
    var backdropStyle: StudioBackdropStyle
    var backdropPadding: CGFloat
}

public final class AnnotationDocument {
    public let baseImage: CGImage
    public private(set) var items: [AnnotationItem] = []
    public private(set) var cropRect: CGRect?
    public var backdropStyle: StudioBackdropStyle
    public var backdropPadding: CGFloat

    private var undoStack: [DocumentSnapshot] = []
    private var redoStack: [DocumentSnapshot] = []
    private var cachedFilteredBaseImage: CGImage?
    private var cachedFilterItemsSnapshot: [AnnotationItem] = []
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init(
        baseImage: CGImage,
        backdropStyle: StudioBackdropStyle = .none,
        backdropPadding: CGFloat = 48
    ) {
        self.baseImage = baseImage
        self.backdropStyle = backdropStyle
        self.backdropPadding = backdropPadding
    }

    public var imagePixelBounds: CGRect {
        CGRect(x: 0, y: 0, width: CGFloat(baseImage.width), height: CGFloat(baseImage.height))
    }

    public var activeCanvasRect: CGRect {
        if let cropRect {
            let clamped = cropRect.standardized.intersection(imagePixelBounds)
            if !clamped.isNull, clamped.width >= 2, clamped.height >= 2 {
                return clamped
            }
        }
        return imagePixelBounds
    }

    public var nextCounterValue: Int {
        let maxExisting = items.filter { $0.tool == .counter }.map(\.counterValue).max() ?? 0
        return maxExisting + 1
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    private func currentSnapshot() -> DocumentSnapshot {
        DocumentSnapshot(
            items: items,
            cropRect: cropRect,
            backdropStyle: backdropStyle,
            backdropPadding: backdropPadding
        )
    }

    private func recordUndoSnapshot() {
        undoStack.append(currentSnapshot())
        if undoStack.count > 80 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    public func addItem(_ item: AnnotationItem) {
        recordUndoSnapshot()
        items.append(item)
    }

    public func addItems(_ newItems: [AnnotationItem]) {
        guard !newItems.isEmpty else { return }
        recordUndoSnapshot()
        items.append(contentsOf: newItems)
    }

    public func updateItem(_ updated: AnnotationItem, recordUndo: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == updated.id }) else { return }
        if recordUndo { recordUndoSnapshot() }
        items[idx] = updated
    }

    public func removeItem(id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        recordUndoSnapshot()
        items.removeAll { $0.id == id }
    }

    public func moveItem(id: UUID, by delta: CGSize, recordUndo: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo { recordUndoSnapshot() }
        items[idx].translate(by: delta)
    }

    public func clearAnnotations() {
        guard !items.isEmpty else { return }
        recordUndoSnapshot()
        items.removeAll()
    }

    public func setCrop(_ rect: CGRect?) {
        if let rect {
            let clamped = rect.standardized.intersection(imagePixelBounds)
            guard !clamped.isNull, clamped.width >= 8, clamped.height >= 8 else { return }
            recordUndoSnapshot()
            cropRect = clamped.integral
        } else if cropRect != nil {
            recordUndoSnapshot()
            cropRect = nil
        }
    }

    public func setBackdrop(_ style: StudioBackdropStyle, padding: CGFloat? = nil) {
        recordUndoSnapshot()
        backdropStyle = style
        if let padding { backdropPadding = max(16, min(200, padding)) }
    }

    @discardableResult
    public func undo() -> Bool {
        guard let prev = undoStack.popLast() else { return false }
        redoStack.append(currentSnapshot())
        apply(prev)
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(currentSnapshot())
        apply(next)
        return true
    }

    private func apply(_ snapshot: DocumentSnapshot) {
        items = snapshot.items
        cropRect = snapshot.cropRect
        backdropStyle = snapshot.backdropStyle
        backdropPadding = snapshot.backdropPadding
    }

    public func topItem(at pixelPoint: CGPoint, tolerance: CGFloat = 12) -> AnnotationItem? {
        for item in items.reversed() {
            if item.hitTest(pixelPoint, tolerance: tolerance) {
                return item
            }
        }
        return nil
    }

    /// Returns `baseImage` with all `.blur` and `.pixelate` regions applied, cached for 120 Hz live overlay rendering.
    public func renderFilteredBaseImage() -> CGImage {
        let filterItems = items.filter { $0.tool == .blur || $0.tool == .pixelate }
        if filterItems.isEmpty {
            cachedFilteredBaseImage = nil
            cachedFilterItemsSnapshot = []
            return baseImage
        }
        if filterItems == cachedFilterItemsSnapshot, let cached = cachedFilteredBaseImage {
            return cached
        }
        if let rendered = Self.applyRegionFilters(filterItems, to: baseImage) {
            cachedFilterItemsSnapshot = filterItems
            cachedFilteredBaseImage = rendered
            return rendered
        }
        return baseImage
    }

    /// Creates a new standalone `AnnotationDocument` cropped to `pixelCropRect` (in top-left baseImage pixels),
    /// translating all intersecting vector & filter annotations so they stay 100 % editable.
    public func makeCroppedSubDocument(pixelCropRect: CGRect) -> AnnotationDocument? {
        let clamped = pixelCropRect.standardized.integral.intersection(imagePixelBounds)
        guard !clamped.isNull, clamped.width >= 2, clamped.height >= 2,
              let croppedCG = baseImage.cropping(to: clamped) else {
            return nil
        }
        let subDoc = AnnotationDocument(
            baseImage: croppedCG,
            backdropStyle: backdropStyle,
            backdropPadding: backdropPadding
        )
        let dx = -clamped.minX
        let dy = -clamped.minY
        var shifted: [AnnotationItem] = []
        for var item in items {
            if item.boundingBox.intersects(clamped.insetBy(dx: -40, dy: -40)) {
                item.translate(by: CGSize(width: dx, height: dy))
                shifted.append(item)
            }
        }
        if !shifted.isEmpty {
            subDoc.addItems(shifted)
        }
        return subDoc
    }

    // MARK: - Full Retina Renderer

    public func renderCompositedImage(includeBackdrop: Bool = true) -> CGImage? {
        // Step 1: Apply blur & pixelate filters on baseImage (uses cache when unchanged)
        let workingImage = renderFilteredBaseImage()

        // Step 2: Draw vector annotations in top-left pixel space
        let w = workingImage.width
        let h = workingImage.height
        let colorSpace = workingImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Draw base image upright
        ctx.draw(workingImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Flip to top-left coordinate system for annotations
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        for item in items where item.tool != .blur && item.tool != .pixelate && item.tool != .select {
            Self.drawVectorAnnotation(item, in: ctx)
        }
        ctx.restoreGState()

        guard var flatImage = ctx.makeImage() else { return nil }

        // Step 3: Apply non-destructive crop
        let activeCrop = activeCanvasRect
        if activeCrop != imagePixelBounds, let cropped = flatImage.cropping(to: activeCrop) {
            flatImage = cropped
        }

        // Step 4: Optional Studio Backdrop frame
        if includeBackdrop, backdropStyle != .none,
           let framed = Self.renderBackdrop(around: flatImage, style: backdropStyle, padding: backdropPadding) {
            return framed
        }
        return flatImage
    }

    private static func applyRegionFilters(_ filters: [AnnotationItem], to source: CGImage) -> CGImage? {
        let imgW = CGFloat(source.width)
        let imgH = CGFloat(source.height)
        var currentCI = CIImage(cgImage: source)
        let extent = currentCI.extent

        for item in filters {
            let topLeftRect = CGRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

            guard !topLeftRect.isNull, topLeftRect.width >= 2, topLeftRect.height >= 2 else { continue }

            // CoreImage uses bottom-left origin
            let ciRect = CGRect(
                x: topLeftRect.minX,
                y: imgH - topLeftRect.maxY,
                width: topLeftRect.width,
                height: topLeftRect.height
            )

            let filteredFull: CIImage
            if item.tool == .blur {
                let radius = max(4, item.filterIntensity)
                filteredFull = currentCI
                    .clampedToExtent()
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                    .cropped(to: extent)
            } else {
                let scale = max(6, item.filterIntensity)
                filteredFull = currentCI
                    .clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [
                        kCIInputScaleKey: scale,
                        kCIInputCenterKey: CIVector(x: ciRect.midX, y: ciRect.midY)
                    ])
                    .cropped(to: extent)
            }

            let patch = filteredFull.cropped(to: ciRect)
            currentCI = patch.composited(over: currentCI)
        }

        return ciContext.createCGImage(currentCI, from: extent)
    }

    public static func drawVectorAnnotation(_ item: AnnotationItem, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if item.isDashed {
            let dash = max(6, item.strokeWidth * 2.2)
            ctx.setLineDash(phase: 0, lengths: [dash, dash * 0.75])
        }

        switch item.tool {
        case .rectangle:
            let rect = CGRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            let corner = min(10, min(rect.width, rect.height) * 0.12)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            if item.isFilled {
                ctx.setFillColor(item.color.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            } else {
                ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(gray: 0, alpha: 0.25))
                ctx.setStrokeColor(item.color.cgColor)
                ctx.setLineWidth(item.strokeWidth)
                ctx.addPath(path)
                ctx.strokePath()
            }

        case .ellipse:
            let rect = CGRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            if item.isFilled {
                ctx.setFillColor(item.color.cgColor)
                ctx.fillEllipse(in: rect)
            } else {
                ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(gray: 0, alpha: 0.25))
                ctx.setStrokeColor(item.color.cgColor)
                ctx.setLineWidth(item.strokeWidth)
                ctx.strokeEllipse(in: rect)
            }

        case .line:
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: CGColor(gray: 0, alpha: 0.25))
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(item.strokeWidth)
            ctx.move(to: item.startPoint)
            ctx.addLine(to: item.endPoint)
            ctx.strokePath()

        case .arrow:
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: CGColor(gray: 0, alpha: 0.28))
            drawStraightArrow(
                from: item.startPoint,
                to: item.endPoint,
                color: item.color.cgColor,
                strokeWidth: item.strokeWidth,
                doubleHeaded: item.doubleHeadedArrow,
                in: ctx
            )

        case .curvedArrow:
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: CGColor(gray: 0, alpha: 0.28))
            drawCurvedArrow(
                from: item.startPoint,
                control: item.effectiveControlPoint,
                to: item.endPoint,
                color: item.color.cgColor,
                strokeWidth: item.strokeWidth,
                in: ctx
            )

        case .freehand:
            drawSmoothPolyline(item.points, color: item.color.cgColor, lineWidth: item.strokeWidth, isHighlighter: false, in: ctx)

        case .highlighter:
            let highlightColor = AnnotationColor(red: item.color.red, green: item.color.green, blue: item.color.blue, alpha: 0.36).cgColor
            ctx.setBlendMode(.multiply)
            ctx.setLineCap(.butt)
            drawSmoothPolyline(item.points, color: highlightColor, lineWidth: max(18, item.strokeWidth * 3.6), isHighlighter: true, in: ctx)

        case .counter:
            drawCounterBadge(item, in: ctx)

        case .text:
            drawTextAnnotation(item, in: ctx)

        case .select, .blur, .pixelate:
            break
        }
    }

    private static func drawStraightArrow(
        from start: CGPoint,
        to end: CGPoint,
        color: CGColor,
        strokeWidth: CGFloat,
        doubleHeaded: Bool,
        in ctx: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= 2 else { return }

        let headLength = max(16, strokeWidth * 3.6)
        let headWidth = max(13, strokeWidth * 2.7)
        let angle = atan2(dy, dx)

        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * (headLength * 0.72),
            y: end.y - sin(angle) * (headLength * 0.72)
        )
        let shaftStart = doubleHeaded
            ? CGPoint(x: start.x + cos(angle) * (headLength * 0.72), y: start.y + sin(angle) * (headLength * 0.72))
            : start

        ctx.setStrokeColor(color)
        ctx.setLineWidth(strokeWidth)
        ctx.move(to: shaftStart)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        drawArrowhead(tip: end, angle: angle, length: headLength, width: headWidth, color: color, in: ctx)
        if doubleHeaded {
            drawArrowhead(tip: start, angle: angle + .pi, length: headLength, width: headWidth, color: color, in: ctx)
        }
    }

    private static func drawCurvedArrow(
        from start: CGPoint,
        control: CGPoint,
        to end: CGPoint,
        color: CGColor,
        strokeWidth: CGFloat,
        in ctx: CGContext
    ) {
        let headLength = max(16, strokeWidth * 3.6)
        let headWidth = max(13, strokeWidth * 2.7)
        let tangentAngle = atan2(end.y - control.y, end.x - control.x)
        let shaftEnd = CGPoint(
            x: end.x - cos(tangentAngle) * (headLength * 0.65),
            y: end.y - sin(tangentAngle) * (headLength * 0.65)
        )

        ctx.setStrokeColor(color)
        ctx.setLineWidth(strokeWidth)
        ctx.move(to: start)
        ctx.addQuadCurve(to: shaftEnd, control: control)
        ctx.strokePath()

        drawArrowhead(tip: end, angle: tangentAngle, length: headLength, width: headWidth, color: color, in: ctx)
    }

    private static func drawArrowhead(
        tip: CGPoint,
        angle: CGFloat,
        length: CGFloat,
        width: CGFloat,
        color: CGColor,
        in ctx: CGContext
    ) {
        let baseCenter = CGPoint(x: tip.x - cos(angle) * length, y: tip.y - sin(angle) * length)
        let perpX = -sin(angle) * (width * 0.5)
        let perpY = cos(angle) * (width * 0.5)
        let wing1 = CGPoint(x: baseCenter.x + perpX, y: baseCenter.y + perpY)
        let wing2 = CGPoint(x: baseCenter.x - perpX, y: baseCenter.y - perpY)
        let notch = CGPoint(x: tip.x - cos(angle) * (length * 0.76), y: tip.y - sin(angle) * (length * 0.76))

        ctx.setFillColor(color)
        ctx.beginPath()
        ctx.move(to: tip)
        ctx.addLine(to: wing1)
        ctx.addLine(to: notch)
        ctx.addLine(to: wing2)
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawSmoothPolyline(
        _ pts: [CGPoint],
        color: CGColor,
        lineWidth: CGFloat,
        isHighlighter: Bool,
        in ctx: CGContext
    ) {
        guard !pts.isEmpty else { return }
        ctx.setStrokeColor(color)
        ctx.setLineWidth(lineWidth)
        if pts.count == 1 {
            let r = lineWidth * 0.5
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r, width: r * 2, height: r * 2))
            return
        }
        ctx.beginPath()
        ctx.move(to: pts[0])
        if pts.count == 2 {
            ctx.addLine(to: pts[1])
        } else {
            for i in 1..<(pts.count - 1) {
                let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) * 0.5, y: (pts[i].y + pts[i + 1].y) * 0.5)
                ctx.addQuadCurve(to: mid, control: pts[i])
            }
            if let last = pts.last {
                ctx.addLine(to: last)
            }
        }
        ctx.strokePath()
    }

    private static func drawCounterBadge(_ item: AnnotationItem, in ctx: CGContext) {
        let radius = max(18, item.fontSize * 0.72)
        let circleRect = CGRect(
            x: item.startPoint.x - radius,
            y: item.startPoint.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: CGColor(gray: 0, alpha: 0.35))
        ctx.setFillColor(item.color.cgColor)
        ctx.fillEllipse(in: circleRect)
        ctx.restoreGState()

        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
        ctx.setLineWidth(max(2.0, radius * 0.11))
        ctx.strokeEllipse(in: circleRect)

        let lum = 0.2126 * item.color.red + 0.7152 * item.color.green + 0.0722 * item.color.blue
        let textColor = lum > 0.68 ? NSColor.black : NSColor.white
        let label = "\(item.counterValue)" as NSString
        let font = NSFont.systemFont(ofSize: radius * 1.05, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        let size = label.size(withAttributes: attrs)
        let drawOrigin = CGPoint(
            x: item.startPoint.x - size.width * 0.5,
            y: item.startPoint.y - size.height * 0.5
        )
        drawNSStringInTopLeftContext(label, at: drawOrigin, attributes: attrs, in: ctx)
    }

    private static func drawTextAnnotation(_ item: AnnotationItem, in ctx: CGContext) {
        let content = (item.text.isEmpty ? "Texte" : item.text) as NSString
        let font = NSFont.systemFont(ofSize: max(12, item.fontSize), weight: .semibold)
        let lum = 0.2126 * item.color.red + 0.7152 * item.color.green + 0.0722 * item.color.blue
        let fgColor: NSColor = item.isBubbleText ? (lum > 0.68 ? .black : .white) : item.color.nsColor

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fgColor
        ]
        let textSize = content.size(withAttributes: attrs)

        if item.isBubbleText {
            let padX = max(12, item.fontSize * 0.52)
            let padY = max(8, item.fontSize * 0.34)
            let bubbleRect = CGRect(
                x: item.startPoint.x,
                y: item.startPoint.y,
                width: textSize.width + padX * 2,
                height: textSize.height + padY * 2
            )
            let corner = min(14, bubbleRect.height * 0.35)
            let path = CGPath(roundedRect: bubbleRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: CGColor(gray: 0, alpha: 0.30))
            ctx.setFillColor(item.color.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
            ctx.setLineWidth(1.5)
            ctx.addPath(path)
            ctx.strokePath()

            drawNSStringInTopLeftContext(
                content,
                at: CGPoint(x: bubbleRect.minX + padX, y: bubbleRect.minY + padY),
                attributes: attrs,
                in: ctx
            )
        } else {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: CGColor(gray: 0, alpha: 0.35))
            drawNSStringInTopLeftContext(content, at: item.startPoint, attributes: attrs, in: ctx)
            ctx.restoreGState()
        }
    }

    private static func drawNSStringInTopLeftContext(
        _ string: NSString,
        at topLeftOrigin: CGPoint,
        attributes: [NSAttributedString.Key: Any],
        in ctx: CGContext
    ) {
        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx
        string.draw(at: topLeftOrigin, withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    public static func renderBackdrop(
        around image: CGImage,
        style: StudioBackdropStyle,
        padding: CGFloat
    ) -> CGImage? {
        guard style != .none else { return image }
        let pad = max(20, padding)
        let outW = Int(CGFloat(image.width) + pad * 2)
        let outH = Int(CGFloat(image.height) + pad * 2)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let stops = style.gradientRGBStops
        let cgColors = [
            CGColor(red: stops[0].0, green: stops[0].1, blue: stops[0].2, alpha: 1.0),
            CGColor(red: stops[1].0, green: stops[1].1, blue: stops[1].2, alpha: 1.0)
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(outH)),
                end: CGPoint(x: CGFloat(outW), y: 0),
                options: []
            )
        }

        let cardRect = CGRect(x: pad, y: pad, width: CGFloat(image.width), height: CGFloat(image.height))
        let corner = min(22, min(cardRect.width, cardRect.height) * 0.04)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -pad * 0.22), blur: pad * 0.65, color: CGColor(gray: 0, alpha: 0.42))
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1.0))
        ctx.addPath(cardPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        ctx.draw(image, in: cardRect)
        ctx.restoreGState()

        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
        ctx.setLineWidth(1.5)
        ctx.addPath(cardPath)
        ctx.strokePath()

        return ctx.makeImage()
    }
}
