import Foundation
import AppKit
import CoreGraphics
import NaturalLanguage

#if canImport(Translation)
import Translation
#endif

#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - 1. Smart Entity Detection (URLs, Emails, Phones, Addresses, Dates, Amounts, HEX Colors)

public enum SmartEntityKind: String, CaseIterable, Codable, Sendable {
    case url
    case email
    case phone
    case address
    case date
    case amount
    case hexColor

    public var localizedName: String {
        switch self {
        case .url: return "Lien Web"
        case .email: return "E-mail"
        case .phone: return "Téléphone"
        case .address: return "Adresse"
        case .date: return "Date / RDV"
        case .amount: return "Montant"
        case .hexColor: return "Couleur HEX"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .url: return "safari"
        case .email: return "envelope"
        case .phone: return "phone"
        case .address: return "map"
        case .date: return "calendar"
        case .amount: return "eurosign.circle"
        case .hexColor: return "paintpalette"
        }
    }

    public var primaryActionTitle: String {
        switch self {
        case .url: return "Ouvrir"
        case .email: return "Écrire"
        case .phone: return "Appeler"
        case .address: return "Plans"
        case .date: return "Calendrier"
        case .amount: return "Copier nombre"
        case .hexColor: return "Copier HEX"
        }
    }
}

public struct DetectedSmartEntity: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: SmartEntityKind
    public let displayValue: String
    public let actionablePayload: String

    public init(
        id: UUID = UUID(),
        kind: SmartEntityKind,
        displayValue: String,
        actionablePayload: String
    ) {
        self.id = id
        self.kind = kind
        self.displayValue = displayValue
        self.actionablePayload = actionablePayload
    }
}

// MARK: - 2. Smart Summary ("Dégager les points clés") Models

public enum SummaryEngineSource: String, Codable, Sendable {
    case appleIntelligence = "Apple Intelligence (Local)"
    case naturalLanguage = "NaturalLanguage (Extractif Local)"
}

public struct SmartSummaryResult: Equatable, Sendable {
    public let synthesis: String
    public let keyPoints: [String]
    public let actionItems: [String]
    public let engineSource: SummaryEngineSource
    public let processingMilliseconds: Int
    public let detectedEntities: [DetectedSmartEntity]

    public init(
        synthesis: String,
        keyPoints: [String],
        actionItems: [String],
        engineSource: SummaryEngineSource,
        processingMilliseconds: Int,
        detectedEntities: [DetectedSmartEntity]
    ) {
        self.synthesis = synthesis
        self.keyPoints = keyPoints
        self.actionItems = actionItems
        self.engineSource = engineSource
        self.processingMilliseconds = processingMilliseconds
        self.detectedEntities = detectedEntities
    }

    public var formattedMarkdown: String {
        var sections: [String] = []
        if !synthesis.isEmpty {
            sections.append("### Synthèse\n\(synthesis)")
        }
        if !keyPoints.isEmpty {
            let bullets = keyPoints.map { "- \($0)" }.joined(separator: "\n")
            sections.append("### Points clés\n\(bullets)")
        }
        if !actionItems.isEmpty {
            let tasks = actionItems.map { "- [ ] \($0)" }.joined(separator: "\n")
            sections.append("### Actions à effectuer\n\(tasks)")
        }
        return sections.joined(separator: "\n\n")
    }
}

// MARK: - 3. On-Image Translation Models

public struct TranslatedTextBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let originalBlock: OCRTextBlock
    public var translatedText: String

    public init(id: UUID = UUID(), originalBlock: OCRTextBlock, translatedText: String) {
        self.id = id
        self.originalBlock = originalBlock
        self.translatedText = translatedText
    }
}

public struct SupportedTranslationLanguage: Identifiable, Equatable, Hashable, Sendable {
    public let code: String
    public let localizedName: String
    public var id: String { code }

    public static let catalog: [SupportedTranslationLanguage] = [
        SupportedTranslationLanguage(code: "fr", localizedName: "Français"),
        SupportedTranslationLanguage(code: "en", localizedName: "Anglais"),
        SupportedTranslationLanguage(code: "es", localizedName: "Espagnol"),
        SupportedTranslationLanguage(code: "de", localizedName: "Allemand"),
        SupportedTranslationLanguage(code: "it", localizedName: "Italien"),
        SupportedTranslationLanguage(code: "pt", localizedName: "Portugais"),
        SupportedTranslationLanguage(code: "nl", localizedName: "Néerlandais"),
        SupportedTranslationLanguage(code: "tr", localizedName: "Turc"),
        SupportedTranslationLanguage(code: "ar", localizedName: "Arabe"),
        SupportedTranslationLanguage(code: "ja", localizedName: "Japonais"),
        SupportedTranslationLanguage(code: "zh-Hans", localizedName: "Chinois simplifié")
    ]
}

