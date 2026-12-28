import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public extension Notification.Name {
    static let iDOShotLibraryDidChange = Notification.Name("com.idoshot.macos.libraryDidChange")
    static let iDOShotClipboardDidChange = Notification.Name("com.idoshot.macos.clipboardDidChange")
}

public enum LibraryItemKind: String, Codable, CaseIterable, Sendable {
    case screenshot
    case scrollCapture
    case cutout
    case recordingVideo
    case recordingGIF

    public var localizedBadge: String {
        switch self {
        case .screenshot: return "Capture"
        case .scrollCapture: return "Défilante"
        case .cutout: return "Détourage"
        case .recordingVideo: return "Vidéo MP4"
        case .recordingGIF: return "GIF"
        }
    }
}

public struct LibraryItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public let kind: LibraryItemKind
    public let fileName: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let byteSize: Int64
    public let createdAt: Date
    public var isFavorite: Bool
    public var recognizedText: String

    public init(
        id: UUID = UUID(),
        title: String,
        kind: LibraryItemKind,
        fileName: String,
        pixelWidth: Int,
        pixelHeight: Int,
        byteSize: Int64,
        createdAt: Date = Date(),
        isFavorite: Bool = false,
        recognizedText: String = ""
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteSize = byteSize
        self.createdAt = createdAt
        self.isFavorite = isFavorite
        self.recognizedText = recognizedText
    }
}

public enum ClipboardEntryKind: String, Codable, CaseIterable, Sendable {
    case text
    case link
    case image

    public var localizedName: String {
        switch self {
        case .text: return "Texte"
        case .link: return "Lien"
        case .image: return "Image"
        }
    }
}

public struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: ClipboardEntryKind
    public let textContent: String?
    public let imageFileName: String?
    public let sourceAppName: String?
    public let sourceBundleID: String?
    public let byteSize: Int64
    public let createdAt: Date
    public var isFavorite: Bool

    public init(
        id: UUID = UUID(),
        kind: ClipboardEntryKind,
        textContent: String?,
        imageFileName: String?,
        sourceAppName: String?,
        sourceBundleID: String?,
        byteSize: Int64,
        createdAt: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.textContent = textContent
        self.imageFileName = imageFileName
        self.sourceAppName = sourceAppName
        self.sourceBundleID = sourceBundleID
        self.byteSize = byteSize
        self.createdAt = createdAt
        self.isFavorite = isFavorite
    }

    public var previewTitle: String {
        if let txt = textContent?.trimmingCharacters(in: .whitespacesAndNewlines), !txt.isEmpty {
            return String(txt.prefix(160))
        }
        return kind == .image ? "Image copiée" : "Élément copié"
    }
}

public final class LibraryStore: @unchecked Sendable {
    public static let shared = LibraryStore()

    public let baseDirectoryURL: URL
    public let mediaDirectoryURL: URL
    public let clipboardDirectoryURL: URL

    private let libraryIndexURL: URL
    private let clipboardIndexURL: URL
    private let lock = NSLock()
    private var itemsCache: [LibraryItem] = []
    private var clipboardCache: [ClipboardEntry] = []
    public var maxClipboardItems: Int

    public init(baseDirectoryURL: URL? = nil, maxClipboardItems: Int = 500) {
        let root: URL
        if let baseDirectoryURL {
            root = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            root = appSupport.appendingPathComponent("iDOShot", isDirectory: true)
        }
        self.baseDirectoryURL = root
        self.mediaDirectoryURL = root.appendingPathComponent("Media", isDirectory: true)
        self.clipboardDirectoryURL = root.appendingPathComponent("Clipboard", isDirectory: true)
        self.libraryIndexURL = root.appendingPathComponent("library_index.json")
        self.clipboardIndexURL = root.appendingPathComponent("clipboard_index.json")
        self.maxClipboardItems = max(10, maxClipboardItems)

        try? FileManager.default.createDirectory(at: mediaDirectoryURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: clipboardDirectoryURL, withIntermediateDirectories: true)

        self.itemsCache = Self.loadJSON([LibraryItem].self, from: libraryIndexURL) ?? []
        self.clipboardCache = Self.loadJSON([ClipboardEntry].self, from: clipboardIndexURL) ?? []
    }

