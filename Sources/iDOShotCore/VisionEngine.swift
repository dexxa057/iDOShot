import Foundation
import CoreGraphics
import CoreImage
import Vision

public struct OCRTextBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let confidence: Float
    /// Top-left pixel coordinates inside the analyzed image.
    public let pixelRect: CGRect
    /// Number of visual text lines represented by this block (1 for single line, >1 when coalesced into a paragraph).
    public let lineCount: Int

    public init(id: UUID = UUID(), text: String, confidence: Float, pixelRect: CGRect, lineCount: Int = 1) {
        self.id = id
        self.text = text
        self.confidence = confidence
        self.pixelRect = pixelRect
        self.lineCount = max(1, lineCount)
    }
}

public struct DetectedBarcode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let payload: String
    public let symbology: String
    public let pixelRect: CGRect

    public init(id: UUID = UUID(), payload: String, symbology: String, pixelRect: CGRect) {
        self.id = id
        self.payload = payload
        self.symbology = symbology
        self.pixelRect = pixelRect
    }
}

public struct OCRAnalysisResult: Equatable, Sendable {
    public let blocks: [OCRTextBlock]
    public let barcodes: [DetectedBarcode]
    public let plainText: String
    public let markdownOutput: String
    public let tsvTableOutput: String?

    public init(
        blocks: [OCRTextBlock],
        barcodes: [DetectedBarcode],
        plainText: String,
        markdownOutput: String,
        tsvTableOutput: String?
    ) {
        self.blocks = blocks
        self.barcodes = barcodes
        self.plainText = plainText
        self.markdownOutput = markdownOutput
        self.tsvTableOutput = tsvTableOutput
    }

    public var isEmpty: Bool {
        plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && barcodes.isEmpty
    }
}

public enum RedactionKind: String, CaseIterable, Codable, Sendable {
    case face
    case email
    case phone
    case financialOrID
    case ipAddress
    case secretCode

    public var localizedName: String {
        switch self {
        case .face: return "Visage"
        case .email: return "Adresse e-mail"
        case .phone: return "Téléphone"
        case .financialOrID: return "Carte / IBAN / Numéro"
        case .ipAddress: return "Adresse IP"
        case .secretCode: return "Code / Mot de passe"
        }
    }
}

public struct RedactionRegion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: RedactionKind
    public let label: String
    public let pixelRect: CGRect
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        kind: RedactionKind,
        label: String,
        pixelRect: CGRect,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.pixelRect = pixelRect
        self.isEnabled = isEnabled
    }
}

public enum VisionEngine {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let warmUpLock = NSLock()
    private nonisolated(unsafe) static var didStartWarmUp = false