public struct ImageTranslationOutcome: Sendable {
    public let sourceLanguageCode: String
    public let targetLanguageCode: String
    public let blocks: [TranslatedTextBlock]
    public let fullOriginalText: String
    public let fullTranslatedText: String
    public let overlaidImage: CGImage
    public let detectedEntities: [DetectedSmartEntity]
    public let processingMilliseconds: Int
    public let requiresSystemLanguageDownload: Bool
}

// MARK: - 4. Unified Local Intelligence Engine

public enum IntelligenceEngine {

    // MARK: Language Identification

    public static func detectDominantLanguageCode(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "en" }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [
            .english, .french, .spanish, .german, .italian,
            .portuguese, .dutch, .turkish, .arabic, .japanese, .simplifiedChinese
        ]
        recognizer.processString(trimmed)

        let hypotheses = recognizer.languageHypotheses(withMaximum: 4)
        if trimmed.count < 48,
           let top = hypotheses.max(by: { $0.value < $1.value }),
           top.key != .english && top.key != .french && top.value < 0.78 {
            let enScore = hypotheses[.english] ?? 0
            let frScore = hypotheses[.french] ?? 0
            if max(enScore, frScore) >= 0.16 {
                return enScore >= frScore ? "en" : "fr"
            }
        }

        if let lang = recognizer.dominantLanguage, lang != .undetermined {
            let raw = lang.rawValue
            if raw.hasPrefix("zh") { return "zh-Hans" }
            return String(raw.prefix(2))
        }
        return "en"
    }

    public static func suggestedTargetLanguageCode(forSource sourceCode: String) -> String {
        if sourceCode.lowercased().hasPrefix("fr") {
            return "en"
        }
        return "fr"
    }

    // MARK: Contextual Smart Entity Detector

    public static func detectSmartEntities(in text: String) -> [DetectedSmartEntity] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [DetectedSmartEntity] = []
        var seenPayloads = Set<String>()

        func appendUnique(kind: SmartEntityKind, display: String, payload: String) {
            let key = "\(kind.rawValue)::\(payload.lowercased())"
            guard !seenPayloads.contains(key) else { return }
            seenPayloads.insert(key)
            results.append(DetectedSmartEntity(kind: kind, displayValue: display, actionablePayload: payload))
        }

        let nsText = trimmed as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        // 1. NSDataDetector for links, emails, phones, addresses, dates
        let checkingTypes: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .address, .date]
        if let detector = try? NSDataDetector(types: checkingTypes.rawValue) {
            for match in detector.matches(in: trimmed, options: [], range: fullRange) {
                let rawSnippet = nsText.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
                switch match.resultType {
                case .link:
                    if let url = match.url {
                        if url.scheme?.lowercased() == "mailto" {
                            let email = url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
                            appendUnique(kind: .email, display: email, payload: url.absoluteString)
                        } else {
                            appendUnique(kind: .url, display: rawSnippet, payload: url.absoluteString)
                        }
                    }
                case .phoneNumber:
                    if let phone = match.phoneNumber {
                        let cleanDigits = phone.filter { $0.isNumber || $0 == "+" }
                        if cleanDigits.count >= 8 {
                            appendUnique(kind: .phone, display: phone, payload: "tel:\(cleanDigits)")
                        }
                    }
                case .address:
                    if rawSnippet.count >= 8 {
                        appendUnique(kind: .address, display: rawSnippet.replacingOccurrences(of: "\n", with: ", "), payload: rawSnippet)
                    }
                case .date:
                    if let date = match.date {
                        let iso = ISO8601DateFormatter().string(from: date)
                        appendUnique(kind: .date, display: rawSnippet, payload: iso)
                    }
                default:
                    break
                }
            }
        }

        // 2. Monetary amounts (€, $, £, CHF, EUR, USD)
        let amountPattern = #"(?:[$€£]\s*\d{1,3}(?:[., ]\d{3})*(?:[.,]\d{1,2})?)|(?:\d{1,3}(?:[., ]\d{3})*(?:[.,]\d{1,2})?\s*(?:€|\$|£|(?:EUR|USD|CHF)\b))"#
        if let regex = try? NSRegularExpression(pattern: amountPattern, options: [.caseInsensitive]) {
            for m in regex.matches(in: trimmed, range: fullRange) {
                let raw = nsText.substring(with: m.range).trimmingCharacters(in: .whitespaces)
                let normalizedNumber = normalizeNumericAmount(raw)
                if !normalizedNumber.isEmpty {
                    appendUnique(kind: .amount, display: raw, payload: normalizedNumber)
                }
            }
        }

        // 3. HEX Colors (#RRGGBB)
        if let hexRegex = try? NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b"#) {
            for m in hexRegex.matches(in: trimmed, range: fullRange) {
                let hex = nsText.substring(with: m.range).uppercased()
                appendUnique(kind: .hexColor, display: hex, payload: hex)
            }
        }

        return Array(results.prefix(16))
    }

    private static func normalizeNumericAmount(_ raw: String) -> String {
        let filtered = raw.filter { $0.isNumber || $0 == "," || $0 == "." }
        guard !filtered.isEmpty else { return "" }
        // Handle European decimal comma (e.g. 1.249,90 or 149,90)
        if let lastComma = filtered.lastIndex(of: ","),
           let lastDot = filtered.lastIndex(of: ".") {
            if lastComma > lastDot {
                return filtered.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                return filtered.replacingOccurrences(of: ",", with: "")
            }
        } else if filtered.contains(",") {
            let parts = filtered.split(separator: ",")
            if parts.count == 2 && parts[1].count <= 2 {
                return filtered.replacingOccurrences(of: ",", with: ".")
            }
            return filtered.replacingOccurrences(of: ",", with: "")
        }
        return filtered
    }

    // MARK: - Smart Summary ("Dégager les points clés") — Apple Intelligence + NaturalLanguage Fallback

    public static func generateSmartSummary(
        for text: String,
        preferOnDeviceLLM: Bool = true
    ) async -> SmartSummaryResult {
        let start = DispatchTime.now()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let entities = detectSmartEntities(in: cleaned)

        guard !cleaned.isEmpty else {
            return SmartSummaryResult(
                synthesis: "Aucun texte exploitable n'a été détecté dans cette capture.",
                keyPoints: [],
                actionItems: [],
                engineSource: .naturalLanguage,
                processingMilliseconds: 0,
                detectedEntities: []
            )
        }

        #if canImport(FoundationModels)
        if preferOnDeviceLLM, #available(macOS 26.0, *) {
            if SystemLanguageModel.default.isAvailable {
                if let llmSummary = try? await summarizeWithAppleIntelligence(text: cleaned) {
                    let ms = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
                    return SmartSummaryResult(
                        synthesis: llmSummary.synthesis,
                        keyPoints: llmSummary.keyPoints,
                        actionItems: llmSummary.actionItems,
                        engineSource: .appleIntelligence,
                        processingMilliseconds: ms,
                        detectedEntities: entities
                    )
                }
            }
        }
        #endif

        let extractive = summarizeWithNaturalLanguage(text: cleaned)
        let ms = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        return SmartSummaryResult(
            synthesis: extractive.synthesis,
            keyPoints: extractive.keyPoints,
            actionItems: extractive.actionItems,
            engineSource: .naturalLanguage,
            processingMilliseconds: ms,
            detectedEntities: entities
        )
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func summarizeWithAppleIntelligence(
        text: String
    ) async throws -> (synthesis: String, keyPoints: [String], actionItems: [String]) {
        let instructions = """
        Tu es un assistant de synthèse local sur macOS. Réponds toujours en français clair et concis, sans inventer d'informations absentes du texte.
        Formate strictement ta réponse avec ces 3 sections exactes :
        SYNTHESE:
        Une phrase ou deux résumant l'essentiel.
        POINTS_CLES:
        - Point clé 1
        - Point clé 2
        ACTIONS:
        - Action concrète ou échéance détectée (ou "Aucune action requise" s'il n'y en a pas)
        """
        let session = LanguageModelSession(instructions: instructions)
        let clippedInput = String(text.prefix(6_000))
        let response = try await session.respond(to: "Analyse et résume ce texte extrait d'une capture d'écran :\n\n\(clippedInput)")
        return parseStructuredSummaryResponse(response.content, fallbackText: text)
    }
    #endif

    public static func parseStructuredSummaryResponse(
        _ rawOutput: String,
        fallbackText: String
    ) -> (synthesis: String, keyPoints: [String], actionItems: [String]) {
        enum Section { case none, synthesis, points, actions }
        var current: Section = .none
        var synthesisLines: [String] = []
        var points: [String] = []
        var actions: [String] = []

        for rawLine in rawOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let upper = line.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).uppercased()

            if upper.hasPrefix("SYNTHESE") || upper.hasPrefix("### SYNTHESE") || upper.hasPrefix("**SYNTHESE") {
                current = .synthesis
                let inline = line.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
                if !inline.isEmpty { synthesisLines.append(inline) }
                continue
            }
            if upper.hasPrefix("POINTS_CLES") || upper.hasPrefix("POINTS CLES") || upper.hasPrefix("### POINTS") || upper.hasPrefix("**POINTS") {
                current = .points
                continue
            }
            if upper.hasPrefix("ACTIONS") || upper.hasPrefix("### ACTIONS") || upper.hasPrefix("**ACTIONS") {
                current = .actions
                continue
            }

            let cleanedBullet = line
                .replacingOccurrences(of: #"^[-•*]\s*(\[[ xX]\]\s*)?"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !cleanedBullet.isEmpty else { continue }

            switch current {
            case .synthesis, .none:
                synthesisLines.append(cleanedBullet)
            case .points:
                points.append(cleanedBullet)
            case .actions:
                let norm = cleanedBullet.lowercased()
                if !norm.contains("aucune action") && norm != "aucune" && norm != "néant" {
                    actions.append(cleanedBullet)
                }
            }
        }

        let finalSynthesis = synthesisLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if finalSynthesis.isEmpty && points.isEmpty {
            return summarizeWithNaturalLanguage(text: fallbackText)
        }
        if points.isEmpty {
            let fallback = summarizeWithNaturalLanguage(text: fallbackText)
            points = fallback.keyPoints
        }
        return (
            finalSynthesis.isEmpty ? (points.first ?? "") : finalSynthesis,
            Array(points.prefix(6)),
            Array(actions.prefix(5))
        )
    }

    /// Deterministic local extractive summarizer powered by `NaturalLanguage` (`NLTokenizer` + lexical TF scoring + action cue detection).
    public static func summarizeWithNaturalLanguage(
        text: String
    ) -> (synthesis: String, keyPoints: [String], actionItems: [String]) {
        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.string = text

        var sentences: [String] = []
        sentenceTokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range]
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count >= 12 {
                sentences.append(s)
            }
            return true
        }

        if sentences.isEmpty {
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            sentences = lines
        }

        guard !sentences.isEmpty else {
            return ("Texte trop court pour être résumé.", [], [])
        }

        // Word frequency scoring ignoring short stop-words
        let stopWords: Set<String> = [
            "le", "la", "les", "un", "une", "des", "de", "du", "et", "ou", "en", "dans", "sur", "pour", "avec", "par",
            "est", "sont", "ce", "cet", "cette", "ces", "qui", "que", "aux", "pas", "plus", "vous", "nous", "ils",
            "the", "and", "for", "that", "this", "with", "from", "are", "was", "were", "will", "have", "has", "not"
        ]
        let wordTokenizer = NLTokenizer(unit: .word)
        var freq: [String: Int] = [:]
        wordTokenizer.string = text.lowercased()
        wordTokenizer.enumerateTokens(in: wordTokenizer.string!.startIndex..<wordTokenizer.string!.endIndex) { r, _ in
            let w = String(wordTokenizer.string![r])
            if w.count >= 3 && !stopWords.contains(w) {
                freq[w, default: 0] += 1
            }
            return true
        }

        var scored: [(index: Int, sentence: String, score: Double)] = []
        for (idx, sentence) in sentences.enumerated() {
            var score = idx == 0 ? 2.5 : 0.0 // Lead sentence bonus
            let lower = sentence.lowercased()
            wordTokenizer.string = lower
            var wordCount = 0
            wordTokenizer.enumerateTokens(in: lower.startIndex..<lower.endIndex) { r, _ in
                let w = String(lower[r])
                if let f = freq[w] {
                    score += Double(f)
                }
                wordCount += 1
                return true
            }
            let norm = max(4.0, Double(wordCount))
            scored.append((idx, sentence, score / norm))
        }

        let topCount = min(4, sentences.count)
        let topRanked = scored
            .sorted { $0.score > $1.score }
            .prefix(topCount)
            .sorted { $0.index < $1.index }

        let synthesis = topRanked.first?.sentence ?? sentences[0]
        let keyPoints = topRanked.map(\.sentence)

        // Action item detection (FR + EN obligation/deadline verbs & markers)
        let actionCues = [
            "doit", "devra", "merci de", "veuillez", "à faire", "todo", "avant ", "d'ici ", "impératif",
            "envoyer", "soumettre", "valider", "confirmer", "répondre", "appeler", "payer", "échéance", "deadline",
            "must", "please", "should", "submit", "due ", "by friday", "by monday", "action required"
        ]
        var actionItems: [String] = []
        for s in sentences {
            let low = s.lowercased()
            if actionCues.contains(where: { low.contains($0) }) {
                actionItems.append(s)
            }
        }

        return (synthesis, keyPoints, Array(actionItems.prefix(5)))
    }

    // MARK: - Native Local Translation + Direct On-Image Layout Overlay

    /// Merges horizontally adjacent words and vertically consecutive lines of the same visual paragraph or multi-line heading
    /// while preserving distinct columns, tables, font-size hierarchy (title vs body vs caption), and bullet items.
    public static func coalesceBlocksIntoLayoutParagraphs(_ rawBlocks: [OCRTextBlock]) -> [OCRTextBlock] {
        guard rawBlocks.count > 1 else { return rawBlocks }

        // Step 1: Group into horizontal rows and merge adjacent intra-line segments (keeping separate table columns split)
        let rawRows = VisionEngine.groupBlocksIntoRows(rawBlocks)
        var mergedRows: [[OCRTextBlock]] = []

        for row in rawRows {
            guard var current = row.first else { continue }
            var lineCells: [OCRTextBlock] = []
            for next in row.dropFirst() {
                let maxH = max(current.pixelRect.height, next.pixelRect.height)
                let minH = min(current.pixelRect.height, next.pixelRect.height)
                let gapX = next.pixelRect.minX - current.pixelRect.maxX
                if minH / max(1, maxH) >= 0.68 && gapX <= maxH * 1.65 {
                    current = OCRTextBlock(
                        id: current.id,
                        text: current.text + " " + next.text,
                        confidence: min(current.confidence, next.confidence),
                        pixelRect: current.pixelRect.union(next.pixelRect),
                        lineCount: 1
                    )
                } else {
                    lineCells.append(current)
                    current = next
                }
            }
            lineCells.append(current)
            mergedRows.append(lineCells)
        }

        // Step 2: Coalesce vertically consecutive single-column lines that share typography & paragraph leading
        struct ParagraphAcc {
            var block: OCRTextBlock
            var totalLineHeight: CGFloat
            var lastLineRect: CGRect
        }

        var output: [OCRTextBlock] = []
        var activeAcc: ParagraphAcc?

        func flushActive() {
            if let acc = activeAcc {
                output.append(acc.block)
                activeAcc = nil
            }
        }

        for row in mergedRows {
            // Multi-column rows (tables, navbars, side-by-side badges) stay independent cells
            if row.count > 1 {
                flushActive()
                output.append(contentsOf: row)
                continue
            }

            guard let line = row.first else { continue }
            let trimmedNext = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let startsBullet = trimmedNext.range(of: #"^(?:[•\-*▪▸]|\d+[.)])\s+"#, options: .regularExpression) != nil

            if var acc = activeAcc, !startsBullet {
                let avgH = acc.totalLineHeight / CGFloat(max(1, acc.block.lineCount))
                let nextH = line.pixelRect.height
                let heightRatio = min(avgH, nextH) / max(1, max(avgH, nextH))
                let verticalGap = line.pixelRect.minY - acc.lastLineRect.maxY
                let maxAllowedGap = max(avgH, nextH) * 0.82
                let leftAligned = abs(line.pixelRect.minX - acc.block.pixelRect.minX) <= avgH * 1.85
                let centerAligned = abs(line.pixelRect.midX - acc.block.pixelRect.midX) <= avgH * 1.35

                if heightRatio >= 0.74
                    && verticalGap >= -max(avgH, nextH) * 0.35
                    && verticalGap <= maxAllowedGap
                    && (leftAligned || centerAligned) {
                    let combinedText = joinWrappedLines(acc.block.text, trimmedNext)
                    acc.block = OCRTextBlock(
                        id: acc.block.id,
                        text: combinedText,
                        confidence: min(acc.block.confidence, line.confidence),
                        pixelRect: acc.block.pixelRect.union(line.pixelRect),
                        lineCount: acc.block.lineCount + 1
                    )
                    acc.totalLineHeight += nextH
                    acc.lastLineRect = line.pixelRect
                    activeAcc = acc
                    continue
                }
            }

            flushActive()
            activeAcc = ParagraphAcc(
                block: line,
                totalLineHeight: line.pixelRect.height,
                lastLineRect: line.pixelRect
            )
        }

        flushActive()
        return output
    }

    private static func joinWrappedLines(_ upperRaw: String, _ lowerRaw: String) -> String {
        let upper = upperRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = lowerRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !upper.isEmpty else { return lower }
        guard !lower.isEmpty else { return upper }

        if upper.hasSuffix("-") && upper.count >= 2 {
            let lastToken = upper.split(separator: " ").last.map(String.init) ?? upper
            let stemBeforeTrailingDash = String(lastToken.dropLast())
            // Compound proper nouns like "Mar-a-" + "Lago" or capitalized second part keep their hyphen
            if stemBeforeTrailingDash.contains("-") || (lower.first?.isUppercase == true) {
                return upper + lower
            }
            // Soft line-wrap hyphenation ("wash-" + "ington" -> "washington")
            return String(upper.dropLast()) + lower
        }
        return upper + " " + lower
    }

    public static func translateCapturedImage(
        _ cgImage: CGImage,
        ocrResult: OCRAnalysisResult? = nil,
        sourceLanguageOverride: String? = nil,
        targetLanguageCode: String? = nil
    ) async throws -> ImageTranslationOutcome {
        let start = DispatchTime.now()
        let analysis = ocrResult ?? VisionEngine.analyzeTextAndBarcodes(in: cgImage, includeBarcodes: false)
        let semanticBlocks = coalesceBlocksIntoLayoutParagraphs(analysis.blocks)
        let semanticOriginalText = semanticBlocks.map(\.text).joined(separator: "\n\n")

        var sourceCode = sourceLanguageOverride ?? detectDominantLanguageCode(for: semanticOriginalText)
        let targetCode = targetLanguageCode ?? suggestedTargetLanguageCode(forSource: sourceCode)
        if sourceCode.caseInsensitiveCompare(targetCode) == .orderedSame {
            sourceCode = targetCode.lowercased().hasPrefix("fr") ? "en" : "fr"
        }

        guard !semanticBlocks.isEmpty else {
            return ImageTranslationOutcome(
                sourceLanguageCode: sourceCode,
                targetLanguageCode: targetCode,
                blocks: [],
                fullOriginalText: "",
                fullTranslatedText: "",
                overlaidImage: cgImage,
                detectedEntities: [],
                processingMilliseconds: 0,
                requiresSystemLanguageDownload: false
            )
        }

        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            let srcLang = Locale.Language(identifier: sourceCode)
            let dstLang = Locale.Language(identifier: targetCode)
            let availability = LanguageAvailability()
            let status = await availability.status(from: srcLang, to: dstLang)

            if status == .installed {
                let session = TranslationSession(installedSource: srcLang, target: dstLang)
                let requests = semanticBlocks.enumerated().map { idx, block in
                    TranslationSession.Request(sourceText: block.text, clientIdentifier: "\(idx)")
                }
                let responses = try await session.translations(from: requests)
                var map: [Int: String] = [:]
                for resp in responses {
                    if let cid = resp.clientIdentifier, let idx = Int(cid) {
                        map[idx] = resp.targetText
                    }
                }

                let translatedBlocks: [TranslatedTextBlock] = semanticBlocks.enumerated().map { idx, block in
                    TranslatedTextBlock(originalBlock: block, translatedText: map[idx] ?? block.text)
                }
                return finalizeTranslationOutcome(
                    baseImage: cgImage,
                    sourceCode: sourceCode,
                    targetCode: targetCode,
                    translatedBlocks: translatedBlocks,
                    fullOriginalText: semanticOriginalText,
                    startTime: start,
                    requiresDownload: false
                )
            } else if status == .supported {
                // Language pair supported by Apple Translation but pack not downloaded yet -> signal UI to trigger `.translationTask` download
                let placeholder = semanticBlocks.map { TranslatedTextBlock(originalBlock: $0, translatedText: $0.text) }
                return ImageTranslationOutcome(
                    sourceLanguageCode: sourceCode,
                    targetLanguageCode: targetCode,
                    blocks: placeholder,
                    fullOriginalText: semanticOriginalText,
                    fullTranslatedText: "",
                    overlaidImage: cgImage,
                    detectedEntities: detectSmartEntities(in: semanticOriginalText),
                    processingMilliseconds: 0,
                    requiresSystemLanguageDownload: true
                )
            }
        }
        #endif

        // Fallback signal for macOS 15 `.translationTask` UI session or macOS 14 notice
        let placeholder = semanticBlocks.map { TranslatedTextBlock(originalBlock: $0, translatedText: $0.text) }
        return ImageTranslationOutcome(
            sourceLanguageCode: sourceCode,
            targetLanguageCode: targetCode,
            blocks: placeholder,
            fullOriginalText: semanticOriginalText,
            fullTranslatedText: "",
            overlaidImage: cgImage,
            detectedEntities: detectSmartEntities(in: semanticOriginalText),
            processingMilliseconds: 0,
            requiresSystemLanguageDownload: true
        )
    }

    public static func finalizeTranslationOutcome(
        baseImage: CGImage,
        sourceCode: String,
        targetCode: String,
        translatedBlocks: [TranslatedTextBlock],
        fullOriginalText: String,
        startTime: DispatchTime = .now(),
        requiresDownload: Bool = false
    ) -> ImageTranslationOutcome {
        let overlaid = renderTranslatedOverlayImage(baseImage: baseImage, translatedBlocks: translatedBlocks) ?? baseImage
        // Group translated blocks in natural reading rows
        let syntheticOCR = translatedBlocks.map {
            OCRTextBlock(id: $0.id, text: $0.translatedText, confidence: 1.0, pixelRect: $0.originalBlock.pixelRect)
        }
        let rows = VisionEngine.groupBlocksIntoRows(syntheticOCR)
        let fullTranslated = rows.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
        let entities = detectSmartEntities(in: fullOriginalText + "\n" + fullTranslated)
        let ms = Int((DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds) / 1_000_000)

        return ImageTranslationOutcome(
            sourceLanguageCode: sourceCode,
            targetLanguageCode: targetCode,
            blocks: translatedBlocks,
            fullOriginalText: fullOriginalText,
            fullTranslatedText: fullTranslated,
            overlaidImage: overlaid,
            detectedEntities: entities,
            processingMilliseconds: ms,
            requiresSystemLanguageDownload: requiresDownload
        )
    }

    // MARK: - Flagship On-Image Layout-Preserving Translation Renderer

    /// Superposes translated text directly onto `baseImage` at each OCR block's exact position,
    /// sampling the local surrounding background color to seamlessly erase original glyphs and pick high-contrast typography.
    public static func renderTranslatedOverlayImage(
        baseImage: CGImage,
        translatedBlocks: [TranslatedTextBlock]
    ) -> CGImage? {
        let w = baseImage.width
        let h = baseImage.height
        guard w > 0, h > 0 else { return nil }

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Flip to top-left pixel coordinate space
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        let imageBounds = CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h))
        let allOriginalRects = translatedBlocks.map { $0.originalBlock.pixelRect }

        // Pass 1: Erase all original text blocks cleanly with their local perimeter background palette
        var blockPalettes: [UUID: (backgroundCGColor: CGColor, rgb: (Int, Int, Int), foregroundNSColor: NSColor)] = [:]
        for item in translatedBlocks {
            let text = item.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let eraseRect = item.originalBlock.pixelRect.insetBy(dx: -5, dy: -4).intersection(imageBounds)
            guard !eraseRect.isNull, eraseRect.width >= 8, eraseRect.height >= 8 else { continue }

            let palette = samplePerimeterBackgroundPalette(in: baseImage, aroundTopLeftRect: eraseRect)
            blockPalettes[item.id] = palette
            let corner = min(6, eraseRect.height * 0.18)
            let bgPath = CGPath(roundedRect: eraseRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

            ctx.saveGState()
            ctx.setFillColor(palette.backgroundCGColor)
            ctx.addPath(bgPath)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Pass 2: Typeset translated paragraphs & labels with adaptive whitespace margin expansion and zero-truncation fitting
        for (idx, item) in translatedBlocks.enumerated() {
            let text = item.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let palette = blockPalettes[item.id] else { continue }

            let baseRect = item.originalBlock.pixelRect.insetBy(dx: -3, dy: -3).intersection(imageBounds)
            guard !baseRect.isNull, baseRect.width >= 8, baseRect.height >= 8 else { continue }

            let expandedRect = expandRectIntoUniformTrailingBackground(
                baseRect,
                blockIndex: idx,
                allRects: allOriginalRects,
                in: baseImage,
                referenceRGB: palette.rgb,
                imageBounds: imageBounds
            )

            if expandedRect.width > baseRect.width + 2 {
                let corner = min(6, expandedRect.height * 0.18)
                let extraPath = CGPath(roundedRect: expandedRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
                ctx.saveGState()
                ctx.setFillColor(palette.backgroundCGColor)
                ctx.addPath(extraPath)
                ctx.fillPath()
                ctx.restoreGState()
            }

            drawAutoFittedTranslatedText(
                text,
                insideTopLeftRect: expandedRect.insetBy(dx: 2, dy: 1),
                originalLineCount: item.originalBlock.lineCount,
                foregroundColor: palette.foregroundNSColor,
                in: ctx
            )
        }

        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Safely extends a block's right margin into empty uniform background space (e.g. when French text is 25% longer than English)
    /// while stopping before any neighboring column, icon, border, or image edge.
    private static func expandRectIntoUniformTrailingBackground(
        _ rect: CGRect,
        blockIndex: Int,
        allRects: [CGRect],
        in image: CGImage,
        referenceRGB: (Int, Int, Int),
        imageBounds: CGRect
    ) -> CGRect {
        let maxExtra = min(max(rect.width * 0.55, 110), imageBounds.maxX - 6 - rect.maxX)
        guard maxExtra >= 8 else { return rect }

        var allowedMaxX = rect.maxX
        let step: CGFloat = 8
        var probeX = rect.maxX + step

        while probeX <= rect.maxX + maxExtra {
            let candidate = CGRect(x: rect.minX, y: rect.minY, width: probeX - rect.minX, height: rect.height)
            // Never collide with another text block on the page
            let collides = allRects.enumerated().contains { otherIdx, other in
                otherIdx != blockIndex && candidate.insetBy(dx: -6, dy: -2).intersects(other)
            }
            if collides { break }

            // Sample top, middle, and bottom pixels at `probeX` to ensure uniform background (no border, icon, or photo)
            let sampleYs = [
                max(0, min(CGFloat(image.height - 1), rect.minY + 2)),
                max(0, min(CGFloat(image.height - 1), rect.midY)),
                max(0, min(CGFloat(image.height - 1), rect.maxY - 2))
            ]
            var uniform = true
            for sy in sampleYs {
                guard let px = ScreenToolsEngine.sampleColor(in: image, pixelX: Int(probeX), pixelY: Int(sy)) else {
                    uniform = false
                    break
                }
                let diff = max(
                    abs(Int(px.red) - referenceRGB.0),
                    max(abs(Int(px.green) - referenceRGB.1), abs(Int(px.blue) - referenceRGB.2))
                )
                if diff > 22 {
                    uniform = false
                    break
                }
            }
            if !uniform { break }

            allowedMaxX = probeX
            probeX += step
        }

        // Also allow a modest downward breathing cushion into empty background below the paragraph if uniform
        var allowedMaxY = rect.maxY
        let extraBottom = min(max(6, rect.height * 0.16), imageBounds.maxY - 4 - rect.maxY)
        if extraBottom >= 4 {
            let testY = rect.maxY + extraBottom
            let candidateDown = CGRect(x: rect.minX, y: rect.minY, width: allowedMaxX - rect.minX, height: testY - rect.minY)
            let collidesDown = allRects.enumerated().contains { otherIdx, other in
                otherIdx != blockIndex && candidateDown.insetBy(dx: -2, dy: -3).intersects(other)
            }
            if !collidesDown,
               let midSample = ScreenToolsEngine.sampleColor(in: image, pixelX: Int(rect.midX), pixelY: min(image.height - 1, Int(testY))) {
                let diff = max(
                    abs(Int(midSample.red) - referenceRGB.0),
                    max(abs(Int(midSample.green) - referenceRGB.1), abs(Int(midSample.blue) - referenceRGB.2))
                )
                if diff <= 22 {
                    allowedMaxY = testY
                }
            }
        }

        return CGRect(
            x: rect.minX,
            y: rect.minY,
            width: allowedMaxX - rect.minX,
            height: allowedMaxY - rect.minY
        )
    }

    private static func samplePerimeterBackgroundPalette(
        in image: CGImage,
        aroundTopLeftRect rect: CGRect
    ) -> (backgroundCGColor: CGColor, rgb: (Int, Int, Int), foregroundNSColor: NSColor) {
        let probePoints: [CGPoint] = [
            CGPoint(x: rect.minX + 1, y: max(0, rect.minY - 2)),
            CGPoint(x: rect.midX, y: max(0, rect.minY - 2)),
            CGPoint(x: rect.maxX - 1, y: max(0, rect.minY - 2)),
            CGPoint(x: rect.minX + 1, y: min(CGFloat(image.height - 1), rect.maxY + 2)),
            CGPoint(x: rect.midX, y: min(CGFloat(image.height - 1), rect.maxY + 2)),
            CGPoint(x: rect.maxX - 1, y: min(CGFloat(image.height - 1), rect.maxY + 2)),
            CGPoint(x: max(0, rect.minX - 2), y: rect.midY),
            CGPoint(x: min(CGFloat(image.width - 1), rect.maxX + 2), y: rect.midY)
        ]

        var rList: [Int] = []
        var gList: [Int] = []
        var bList: [Int] = []

        for pt in probePoints {
            if let s = ScreenToolsEngine.sampleColor(in: image, pixelX: Int(pt.x), pixelY: Int(pt.y)) {
                rList.append(Int(s.red))
                gList.append(Int(s.green))
                bList.append(Int(s.blue))
            }
        }

        guard !rList.isEmpty else {
            return (CGColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 0.99), (245, 245, 247), .black)
        }

        rList.sort()
        gList.sort()
        bList.sort()
        let mid = rList.count / 2
        let medR = rList[mid]
        let medG = gList[mid]
        let medB = bList[mid]
        let r = CGFloat(medR) / 255.0
        let g = CGFloat(medG) / 255.0
        let b = CGFloat(medB) / 255.0

        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let fg: NSColor = lum < 0.52
            ? NSColor(srgbRed: 0.97, green: 0.98, blue: 1.0, alpha: 1.0)
            : NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)

        return (CGColor(srgbRed: r, green: g, blue: b, alpha: 0.99), (medR, medG, medB), fg)
    }

    private static func drawAutoFittedTranslatedText(
        _ text: String,
        insideTopLeftRect box: CGRect,
        originalLineCount: Int,
        foregroundColor: NSColor,
        in ctx: CGContext
    ) {
        guard box.width >= 6, box.height >= 6 else { return }
        let nsText = text as NSString
        let singleLineHeight = box.height / CGFloat(max(1, originalLineCount))
        let fontWeight: NSFont.Weight = singleLineHeight >= 28 ? .semibold : .regular

        let longestToken = text
            .components(separatedBy: .whitespacesAndNewlines)
            .max(by: { $0.count < $1.count }) ?? text

        var chosenAttrs: [NSAttributedString.Key: Any] = [:]
        var finalMeasured = CGRect.zero

        // Start from the natural original line height and step down by 0.5 pt until the entire wrapped text
        // AND its longest individual word fit inside `box` without ANY ellipsis or horizontal/vertical clipping.
        let maxStartSize = min(72, max(8.0, singleLineHeight * 0.80))
        let minFloorSize: CGFloat = 5.5
        var candidateSize = maxStartSize

        while candidateSize >= minFloorSize {
            let font = NSFont.systemFont(ofSize: candidateSize, weight: fontWeight)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.alignment = .left
            paragraph.lineSpacing = originalLineCount > 1 ? max(0.5, candidateSize * 0.08) : 0

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: foregroundColor,
                .paragraphStyle: paragraph
            ]
            if candidateSize <= 9.0 {
                attrs[.kern] = -0.2
            }

            // Measure against unconstrained height so we see the true full height of all wrapped lines!
            let measured = nsText.boundingRect(
                with: NSSize(width: box.width, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )
            let wordWidth = (longestToken as NSString).size(withAttributes: [.font: font]).width

            chosenAttrs = attrs
            finalMeasured = measured

            if ceil(measured.height) <= box.height * 1.04 && ceil(wordWidth) <= box.width * 1.02 {
                break
            }
            candidateSize -= (candidateSize > 16 ? 1.0 : 0.5)
        }

        let verticalOffset = originalLineCount == 1
            ? max(0, (box.height - finalMeasured.height) * 0.5)
            : max(0, min(4, (box.height - finalMeasured.height) * 0.25))

        // Give extra vertical draw buffer below `finalMeasured.height` and NEVER pass `.truncatesLastVisibleLine`!
        let drawRect = CGRect(
            x: box.minX,
            y: box.minY + verticalOffset,
            width: box.width + 2,
            height: max(box.height - verticalOffset + 6, ceil(finalMeasured.height) + 6)
        )

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        nsText.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: chosenAttrs)
        NSGraphicsContext.restoreGraphicsState()
    }
}
