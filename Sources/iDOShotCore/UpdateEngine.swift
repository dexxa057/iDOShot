import Foundation
import CryptoKit

// MARK: - Semantic Version

public struct SemanticVersion: Comparable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int = 0, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        let trimmedPre = prerelease?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.prerelease = (trimmedPre?.isEmpty == false) ? trimmedPre : nil
    }

    public init?(parsing raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Strip optional +build metadata
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        guard !cleaned.isEmpty else { return nil }

        var prePart: String?
        let corePart: String
        if let dashIdx = cleaned.firstIndex(of: "-") {
            corePart = String(cleaned[..<dashIdx])
            let afterDash = String(cleaned[cleaned.index(after: dashIdx)...])
            prePart = afterDash.isEmpty ? nil : afterDash
        } else {
            corePart = cleaned
        }

        let comps = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard comps.count >= 2 && comps.count <= 4 else { return nil }
        guard let maj = Int(comps[0]), let min = Int(comps[1]) else { return nil }
        let pat: Int
        if comps.count >= 3 {
            guard let p = Int(comps[2]) else { return nil }
            pat = p
        } else {
            pat = 0
        }

        self.init(major: maj, minor: min, patch: pat, prerelease: prePart)
    }

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (.some, nil):
            // Prerelease is lower precedence than final release (1.4.0-beta.1 < 1.4.0)
            return true
        case (nil, .some):
            return false
        case let (.some(lPre), .some(rPre)):
            return lPre.localizedStandardCompare(rPre) == .orderedAscending
        }
    }
}

// MARK: - GitHub Release Models

public struct GitHubReleaseAsset: Equatable, Sendable {
    public let name: String
    public let downloadURL: URL
    public let sizeBytes: Int64
    public let contentType: String
    public let sha256Hex: String?

    public init(
        name: String,
        downloadURL: URL,
        sizeBytes: Int64,
        contentType: String,
        sha256Hex: String? = nil
    ) {
        self.name = name
        self.downloadURL = downloadURL
        self.sizeBytes = sizeBytes
        self.contentType = contentType
        self.sha256Hex = sha256Hex?.lowercased()
    }

    public var formattedSize: String {
        guard sizeBytes > 0 else { return "" }
        let fmt = ByteCountFormatter()
        fmt.allowedUnits = [.useKB, .useMB, .useGB]
        fmt.countStyle = .file
        return fmt.string(fromByteCount: sizeBytes)
    }
}

public struct GitHubReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let title: String
    public let notesMarkdown: String
    public let htmlURL: URL?
    public let publishedAt: Date?
    public let isDraft: Bool
    public let isPrerelease: Bool
    public let assets: [GitHubReleaseAsset]

    public init(
        tagName: String,
        version: SemanticVersion,
        title: String,
        notesMarkdown: String,
        htmlURL: URL?,
        publishedAt: Date?,
        isDraft: Bool,
        isPrerelease: Bool,
        assets: [GitHubReleaseAsset]
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notesMarkdown = notesMarkdown
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
        self.isDraft = isDraft
        self.isPrerelease = isPrerelease
        self.assets = assets
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case updateAvailable(release: GitHubReleaseInfo, asset: GitHubReleaseAsset, currentVersion: SemanticVersion)
    case upToDate(currentVersion: SemanticVersion, latestVersion: SemanticVersion?)
    case noPublishedReleaseYet(currentVersion: SemanticVersion, repositorySlug: String)
    case failure(message: String)
}

public enum UpdateInstallerError: LocalizedError, Equatable, Sendable {
    case invalidReleasePayload
    case checksumMismatch(expected: String, actual: String)
    case unsupportedArchiveFormat(String)
    case dmgMountFailed(String)
    case zipExtractionFailed(String)
    case appBundleNotFoundInArchive
    case bundleIdentifierMismatch(expected: String, actual: String)
    case invalidCodeSignature(String)

