// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 下载位置：默认在应用内部目录；自定义目录只保存 .mp4 媒体文件，索引与队列由应用单独保存。
enum DownloadLocation {
    private static let pathKey = "download.directory.path"
    private static let bookmarkKey = "download.directory.bookmark"

    static func current() -> URL? {
        let defaults = UserDefaults.standard
        #if targetEnvironment(macCatalyst)
        if let data = defaults.data(forKey: bookmarkKey) {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                if stale { save(url) }
                return url
            }
        }
        #endif
        if let path = defaults.string(forKey: pathKey), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return nil
    }

    static func save(_ url: URL) {
        let defaults = UserDefaults.standard
        #if targetEnvironment(macCatalyst)
        let scoped = url.startAccessingSecurityScopedResource()
        if let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(data, forKey: bookmarkKey)
        }
        if scoped { url.stopAccessingSecurityScopedResource() }
        #endif
        defaults.set(url.path, forKey: pathKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: pathKey)
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }
}

@MainActor final class DownloadLibrary: ObservableObject {
    static let shared = DownloadLibrary()
    struct Job: Codable, Identifiable {
        let drama: Drama
        let episode: Episode
        let quality: String
        var id: String { SavedEpisode.key(drama.id, episode.id) }
        var state: String = "排队中"
        var fraction: Double = 0
        var waiting = true
    }
    @Published private(set) var jobs = [Job]()
    @Published private(set) var saved = [SavedEpisode]()
    @Published var message: String?
    /// 当前媒体目录，默认位置或用户自定义位置。
    @Published private(set) var mediaDirectory: URL
    @Published private(set) var usesCustomDirectory: Bool
    private var running: String?
    private var worker: Task<Void, Never>?
    private var archive: OfflineArchive
    private var queueURL: URL { archive.queueURL }

    private init() {
        let custom = DownloadLocation.current()
        let root = custom ?? OfflineArchive.defaultMediaRoot
        archive = OfflineArchive(mediaRoot: root, storeRoot: OfflineArchive.defaultStoreRoot)
        mediaDirectory = root
        usesCustomDirectory = custom != nil
        do {
            saved = try archive.list()
            if FileManager.default.fileExists(atPath: queueURL.path) {
                let queue = try JSONDecoder().decode([Job].self, from: Data(contentsOf: queueURL))
                jobs = queue.filter { job in !saved.contains { $0.id == job.id } }.map {
                    var j = $0; j.waiting = false; j.fraction = 0; j.state = "已暂停"; return j
                }
            }
        } catch { message = "下载记录暂时无法读取，请稍后重试。" }
    }

    /// 切换媒体保存位置；已下载条目按各自记录的位置继续读取，之后的新下载写入新位置。
    @discardableResult
    func setMediaDirectory(_ url: URL) -> Bool {
        let target = url.standardizedFileURL
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
        } catch {
            message = "无法使用该文件夹，请重新选择。"
            return false
        }
        guard fm.isWritableFile(atPath: target.path) else {
            message = "该文件夹不可写，请重新选择。"
            return false
        }
        DownloadLocation.save(target)
        archive = OfflineArchive(mediaRoot: target, storeRoot: OfflineArchive.defaultStoreRoot)
        mediaDirectory = target
        usesCustomDirectory = true
        message = nil
        return true
    }

    func resetMediaDirectory() {
        DownloadLocation.clear()
        archive = OfflineArchive.default
        mediaDirectory = OfflineArchive.defaultMediaRoot
        usesCustomDirectory = false
        message = nil
    }

    func local(_ drama: Drama, _ episode: Episode) -> (URL, String)? {
        guard let entry = saved.first(where: { $0.drama.id == drama.id && $0.episode.id == episode.id }),
              archive.exists(entry) else { return nil }
        return (archive.movie(entry), entry.definition)
    }

    func enqueue(_ detail: DramaDetail, ids: Set<String>, quality: String) {
        var taken = Set(saved.map(\.id) + jobs.map(\.id))
        for episode in detail.episodes where ids.contains(episode.id) {
            let job = Job(drama: detail.drama, episode: episode, quality: quality)
            if taken.insert(job.id).inserted { jobs.append(job) }
        }
        persistQueue()
        startNext()
    }

    private func persistQueue() {
        do {
            try FileManager.default.createDirectory(at: archive.storeRoot, withIntermediateDirectories: true)
            try JSONEncoder().encode(jobs).write(to: queueURL, options: .atomic)
        } catch { message = "无法保存队列，请检查剩余空间。" }
    }

    func remove(_ entry: SavedEpisode) {
        do { try archive.remove(entry); saved.removeAll { $0.id == entry.id } }
        catch { message = "删除未完成，请稍后重试。" }
    }
    func cancel(_ job: Job) {
        if running == job.id { worker?.cancel() }
        jobs.removeAll { $0.id == job.id }
        persistQueue()
    }
    func toggle(_ job: Job) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        if running == job.id { worker?.cancel() }
        jobs[i].waiting.toggle()
        jobs[i].state = jobs[i].waiting ? "排队中" : "已暂停"
        jobs[i].fraction = 0
        persistQueue()
        startNext()
    }

    private func startNext() {
        guard running == nil, let job = jobs.first(where: \.waiting) else { return }
        running = job.id
        worker = Task {
            let activity = UUID()
            TransferIdleTimer.acquire(activity)
            defer { TransferIdleTimer.release(activity); running = nil; worker = nil; persistQueue(); startNext() }
            do {
                let track = try await DramaAPI.shared.track(episodeID: job.episode.id, seriesID: job.drama.id, quality: job.quality,
                                                            isAlbumEpisode: job.episode.isAlbumEpisode)
                try Task.checkCancellation()
                let source = try await MediaPreparer.shared.prepare(track: track, episodeID: job.episode.id) { [weak owner = self] status, progress in
                    Task { @MainActor in
                        guard let self = owner, self.running == job.id,
                              let i = self.jobs.firstIndex(where: { $0.id == job.id && $0.waiting }) else { return }
                        self.jobs[i].state = status
                        self.jobs[i].fraction = progress.isFinite ? min(max(progress, 0), 1) : 0
                    }
                }
                try Task.checkCancellation()
                await MediaPreparer.shared.pin(source)
                defer { Task { await MediaPreparer.shared.unpin(source) } }
                let archive = archive
                let copy = Task.detached(priority: .utility) {
                    try archive.store(source, drama: job.drama, episode: job.episode, definition: track.definition)
                }
                let entry = try await withTaskCancellationHandler(operation: { try await copy.value }, onCancel: { copy.cancel() })
                guard jobs.contains(where: { $0.id == job.id }) else { try? archive.remove(entry); return }
                saved.insert(entry, at: 0)
                jobs.removeAll { $0.id == job.id }
            } catch {
                guard !Task.isCancelled, let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
                jobs[i].state = (error as? CocoaError)?.code == .fileWriteOutOfSpace ? "存储空间不足" : "下载失败，可重试"
                jobs[i].waiting = false
            }
        }
    }
}