    // MARK: - Library Management

    public func allItems() -> [LibraryItem] {
        lock.lock()
        defer { lock.unlock() }
        return itemsCache
    }

    public func fileURL(for item: LibraryItem) -> URL {
        mediaDirectoryURL.appendingPathComponent(item.fileName)
    }

    @discardableResult
    public func saveImage(
        _ cgImage: CGImage,
        title: String? = nil,
        kind: LibraryItemKind = .screenshot,
        format: ExportImageFormat = .png,
        jpegQuality: Double = 0.92,
        recognizedText: String = "",
        createdAt: Date = Date()
    ) throws -> LibraryItem {
        let id = UUID()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let displayTitle = title ?? "iDOShot \(formatter.string(from: createdAt))"
        let fileName = "\(id.uuidString).\(format.fileExtension)"
        let targetURL = mediaDirectoryURL.appendingPathComponent(fileName)

        let data = try Self.encodeCGImage(cgImage, format: format, quality: jpegQuality)
        try data.write(to: targetURL, options: .atomic)

        let item = LibraryItem(
            id: id,
            title: displayTitle,
            kind: kind,
            fileName: fileName,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            byteSize: Int64(data.count),
            createdAt: createdAt,
            isFavorite: false,
            recognizedText: recognizedText
        )

        lock.lock()
        itemsCache.insert(item, at: 0)
        let snapshot = itemsCache
        lock.unlock()

        Self.saveJSON(snapshot, to: libraryIndexURL)
        notifyLibraryChange()
        return item
    }

    @discardableResult
    public func registerMediaFile(
        at sourceURL: URL,
        title: String? = nil,
        kind: LibraryItemKind,
        pixelWidth: Int,
        pixelHeight: Int,
        createdAt: Date = Date()
    ) throws -> LibraryItem {
        let id = UUID()
        let ext = sourceURL.pathExtension.isEmpty ? (kind == .recordingGIF ? "gif" : "mp4") : sourceURL.pathExtension
        let fileName = "\(id.uuidString).\(ext)"
        let targetURL = mediaDirectoryURL.appendingPathComponent(fileName)
        if sourceURL.standardizedFileURL != targetURL.standardizedFileURL {
            try FileManager.default.copyItem(at: sourceURL, to: targetURL)
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: targetURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let item = LibraryItem(
            id: id,
            title: title ?? "\(kind.localizedBadge) \(formatter.string(from: createdAt))",
            kind: kind,
            fileName: fileName,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            byteSize: size,
            createdAt: createdAt
        )

        lock.lock()
        itemsCache.insert(item, at: 0)
        let snapshot = itemsCache
        lock.unlock()

        Self.saveJSON(snapshot, to: libraryIndexURL)
        notifyLibraryChange()
        return item
    }

    public func updateRecognizedText(_ text: String, for itemID: UUID) {
        lock.lock()
        guard let idx = itemsCache.firstIndex(where: { $0.id == itemID }) else {
            lock.unlock()
            return
        }
        itemsCache[idx].recognizedText = text
        let snapshot = itemsCache
        lock.unlock()

        Self.saveJSON(snapshot, to: libraryIndexURL)
        notifyLibraryChange()
    }

    public func toggleFavorite(itemID: UUID) {
        lock.lock()
        guard let idx = itemsCache.firstIndex(where: { $0.id == itemID }) else {
            lock.unlock()
            return
        }
        itemsCache[idx].isFavorite.toggle()
        let snapshot = itemsCache
        lock.unlock()

        Self.saveJSON(snapshot, to: libraryIndexURL)
        notifyLibraryChange()
    }

    public func deleteItem(itemID: UUID) {
        lock.lock()
        guard let idx = itemsCache.firstIndex(where: { $0.id == itemID }) else {
            lock.unlock()
            return
        }
        let removed = itemsCache.remove(at: idx)
        let snapshot = itemsCache
        lock.unlock()

        try? FileManager.default.removeItem(at: mediaDirectoryURL.appendingPathComponent(removed.fileName))
        Self.saveJSON(snapshot, to: libraryIndexURL)
        notifyLibraryChange()
    }

    public func searchItems(
        query: String = "",
        kindFilter: LibraryItemKind? = nil,
        favoritesOnly: Bool = false
    ) -> [LibraryItem] {
        let normalizedQuery = Self.normalizeSearch(query)
        return allItems().filter { item in
            if favoritesOnly && !item.isFavorite { return false }
            if let kindFilter, item.kind != kindFilter { return false }
            guard !normalizedQuery.isEmpty else { return true }
            let haystack = Self.normalizeSearch("\(item.title) \(item.recognizedText) \(item.kind.localizedBadge)")
            return haystack.contains(normalizedQuery)
        }
    }

    public func pruneExpiredLibraryItems(retentionDays: Int, now: Date = Date()) {
        guard retentionDays > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)

        lock.lock()
        var kept: [LibraryItem] = []
        var deleted: [LibraryItem] = []
        for item in itemsCache {
            if item.isFavorite || item.createdAt >= cutoff {
                kept.append(item)
            } else {
                deleted.append(item)
            }
        }
        guard !deleted.isEmpty else {
            lock.unlock()
            return
        }
        itemsCache = kept
        lock.unlock()

        for item in deleted {
            try? FileManager.default.removeItem(at: mediaDirectoryURL.appendingPathComponent(item.fileName))
        }
        Self.saveJSON(kept, to: libraryIndexURL)
        notifyLibraryChange()
    }

