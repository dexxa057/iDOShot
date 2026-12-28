import AppKit
import SwiftUI
import iDOShotCore

public extension Notification.Name {
    static let iDOShotUpdateAvailabilityDidChange = Notification.Name("com.idoshot.macos.updateAvailabilityDidChange")
}

// MARK: - Live Download Delegate (Preserves temp file synchronously before URLSession cleans it up)

private final class ReleaseAssetDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onComplete: @Sendable (Result<URL, Error>) -> Void
    private let lock = NSLock()
    private var didFinish = false

    init(
        destinationURL: URL,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onComplete: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finishOnce(.failure(NSError(
                domain: "iDOShot.UpdateDownload",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Échec du téléchargement depuis GitHub (HTTP \(http.statusCode))."]
            )))
            return
        }

        do {
            try? FileManager.default.removeItem(at: destinationURL)
            try FileManager.default.moveItem(at: location, to: destinationURL)
            finishOnce(.success(destinationURL))
        } catch {
            finishOnce(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finishOnce(.failure(error))
        }
    }

    private func finishOnce(_ result: Result<URL, Error>) {
        lock.lock()
        let already = didFinish
        didFinish = true
        lock.unlock()
        guard !already else { return }
        onComplete(result)
    }
}

// MARK: - Update Coordinator

@MainActor
public final class UpdateCoordinator: ObservableObject {
    public static let shared = UpdateCoordinator()

    public enum Phase: Equatable {
        case idle
        case checking
        case upToDate(current: SemanticVersion)
        case noPublishedReleaseYet(current: SemanticVersion, slug: String)
        case updateAvailable(release: GitHubReleaseInfo, asset: GitHubReleaseAsset, current: SemanticVersion)
        case downloading(release: GitHubReleaseInfo, asset: GitHubReleaseAsset, fraction: Double, receivedBytes: Int64, totalBytes: Int64)
        case verifyingAndExtracting(release: GitHubReleaseInfo)
        case installingAndRelaunching(release: GitHubReleaseInfo)
        case error(message: String)
    }

    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var availableRelease: GitHubReleaseInfo?
    @Published public private(set) var availableAsset: GitHubReleaseAsset?

    private var periodicTimer: Timer?
    private var activeDownloadSession: URLSession?
    private var activeDownloadTask: URLSessionDownloadTask?

    private init() {}