struct EpisodeDownloadButton: View {
    let detail: DramaDetail
    @State private var shown = false
    var body: some View {
        Button { shown = true } label: { Label("下载", systemImage: "arrow.down.circle") }
            .accessibilityIdentifier("detail.download")
            .sheet(isPresented: $shown) { EpisodeDownloadPicker(detail: detail) }
    }
}

struct EpisodeDownloadPicker: View {
    @EnvironmentObject private var model: AppModel
    let detail: DramaDetail
    var initial: Int = 0
    var inline = false
    var onFinish: (() -> Void)? = nil
    @ObservedObject private var store = DownloadLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Set<String>()
    @AppStorage("offline.quality") private var quality = ""
    private var available: [Episode] {
        let taken = Set(store.saved.map(\.id) + store.jobs.map(\.id))
        return detail.episodes.filter { !taken.contains(SavedEpisode.key(detail.drama.id, $0.id)) }
    }

    var body: some View {
        if inline {
            content
        } else {
            NavigationStack {
                content
                    .padding()
                    .navigationTitle("下载选集")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            }.tint(model.appearance.accent)
        }
    }

    private func episodeGrid(ids: Set<String>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 6)], spacing: 6) {
            ForEach(detail.episodes) { episode in
                let selected = selection.contains(episode.id)
                let enabled = ids.contains(episode.id)
                Button {
                    if selected { selection.remove(episode.id) } else { selection.insert(episode.id) }
                } label: {
                    Text(enabled ? "\(episode.index)" : "✓ \(episode.index)")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(selected ? model.appearance.onAccent : model.appearance.accent)
                        .background(selected ? model.appearance.accent : Color.clear,
                                    in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                            .stroke(selected ? Color.clear : model.appearance.accent, lineWidth: 1))
                }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.5)
            }
        }
    }

    private var content: some View {
        let ids = Set(available.map(\.id))
        return VStack(alignment: .leading, spacing: 14) {
            Text(detail.drama.title).font(.headline).lineLimit(2)
            EditorialSlidingPillBar(items: PlaybackQuality.options, selection: $quality,
                                    title: { PlaybackQuality.label($0) },
                                    style: .primary, equalWidth: true, idleStroke: true)
            HStack(spacing: 8) {
                let secondaryShape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                Button { selection = selection == ids ? [] : ids } label: {
                    Text(selection == ids ? "取消全选" : "全选")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(model.appearance.accent)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.clear, in: secondaryShape)
                        .overlay(secondaryShape.stroke(model.appearance.accent, lineWidth: 1))
                }.buttonStyle(.plain)
                Spacer()
                Button {
                    selection = Set(detail.episodes.dropFirst(initial).filter { ids.contains($0.id) }.prefix(10).map(\.id))
                } label: {
                    Text("从本集选 10 集")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(model.appearance.accent)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.clear, in: secondaryShape)
                        .overlay(secondaryShape.stroke(model.appearance.accent, lineWidth: 1))
                }.buttonStyle(.plain)
            }.disabled(ids.isEmpty).opacity(ids.isEmpty ? 0.45 : 1)
            if inline {
                // 内联在更多设置浮窗的外层 ScrollView 里，不能再套内层 ScrollView，否则滚轮会被内层吃掉。
                episodeGrid(ids: ids)
            } else {
                ScrollView { episodeGrid(ids: ids) }
            }
            Text("已下载或排队中的剧集会显示勾号。请保持应用在前台，使用蜂窝网络会消耗流量。").font(.caption).foregroundStyle(model.appearance.muted)
            Button {
                store.enqueue(detail, ids: selection.intersection(ids), quality: quality)
                if let onFinish { onFinish() } else { dismiss() }
            } label: {
                Text("加入下载队列（\(selection.intersection(ids).count) 集）")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent, cornerRadius: AppButtonRadius.regular)).disabled(selection.isDisjoint(with: ids)).accessibilityIdentifier("download.enqueue")
        }
        .onAppear { if detail.episodes.indices.contains(initial), ids.contains(detail.episodes[initial].id) { selection.insert(detail.episodes[initial].id) } }
    }
}
