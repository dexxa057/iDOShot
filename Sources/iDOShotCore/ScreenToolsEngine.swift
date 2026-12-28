import Foundation
import AppKit
import CoreGraphics

public enum ColorCopyFormat: String, CaseIterable, Codable, Sendable {
    case hex
    case rgb
    case hsl
    case swiftUI

    public var localizedName: String {
        switch self {
        case .hex: return "HEX (#RRGGBB)"
        case .rgb: return "CSS RGB"
        case .hsl: return "CSS HSL"
        case .swiftUI: return "SwiftUI Color"
        }
    }
}

public struct ColorSample: Equatable, Codable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: UInt8
    public let pixelX: Int
    public let pixelY: Int

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255, pixelX: Int = 0, pixelY: Int = 0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.pixelX = pixelX
        self.pixelY = pixelY
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    public var rgbString: String {
        "rgb(\(red), \(green), \(blue))"
    }

    public var hslString: String {
        let r = Double(red) / 255.0
        let g = Double(green) / 255.0
        let b = Double(blue) / 255.0
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let l = (maxC + minC) * 0.5

        var h = 0.0
        var s = 0.0
        let d = maxC - minC
        if d > 0.00001 {
            s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC)
            if maxC == r {
                h = (g - b) / d + (g < b ? 6.0 : 0.0)
            } else if maxC == g {
                h = (b - r) / d + 2.0
            } else {
                h = (r - g) / d + 4.0
            }
            h /= 6.0
        }
        return String(format: "hsl(%d, %d%%, %d%%)", Int(round(h * 360)), Int(round(s * 100)), Int(round(l * 100)))
    }

    public var swiftUIString: String {
        String(
            format: "Color(red: %.3f, green: %.3f, blue: %.3f)",
            Double(red) / 255.0,
            Double(green) / 255.0,
            Double(blue) / 255.0
        )
    }

    public func formatted(_ format: ColorCopyFormat) -> String {
        switch format {
        case .hex: return hexString
        case .rgb: return rgbString
        case .hsl: return hslString
        case .swiftUI: return swiftUIString
        }
    }

    public var cgColor: CGColor {
        CGColor(
            red: CGFloat(red) / 255.0,
            green: CGFloat(green) / 255.0,
            blue: CGFloat(blue) / 255.0,
            alpha: CGFloat(alpha) / 255.0
        )
    }

    public var prefersWhiteForeground: Bool {
        let luminance = (0.2126 * Double(red) + 0.7152 * Double(green) + 0.0722 * Double(blue)) / 255.0
        return luminance < 0.62
    }
}

public struct MeasurementSegment: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let index: Int
    public let startPixel: CGPoint
    public let endPixel: CGPoint
    public let scaleFactor: CGFloat

    public init(id: UUID = UUID(), index: Int, startPixel: CGPoint, endPixel: CGPoint, scaleFactor: CGFloat = 2.0) {
        self.id = id
        self.index = index
        self.startPixel = startPixel
        self.endPixel = endPixel
        self.scaleFactor = max(1.0, scaleFactor)
    }

    public var deltaX: CGFloat { endPixel.x - startPixel.x }
    public var deltaY: CGFloat { endPixel.y - startPixel.y }
    public var pixelLength: CGFloat { hypot(deltaX, deltaY) }
    public var pointLength: CGFloat { pixelLength / scaleFactor }

    public var angleDegrees: CGFloat {
        let deg = atan2(deltaY, deltaX) * 180.0 / .pi
        return deg < 0 ? deg + 360.0 : deg
    }

    public var shortLabel: String {
        String(format: "%.0f px (%.0f pt)", pixelLength, pointLength)
    }
}

public struct MeasurementSession: Equatable, Sendable {
    public private(set) var points: [CGPoint] = []
    public let scaleFactor: CGFloat

    public init(scaleFactor: CGFloat = 2.0) {
        self.scaleFactor = max(1.0, scaleFactor)
    }

    public mutating func addPoint(_ point: CGPoint, snapOrthogonal: Bool = false) {
        if snapOrthogonal, let prev = points.last {
            points.append(ScreenToolsEngine.snapPoint(point, relativeTo: prev))
        } else {
            points.append(point)
        }
    }

    @discardableResult
    public mutating func undoLastPoint() -> Bool {
        guard !points.isEmpty else { return false }
        points.removeLast()
        return true
    }

    public mutating func reset() {
        points.removeAll()
    }

