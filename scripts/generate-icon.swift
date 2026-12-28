import AppKit
import CoreGraphics

let outputIconsetPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.iconset"
let fm = FileManager.default
try? fm.removeItem(atPath: outputIconsetPath)
try fm.createDirectory(atPath: outputIconsetPath, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let s = CGFloat(pixelSize)

    // macOS squircle inset
    let pad = s * 0.095
    let squircleRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = squircleRect.width * 0.225
    let bgPath = CGPath(roundedRect: squircleRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Deep studio gradient (obsidian violet -> electric royal blue -> vibrant cyan)
    cg.saveGState()
    cg.addPath(bgPath)
    cg.clip()
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(red: 0.07, green: 0.09, blue: 0.24, alpha: 1.0),
        CGColor(red: 0.17, green: 0.31, blue: 0.88, alpha: 1.0),
        CGColor(red: 0.05, green: 0.76, blue: 0.96, alpha: 1.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.52, 1.0]
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
    cg.drawLinearGradient(
        gradient,
        start: CGPoint(x: squircleRect.minX, y: squircleRect.minY),
        end: CGPoint(x: squircleRect.maxX, y: squircleRect.maxY),
        options: []
    )

    // Subtle specular highlight arc at top
    let glowRect = CGRect(x: squircleRect.minX - s * 0.1, y: squircleRect.midY, width: squircleRect.width + s * 0.2, height: squircleRect.height * 0.7)
    cg.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.09))
    cg.fillEllipse(in: glowRect)
    cg.restoreGState()

    // Subtle inner rim
    cg.saveGState()
    cg.addPath(bgPath)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()
    cg.restoreGState()

    // Precision viewfinder brackets (4 corners)
    let vfInset = s * 0.23
    let vfRect = CGRect(x: vfInset, y: vfInset, width: s - vfInset * 2, height: s - vfInset * 2)
    let arm = s * 0.11
    let strokeW = max(1.5, s * 0.042)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.035, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
    cg.setStrokeColor(CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.96))
    cg.setLineWidth(strokeW)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    // Top-left
    cg.move(to: CGPoint(x: vfRect.minX, y: vfRect.maxY - arm))
    cg.addLine(to: CGPoint(x: vfRect.minX, y: vfRect.maxY))
    cg.addLine(to: CGPoint(x: vfRect.minX + arm, y: vfRect.maxY))
    // Top-right
    cg.move(to: CGPoint(x: vfRect.maxX - arm, y: vfRect.maxY))
    cg.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.maxY))
    cg.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.maxY - arm))
    // Bottom-left
    cg.move(to: CGPoint(x: vfRect.minX, y: vfRect.minY + arm))
    cg.addLine(to: CGPoint(x: vfRect.minX, y: vfRect.minY))
    cg.addLine(to: CGPoint(x: vfRect.minX + arm, y: vfRect.minY))
    // Bottom-right
    cg.move(to: CGPoint(x: vfRect.maxX - arm, y: vfRect.minY))
    cg.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.minY))
    cg.addLine(to: CGPoint(x: vfRect.maxX, y: vfRect.minY + arm))
    cg.strokePath()

    // Central camera aperture ring
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let outerR = s * 0.145
    let innerR = s * 0.068
    cg.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22))
    cg.fillEllipse(in: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2))

    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.95))
    cg.setLineWidth(max(1.2, s * 0.032))
    cg.strokeEllipse(in: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2))

    // Glowing coral/amber shutter core dot
    cg.setFillColor(CGColor(red: 1.0, green: 0.36, blue: 0.32, alpha: 1.0))
    cg.fillEllipse(in: CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2))
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, size) in specs {
    let pngData = renderIcon(pixelSize: size)
    let url = URL(fileURLWithPath: outputIconsetPath).appendingPathComponent(filename)
    try pngData.write(to: url)
}
