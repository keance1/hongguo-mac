// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CryptoKit

/// The library is separate from the disposable player cache.
/// 媒体文件（.mp4）放在 mediaRoot；下载索引与队列放在应用内部的 storeRoot，保证用户可见的下载目录里只有媒体文件。
struct SavedEpisode: Identifiable, Codable, Sendable {
    let drama: Drama
    let episode: Episode
    let definition: String
    let bytes: Int64
    let saved: Date
    /// 媒体目录内的文件名；nil 表示旧版默认目录布局（Application Support/DownloadedEpisodes-v1/<id>/episode.mp4）。
    var fileName: String? = nil
    /// 媒体文件所在目录；nil 表示旧版默认目录布局。
    var directoryPath: String? = nil
    var id: String { Self.key(drama.id, episode.id) }

    static func key(_ series: String, _ episode: String) -> String {
        SHA256.hash(data: Data((series + "\u{0}" + episode).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct OfflineArchive: Sendable {
    let mediaRoot: URL
    let storeRoot: URL

    static let defaultMediaRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DownloadedEpisodes-v1", isDirectory: true)
    static let defaultStoreRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DownloadedEpisodesStore-v1", isDirectory: true)
    static let `default` = OfflineArchive(mediaRoot: defaultMediaRoot, storeRoot: defaultStoreRoot)

    private static let indexLock = NSLock()

    init(mediaRoot: URL, storeRoot: URL) {
        self.mediaRoot = mediaRoot
        self.storeRoot = storeRoot
    }

    private var indexURL: URL { storeRoot.appendingPathComponent("index.json") }
    var queueURL: URL { storeRoot.appendingPathComponent("queue.json") }

    private static func legacyMovie(_ entry: SavedEpisode) -> URL {
        defaultMediaRoot.appendingPathComponent(entry.id, isDirectory: true).appendingPathComponent("episode.mp4")
    }

    func movie(_ entry: SavedEpisode) -> URL {
        if let name = entry.fileName, let dir = entry.directoryPath {
            return URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent(name)
        }
        return Self.legacyMovie(entry)
    }

    func exists(_ entry: SavedEpisode) -> Bool {
        guard entry.bytes > 0, let values = try? movie(entry).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true && Int64(values.fileSize ?? 0) == entry.bytes
    }

    func list() throws -> [SavedEpisode] {
        Self.migrateLegacyIfNeeded()
        return try Self.withIndexLock {
            try loadIndex().filter { exists($0) }.sorted { $0.saved > $1.saved }
        }
    }

    func store(_ source: URL, drama: Drama, episode: Episode, definition: String) throws -> SavedEpisode {
        let fm = FileManager.default
        try fm.createDirectory(at: mediaRoot, withIntermediateDirectories: true)
        if mediaRoot.standardizedFileURL == Self.defaultMediaRoot.standardizedFileURL {
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            var root = mediaRoot
            try? root.setResourceValues(flags)
        }
        // 暂存文件放在目标目录内，保证最后一步 rename 是原子操作；完成后目录里只留下 .mp4。
        let tmp = mediaRoot.appendingPathComponent(".\(UUID().uuidString).part", isDirectory: false)
        defer { try? fm.removeItem(at: tmp) }
        try Task.checkCancellation()
        try fm.copyItem(at: source, to: tmp)
        let bytes = try tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard bytes > 0 else { throw CocoaError(.fileReadCorruptFile) }

        let id = SavedEpisode.key(drama.id, episode.id)
        let base = Self.mediaBaseName(title: drama.title, episodeIndex: episode.index)
        let name = try Self.withIndexLock { () -> String in
            let index = try loadIndex()
            return Self.availableName(base: base, in: mediaRoot, entryID: id, existing: index, fileManager: fm)
        }
        let target = mediaRoot.appendingPathComponent(name, isDirectory: false)
        try Task.checkCancellation()
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: target)
        }

        let entry = SavedEpisode(drama: drama, episode: episode, definition: definition, bytes: Int64(bytes), saved: Date(),
                                 fileName: name, directoryPath: mediaRoot.path)
        do {
            try Self.withIndexLock {
                var index = try loadIndex()
                index.removeAll { $0.id == entry.id }
                index.append(entry)
                try writeIndex(index)
            }
        } catch {
            try? fm.removeItem(at: target)
            throw error
        }
        return entry
    }

    func remove(_ entry: SavedEpisode) throws {
        let fm = FileManager.default
        if entry.fileName != nil, entry.directoryPath != nil {
            let url = movie(entry)
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        } else {
            // 旧版每条下载独占一个哈希目录，删除整个目录；新版只删除单个媒体文件。
            let folder = Self.defaultMediaRoot.appendingPathComponent(entry.id, isDirectory: true)
            if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
        }
        try Self.withIndexLock {
            var index = try loadIndex()
            index.removeAll { $0.id == entry.id }
            try writeIndex(index)
        }
    }

    // MARK: - Index

    private func loadIndex() throws -> [SavedEpisode] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: indexURL.path) else { return [] }
        return try JSONDecoder().decode([SavedEpisode].self, from: Data(contentsOf: indexURL))
    }