    public func startAutomaticChecksIfEnabled() {
        periodicTimer?.invalidate()
        // Re-check quietly every 12 hours while running in the menu bar
        let timer = Timer(timeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if PreferencesStore.shared.autoCheckUpdatesOnLaunch {
                    await self?.performCheck(userInitiated: false)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        periodicTimer = timer

        guard PreferencesStore.shared.autoCheckUpdatesOnLaunch else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            Task { @MainActor in
                await self?.performCheck(userInitiated: false)
            }
        }
    }

    public func checkForUpdatesInteractive() {
        UpdateWindowController.shared.present()
        if case .downloading = phase { return }
        if case .verifyingAndExtracting = phase { return }
        if case .installingAndRelaunching = phase { return }

        Task { @MainActor in
            await performCheck(userInitiated: true)
        }
    }

    public func performCheck(userInitiated: Bool) async {
        if userInitiated {
            phase = .checking
        }

        let current = UpdateEngine.currentInstalledVersion()
        let slug = PreferencesStore.shared.gitHubRepositorySlug
        let outcome = await UpdateEngine.checkLatestRelease(repositorySlug: slug, currentVersion: current)
        PreferencesStore.shared.lastUpdateCheckDate = Date()

        switch outcome {
        case let .updateAvailable(release, asset, cur):
            availableRelease = release
            availableAsset = asset
            phase = .updateAvailable(release: release, asset: asset, current: cur)
            NotificationCenter.default.post(name: .iDOShotUpdateAvailabilityDidChange, object: release)

            let skipped = PreferencesStore.shared.skippedUpdateVersion
            if userInitiated || skipped != release.version.description {
                UpdateWindowController.shared.present()
            }

        case let .upToDate(cur, _):
            availableRelease = nil
            availableAsset = nil
            NotificationCenter.default.post(name: .iDOShotUpdateAvailabilityDidChange, object: nil)
            if userInitiated {
                phase = .upToDate(current: cur)
            }

        case let .noPublishedReleaseYet(cur, repoSlug):
            availableRelease = nil
            availableAsset = nil
            NotificationCenter.default.post(name: .iDOShotUpdateAvailabilityDidChange, object: nil)
            if userInitiated {
                phase = .noPublishedReleaseYet(current: cur, slug: repoSlug)
            }

        case let .failure(message):
            if userInitiated {
                phase = .error(message: message)
            }
        }
    }

    public func skipCurrentAvailableVersion() {
        if let rel = availableRelease {
            PreferencesStore.shared.skippedUpdateVersion = rel.version.description
            ToastHUDController.shared.show(
                title: "Version v\(rel.version) ignorée",
                subtitle: "Vous serez notifié lors de la version suivante",
                symbolName: "bell.slash.fill",
                accentColor: .secondary
            )
        }
        UpdateWindowController.shared.close()
    }

    public func cancelActiveDownload() {
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        activeDownloadSession?.invalidateAndCancel()
        activeDownloadSession = nil

        if let rel = availableRelease, let asset = availableAsset {
            phase = .updateAvailable(release: rel, asset: asset, current: UpdateEngine.currentInstalledVersion())
        } else {
            phase = .idle
        }
    }

    public func downloadAndInstallCurrentUpdate() {
        guard let release = availableRelease, let asset = availableAsset else { return }
        PreferencesStore.shared.skippedUpdateVersion = nil

        phase = .downloading(
            release: release,
            asset: asset,
            fraction: 0.0,
            receivedBytes: 0,
            totalBytes: asset.sizeBytes
        )

        let downloadDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("iDOShot-Downloads-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadDir, withIntermediateDirectories: true)
        let localArchiveURL = downloadDir.appendingPathComponent(asset.name)

        let expectedTotalFallback = asset.sizeBytes
        let delegate = ReleaseAssetDownloadDelegate(
            destinationURL: localArchiveURL,
            onProgress: { [weak self] written, expected in
                let total = expected > 0 ? expected : expectedTotalFallback
                let frac = total > 0 ? min(1.0, max(0.0, Double(written) / Double(total))) : 0.0
                Task { @MainActor in
                    guard let self else { return }
                    if case .downloading = self.phase {
                        self.phase = .downloading(
                            release: release,
                            asset: asset,
                            fraction: frac,
                            receivedBytes: written,
                            totalBytes: total
                        )
                    }
                }
            },
            onComplete: { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    self.activeDownloadTask = nil
                    self.activeDownloadSession?.finishTasksAndInvalidate()
                    self.activeDownloadSession = nil

                    switch result {
                    case .success(let savedArchiveURL):
                        await self.verifyExtractAndInstall(
                            archiveURL: savedArchiveURL,
                            downloadDir: downloadDir,
                            release: release,
                            asset: asset
                        )
                    case .failure(let err):
                        try? FileManager.default.removeItem(at: downloadDir)
                        let nsErr = err as NSError
                        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                            self.phase = .updateAvailable(
                                release: release,
                                asset: asset,
                                current: UpdateEngine.currentInstalledVersion()
                            )
                        } else {
                            self.phase = .error(message: "Échec du téléchargement : \(err.localizedDescription)")
                        }
                    }
                }
            }
        )

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        self.activeDownloadSession = session

        var req = URLRequest(url: asset.downloadURL)
        req.setValue("iDOShot-Updater/\(UpdateEngine.currentInstalledVersion().description)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        self.activeDownloadTask = task
        task.resume()
    }

    private func verifyExtractAndInstall(
        archiveURL: URL,
        downloadDir: URL,
        release: GitHubReleaseInfo,
        asset: GitHubReleaseAsset
    ) async {
        phase = .verifyingAndExtracting(release: release)
        let assetName = asset.name
        let expectedSHA = asset.sha256Hex

        let extractionResult: Result<(stagedAppURL: URL, stagingDirectory: URL), Error> = await Task.detached(priority: .userInitiated) {
            defer { try? FileManager.default.removeItem(at: downloadDir) }
            do {
                let extracted = try UpdateEngine.extractAndVerifyAppBundle(
                    fromArchive: archiveURL,
                    expectedAssetName: assetName,
                    expectedSHA256Hex: expectedSHA,
                    expectedBundleID: UpdateEngine.expectedBundleIdentifier,
                    requireValidCodeSignature: true
                )
                return .success(extracted)
            } catch {
                return .failure(error)
            }
        }.value

        switch extractionResult {
        case .failure(let error):
            phase = .error(message: error.localizedDescription)

        case .success(let staged):
            phase = .installingAndRelaunching(release: release)
            launchAtomicSwapAndTerminate(
                stagedAppURL: staged.stagedAppURL,
                stagingRootURL: staged.stagingDirectory
            )
        }
    }

    private func launchAtomicSwapAndTerminate(stagedAppURL: URL, stagingRootURL: URL) {
        let targetAppURL = UpdateEngine.resolveTargetInstallAppURL()
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let scriptContent = UpdateEngine.buildAtomicSwapShellScript(
            stagedAppPath: stagedAppURL.path,
            targetAppPath: targetAppURL.path,
            stagingRootPath: stagingRootURL.path,
            oldPID: currentPID,
            relaunch: true
        )

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("idoshot-updater-\(UUID().uuidString).sh")
        do {
            try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
            launcher.arguments = ["-c", "/usr/bin/nohup \(UpdateEngine.shellSingleQuoted(scriptURL.path)) >/dev/null 2>&1 &"]
            try launcher.run()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NSApp.terminate(nil)
            }
        } catch {
            phase = .error(message: "Impossible de lancer l'installateur de mise à jour : \(error.localizedDescription)")
        }
    }
}