    public var segments: [MeasurementSegment] {
        guard points.count >= 2 else { return [] }
        return (0..<(points.count - 1)).map { idx in
            MeasurementSegment(
                index: idx + 1,
                startPixel: points[idx],
                endPixel: points[idx + 1],
                scaleFactor: scaleFactor
            )
        }
    }

    public var totalPixelLength: CGFloat {
        segments.reduce(0) { $0 + $1.pixelLength }
    }

    public var totalPointLength: CGFloat {
        totalPixelLength / scaleFactor
    }

    public func liveSegment(to hoverPoint: CGPoint, snapOrthogonal: Bool = false) -> MeasurementSegment? {
        guard let last = points.last else { return nil }
        let target = snapOrthogonal ? ScreenToolsEngine.snapPoint(hoverPoint, relativeTo: last) : hoverPoint
        return MeasurementSegment(
            index: segments.count + 1,
            startPixel: last,
            endPixel: target,
            scaleFactor: scaleFactor
        )
    }

    public var formattedReport: String {
        let segs = segments
        guard !segs.isEmpty else { return "Aucune mesure enregistrée" }
        var lines: [String] = []
        for s in segs {
            lines.append(String(
                format: "Segment #%d : %.1f px (%.1f pt) • ΔX: %.0f px, ΔY: %.0f px • Angle: %.1f°",
                s.index, s.pixelLength, s.pointLength, s.deltaX, s.deltaY, s.angleDegrees
            ))
        }
        if segs.count > 1 {
            lines.append(String(format: "Total (%d segments) : %.1f px (%.1f pt)", segs.count, totalPixelLength, totalPointLength))
        }
        return lines.joined(separator: "\n")
    }
}

public enum ScreenToolsEngine {
    /// Reads the exact RGBA pixel at top-left coordinates `(pixelX, pixelY)` inside `cgImage`.
    public static func sampleColor(in cgImage: CGImage, pixelX: Int, pixelY: Int) -> ColorSample? {
        guard cgImage.width > 0, cgImage.height > 0 else { return nil }
        let cx = max(0, min(cgImage.width - 1, pixelX))
        let cy = max(0, min(cgImage.height - 1, pixelY))

        guard let singlePixel = cgImage.cropping(to: CGRect(x: cx, y: cy, width: 1, height: 1)) else {
            return nil
        }

        var rgba = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return nil
        }

        ctx.draw(singlePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return ColorSample(
            red: rgba[0],
            green: rgba[1],
            blue: rgba[2],
            alpha: rgba[3],
            pixelX: cx,
            pixelY: cy
        )
    }

    /// Snaps `target` relative to `origin` along 45-degree increments (0°, 45°, 90°, 135°...).
    public static func snapPoint(_ target: CGPoint, relativeTo origin: CGPoint) -> CGPoint {
        let dx = target.x - origin.x
        let dy = target.y - origin.y
        let dist = hypot(dx, dy)
        guard dist > 0.001 else { return origin }
        let angle = atan2(dy, dx)
        let step = CGFloat.pi / 4.0
        let snappedAngle = round(angle / step) * step
        return CGPoint(
            x: round(origin.x + cos(snappedAngle) * dist),
            y: round(origin.y + sin(snappedAngle) * dist)
        )
    }

    /// Renders a clean measurement diagram onto `baseImage` for copying or saving.
    public static func renderMeasurementImage(
        session: MeasurementSession,
        over baseImage: CGImage
    ) -> CGImage? {
        let w = baseImage.width
        let h = baseImage.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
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

        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        let cyan = CGColor(red: 0.04, green: 0.72, blue: 1.0, alpha: 1.0)
        for seg in session.segments {
            ctx.setStrokeColor(cyan)
            ctx.setLineWidth(3.0)
            ctx.move(to: seg.startPixel)
            ctx.addLine(to: seg.endPixel)
            ctx.strokePath()

            let mid = CGPoint(
                x: (seg.startPixel.x + seg.endPixel.x) * 0.5,
                y: (seg.startPixel.y + seg.endPixel.y) * 0.5
            )
            let badge = AnnotationItem(
                tool: .text,
                startPoint: CGPoint(x: mid.x + 8, y: mid.y - 16),
                endPoint: mid,
                text: seg.shortLabel,
                fontSize: 20,
                isBubbleText: true,
                color: .obsidian
            )
            AnnotationDocument.drawVectorAnnotation(badge, in: ctx)
        }

        for pt in session.points {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: pt.x - 6, y: pt.y - 6, width: 12, height: 12))
            ctx.setFillColor(cyan)
            ctx.fillEllipse(in: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8))
        }

        ctx.restoreGState()
        return ctx.makeImage()
    }
}