    // MARK: - Clipboard History Management

    public func allClipboardEntries() -> [ClipboardEntry] {
        lock.lock()
        defer { lock.unlock() }
        return clipboardCache
    }

    public func clipboardImageURL(for entry: ClipboardEntry) -> URL? {
        guard let name = entry.imageFileName else { return nil }
        return clipboardDirectoryURL.appendingPathComponent(name)
    }

    public static func shouldIgnorePasteboard(
        types: [String],
        frontmostBundleID: String?,
        excludedBundleIDs: [String]
    ) -> Bool {
        if let frontmostBundleID,
           excludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(frontmostBundleID) == .orderedSame }) {
            return true
        }
        let confidentialMarkers: Set<String> = [
            "org.nspasteboard.ConcealedType",
            "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType",
            "com.agilebits.onepassword"
        ]
        for t in types where confidentialMarkers.contains(t) {
            return true
        }
        return false
    }

    @discardableResult
    public func recordClipboardText(
        _ text: String,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        createdAt: Date = Date()
    ) -> ClipboardEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let utf8Count = Int64(text.utf8.count)
        guard utf8Count <= 5_000_000 else { return nil } // ignore >5MB text dumps

        lock.lock()
        if let latest = clipboardCache.first, latest.textContent == text {
            lock.unlock()
            return nil
        }

        let isLink: Bool = {
            guard !trimmed.contains("\n"),
                  let url = URL(string: trimmed),
                  let scheme = url.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        }()

        let entry = ClipboardEntry(
            kind: isLink ? .link : .text,
            textContent: text,
            imageFileName: nil,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID,
            byteSize: utf8Count,
            createdAt: createdAt
        )
        clipboardCache.insert(entry, at: 0)
        trimClipboardOverflowLocked()
        let snapshot = clipboardCache
        lock.unlock()

        Self.saveJSON(snapshot, to: clipboardIndexURL)
        notifyClipboardChange()
        return entry
    }

    @discardableResult
    public func recordClipboardImage(
        _ cgImage: CGImage,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        createdAt: Date = Date()
    ) -> ClipboardEntry? {
        guard let pngData = try? Self.encodeCGImage(cgImage, format: .png, quality: 1.0),
              pngData.count <= 40_000_000 else {
            return nil
        }
        let id = UUID()
        let fileName = "\(id.uuidString).png"
        let url = clipboardDirectoryURL.appendingPathComponent(fileName)
        guard (try? pngData.write(to: url, options: .atomic)) != nil else { return nil }

        let entry = ClipboardEntry(
            id: id,
            kind: .image,
            textContent: nil,
            imageFileName: fileName,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID,
            byteSize: Int64(pngData.count),
            createdAt: createdAt
        )

        lock.lock()
        clipboardCache.insert(entry, at: 0)
        trimClipboardOverflowLocked()
        let snapshot = clipboardCache
        lock.unlock()

        Self.saveJSON(snapshot, to: clipboardIndexURL)
        notifyClipboardChange()
        return entry
    }

    public func toggleClipboardFavorite(entryID: UUID) {
        lock.lock()
        guard let idx = clipboardCache.firstIndex(where: { $0.id == entryID }) else {
            lock.unlock()
            return
        }
        clipboardCache[idx].isFavorite.toggle()
        let snapshot = clipboardCache
        lock.unlock()

        Self.saveJSON(snapshot, to: clipboardIndexURL)
        notifyClipboardChange()
    }

    public func deleteClipboardEntry(entryID: UUID) {
        lock.lock()
        guard let idx = clipboardCache.firstIndex(where: { $0.id == entryID }) else {
            lock.unlock()
            return
        }
        let removed = clipboardCache.remove(at: idx)
        let snapshot = clipboardCache
        lock.unlock()

        if let name = removed.imageFileName {
            try? FileManager.default.removeItem(at: clipboardDirectoryURL.appendingPathComponent(name))
        }
        Self.saveJSON(snapshot, to: clipboardIndexURL)
        notifyClipboardChange()
    }

    public func clearClipboardHistory(keepFavorites: Bool = false) {
        lock.lock()
        let removed = keepFavorites ? clipboardCache.filter { !$0.isFavorite } : clipboardCache
        clipboardCache = keepFavorites ? clipboardCache.filter { $0.isFavorite } : []
        let snapshot = clipboardCache
        lock.unlock()

        for entry in removed {
            if let name = entry.imageFileName {
                try? FileManager.default.removeItem(at: clipboardDirectoryURL.appendingPathComponent(name))
            }
        }
        Self.saveJSON(snapshot, to: clipboardIndexURL)
        notifyClipboardChange()
    }

    public func searchClipboard(
        query: String = "",
        kindFilter: ClipboardEntryKind? = nil,
        favoritesOnly: Bool = false
    ) -> [ClipboardEntry] {
        let q = Self.normalizeSearch(query)
        return allClipboardEntries().filter { entry in
            if favoritesOnly && !entry.isFavorite { return false }
            if let kindFilter, entry.kind != kindFilter { return false }
            guard !q.isEmpty else { return true }
            let haystack = Self.normalizeSearch("\(entry.textContent ?? "") \(entry.sourceAppName ?? "") \(entry.kind.localizedName)")
            return haystack.contains(q)
        }
    }

    private func trimClipboardOverflowLocked() {
        let dynamicCap = min(5_000, max(10, maxClipboardItems))
        while clipboardCache.count > dynamicCap {
            if let idx = clipboardCache.lastIndex(where: { !$0.isFavorite }) {
                let removed = clipboardCache.remove(at: idx)
                if let name = removed.imageFileName {
                    try? FileManager.default.removeItem(at: clipboardDirectoryURL.appendingPathComponent(name))
                }
            } else {
                break
            }
        }
    }

    // MARK: - Image Encoding & Helpers

    public static func encodeCGImage(
        _ cgImage: CGImage,
        format: ExportImageFormat,
        quality: Double = 0.92
    ) throws -> Data {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "iDOShot.ImageEncode", code: 1, userInfo: [NSLocalizedDescriptionKey: "Impossible de créer la destination d'image"])
        }
        var props: [CFString: Any] = [:]
        if format != .png {
            props[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
        }
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "iDOShot.ImageEncode", code: 2, userInfo: [NSLocalizedDescriptionKey: "Échec de l'encodage de l'image"])
        }
        return mutableData as Data
    }

    private static func normalizeSearch(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private static func saveJSON<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func notifyLibraryChange() {
        NotificationCenter.default.post(name: .iDOShotLibraryDidChange, object: self)
    }

    private func notifyClipboardChange() {
        NotificationCenter.default.post(name: .iDOShotClipboardDidChange, object: self)
    }
}