// MARK: - Update Window Controller

public final class UpdateWindowController: NSWindowController {
    public static let shared = UpdateWindowController()

    private init() {
        let rect = NSRect(x: 0, y: 0, width: 600, height: 430)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "iDOShot — Mises à jour automatiques GitHub"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 600, height: 430)
        window.maxSize = NSSize(width: 600, height: 430)
        window.setContentSize(NSSize(width: 600, height: 430))
        window.center()
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        super.init(window: window)
        let hosting = NSHostingView(rootView: UpdateWindowRootView(coordinator: UpdateCoordinator.shared, onClose: { [weak self] in
            self?.close()
        }))
        hosting.sizingOptions = []
        hosting.frame = NSRect(x: 0, y: 0, width: 600, height: 430)
        window.contentView = hosting
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    public func present() {
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        if let screen = targetScreen?.visibleFrame, let win = window {
            let fixedSize = NSSize(width: 600, height: 430)
            let newFrame = NSRect(
                x: screen.midX - fixedSize.width * 0.5,
                y: screen.midY - fixedSize.height * 0.5,
                width: fixedSize.width,
                height: fixedSize.height
            )
            win.setFrame(newFrame, display: true)
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

private struct UpdateWindowRootView: View {
    @ObservedObject var coordinator: UpdateCoordinator
    let onClose: () -> Void

    @State private var autoCheck: Bool = PreferencesStore.shared.autoCheckUpdatesOnLaunch

    private var installedVersionString: String {
        UpdateEngine.currentInstalledVersion().description
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Mises à jour iDOShot (GitHub Releases)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .lineLimit(1)

                    Text("Téléchargement direct et installation en 1 clic — sans navigateur ni connexion GitHub.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()
            }
            .padding(.top, 22)

            Divider()

            // Dynamic Body
            Group {
                switch coordinator.phase {
                case .idle, .checking:
                    centeredStateView(
                        symbol: nil,
                        tint: .cyan,
                        title: "Vérification des mises à jour sur GitHub…",
                        subtitle: "Dépôt : github.com/\(PreferencesStore.shared.gitHubRepositorySlug) • Version installée : v\(installedVersionString)",
                        showSpinner: true
                    )

                case .upToDate(let cur):
                    centeredStateView(
                        symbol: "checkmark.seal.fill",
                        tint: .green,
                        title: "iDOShot est à jour (v\(cur.description))",
                        subtitle: "Vous disposez déjà de la dernière version publiée sur GitHub Releases.",
                        showSpinner: false
                    )

                case let .noPublishedReleaseYet(cur, slug):
                    centeredStateView(
                        symbol: "checkmark.circle.fill",
                        tint: .cyan,
                        title: "Version actuelle installée : v\(cur.description)",
                        subtitle: "Aucune nouvelle release publique n'est encore publiée sur github.com/\(slug). Dès qu'une version supérieure sera publiée, iDOShot la téléchargera et l'installera automatiquement ici.",
                        showSpinner: false
                    )

                case let .updateAvailable(release, asset, current):
                    releaseDetailCard(release: release, asset: asset, current: current, progressOverlay: nil)

                case let .downloading(release, asset, fraction, received, total):
                    releaseDetailCard(
                        release: release,
                        asset: asset,
                        current: UpdateEngine.currentInstalledVersion(),
                        progressOverlay: (
                            fraction: fraction,
                            label: formatDownloadProgress(received: received, total: total, fraction: fraction),
                            indeterminate: total <= 0
                        )
                    )

                case .verifyingAndExtracting(let release):
                    centeredStateView(
                        symbol: nil,
                        tint: .cyan,
                        title: "Vérification SHA-256 & extraction de v\(release.version)…",
                        subtitle: "Contrôle d'intégrité cryptographique et préparation du bundle macOS.",
                        showSpinner: true
                    )

                case .installingAndRelaunching(let release):
                    centeredStateView(
                        symbol: "sparkles",
                        tint: .mint,
                        title: "Installation d'iDOShot v\(release.version) en cours…",
                        subtitle: "L'application va se fermer puis se relancer automatiquement dans une seconde.",
                        showSpinner: true
                    )

                case .error(let message):
                    centeredStateView(
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        title: "Vérification ou mise à jour interrompue",
                        subtitle: message,
                        showSpinner: false
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Footer Controls (Zero Truncation!)
            HStack(spacing: 10) {
                Toggle("Vérifier automatiquement au lancement", isOn: $autoCheck)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: autoCheck) { _, val in
                        PreferencesStore.shared.autoCheckUpdatesOnLaunch = val
                    }

                Spacer(minLength: 8)

                footerButtons
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .frame(width: 600, height: 430)
    }

    @ViewBuilder
    private var footerButtons: some View {
        switch coordinator.phase {
        case .updateAvailable:
            Button("Ignorer cette version") {
                coordinator.skipCurrentAvailableVersion()
            }
            .fixedSize(horizontal: true, vertical: false)

            Button("Plus tard") {
                onClose()
            }
            .fixedSize(horizontal: true, vertical: false)

            Button {
                coordinator.downloadAndInstallCurrentUpdate()
            } label: {
                Label("Télécharger et installer", systemImage: "arrow.down.circle.fill")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .fixedSize(horizontal: true, vertical: false)

        case .downloading:
            Button("Annuler le téléchargement") {
                coordinator.cancelActiveDownload()
            }
            .fixedSize(horizontal: true, vertical: false)

        case .verifyingAndExtracting, .installingAndRelaunching, .checking:
            Button("Fermer") {
                onClose()
            }
            .disabled(isBusyInstalling)
            .fixedSize(horizontal: true, vertical: false)

        default:
            Button {
                Task { await coordinator.performCheck(userInitiated: true) }
            } label: {
                Label("Re-vérifier", systemImage: "arrow.clockwise")
            }
            .fixedSize(horizontal: true, vertical: false)

            Button("Fermer") {
                onClose()
            }
            .buttonStyle(.borderedProminent)
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var isBusyInstalling: Bool {
        switch coordinator.phase {
        case .verifyingAndExtracting, .installingAndRelaunching:
            return true
        default:
            return false
        }
    }

    private func centeredStateView(
        symbol: String?,
        tint: Color,
        title: String,
        subtitle: String,
        showSpinner: Bool
    ) -> some View {
        VStack(spacing: 12) {
            Spacer()
            if showSpinner {
                ProgressView()
                    .controlSize(.large)
            }
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 40))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func releaseDetailCard(
        release: GitHubReleaseInfo,
        asset: GitHubReleaseAsset,
        current: SemanticVersion,
        progressOverlay: (fraction: Double, label: String, indeterminate: Bool)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label("v\(current.description) → v\(release.version.description)", systemImage: "sparkles")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.cyan.opacity(0.14), in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)

                if !asset.formattedSize.isEmpty {
                    Text(asset.formattedSize)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if asset.sha256Hex != nil {
                    Label("SHA-256 vérifié", systemImage: "checkmark.shield.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.green)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer()
            }

            Text(release.title)
                .font(.system(size: 14.5, weight: .semibold))
                .lineLimit(2)

            ScrollView {
                Text(release.notesMarkdown.isEmpty ? "Améliorations de performances, correctifs et nouveautés macOS." : release.notesMarkdown)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.9))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let prog = progressOverlay {
                VStack(alignment: .leading, spacing: 6) {
                    if prog.indeterminate {
                        ProgressView()
                            .progressViewStyle(.linear)
                    } else {
                        ProgressView(value: prog.fraction, total: 1.0)
                            .progressViewStyle(.linear)
                    }
                    Text(prog.label)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                }
                .padding(10)
                .background(Color.cyan.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }

    private func formatDownloadProgress(received: Int64, total: Int64, fraction: Double) -> String {
        let fmt = ByteCountFormatter()
        fmt.allowedUnits = [.useKB, .useMB]
        fmt.countStyle = .file
        let recStr = fmt.string(fromByteCount: received)
        if total > 0 {
            let totStr = fmt.string(fromByteCount: total)
            let pct = Int(round(fraction * 100))
            return "Téléchargement en cours : \(pct) % (\(recStr) / \(totStr))"
        }
        return "Téléchargement en cours : \(recStr) reçus…"
    }
}