    /// Pre-warms Apple Vision's fast neural text recognition pipeline on a background thread at launch
    /// so the user's very first OCR / Translation / Summary capture executes in ~20–35 ms.
    public static func warmUp() {
        warmUpLock.lock()
        let alreadyStarted = didStartWarmUp
        didStartWarmUp = true
        warmUpLock.unlock()
        guard !alreadyStarted else { return }

        DispatchQueue.global(qos: .utility).async {
            guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: nil,
                      width: 128,
                      height: 64,
                      bitsPerComponent: 8,
                      bytesPerRow: 128 * 4,
                      space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return }
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 64))
            guard let dummy = ctx.makeImage() else { return }

            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .fast
            req.usesLanguageCorrection = true
            req.automaticallyDetectsLanguage = false
            req.recognitionLanguages = ["en-US", "fr-FR"]
            let handler = VNImageRequestHandler(cgImage: dummy, options: [:])
            try? handler.perform([req])
        }
    }

    // MARK: - Local OCR & Barcode Recognition

    /// Normalizes any `CGImage` (including sub-cropped `IOSurface` / BGRA / HDR DisplayP3 captures from `ScreenCaptureKit`)
    /// into a standalone 8-bit sRGB bitmap with background-matched quiet-zone padding, 2x upscaling on small web crops,
    /// and 64-px bucketed dimensions so Apple Neural Engine reuses compiled tensor plans without 50s MIL stalls.
    private static func prepareImageForVision(_ source: CGImage) -> (image: CGImage, scale: CGFloat, pad: CGFloat) {
        let origW = source.width
        let origH = source.height
        guard origW > 0, origH > 0 else { return (source, 1.0, 0.0) }

        let scale: CGFloat = (origH < 180 || origW < 320) ? 2.0 : 1.0
        let pad: CGFloat = 24.0
        let rawW = max(64, Int(ceil(CGFloat(origW) * scale + pad * 2)))
        let rawH = max(64, Int(ceil(CGFloat(origH) * scale + pad * 2)))
        let prepW = ((rawW + 63) / 64) * 64
        let prepH = ((rawH + 63) / 64) * 64

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: prepW,
            height: prepH,
            bitsPerComponent: 8,
            bytesPerRow: prepW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (source, 1.0, 0.0)
        }

        // Fill quiet-zone border with the corner background color so glyphs touching the crop edge have natural margin
        if let corner = ScreenToolsEngine.sampleColor(in: source, pixelX: 0, pixelY: 0) {
            ctx.setFillColor(corner.cgColor)
        } else {
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        }
        ctx.fill(CGRect(x: 0, y: 0, width: prepW, height: prepH))

        ctx.interpolationQuality = .high
        let drawH = CGFloat(origH) * scale
        // Place at top-left (x: pad, topOffset: pad) -> in bottom-left CGContext coordinates, y = prepH - pad - drawH
        let targetRect = CGRect(
            x: pad,
            y: CGFloat(prepH) - pad - drawH,
            width: CGFloat(origW) * scale,
            height: drawH
        )
        ctx.draw(source, in: targetRect)

        guard let normalized = ctx.makeImage() else {
            return (source, 1.0, 0.0)
        }
        return (normalized, scale, pad)
    }

    private static func makeHighContrastLuminanceImage(_ source: CGImage) -> CGImage? {
        let ci = CIImage(cgImage: source)
        guard let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        filter.setValue(1.55, forKey: kCIInputContrastKey)
        guard let out = filter.outputImage else { return nil }
        return ciContext.createCGImage(out, from: ci.extent)
    }

    public static func analyzeTextAndBarcodes(
        in cgImage: CGImage,
        recognitionLanguages: [String] = ["en-US", "fr-FR"],
        includeBarcodes: Bool = false
    ) -> OCRAnalysisResult {
        let origW = CGFloat(cgImage.width)
        let origH = CGFloat(cgImage.height)
        let origBounds = CGRect(x: 0, y: 0, width: origW, height: origH)

        let prepared = prepareImageForVision(cgImage)
        let prepW = CGFloat(prepared.image.width)
        let prepH = CGFloat(prepared.image.height)

        var textBlocks: [OCRTextBlock] = []
        var barcodes: [DetectedBarcode] = []

        func extractBlocks(from inputImage: CGImage, languageCorrection: Bool) -> [OCRTextBlock] {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .fast
            req.usesLanguageCorrection = languageCorrection
            if recognitionLanguages.isEmpty {
                req.automaticallyDetectsLanguage = true
            } else {
                req.automaticallyDetectsLanguage = false
                req.recognitionLanguages = recognitionLanguages
            }

            let handler = VNImageRequestHandler(cgImage: inputImage, options: [:])
            do {
                try handler.perform([req])
            } catch {
                return []
            }

            guard let observations = req.results else { return [] }
            var extracted: [OCRTextBlock] = []
            for obs in observations {
                guard let top = obs.topCandidates(1).first else { continue }
                let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let prepRect = visionBoxToTopLeftPixelRect(obs.boundingBox, imageWidth: prepW, imageHeight: prepH)
                let mapped = CGRect(
                    x: (prepRect.origin.x - prepared.pad) / prepared.scale,
                    y: (prepRect.origin.y - prepared.pad) / prepared.scale,
                    width: prepRect.width / prepared.scale,
                    height: prepRect.height / prepared.scale
                ).intersection(origBounds)

                let finalRect = (mapped.isNull || mapped.width < 2 || mapped.height < 2)
                    ? CGRect(x: 0, y: 0, width: origW, height: origH)
                    : mapped
                extracted.append(OCRTextBlock(text: trimmed, confidence: top.confidence, pixelRect: finalRect))
            }
            return extracted
        }

        // Pass 1: Blazing-fast (~20–35 ms) dictionary-corrected Latin OCR (avoids 60s macOS e5rt Code-13 ANE compiler bug!)
        textBlocks = extractBlocks(from: prepared.image, languageCorrection: true)

        // Pass 2: Raw character pass without dictionary filtering (rescues short UI labels / code / URLs)
        if textBlocks.isEmpty {
            textBlocks = extractBlocks(from: prepared.image, languageCorrection: false)
        }

        // Pass 3: High-contrast desaturated luminance pass (rescues blue-highlighted browser selections & low-contrast dark-mode text)
        if textBlocks.isEmpty, let hiContrast = makeHighContrastLuminanceImage(prepared.image) {
            textBlocks = extractBlocks(from: hiContrast, languageCorrection: false)
        }

        // Separate isolated barcode pass so a barcode error can never abort text OCR
        if includeBarcodes {
            let barcodeReq = VNDetectBarcodesRequest()
            barcodeReq.symbologies = [.qr, .ean13, .ean8, .code128, .pdf417, .aztec, .dataMatrix]
            let barcodeHandler = VNImageRequestHandler(cgImage: prepared.image, options: [:])
            try? barcodeHandler.perform([barcodeReq])

            if let codeObs = barcodeReq.results {
                for obs in codeObs {
                    guard let payload = obs.payloadStringValue, !payload.isEmpty else { continue }
                    let prepRect = visionBoxToTopLeftPixelRect(obs.boundingBox, imageWidth: prepW, imageHeight: prepH)
                    let mapped = CGRect(
                        x: (prepRect.origin.x - prepared.pad) / prepared.scale,
                        y: (prepRect.origin.y - prepared.pad) / prepared.scale,
                        width: prepRect.width / prepared.scale,
                        height: prepRect.height / prepared.scale
                    ).intersection(origBounds)
                    barcodes.append(DetectedBarcode(
                        payload: payload,
                        symbology: obs.symbology.rawValue.replacingOccurrences(of: "VNBarcodeSymbology", with: ""),
                        pixelRect: mapped.isNull ? origBounds : mapped
                    ))
                }
            }
        }

        // Sort reading order: top-to-bottom rows, then left-to-right within the same row
        let rows = groupBlocksIntoRows(textBlocks)
        let orderedBlocks = rows.flatMap { $0 }

        let plainLines = rows.map { row in
            row.map(\.text).joined(separator: "  ")
        }
        var plainText = plainLines.joined(separator: "\n")
        if plainText.isEmpty && !barcodes.isEmpty {
            plainText = barcodes.map(\.payload).joined(separator: "\n")
        }

        let tablePair = buildStructuredTableIfAligned(rows: rows)
        let markdown: String
        if let mdTable = tablePair?.markdown {
            markdown = mdTable
        } else {
            markdown = rows.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n\n")
        }

        return OCRAnalysisResult(
            blocks: orderedBlocks,
            barcodes: barcodes,
            plainText: plainText,
            markdownOutput: markdown,
            tsvTableOutput: tablePair?.tsv
        )
    }

    // MARK: - Smart Local Redaction (Faces + Sensitive PII)

    public static func detectSensitiveRegions(in cgImage: CGImage) -> [RedactionRegion] {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        var regions: [RedactionRegion] = []

        // 1. Face detection + fast PII OCR (~30 ms, avoiding ANE e5rt stall)
        let faceReq = VNDetectFaceRectanglesRequest()
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLevel = .fast
        textReq.usesLanguageCorrection = false
        textReq.automaticallyDetectsLanguage = false
        textReq.recognitionLanguages = ["fr-FR", "en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([faceReq, textReq])

        if let faces = faceReq.results {
            for (idx, face) in faces.enumerated() {
                let rect = visionBoxToTopLeftPixelRect(face.boundingBox, imageWidth: w, imageHeight: h)
                    .insetBy(dx: -6, dy: -6)
                    .intersection(CGRect(x: 0, y: 0, width: w, height: h))
                regions.append(RedactionRegion(kind: .face, label: "Visage #\(idx + 1)", pixelRect: rect))
            }
        }

        // 2. Sensitive PII patterns in recognized text
        if let textObs = textReq.results {
            for obs in textObs {
                guard let candidate = obs.topCandidates(1).first else { continue }
                let str = candidate.string
                for match in classifySensitiveMatches(in: str) {
                    // Tight sub-bounding-box when Vision can locate the substring
                    var subBox = obs.boundingBox
                    if let range = Range(match.nsRange, in: str),
                       let boxObs = try? candidate.boundingBox(for: range) {
                        subBox = boxObs.boundingBox
                    }
                    let pxRect = visionBoxToTopLeftPixelRect(subBox, imageWidth: w, imageHeight: h)
                        .insetBy(dx: -4, dy: -3)
                        .intersection(CGRect(x: 0, y: 0, width: w, height: h))
                    regions.append(RedactionRegion(kind: match.kind, label: match.maskedLabel, pixelRect: pxRect))
                }
            }
        }

        return regions
    }

    public struct SensitiveTextMatch: Equatable, Sendable {
        public let kind: RedactionKind
        public let nsRange: NSRange
        public let maskedLabel: String
    }

    public static func classifySensitiveMatches(in text: String) -> [SensitiveTextMatch] {
        var found: [SensitiveTextMatch] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return [] }

        let patterns: [(RedactionKind, String)] = [
            (.email, #"[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#),
            (.ipAddress, #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#),
            (.financialOrID, #"\b[A-Z]{2}\d{2}[A-Z0-9 ]{11,30}\b"#), // IBAN
            (.financialOrID, #"\b(?:\d[ -]*?){13,19}\b"#), // Card / long ID
            (.phone, #"(?:\+\d{1,3}[\s.-]?)?(?:\(?\d{2,4}\)?[\s.-]?){3,5}\d{2,4}"#),
            (.secretCode, #"(?i)\b(?:mot de passe|password|code|otp|token|secret|api[_-]?key)\s*[:=]\s*\S+"#)
        ]

        var coveredRanges: [NSRange] = []
        for (kind, pattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for m in regex.matches(in: text, range: fullRange) {
                let r = m.range
                if coveredRanges.contains(where: { NSIntersectionRange($0, r).length > 0 }) {
                    continue
                }
                let raw = nsText.substring(with: r).trimmingCharacters(in: .whitespaces)
                if kind == .phone {
                    let digitCount = raw.filter(\.isNumber).count
                    if digitCount < 8 || digitCount > 15 { continue }
                }
                coveredRanges.append(r)
                let preview = raw.count > 6 ? "\(raw.prefix(3))•••\(raw.suffix(2))" : "••••"
                found.append(SensitiveTextMatch(kind: kind, nsRange: r, maskedLabel: "\(kind.localizedName) (\(preview))"))
            }
        }
        return found
    }

    // MARK: - 1-Click Local Foreground Cutout (Background Removal)

    public static func removeBackground(from cgImage: CGImage) throws -> CGImage {
        let inputCI = CIImage(cgImage: cgImage)
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty else {
            throw NSError(
                domain: "iDOShot.VisionCutout",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Aucun sujet principal distinct n'a été détecté dans cette image."]
            )
        }

        let maskPixelBuffer = try observation.generateScaledMaskForImage(
            forInstances: observation.allInstances,
            from: handler
        )
        let maskCI = CIImage(cvPixelBuffer: maskPixelBuffer)
        let clearBG = CIImage(color: .clear).cropped(to: inputCI.extent)

        let blended = inputCI.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: clearBG,
            kCIInputMaskImageKey: maskCI
        ])

        guard let out = ciContext.createCGImage(blended, from: inputCI.extent) else {
            throw NSError(
                domain: "iDOShot.VisionCutout",
                code: 500,
                userInfo: [NSLocalizedDescriptionKey: "Échec du rendu PNG transparent."]
            )
        }
        return out
    }

    // MARK: - Geometry & Table Helpers

    public static func visionBoxToTopLeftPixelRect(
        _ box: CGRect,
        imageWidth: CGFloat,
        imageHeight: CGFloat
    ) -> CGRect {
        let x = box.origin.x * imageWidth
        let w = box.size.width * imageWidth
        let h = box.size.height * imageHeight
        let y = (1.0 - box.origin.y - box.size.height) * imageHeight
        return CGRect(x: x, y: y, width: w, height: h)
    }

    public static func groupBlocksIntoRows(_ blocks: [OCRTextBlock]) -> [[OCRTextBlock]] {
        guard !blocks.isEmpty else { return [] }
        let sortedByY = blocks.sorted { $0.pixelRect.midY < $1.pixelRect.midY }
        var rows: [[OCRTextBlock]] = []

        for block in sortedByY {
            if var lastRow = rows.last,
               let anchor = lastRow.first {
                let tolerance = max(anchor.pixelRect.height, block.pixelRect.height) * 0.55
                if abs(block.pixelRect.midY - anchor.pixelRect.midY) <= tolerance {
                    lastRow.append(block)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([block])
        }

        return rows.map { row in
            row.sorted { $0.pixelRect.minX < $1.pixelRect.minX }
        }
    }

    private static func buildStructuredTableIfAligned(rows: [[OCRTextBlock]]) -> (markdown: String, tsv: String)? {
        let multiColRows = rows.filter { $0.count >= 2 }
        guard rows.count >= 2, multiColRows.count >= 2 else { return nil }
        let maxCols = min(12, rows.map(\.count).max() ?? 0)
        guard maxCols >= 2 else { return nil }

        let tsvLines = rows.map { row in
            row.map { $0.text.replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t")
        }
        let tsv = tsvLines.joined(separator: "\n")

        var mdLines: [String] = []
        for (idx, row) in rows.enumerated() {
            var cells = row.map { $0.text.replacingOccurrences(of: "|", with: "\\|") }
            while cells.count < maxCols { cells.append("") }
            mdLines.append("| " + cells.prefix(maxCols).joined(separator: " | ") + " |")
            if idx == 0 {
                let sep = Array(repeating: "---", count: maxCols).joined(separator: " | ")
                mdLines.append("| " + sep + " |")
            }
        }
        return (mdLines.joined(separator: "\n"), tsv)
    }
}
