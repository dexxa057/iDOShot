import Foundation
import CoreGraphics

public enum ScrollStitchOutcome: Equatable, Sendable {
    case initialFrame
    case appended(deltaPixels: Int, totalHeight: Int)
    case noMovement
    case LowConfidence
    case reachedHeightLimit(totalHeight: Int)
}

public final class ScrollStitchSession {
    public let width: Int
    public let maxTotalHeight: Int
    public private(set) var frameCount: Int = 0
    public private(set) var currentHeight: Int = 0

    // RGBA 8-bit premultipliedLast top-left pixel buffer (row 0 = top of stitched image)
    private var accumulatedRGBA: [UInt8] = []
    private var previousFrameRGBA: [UInt8] = []
    private var previousLumaSignature: [UInt8] = []
    private var singleFrameHeight: Int = 0
    private let sampleCols = 64

    public init(width: Int, maxTotalHeight: Int = 24_000) {
        self.width = max(16, width)
        self.maxTotalHeight = max(512, maxTotalHeight)
    }

    public func appendFrame(_ frame: CGImage) -> ScrollStitchOutcome {
        guard frame.width == width, frame.height >= 32 else {
            return .LowConfidence
        }
        let h = frame.height
        guard let rgba = Self.extractTopLeftRGBA(from: frame) else {
            return .LowConfidence
        }
        let sig = Self.computeInteriorLumaGrid(rgba: rgba, width: width, height: h, cols: sampleCols)

        if frameCount == 0 {
            singleFrameHeight = h
            currentHeight = h
            accumulatedRGBA = rgba
            previousFrameRGBA = rgba
            previousLumaSignature = sig
            frameCount = 1
            return .initialFrame
        }

        guard h == singleFrameHeight else {
            return .LowConfidence
        }

        if currentHeight >= maxTotalHeight {
            return .reachedHeightLimit(totalHeight: currentHeight)
        }

        // Estimate vertical downward scroll offset `dy` (content moves UP in new frame by `dy` rows)
        guard let match = estimateVerticalScrollOffset(prevSig: previousLumaSignature, newSig: sig, height: h) else {
            return .LowConfidence
        }

        if match.dy == 0 {
            return .noMovement
        }

        let dy = min(match.dy, maxTotalHeight - currentHeight)
        guard dy > 0 else {
            return .reachedHeightLimit(totalHeight: currentHeight)
        }

        let stickyFooterRows = detectStickyFooterRows(prevSig: previousLumaSignature, newSig: sig, height: h, dy: dy)
        let bytesPerRow = width * 4

        // Remove stickyFooterRows from end of accumulatedRGBA, then append (dy + stickyFooterRows) from new frame
        let removeBytes = stickyFooterRows * bytesPerRow
        if removeBytes > 0 && removeBytes < accumulatedRGBA.count {
            accumulatedRGBA.removeLast(removeBytes)
        }

        let copyStartRow = max(0, h - stickyFooterRows - dy)
        let copyByteStart = copyStartRow * bytesPerRow
        let copyByteEnd = h * bytesPerRow
        if copyByteStart < copyByteEnd && copyByteEnd <= rgba.count {
            accumulatedRGBA.append(contentsOf: rgba[copyByteStart..<copyByteEnd])
        }

        currentHeight = accumulatedRGBA.count / bytesPerRow
        previousFrameRGBA = rgba
        previousLumaSignature = sig
        frameCount += 1

        if currentHeight >= maxTotalHeight {
            return .reachedHeightLimit(totalHeight: currentHeight)
        }
        return .appended(deltaPixels: dy, totalHeight: currentHeight)
    }