    public var errorDescription: String? {
        switch self {
        case .invalidReleasePayload:
            return "La réponse GitHub Releases est invalide ou ne contient pas de numéro de version valide."
        case let .checksumMismatch(expected, actual):
            return "Échec de vérification d'intégrité SHA-256 (attendu : \(expected.prefix(12))…, reçu : \(actual.prefix(12))…)."
        case let .unsupportedArchiveFormat(name):
            return "Format d'archive non pris en charge : \(name)."
        case let .dmgMountFailed(detail):
            return "Impossible d'ouvrir l'image disque DMG téléchargée (\(detail))."
        case let .zipExtractionFailed(detail):
            return "Impossible d'extraire l'archive ZIP téléchargée (\(detail))."
        case .appBundleNotFoundInArchive:
            return "Aucun bundle iDOShot.app n'a été trouvé dans l'archive de mise à jour."
        case let .bundleIdentifierMismatch(expected, actual):
            return "Identifiant d'application inattendu (\(actual) au lieu de \(expected)). Mise à jour annulée par sécurité."
        case let .invalidCodeSignature(detail):
            return "Le binaire téléchargé a échoué à la vérification d'intégrité macOS (\(detail))."
        }
    }
}

// MARK: - Update Engine

public enum UpdateEngine {
    public static let defaultGitHubOwner = "dexxa057"
    public static let defaultGitHubRepo = "iDOShot"
    public static let defaultRepositorySlug = "\(defaultGitHubOwner)/\(defaultGitHubRepo)"
    public static let expectedBundleIdentifier = "com.idoshot.macos"
    public static let fallbackCompiledVersion = "1.3.1"

    public static func currentInstalledVersion(bundle: Bundle = .main) -> SemanticVersion {
        if let raw = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
           let parsed = SemanticVersion(parsing: raw) {
            return parsed
        }
        return SemanticVersion(parsing: fallbackCompiledVersion) ?? SemanticVersion(major: 1, minor: 3, patch: 1)
    }

    public static func parseRepositorySlug(_ slug: String) -> (owner: String, repo: String) {
        let trimmed = slug
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://github.com/", with: "")
            .replacingOccurrences(of: ".git", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = trimmed.split(separator: "/")
        if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
            return (String(parts[0]), String(parts[1]))
        }
        return (defaultGitHubOwner, defaultGitHubRepo)
    }

    // MARK: - GitHub REST API JSON Parsing (Zero Authentication Needed)

