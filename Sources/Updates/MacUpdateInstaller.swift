// SPDX-License-Identifier: GPL-3.0-only
#if targetEnvironment(macCatalyst)
import Foundation
import Darwin

/// Mac 自助更新安装：解压已校验的更新 zip，并在当前 App 退出后替换应用包并重启。
enum MacUpdateInstaller {
    enum InstallerError: LocalizedError {
        case extractFailed, appMissing, signatureInvalid, notWritable, spawnFailed
        var errorDescription: String? {
            switch self {
            case .extractFailed: return "解压更新包失败"
            case .appMissing: return "更新包中没有找到应用"
            case .signatureInvalid: return "更新包签名校验失败"
            case .notWritable: return "没有权限写入应用所在目录"
            case .spawnFailed: return "无法启动安装进程"
            }
        }
    }

    /// 解压并拉起后台安装脚本；返回后调用方应尽快退出 App，由脚本覆盖安装并重新打开。
    static func scheduleInstall(zip: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("yougeguo-update-\(UUID().uuidString)", isDirectory: true)
        let extracted = work.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extracted, withIntermediateDirectories: true)

        guard try runAndWait("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path]) == 0 else {
            throw InstallerError.extractFailed
        }
        guard let newApp = try fm.contentsOfDirectory(at: extracted, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else {
            throw InstallerError.appMissing
        }
        guard try runAndWait("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) == 0 else {
            throw InstallerError.signatureInvalid
        }

        // 目标取新应用包自己的名字（如 有个果.app）：旧版 Hongguo.app 升级到改名的 0.3.2 时顺带换成新名字。
        let current = Bundle.main.bundleURL
        let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let target: URL
        if isWritableInstallLocation(current) {
            target = current.deletingLastPathComponent().appendingPathComponent(newApp.lastPathComponent)
        } else if fm.isWritableFile(atPath: applications.path) {
            target = applications.appendingPathComponent(newApp.lastPathComponent)
        } else {
            throw InstallerError.notWritable
        }
        var oldRemoval = ""
        if current.path != target.path, current.deletingLastPathComponent().path == target.deletingLastPathComponent().path {
            oldRemoval = "rm -rf \"\(current.path)\" 2>/dev/null\n"
        }

        // 脚本先等当前进程退出，再替换应用包、清除隔离属性并重新打开。
        let scriptURL = work.appendingPathComponent("install.sh")
        let script = """
        #!/bin/sh
        while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(target.path)" || exit 1
        \(oldRemoval)/usr/bin/ditto "\(newApp.path)" "\(target.path)" || exit 1
        /usr/bin/xattr -dr com.apple.quarantine "\(target.path)" 2>/dev/null
        /usr/bin/open "\(target.path)"
        rm -rf "\(work.path)" 2>/dev/null
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        try spawnDetached("/bin/sh", [scriptURL.path])
    }

    private static func isWritableInstallLocation(_ app: URL) -> Bool {
        let parent = app.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path)
    }

    private static func environment() -> [UnsafeMutablePointer<CChar>?] {
        ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    }

    private static func runAndWait(_ path: String, _ args: [String]) throws -> Int32 {
        var pid: pid_t = 0
        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        var envp = environment()
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        guard posix_spawn(&pid, path, nil, nil, &argv, &envp) == 0 else { throw InstallerError.spawnFailed }
        var status: Int32 = 0
        guard waitpid(pid, &status, 0) == pid else { throw InstallerError.spawnFailed }
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : 1
    }

    private static func spawnDetached(_ path: String, _ args: [String]) throws {
        var pid: pid_t = 0
        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        var envp = environment()
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        guard posix_spawn(&pid, path, nil, nil, &argv, &envp) == 0 else { throw InstallerError.spawnFailed }
    }
}
#endif
