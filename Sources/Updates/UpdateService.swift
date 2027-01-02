// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Combine

/// 当前安装包的版本显示：正式版为 `0.3.2 (52)`，预发布版带 Beta 标记 `0.3.2-beta.1 (51)`。
enum AppVersion {
    static let marketing: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    static let build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    static let betaTag: String = (Bundle.main.object(forInfoDictionaryKey: "YGBetaTag") as? String) ?? ""
    static var name: String { betaTag.isEmpty ? marketing : "\(marketing)-\(betaTag)" }
    static var display: String { "\(name) (\(build))" }
}

@MainActor
final class UpdateService: ObservableObject {
    static let shared = UpdateService()
    enum Phase { case idle, checking, current, available, unsupported, downloading, ready, failed }
    @Published var route: UpdateRoute {
        didSet { UserDefaults.standard.set(route.rawValue, forKey: "updates.route") }
    }
    @Published var checksOnLaunch: Bool {
        didSet { UserDefaults.standard.set(checksOnLaunch, forKey: "updates.checkOnLaunch") }
    }
    @Published var includeBeta: Bool {
        didSet {
            UserDefaults.standard.set(includeBeta, forKey: "updates.includeBeta")
            if !includeBeta && manifestIsBeta && phase != .downloading {
                discardFile()
                manifest = nil; manifestIsBeta = false; usedRoute = nil; phase = .idle; message = Self.idleMessage
            }
        }
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var manifest: UpdateManifest?
    @Published private(set) var manifestIsBeta = false
    @Published private(set) var message = UpdateService.idleMessage
    private static let idleMessage = "点按“检查更新”获取最新版本。"
    @Published private(set) var progress: Double = 0
    @Published private(set) var receivedBytes: Int64 = 0
    @Published private(set) var verifiedFile: URL?
    @Published private(set) var usedRoute: UpdateRoute?
    /// 已点击「立即安装」，正在重启并替换应用。
    @Published var installing = false
    /// 「更新内容」弹窗是否展示（各入口共用）。
    @Published var showsDetail = false
    func presentDetail() { showsDetail = true }
    func dismissDetail() { showsDetail = false }
    private var operation: Task<Void, Never>?
    private var generation = UUID()
    static var cacheDirectory: URL { CacheStorage.defaultUpdatesDirectory }
    private static var downloadingMessage: String {
        #if targetEnvironment(macCatalyst)
        return "正在下载并校验更新包…"
        #else
        return "正在下载并校验 IPA…"
        #endif
    }
    private static var verifiedMessage: String {
        #if targetEnvironment(macCatalyst)
        return "安装包大小和 SHA-256 校验通过。可在更新页导出安装包。"
        #else
        return "安装包大小和 SHA-256 校验通过。请导出到全能签，使用你自己的签名后安装。"
        #endif
    }
    private let directory: URL
    let currentVersion: String
    let currentBuild: Int
    let currentVersionDisplay: String
    let systemVersion: String

    var busy: Bool { phase == .checking || phase == .downloading }
    var hasPendingUpdate: Bool {
        guard let manifest else { return false }
        return UpdateRules.isNewer(version: manifest.version, build: manifest.build, currentVersion: currentVersion, currentBuild: currentBuild)
            && UpdateRules.supports(manifest.minimumOSVersion, systemVersion: systemVersion)
            && (phase == .available || phase == .downloading || phase == .ready)
    }
    /// 清单展示名：Beta 从下载地址的 tag 中取 `-beta.N`，例如 `0.3.2-beta.1（52）`。
    nonisolated static func displayVersion(_ manifest: UpdateManifest) -> String {
        let tag = manifest.officialURL.deletingLastPathComponent().lastPathComponent
        if UpdateRules.validBetaTag(tag), tag.hasPrefix("v") {
            return "\(tag.dropFirst())（\(manifest.build)）"
        }
        return "\(manifest.version)（\(manifest.build)）"
    }
    var canDownload: Bool {
        guard let manifest else { return false }
        return !busy && verifiedFile == nil && UpdateRules.isNewer(version: manifest.version, build: manifest.build, currentVersion: currentVersion, currentBuild: currentBuild)
            && UpdateRules.supports(manifest.minimumOSVersion, systemVersion: systemVersion)
    }
    init(bundle: Bundle = .main) {
        currentVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        currentBuild = Int(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
        currentVersionDisplay = AppVersion.display
        let version = ProcessInfo.processInfo.operatingSystemVersion
        systemVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        route = .github
        checksOnLaunch = UserDefaults.standard.object(forKey: "updates.checkOnLaunch") as? Bool ?? true
        includeBeta = UserDefaults.standard.bool(forKey: "updates.includeBeta")
        directory = Self.cacheDirectory
        // The updater owns this folder; partial or previous-launch downloads are never offered as verified.
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
    }
    func check() {
        guard !busy else { return }
        discardFile()
        manifest = nil; manifestIsBeta = false; usedRoute = nil; phase = .checking; message = "正在检查更新…"
        let ticket = UUID(); generation = ticket
        let selectedRoute = route
        let checkBeta = includeBeta
        let routes = selectedRoute.candidates
        operation = Task { [weak self] in
            guard let self else { return }
            let betaTask: Task<(UpdateManifest, UpdateRoute)?, Error>? = checkBeta ? Task {
                try await Self.fetchBetaManifest(route: selectedRoute)
            } : nil

            var stableResult: Result<(UpdateManifest, UpdateRoute), Error> = .failure(UpdateError.network)
            for (index, line) in routes.enumerated() {
                guard !Task.isCancelled, ticket == self.generation else { betaTask?.cancel(); return }
                if index > 0 { self.message = "上一条线路未完成检查，正在尝试\(line.title)…" }
                do {
                    let transfer = UpdateTransfer(address: line.manifestURL, target: .manifest)
                    guard case .manifest(let data) = try await transfer.run() else { throw UpdateError.invalidManifest }
                    let decoded = try UpdateRules.decode(data)
                    stableResult = .success((decoded, line))
                    break
                } catch is CancellationError { betaTask?.cancel(); return }
                catch { stableResult = .failure(error) }
            }

            var betaCandidate: (UpdateManifest, UpdateRoute)?
            var betaFailed = false
            if let betaTask {
                do { betaCandidate = try await betaTask.value }
                catch is CancellationError { return }
                catch { betaFailed = true }
            }

            try? Task.checkCancellation()
            guard !Task.isCancelled, ticket == self.generation else { return }

            let stable = try? stableResult.get()
            let chosenBeta: (UpdateManifest, UpdateRoute)? = betaCandidate.flatMap { candidate in
                let m = candidate.0
                let newerThanInstalled = UpdateRules.isNewer(version: m.version, build: m.build, currentVersion: self.currentVersion, currentBuild: self.currentBuild)
                let supported = UpdateRules.supports(m.minimumOSVersion, systemVersion: self.systemVersion)
                guard newerThanInstalled && supported else { return nil }
                if let stableManifest = stable?.0,
                   UpdateRules.supports(stableManifest.minimumOSVersion, systemVersion: self.systemVersion),
                   !UpdateRules.isNewer(version: m.version, build: m.build, currentVersion: stableManifest.version, currentBuild: stableManifest.build) {
                    return nil
                }
                return candidate
            }

            if let (betaManifest, betaRoute) = chosenBeta {
                self.manifest = betaManifest; self.manifestIsBeta = true; self.usedRoute = betaRoute; self.operation = nil
                self.phase = .available; self.message = "发现 Beta 版本 \(Self.displayVersion(betaManifest))。"
                return
            }

            switch stableResult {
            case .success(let (stableManifest, stableRoute)):
                self.manifest = stableManifest; self.manifestIsBeta = false; self.usedRoute = stableRoute; self.operation = nil
                if !UpdateRules.supports(stableManifest.minimumOSVersion, systemVersion: self.systemVersion) {
                    self.phase = .unsupported; self.message = "最新版本需要 macOS \(stableManifest.minimumOSVersion)，当前为 macOS \(self.systemVersion)。"
                } else if UpdateRules.isNewer(version: stableManifest.version, build: stableManifest.build, currentVersion: self.currentVersion, currentBuild: self.currentBuild) {
                    self.phase = .available; self.message = "发现新版本 \(Self.displayVersion(stableManifest))。"
                } else if betaFailed {
                    self.phase = .current; self.message = "当前已是最新正式版本，暂时无法检查 Beta 更新。"
                } else {
                    self.phase = .current; self.message = "当前已是最新版本。"
                }
            case .failure(let error):
                self.phase = .failed; self.message = self.safeMessage(error); self.operation = nil
            }
        }
    }

    private static func fetchBetaManifest(route: UpdateRoute) async throws -> (UpdateManifest, UpdateRoute)? {
        var listError: Error = UpdateError.network
        var resolvedTag: String?
        for entry in UpdateRules.betaReleaseListRoutes(for: route) {
            try Task.checkCancellation()
            do {
                let transfer = UpdateTransfer(address: entry.url, target: .betaReleaseList)
                guard case .manifest(let data) = try await transfer.run() else { throw UpdateError.invalidManifest }
                resolvedTag = try UpdateRules.newestBetaTag(from: data)
                listError = UpdateError.noRelease
                break
            } catch is CancellationError { throw CancellationError() }
            catch { listError = error }
        }
        guard let tag = resolvedTag else {
            if case UpdateError.noRelease = listError { return nil }
            throw listError
        }
        var manifestError: Error = UpdateError.network
        for line in route.candidates {
            try Task.checkCancellation()
            guard let url = UpdateRules.betaManifestURL(tag: tag, route: line) else { continue }
            do {
                let transfer = UpdateTransfer(address: url, target: .betaManifest(tag: tag))
                guard case .manifest(let data) = try await transfer.run() else { throw UpdateError.invalidManifest }
                let decoded = try UpdateRules.decode(data, expectedTag: tag)
                return (decoded, line)
            } catch is CancellationError { throw CancellationError() }
            catch { manifestError = error }
        }
        throw manifestError
    }
    /// Quiet launch check: returns a newer, installable release the user has not ignored. Failures stay silent and leave the manual page idle.
    func checkOnLaunch() async -> UpdateManifest? {
        guard checksOnLaunch, phase == .idle else { return nil }
        check()
        await operation?.value
        guard phase == .available, let manifest else {
            if phase == .failed { phase = .idle; manifest = nil; usedRoute = nil; message = Self.idleMessage }
            return nil
        }
        return UserDefaults.standard.string(forKey: "updates.ignoredRelease") == Self.releaseKey(manifest) ? nil : manifest
    }
    /// Stops the launch prompt for this exact release; a manual check still offers it.
    func ignore(_ manifest: UpdateManifest) { UserDefaults.standard.set(Self.releaseKey(manifest), forKey: "updates.ignoredRelease") }
    private static func releaseKey(_ manifest: UpdateManifest) -> String { "\(manifest.version)+\(manifest.build)" }
    func download() {
        guard canDownload, let manifest else { return }
        discardFile()
        phase = .downloading; message = Self.downloadingMessage; progress = 0; receivedBytes = 0
        let ticket = UUID(); generation = ticket
        let routes = route.candidates
        operation = Task { [weak self] in
            guard let self else { return }
            var failure: Error = UpdateError.network
            do { try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true) }
            catch { self.phase = .failed; self.message = UpdateError.storage.localizedDescription; self.operation = nil; return }
            for (index, line) in routes.enumerated() {
                guard !Task.isCancelled, ticket == self.generation else { return }
                let destination = self.directory.appendingPathComponent(UUID().uuidString + ".ipa")
                self.progress = 0; self.receivedBytes = 0
                if index > 0 { self.message = "上一条线路未完成下载，正在尝试\(line.title)…" }
                do {
                    let transfer = UpdateTransfer(address: manifest.assetURL(for: line),
                        target: .ipa(destination: destination, official: manifest.officialURL, size: manifest.size, sha256: manifest.sha256)) { [weak self] received, total in
                        Task { @MainActor in
                            guard let self, ticket == self.generation else { return }
                            self.receivedBytes = received; self.progress = min(1, Double(received) / Double(max(1, total)))
                        }
                    }
                    guard case .ipa(let file) = try await transfer.run() else { throw UpdateError.invalidIPA }
                    do { try Task.checkCancellation() } catch { try? FileManager.default.removeItem(at: file); throw error }
                    guard ticket == self.generation else { try? FileManager.default.removeItem(at: file); return }
                    let readable = self.directory.appendingPathComponent(manifest.exportFilename)
                    do { try FileManager.default.moveItem(at: file, to: readable) }
                    catch { try? FileManager.default.removeItem(at: file); throw UpdateError.storage }
                    self.verifiedFile = readable; self.usedRoute = line; self.progress = 1
                    #if targetEnvironment(macCatalyst)
                    self.phase = .ready
                    self.message = "下载并校验通过，可以安装更新。"
                    self.installing = false
                    self.operation = nil
                    return
                    #else
                    self.phase = .ready
                    self.message = Self.verifiedMessage
                    self.operation = nil; return
                    #endif
                } catch is CancellationError { try? FileManager.default.removeItem(at: destination); return }
                catch { try? FileManager.default.removeItem(at: destination); failure = error }
            }
            guard ticket == self.generation else { return }
            self.phase = .failed; self.message = self.safeMessage(failure); self.operation = nil
        }
    }
    /// 用户点击「立即安装」后：替换应用并重启。失败则停在就绪态，可导出安装包手动安装。
    func installVerified() {
        #if targetEnvironment(macCatalyst)
        guard !installing, let file = verifiedFile else { return }
        installing = true
        do {
            try MacUpdateInstaller.scheduleInstall(zip: file)
            message = "正在重启并安装更新…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { exit(0) }
        } catch {
            installing = false
            message = "安装失败：\(error.localizedDescription)。请导出安装包手动安装。"
        }
        #endif
    }
    func cancel() {
        guard busy else { return }
        generation = UUID(); operation?.cancel(); operation = nil
        phase = manifest == nil ? .idle : .available
        progress = 0; receivedBytes = 0; message = "已取消。未完成的下载文件会被清理。"
    }
    func discardFile() {
        guard phase != .downloading else { return }
        if let verifiedFile { try? FileManager.default.removeItem(at: verifiedFile) }
        CacheStorage.deleteChildren(of: directory)
        verifiedFile = nil
        installing = false
        if phase == .ready { phase = .available; message = "已清理更新安装包。" }
    }
    private func safeMessage(_ error: Error) -> String { (error as? UpdateError)?.localizedDescription ?? UpdateError.network.localizedDescription }
}