    private struct RawGitHubReleaseDTO: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String?
        let published_at: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [RawGitHubAssetDTO]?
    }

    private struct RawGitHubAssetDTO: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int64?
        let content_type: String?
        let digest: String?
    }

    public static func parseGitHubReleaseJSON(_ data: Data) throws -> GitHubReleaseInfo {
        let decoder = JSONDecoder()
        let dto: RawGitHubReleaseDTO
        if let single = try? decoder.decode(RawGitHubReleaseDTO.self, from: data) {
            dto = single
        } else if let list = try? decoder.decode([RawGitHubReleaseDTO].self, from: data),
                  let firstStable = list.first(where: { $0.draft != true && $0.prerelease != true }) ?? list.first(where: { $0.draft != true }) {
            dto = firstStable
        } else {
            throw UpdateInstallerError.invalidReleasePayload
        }

        guard let version = SemanticVersion(parsing: dto.tag_name) else {
            throw UpdateInstallerError.invalidReleasePayload
        }

        let iso = ISO8601DateFormatter()
        let pubDate = dto.published_at.flatMap { iso.date(from: $0) }

        let parsedAssets: [GitHubReleaseAsset] = (dto.assets ?? []).compactMap { raw in
            guard let url = URL(string: raw.browser_download_url) else { return nil }
            var sha256: String?
            if let digest = raw.digest?.trimmingCharacters(in: .whitespacesAndNewlines),
               digest.lowercased().hasPrefix("sha256:") {
                let hex = String(digest.dropFirst("sha256:".count)).lowercased()
                if hex.count == 64 {
                    sha256 = hex
                }
            }
            return GitHubReleaseAsset(
                name: raw.name,
                downloadURL: url,
                sizeBytes: raw.size ?? 0,
                contentType: raw.content_type ?? "application/octet-stream",
                sha256Hex: sha256
            )
        }

        let rawTitle = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = rawTitle.isEmpty ? "iDOShot v\(version.description)" : rawTitle
        let notes = dto.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return GitHubReleaseInfo(
            tagName: dto.tag_name,
            version: version,
            title: title,
            notesMarkdown: notes,
            htmlURL: dto.html_url.flatMap(URL.init(string:)),
            publishedAt: pubDate,
            isDraft: dto.draft ?? false,
            isPrerelease: dto.prerelease ?? false,
            assets: parsedAssets
        )
    }

    public static func selectBestAsset(
        from assets: [GitHubReleaseAsset],
        appName: String = "iDOShot"
    ) -> GitHubReleaseAsset? {
        let prefix = appName.lowercased()
        let validAssets = assets.filter { asset in
            let lower = asset.name.lowercased()
            return !lower.contains("dsym") && !lower.contains("source")
        }

        // 1. Preferred: App-named DMG (e.g. iDOShot-1.4.0.dmg)
        if let namedDMG = validAssets.first(where: {
            $0.name.lowercased().hasPrefix(prefix) && $0.name.lowercased().hasSuffix(".dmg")
        }) {
            return namedDMG
        }
        // 2. Any DMG
        if let anyDMG = validAssets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }) {
            return anyDMG
        }
        // 3. App-named ZIP (e.g. iDOShot-1.4.0-universal.zip)
        if let namedZIP = validAssets.first(where: {
            $0.name.lowercased().hasPrefix(prefix) && $0.name.lowercased().hasSuffix(".zip")
        }) {
            return namedZIP
        }
        // 4. Any ZIP
        return validAssets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
    }

    public static func evaluateRelease(
        _ release: GitHubReleaseInfo,
        currentVersion: SemanticVersion,
        appName: String = "iDOShot"
    ) -> UpdateCheckResult {
        guard !release.isDraft else {
            return .upToDate(currentVersion: currentVersion, latestVersion: nil)
        }
        if release.version > currentVersion {
            guard let bestAsset = selectBestAsset(from: release.assets, appName: appName) else {
                return .failure(message: "La version v\(release.version) existe sur GitHub mais ne contient pas encore d'installateur .dmg ou .zip.")
            }
            return .updateAvailable(release: release, asset: bestAsset, currentVersion: currentVersion)
        }
        return .upToDate(currentVersion: currentVersion, latestVersion: release.version)
    }

    public static func checkLatestRelease(
        repositorySlug: String = defaultRepositorySlug,
        currentVersion: SemanticVersion = currentInstalledVersion(),
        session: URLSession = .shared
    ) async -> UpdateCheckResult {
        let pair = parseRepositorySlug(repositorySlug)
        let slug = "\(pair.owner)/\(pair.repo)"
        guard let url = URL(string: "https://api.github.com/repos/\(pair.owner)/\(pair.repo)/releases/latest") else {
            return .failure(message: "Adresse du dépôt GitHub invalide (\(slug)).")
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("iDOShot-Updater/\(currentVersion.description)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(message: "Réponse réseau invalide depuis GitHub.")
            }

            switch http.statusCode {
            case 200:
                let release = try parseGitHubReleaseJSON(data)
                return evaluateRelease(release, currentVersion: currentVersion)
            case 404:
                return .noPublishedReleaseYet(currentVersion: currentVersion, repositorySlug: slug)
            case 403, 429:
                return .failure(message: "Limite temporaire de requêtes publiques GitHub atteinte. Réessayez dans quelques minutes.")
            default:
                return .failure(message: "Serveur GitHub indisponible (HTTP \(http.statusCode)).")
            }
        } catch {
            return .failure(message: "Impossible de joindre GitHub (\(error.localizedDescription)). Vérifiez votre connexion Internet.")
        }
    }

    // MARK: - SHA-256 & Safe Extraction (.dmg & .zip)

    public static func computeSHA256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: 64 * 1024)) ?? nil
            if let chunk, !chunk.isEmpty {
                hasher.update(data: chunk)
                return true
            }
            return false
        }) {}

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verifySHA256(of fileURL: URL, expectedHex: String?) throws {
        guard let expected = expectedHex?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !expected.isEmpty else {
            return
        }
        let actual = try computeSHA256Hex(of: fileURL).lowercased()
        guard actual == expected else {
            throw UpdateInstallerError.checksumMismatch(expected: expected, actual: actual)
        }
    }

    public static func extractAndVerifyAppBundle(
        fromArchive archiveURL: URL,
        expectedAssetName: String,
        expectedSHA256Hex: String?,
        expectedBundleID: String = expectedBundleIdentifier,
        requireValidCodeSignature: Bool = true
    ) throws -> (stagedAppURL: URL, stagingDirectory: URL) {
        try verifySHA256(of: archiveURL, expectedHex: expectedSHA256Hex)

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("iDOShot-Update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let lowerName = expectedAssetName.lowercased()
        let stagedAppURL = stagingDir.appendingPathComponent("iDOShot.app", isDirectory: true)

        do {
            if lowerName.hasSuffix(".dmg") {
                try extractAppFromDMG(dmgURL: archiveURL, destinationAppURL: stagedAppURL, stagingDir: stagingDir)
            } else if lowerName.hasSuffix(".zip") {
                try extractAppFromZIP(zipURL: archiveURL, destinationAppURL: stagedAppURL, stagingDir: stagingDir)
            } else {
                throw UpdateInstallerError.unsupportedArchiveFormat(expectedAssetName)
            }

            // Verify CFBundleIdentifier matches iDOShot
            let infoPlistURL = stagedAppURL.appendingPathComponent("Contents/Info.plist")
            guard let plistData = try? Data(contentsOf: infoPlistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                  let actualBundleID = plist["CFBundleIdentifier"] as? String else {
                throw UpdateInstallerError.appBundleNotFoundInArchive
            }
            guard actualBundleID == expectedBundleID else {
                throw UpdateInstallerError.bundleIdentifierMismatch(expected: expectedBundleID, actual: actualBundleID)
            }

            // Strip Gatekeeper quarantine xattr on the verified staged app bundle so direct GitHub downloads launch seamlessly
            _ = runProcess(executable: "/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", stagedAppURL.path])

            if requireValidCodeSignature {
                let verifyRes = runProcess(executable: "/usr/bin/codesign", arguments: ["--verify", "--deep", stagedAppURL.path])
                if verifyRes.exitCode != 0 {
                    throw UpdateInstallerError.invalidCodeSignature(verifyRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }

            return (stagedAppURL, stagingDir)
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    private static func extractAppFromDMG(dmgURL: URL, destinationAppURL: URL, stagingDir: URL) throws {
        let mountPoint = stagingDir.appendingPathComponent("mnt", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        let attach = runProcess(
            executable: "/usr/bin/hdiutil",
            arguments: [
                "attach", dmgURL.path,
                "-mountpoint", mountPoint.path,
                "-nobrowse",
                "-readonly",
                "-noautoopen"
            ],
            stdinText: "Y\n"
        )
        guard attach.exitCode == 0 else {
            throw UpdateInstallerError.dmgMountFailed(attach.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        defer {
            _ = runProcess(executable: "/usr/bin/hdiutil", arguments: ["detach", mountPoint.path, "-force"])
        }

        guard let foundApp = findAppBundle(in: mountPoint) else {
            throw UpdateInstallerError.appBundleNotFoundInArchive
        }

        let copyRes = runProcess(executable: "/usr/bin/ditto", arguments: [foundApp.path, destinationAppURL.path])
        guard copyRes.exitCode == 0 else {
            throw UpdateInstallerError.dmgMountFailed(copyRes.stderr)
        }
    }

    private static func extractAppFromZIP(zipURL: URL, destinationAppURL: URL, stagingDir: URL) throws {
        let unzipDir = stagingDir.appendingPathComponent("unzipped", isDirectory: true)
        try FileManager.default.createDirectory(at: unzipDir, withIntermediateDirectories: true)

        let unzip = runProcess(executable: "/usr/bin/ditto", arguments: ["-x", "-k", zipURL.path, unzipDir.path])
        guard unzip.exitCode == 0 else {
            throw UpdateInstallerError.zipExtractionFailed(unzip.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        guard let foundApp = findAppBundle(in: unzipDir) else {
            throw UpdateInstallerError.appBundleNotFoundInArchive
        }

        let copyRes = runProcess(executable: "/usr/bin/ditto", arguments: [foundApp.path, destinationAppURL.path])
        guard copyRes.exitCode == 0 else {
            throw UpdateInstallerError.zipExtractionFailed(copyRes.stderr)
        }
        try? FileManager.default.removeItem(at: unzipDir)
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let topItems = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) else {
            return nil
        }

        let topApps = topItems.filter { url in
            guard url.pathExtension.lowercased() == "app" else { return false }
            let isSymlink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
            return !isSymlink
        }
        if let exact = topApps.first(where: { $0.lastPathComponent.caseInsensitiveCompare("iDOShot.app") == .orderedSame }) {
            return exact
        }
        if let firstTop = topApps.first {
            return firstTop
        }

        // Check 1 level deeper (e.g. nested folder inside ZIP)
        for folder in topItems where folder.lastPathComponent != "__MACOSX" {
            if let subItems = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
                let subApps = subItems.filter { $0.pathExtension.lowercased() == "app" }
                if let exact = subApps.first(where: { $0.lastPathComponent.caseInsensitiveCompare("iDOShot.app") == .orderedSame }) {
                    return exact
                }
                if let firstSub = subApps.first {
                    return firstSub
                }
            }
        }
        return nil
    }

    // MARK: - Target App Location & Atomic In-Place Swap Script

    public static func resolveTargetInstallAppURL(runningBundleURL: URL = Bundle.main.bundleURL) -> URL {
        let standardized = runningBundleURL.standardizedFileURL
        if standardized.pathExtension.lowercased() == "app",
           !standardized.path.hasPrefix("/Volumes/"),
           !standardized.path.contains("/AppTranslocation/") {
            return standardized
        }
        return URL(fileURLWithPath: "/Applications/iDOShot.app")
    }

    public static func shellSingleQuoted(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func buildAtomicSwapShellScript(
        stagedAppPath: String,
        targetAppPath: String,
        stagingRootPath: String,
        oldPID: Int32,
        relaunch: Bool = true
    ) -> String {
        let qStaged = shellSingleQuoted(stagedAppPath)
        let qTarget = shellSingleQuoted(targetAppPath)
        let qBackup = shellSingleQuoted(targetAppPath + ".previous")
        let qStagingRoot = shellSingleQuoted(stagingRootPath)
        let relaunchLine = relaunch ? "/usr/bin/open -n \"${TARGET_APP}\"" : ":"

        return """
        #!/bin/sh
        set -u
        OLD_PID=\(oldPID)
        STAGED_APP=\(qStaged)
        TARGET_APP=\(qTarget)
        BACKUP_APP=\(qBackup)
        STAGING_ROOT=\(qStagingRoot)

        # Wait up to 8 seconds for the running iDOShot instance to exit cleanly
        i=0
        while [ "$i" -lt 40 ]; do
            if ! kill -0 "$OLD_PID" 2>/dev/null; then
                break
            fi
            /bin/sleep 0.2
            i=$((i + 1))
        done

        swap_direct() {
            /bin/rm -rf "$BACKUP_APP" 2>/dev/null || true
            if [ -e "$TARGET_APP" ]; then
                /bin/mv "$TARGET_APP" "$BACKUP_APP" || return 1
            fi
            if /usr/bin/ditto "$STAGED_APP" "$TARGET_APP"; then
                /bin/rm -rf "$BACKUP_APP" 2>/dev/null || true
                /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
                return 0
            else
                if [ -e "$BACKUP_APP" ] && [ ! -e "$TARGET_APP" ]; then
                    /bin/mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
                fi
                return 1
            fi
        }

        if ! swap_direct; then
            # Fallback to macOS Administrator prompt if /Applications requires elevated privileges
            ADMIN_CMD="/bin/rm -rf \\"$BACKUP_APP\\" && ( [ ! -e \\"$TARGET_APP\\" ] || /bin/mv \\"$TARGET_APP\\" \\"$BACKUP_APP\\" ) && /usr/bin/ditto \\"$STAGED_APP\\" \\"$TARGET_APP\\" && /bin/rm -rf \\"$BACKUP_APP\\" && /usr/bin/xattr -dr com.apple.quarantine \\"$TARGET_APP\\" || true"
            /usr/bin/osascript -e "do shell script \\"$ADMIN_CMD\\" with administrator privileges" >/dev/null 2>&1 || {
                if [ -e "$BACKUP_APP" ] && [ ! -e "$TARGET_APP" ]; then
                    /bin/mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
                fi
                /bin/rm -rf "$STAGING_ROOT" 2>/dev/null || true
                exit 1
            }
        fi

        /bin/rm -rf "$STAGING_ROOT" 2>/dev/null || true
        \(relaunchLine)
        exit 0
        """
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        stdinText: String? = nil
    ) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        var inPipe: Pipe?
        if stdinText != nil {
            let p = Pipe()
            proc.standardInput = p
            inPipe = p
        }

        do {
            try proc.run()
            if let stdinText, let inPipe, let data = stdinText.data(using: .utf8) {
                try? inPipe.fileHandleForWriting.write(contentsOf: data)
                try? inPipe.fileHandleForWriting.close()
            }
            proc.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            return (
                proc.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}