    private func writeIndex(_ entries: [SavedEpisode]) throws {
        try FileManager.default.createDirectory(at: storeRoot, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: indexURL, options: .atomic)
    }

    private static func withIndexLock<T>(_ body: () throws -> T) rethrows -> T {
        indexLock.lock()
        defer { indexLock.unlock() }
        return try body()
    }

    // MARK: - Naming

    /// 生成可读的媒体文件名（不含扩展名），剔除文件系统不接受的字符并限制长度。
    static func mediaBaseName(title: String, episodeIndex: Int) -> String {
        let bad = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        var cleaned = title.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.count > 60 {
            cleaned = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cleaned.isEmpty { cleaned = "未命名剧集" }
        return "\(cleaned) 第\(episodeIndex)集"
    }

    private static func availableName(base: String, in dir: URL, entryID: String, existing: [SavedEpisode], fileManager: FileManager) -> String {
        let dirPath = dir.path
        let prior = existing.first(where: { $0.id == entryID }).flatMap { $0.directoryPath == dirPath ? $0.fileName : nil }
        var n = 1
        while true {
            let name = n == 1 ? "\(base).mp4" : "\(base) (\(n)).mp4"
            let ownedByOther = existing.contains { $0.id != entryID && $0.directoryPath == dirPath && $0.fileName == name }
            if !ownedByOther, (!fileManager.fileExists(atPath: dir.appendingPathComponent(name).path) || name == prior) {
                return name
            }
            n += 1
        }
    }

    // MARK: - Migration

    /// 旧版把 episode.mp4 与 info.json 放在同一个哈希目录，队列也在媒体目录里。
    /// 升级后首次读取时把旧下载搬到新的媒体目录、写入统一索引，并清理旧目录与旧队列文件。
    static func migrateLegacyIfNeeded() {
        migrateLegacy(legacyRoot: defaultMediaRoot, storeRoot: defaultStoreRoot)
    }

    static func migrateLegacy(legacyRoot: URL, storeRoot: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyRoot.path) else { return }
        try? fm.createDirectory(at: storeRoot, withIntermediateDirectories: true)
        let legacyQueue = legacyRoot.appendingPathComponent("queue.json")

        // 队列迁移
        if fm.fileExists(atPath: legacyQueue.path) {
            let newQueue = storeRoot.appendingPathComponent("queue.json")
            if fm.fileExists(atPath: newQueue.path) {
                try? fm.removeItem(at: legacyQueue)
            } else {
                try? fm.moveItem(at: legacyQueue, to: newQueue)
            }
        }

        guard let contents = try? fm.contentsOfDirectory(at: legacyRoot, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return }
        let candidates = contents.filter { folder in
            (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
                && fm.fileExists(atPath: folder.appendingPathComponent("info.json").path)
                && fm.fileExists(atPath: folder.appendingPathComponent("episode.mp4").path)
        }
        guard !candidates.isEmpty else { return }

        indexLock.lock()
        defer { indexLock.unlock() }
        let archive = OfflineArchive(mediaRoot: legacyRoot, storeRoot: storeRoot)
        var index = (try? archive.loadIndex()) ?? []
        var changed = false
        for folder in candidates {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("info.json")),
                  let legacy = try? JSONDecoder().decode(SavedEpisode.self, from: data),
                  folder.lastPathComponent == legacy.id else { continue }
            let video = folder.appendingPathComponent("episode.mp4")
            guard let size = try? video.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) == legacy.bytes, legacy.bytes > 0 else { continue }
            let base = archiveBaseName(legacy)
            let name = availableName(base: base, in: legacyRoot, entryID: legacy.id, existing: index, fileManager: fm)
            let target = legacyRoot.appendingPathComponent(name)
            let alreadyMigrated = fm.fileExists(atPath: target.path) && index.contains { $0.id == legacy.id && $0.directoryPath == legacyRoot.path && $0.fileName == name }
            if !alreadyMigrated {
                do {
                    try fm.moveItem(at: video, to: target)
                } catch { continue }
                var upgraded = legacy
                upgraded.fileName = name
                upgraded.directoryPath = legacyRoot.path
                index.removeAll { $0.id == upgraded.id }
                index.append(upgraded)
                changed = true
            }
            try? fm.removeItem(at: folder)
        }
        if changed {
            try? archive.writeIndex(index)
        }
    }

    private static func archiveBaseName(_ entry: SavedEpisode) -> String {
        mediaBaseName(title: entry.drama.title, episodeIndex: entry.episode.index)
    }
}