    public func makeStitchedImage() -> CGImage? {
        guard currentHeight > 0, accumulatedRGBA.count == width * currentHeight * 4 else {
            return nil
        }
        let bytesPerRow = width * 4
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let cfData = Data(accumulatedRGBA) as CFData
        guard let provider = CGDataProvider(data: cfData) else { return nil }
        return CGImage(
            width: width,
            height: currentHeight,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    // MARK: - Registration Algorithm

    private func estimateVerticalScrollOffset(
        prevSig: [UInt8],
        newSig: [UInt8],
        height h: Int
    ) -> (dy: Int, meanDiff: Double)? {
        // Check first if frame is practically unchanged in the central scrollable band
        let bandTop = max(4, Int(Double(h) * 0.18))
        let bandBottom = min(h - 4, Int(Double(h) * 0.62))
        guard bandBottom - bandTop >= 12 else { return nil }

        let zeroDiff = bandMeanAbsDiff(prevSig: prevSig, newSig: newSig, bandTop: bandTop, bandBottom: bandBottom, dy: 0)
        if zeroDiff < 1.8 {
            return (0, zeroDiff)
        }

        // Verify the reference band has enough visual texture so blank space does not misfire
        let texture = bandRowContrast(sig: newSig, bandTop: bandTop, bandBottom: bandBottom)
        let maxShift = min(h - bandBottom - 2, Int(Double(h) * 0.72))
        guard maxShift >= 3 else { return nil }

        // Coarse scan step = 3, then fine 1-px refinement around top candidates
        var bestDy = 0
        var bestScore = Double.greatestFiniteMagnitude

        var coarseCandidates: [(Int, Double)] = []
        var dy = 2
        while dy <= maxShift {
            let diff = bandMeanAbsDiff(prevSig: prevSig, newSig: newSig, bandTop: bandTop, bandBottom: bandBottom, dy: dy)
            coarseCandidates.append((dy, diff))
            dy += 3
        }
        coarseCandidates.sort { $0.1 < $1.1 }

        for (centerDy, _) in coarseCandidates.prefix(4) {
            let lo = max(1, centerDy - 3)
            let hi = min(maxShift, centerDy + 3)
            for candidate in lo...hi {
                let diff = bandMeanAbsDiff(prevSig: prevSig, newSig: newSig, bandTop: bandTop, bandBottom: bandBottom, dy: candidate)
                if diff < bestScore {
                    bestScore = diff
                    bestDy = candidate
                }
            }
        }

        let threshold = texture < 3.0 ? 6.0 : 22.0
        guard bestDy > 0, bestScore <= threshold else {
            return nil
        }
        return (bestDy, bestScore)
    }

    private func detectStickyFooterRows(prevSig: [UInt8], newSig: [UInt8], height h: Int, dy: Int) -> Int {
        guard dy >= 6 else { return 0 }
        let maxFooter = min(Int(Double(h) * 0.22), h - dy - 8)
        guard maxFooter >= 4 else { return 0 }

        var stickyRows = 0
        for offsetFromBottom in 0..<maxFooter {
            let row = h - 1 - offsetFromBottom
            let rowDiff = singleRowMeanAbsDiff(prevSig: prevSig, newSig: newSig, rowA: row, rowB: row)
            let shiftedDiff = singleRowMeanAbsDiff(prevSig: prevSig, newSig: newSig, rowA: min(h - 1, row), rowB: max(0, row - dy))
            // Sticky row stays identical in-place while differing from scrolled content
            if rowDiff < 2.2 && shiftedDiff > 5.0 {
                stickyRows += 1
            } else if stickyRows > 0 {
                break
            }
        }
        return stickyRows
    }

    private func bandMeanAbsDiff(
        prevSig: [UInt8],
        newSig: [UInt8],
        bandTop: Int,
        bandBottom: Int,
        dy: Int
    ) -> Double {
        var sum: Int = 0
        var count: Int = 0
        let step = max(1, (bandBottom - bandTop) / 48)
        var r = bandTop
        while r < bandBottom {
            let prevRow = r + dy
            let baseNew = r * sampleCols
            let basePrev = prevRow * sampleCols
            for c in 0..<sampleCols {
                sum += abs(Int(newSig[baseNew + c]) - Int(prevSig[basePrev + c]))
            }
            count += sampleCols
            r += step
        }
        return count > 0 ? Double(sum) / Double(count) : 255.0
    }

    private func singleRowMeanAbsDiff(prevSig: [UInt8], newSig: [UInt8], rowA: Int, rowB: Int) -> Double {
        var sum = 0
        let baseA = rowA * sampleCols
        let baseB = rowB * sampleCols
        for c in 0..<sampleCols {
            sum += abs(Int(prevSig[baseA + c]) - Int(newSig[baseB + c]))
        }
        return Double(sum) / Double(sampleCols)
    }

    private func bandRowContrast(sig: [UInt8], bandTop: Int, bandBottom: Int) -> Double {
        var diffSum = 0
        var count = 0
        for r in bandTop..<(bandBottom - 1) {
            let base0 = r * sampleCols
            let base1 = (r + 1) * sampleCols
            for c in 0..<sampleCols {
                diffSum += abs(Int(sig[base0 + c]) - Int(sig[base1 + c]))
            }
            count += sampleCols
        }
        return count > 0 ? Double(diffSum) / Double(count) : 0
    }

    /// Extracts top-left row-major RGBA pixels from `CGImage`.
    private static func extractTopLeftRGBA(from image: CGImage) -> [UInt8]? {
        let w = image.width
        let h = image.height
        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: h * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

        let ok = buffer.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else {
                return false
            }
            // CGContext draws image upright into top-left row 0 of `data`!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? buffer : nil
    }

    private static func computeInteriorLumaGrid(rgba: [UInt8], width: Int, height: Int, cols: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: height * cols)
        let minX = Int(Double(width) * 0.08)
        let maxX = max(minX + 1, Int(Double(width) * 0.90))
        let spanX = max(1, maxX - minX)

        for r in 0..<height {
            let rowByteOffset = r * width * 4
            let outRow = r * cols
            for c in 0..<cols {
                let x = min(width - 1, minX + (c * spanX) / cols)
                let px = rowByteOffset + x * 4
                let luma = (77 * Int(rgba[px]) + 150 * Int(rgba[px + 1]) + 29 * Int(rgba[px + 2])) >> 8
                out[outRow + c] = UInt8(clamping: luma)
            }
        }
        return out
    }
}
