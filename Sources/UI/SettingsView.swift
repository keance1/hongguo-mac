// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers

/// Bridges `CacheStorage` to iOS playback, image (`URLCache`) and unsigned-IPA update caches.
enum AppCacheStorage {
    /// Empty SQLite `Cache.db` metadata overhead observed right after `URLCache.shared.removeAllCachedResponses()`.
    private static var emptyImageCacheFloor: Int64 = 0

    private static func currentImageBytes() -> Int64 {
        let raw = Int64(max(0, URLCache.shared.currentDiskUsage))
        if raw < emptyImageCacheFloor { emptyImageCacheFloor = raw }
        return max(0, raw - emptyImageCacheFloor)
    }

    private static func clearImageCache() async {
        URLCache.shared.removeAllCachedResponses()
        try? await Task.sleep(nanoseconds: 120_000_000)
        let residual = Int64(max(0, URLCache.shared.currentDiskUsage))
        // Keep the baseline strictly bounded so real cached responses are never hidden.
        emptyImageCacheFloor = min(residual, 512 * 1024)
    }

    static func measure() async -> CacheSnapshot {
        await CacheStorage.measure(
            measureMedia: { await MediaPreparer.shared.cacheSize() },
            measureImage: { currentImageBytes() },
            updatesDirectory: UpdateService.cacheDirectory
        )
    }

    static func clear(_ category: CacheCategory, allowUpdatesCleanup: Bool) async throws -> CacheSnapshot {
        let snapshot = try await CacheStorage.clear(
            category,
            allowUpdatesCleanup: allowUpdatesCleanup,
            clearMedia: { try await MediaPreparer.shared.clearCache() },
            clearImage: { await clearImageCache() },
            updatesDirectory: UpdateService.cacheDirectory,
            measureMedia: { await MediaPreparer.shared.cacheSize() },
            measureImage: { currentImageBytes() }
        )
        if category == .updates && allowUpdatesCleanup {
            await MainActor.run { UpdateService.shared.discardFile() }
        }
        return snapshot
    }

    static func clearAll(allowUpdatesCleanup: Bool) async throws -> CacheSnapshot {
        let snapshot = try await CacheStorage.clearAll(
            allowUpdatesCleanup: allowUpdatesCleanup,
            clearMedia: { try await MediaPreparer.shared.clearCache() },
            clearImage: { await clearImageCache() },
            updatesDirectory: UpdateService.cacheDirectory,
            measureMedia: { await MediaPreparer.shared.cacheSize() },
            measureImage: { currentImageBytes() }
        )
        if allowUpdatesCleanup {
            await MainActor.run { UpdateService.shared.discardFile() }
        }
        return snapshot
    }
}

/// 设置项卡片：标题在上、内容放进深色圆角卡片、说明在下。用于设置页与独立设置窗口。
struct SettingsCard<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let title: String?
    let footer: String?
    private let content: Content

    init(title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        let theme = model.appearance
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(theme.separator, lineWidth: 1)
            )
            if let footer {
                Text(footer)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 设置单页（iOS）：账号、外观、播放、记录与下载、存储、版本更新与关于全部平铺在同一页。
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AccountSettingsView()
                AppearanceSettingsView()
                PlaybackSettingsView()
                DanmakuSettingsView()
                QualitySettingsView()
                SpeedSettingsView()
                ReservationReminderSettingsView()
                StatisticsSettingsView()
                DownloadsSettingsView()
                StorageSettingsView()
                UpdateSettingsView()
                AboutSettingsView()
            }
            .padding(16)
        }
        .background(model.appearance.background.ignoresSafeArea())
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .secondaryPage()
    }
}

/// 预约提醒卡片：本机预约上线提醒开关。
struct ReservationReminderSettingsView: View {
    @ObservedObject private var localReservations = LocalReservations.shared

    var body: some View {
        SettingsCard(footer: "打开应用时检查排期，确认正片上线后通知一次。下拉可刷新全部排期。本机预约不会上传到账号。") {
            LabeledSwitchRow(title: "本机预约上线提醒", isOn: Binding(get: { localReservations.remindersEnabled }, set: { enabled in
                Task { await localReservations.setReminders(enabled) }
            }))
            .disabled(localReservations.requestingPermission)
            .accessibilityIdentifier("reservations.reminders")
        }
    }
}

/// 设置窗口右侧主区域可用尺寸（不含页边距），用于让统计页等自适应窗口大小。
private struct SettingsPaneSizeKey: EnvironmentKey {
    static let defaultValue = CGSize(width: 340, height: 620)
}

extension EnvironmentValues {
    var settingsPaneSize: CGSize {
        get { self[SettingsPaneSizeKey.self] }
        set { self[SettingsPaneSizeKey.self] = newValue }
    }
}

/// 统计：观看统计直接显示在设置窗口右侧，并按窗口可用尺寸自适应：宽时左右双栏，窄时上下排列。
struct StatisticsSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.settingsPaneSize) private var paneSize
    @State private var confirmClearStats = false

    var body: some View {
        WatchStatsReader { snapshot, today in
            let width = max(1, paneSize.width)
            let spacing: CGFloat = 12
            let wide = width >= 500
            let column = wide ? max(1, (width - spacing) / 2) : width
            // 高度充足时放大格子但不超过 22；窗口较矮时缩小，尽量完整显示热力图。
            let maxCell: CGFloat = min(22, max(12, (paneSize.height - 210) / 7))
            let dates = watchHeatmapDates(today: today)
            VStack(alignment: .leading, spacing: 14) {
                Group {
                    if wide {
                        EqualHeightColumns(spacing: spacing) {
                            WatchSummaryCard(snapshot: snapshot, today: today, dates: dates, colors: model.appearance)
                            WatchHeatmapCard(snapshot: snapshot, today: today, dates: dates, colors: model.appearance,
                                             width: column, maxCell: maxCell)
                        }
                    } else {
                        VStack(spacing: spacing) {
                            WatchSummaryCard(snapshot: snapshot, today: today, dates: dates, colors: model.appearance)
                            WatchHeatmapCard(snapshot: snapshot, today: today, dates: dates, colors: model.appearance,
                                             width: column, maxCell: maxCell)
                        }
                    }
                }
                .frame(width: width)

                let empty = snapshot.totalMillis == 0
                let theme = model.appearance
                HStack(spacing: 10) {
                    if empty {
                        Text("暂无记录").font(.caption).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                    Button(role: .destructive) {
                        confirmClearStats = true
                    } label: {
                        Label("清空观看统计", systemImage: "calendar")
                    }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: Color.red, foreground: empty ? theme.muted : Color.red, cornerRadius: AppButtonRadius.large, fontWeight: .regular))
                    .disabled(empty)
                    .accessibilityIdentifier("storage.clearWatchStats")
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert("清空观看统计？", isPresented: $confirmClearStats) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) { WatchTimeTracker.shared.clear() }
        } message: {
            Text("将永久删除本机所有观看时长和热力图数据。观看历史和续播进度会保留。")
        }
    }
}

/// 下载：下载管理直接显示在设置窗口右侧，下方是下载位置设置。
struct DownloadsSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var downloads = DownloadLibrary.shared
    @State private var choosingDownloadFolder = false
    @State private var downloadFolderError: String?
    @State private var removals = [SavedEpisode]()

    private var groups: [[SavedEpisode]] {
        var seen = Set<String>()
        let all = Dictionary(grouping: downloads.saved, by: { $0.drama.id })
        return downloads.saved.compactMap { entry in
            seen.insert(entry.drama.id).inserted ? all[entry.drama.id]?.sorted { $0.episode.index < $1.episode.index } : nil
        }
    }

    var body: some View {
        let theme = model.appearance
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "下载管理", footer: "请保持应用在前台。暂停后会从该集开头重试，已完成的分集不受影响。") {
                downloadManager(theme: theme)
            }

            SettingsCard(title: "下载位置", footer: "下载目录只保存 .mp4 剧集文件，下载记录与队列由应用单独管理。更改位置只影响之后下载的剧集，已下载的文件仍保留在原位置并可正常播放。") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(downloads.usesCustomDirectory ? "自定义位置" : "默认位置")
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                    Text(downloads.mediaDirectory.path)
                        .font(.footnote.monospaced())
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("storage.downloadDirectory.path")
                }
                Button {
                    downloadFolderError = nil
                    choosingDownloadFolder = true
                } label: {
                    Label("更改下载位置…", systemImage: "folder")
                }
                .buttonStyle(CompactActionButtonStyle(tint: theme.accent, foreground: theme.onAccent))
                .accessibilityIdentifier("storage.downloadDirectory.choose")
                if downloads.usesCustomDirectory {
                    Button(role: .destructive) {
                        downloads.resetMediaDirectory()
                        downloadFolderError = nil
                    } label: {
                        Label("恢复默认位置", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: Color.red, foreground: Color.red, cornerRadius: AppButtonRadius.large, fontWeight: .regular))
                    .accessibilityIdentifier("storage.downloadDirectory.reset")
                }
                if let downloadFolderError {
                    Label(downloadFolderError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .fileImporter(isPresented: $choosingDownloadFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                let ok = downloads.setMediaDirectory(url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                if !ok { downloadFolderError = downloads.message ?? "无法使用该文件夹，请重新选择。" }
                if ok { downloadFolderError = nil }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    downloadFolderError = "选择文件夹失败：\(error.localizedDescription)"
                }
            }
        }
        .confirmationDialog("删除选中的 \(removals.count) 集下载？", isPresented: Binding(
            get: { !removals.isEmpty }, set: { if !$0 { removals = [] } }), titleVisibility: .visible, presenting: removals) { entries in
            Button("删除下载", role: .destructive) { entries.forEach(downloads.remove) }
        }
    }

    @ViewBuilder
    private func downloadManager(theme: ThemeColors) -> some View {
        if let message = downloads.message {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Color.red)
        }

        if !downloads.jobs.isEmpty {
            Text("下载队列")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.muted)
            ForEach(downloads.jobs) { job in
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(job.drama.title) · 第 \(job.episode.index) 集")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                        Text(job.state)
                            .font(.caption)
                            .foregroundStyle(theme.muted)
                        if job.waiting {
                            ProgressView(value: job.fraction)
                                .tint(theme.accent)
                        }
                    }
                    Spacer(minLength: 8)
                    Button(job.waiting ? "暂停" : (job.state == "已暂停" ? "继续" : "重试")) { downloads.toggle(job) }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .buttonStyle(.plain)
                    Button("取消", role: .destructive) { downloads.cancel(job) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
        }

        if downloads.saved.isEmpty && downloads.jobs.isEmpty {
            Label("在剧集详情或播放页的「更多」中选择下载", systemImage: "arrow.down.circle")
                .font(.subheadline)
                .foregroundStyle(theme.ink.opacity(0.82))
        }

        ForEach(groups, id: \.first?.drama.id) { group in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(group.first?.drama.title ?? "")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button("删除整剧") { removals = group }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .buttonStyle(.plain)
                }
                ForEach(group) { entry in
                    HStack(spacing: 8) {
                        Button {
                            let episodes = group.map(\.episode)
                            let detail = DramaDetail(drama: entry.drama, episodes: episodes)
                            model.play(detail, index: group.firstIndex(where: { $0.id == entry.id }), offlineOnly: true)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.circle.fill")
                                    .foregroundStyle(theme.accent)
                                Text("第 \(entry.episode.index) 集")
                                    .foregroundStyle(theme.ink)
                                Spacer(minLength: 8)
                                Text(entry.definition + " · " + ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))
                                    .font(.caption)
                                    .foregroundStyle(theme.muted)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("download.play." + entry.id)
                        Button {
                            removals = [entry]
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.semibold))
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.muted)
                        .accessibilityLabel("删除第 \(entry.episode.index) 集下载")
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.top, 2)
        }
    }
}

/// 版本更新入口卡片（iOS 单页设置使用）。
struct UpdateSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = UpdateService.shared

    private var updateRowSubtitle: String {
        if updates.phase == .downloading {
            let pct = Int((min(max(updates.progress, 0), 1) * 100).rounded())
            return "正在下载更新包 \(pct)%"
        }
        if updates.phase == .ready, let manifest = updates.manifest {
            return "v\(manifest.version) 已校验就绪 · 点此导出"
        }
        if updates.hasPendingUpdate, let manifest = updates.manifest {
            return "发现新版本 v\(manifest.version) · 点此查看"
        }
        return "当前 v\(appShortVersion) · 检查是否有新版本"
    }

    var body: some View {
        SettingsCard(title: "版本更新") {
            NavigationLink {
                UpdateView()
            } label: {
                SettingsHubRow(
                    title: "检查更新",
                    subtitle: updateRowSubtitle,
                    status: "",
                    symbol: "arrow.triangle.2.circlepath",
                    tint: model.appearance.accent
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("my.updates")
        }
    }
}

/// 关于：居中品牌卡片（logo、版本、说明、链接按钮、版权），macOS 设置窗口在卡片下方内嵌版本更新。
struct AboutSettingsView: View {
    var includesUpdates = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            aboutCard
            if includesUpdates { UpdateInlineSettingsView() }
        }
        .accessibilityIdentifier("my.aboutSection")
    }

    private var aboutCard: some View {
        let theme = model.appearance
        return SettingsCard {
            VStack(spacing: 12) {
                Image("HawthornLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)

                VStack(spacing: 5) {
                    Text("有个果 for macOS")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("版本 \(appVersionText)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                    VStack(spacing: 3) {
                        Text("为桌面提供更好体验。")
                        Text("基于 OOIUa/hongguo-ios 修改。")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)
                    .padding(.top, 8)
                }

                HStack(spacing: 10) {
                    Link(destination: URL(string: "https://github.com/OOIUa/hongguo-ios")!) {
                        aboutPill("iOS 原版项目", theme: theme)
                    }
                    .buttonStyle(.plain)
                    Link(destination: URL(string: "https://github.com/OOIUa/hongguo-android")!) {
                        aboutPill("Android 原项目", theme: theme)
                    }
                    .buttonStyle(.plain)
                    Link(destination: URL(string: "https://github.com/keance1/hongguo-mac")!) {
                        aboutPill("在 GitHub 上查看", theme: theme)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)

                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11, weight: .semibold))
                    Text("GPL-3.0-only 开源许可")
                    Text("·")
                    Text("© 2026 有个果")
                }
                .font(.system(size: 11))
                .foregroundStyle(theme.muted)
                .padding(.top, 6)
                .accessibilityLabel("GPL-3.0 开源许可")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
    }

    private func aboutPill(_ title: String, theme: ThemeColors) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
        return Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Color.clear, in: shape)
            .overlay(shape.stroke(theme.accent, lineWidth: 1))
            .contentShape(shape)
    }
}

private var appShortVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
}

private var appVersionText: String {
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    return "\(appShortVersion) (\(build))"
}

private struct SettingsHubRow: View {
    let title: String
    let subtitle: String
    let status: String
    let symbol: String
    let tint: Color
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(status)
                .font(.subheadline)
                .foregroundStyle(theme.muted)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.muted)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

/// 通用（设置窗口）：外观、播放、画质、倍速、预约提醒五组卡片集中在一页。
struct GeneralSettingsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            AppearanceSettingsView()
            PlaybackSettingsView()
            QualitySettingsView()
            SpeedSettingsView()
            DanmakuSettingsView()
            ReservationReminderSettingsView()
        }
    }
}

/// 外观设置：外观模式（跟随系统 / 浅色 / 深色）。主题样式已固定，不再提供切换。
struct AppearanceSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "外观") {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(AppearanceMode.allCases) { mode in
                        let selected = model.currentMode == mode
                        Button {
                            model.appearanceMode = mode
                        } label: {
                            SettingsPreviewTile(title: mode.name, selected: selected, previewHeight: 72) {
                                AppearanceModePreview(mode: mode)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mode.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("appearance.mode.\(mode.rawValue)")
                    }
                }
                .accessibilityIdentifier("appearance.mode")
                .padding(.vertical, 2)
            }
            SettingsCard(title: "主题色", footer: "主题色用于文字、图标与选中强调；主题色2固定为浅色纯白、深色同右侧背景。") {
                HStack(alignment: .top, spacing: 16) {
                    themeColumn(title: "浅色模式", dark: false, accentHex: $model.lightAccentHex)
                    Rectangle()
                        .fill(model.appearance.separator)
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                    themeColumn(title: "深色模式", dark: true, accentHex: $model.darkAccentHex)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 单侧主题色栏：模式标题 + 主题色 + 对应预览（主题色2 固定为浅色纯白 / 深色右侧背景）。
    private func themeColumn(title: String, dark: Bool, accentHex: Binding<UInt32>) -> some View {
        let theme = model.appearance
        let secondary: Color = dark ? Color(hex: 0x1C1C1E) : .white
        return VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.muted)
            accentRow(title: "主题色", hex: accentHex, identifier: dark ? "appearance.theme.dark" : "appearance.theme.light")
            ThemePairPreview(dark: dark, accent: Color(hex: accentHex.wrappedValue), secondary: secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accentRow(title: String, hex: Binding<UInt32>, identifier: String) -> some View {
        let theme = model.appearance
        return HStack(spacing: 12) {
            Text(title)
                .font(.body)
                .foregroundStyle(theme.ink)
            Spacer(minLength: 8)
            Text(String(format: "#%06X", hex.wrappedValue))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.muted)
            ThemeColorPicker(hex: hex, identifier: identifier)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 主题色与主题色2的简易抽象预览：左侧栏用主题色2，右侧主区展示主题色文字/指示与主题色2主按钮。
private struct ThemePairPreview: View {
    let dark: Bool
    let accent: Color
    let secondary: Color

    var body: some View {
        let contentBG = dark ? Color(hex: 0x1C1C1E) : Color.white
        let ink = dark ? Color.white : Color.black
        let border = dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
        let divider = dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(accent.opacity(0.85)).frame(width: 16, height: 4)
                    Capsule().fill(ink.opacity(0.28)).frame(width: 12, height: 4)
                    Capsule().fill(ink.opacity(0.28)).frame(width: 14, height: 4)
                }
                .padding(.horizontal, 6)
                .padding(.top, 10)
                .frame(width: 30, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(secondary)
                Rectangle().fill(divider).frame(width: 1).frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(accent).frame(width: 7, height: 7)
                        Capsule().fill(ink.opacity(0.55)).frame(width: 34, height: 5)
                    }
                    Capsule()
                        .fill(secondary)
                        .overlay(Capsule().stroke(accent, lineWidth: 1))
                        .frame(width: 56, height: 15)
                    Capsule().fill(ink.opacity(0.18)).frame(width: 42, height: 4)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(contentBG)
            }
            .frame(height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(border, lineWidth: 1))
        }
    }
}

/// 主题色选择器（组合）：色块按钮打开小面板 = 预设色板 + HSV（色相/饱和度/明度）滑条 + 十六进制输入。
private struct ThemeColorPicker: View {
    @Binding var hex: UInt32
    var identifier: String
    @EnvironmentObject private var model: AppModel
    @State private var showPanel = false
    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var brightness: Double = 0
    @State private var hexText = ""

    /// 预设色板：前两个为原有默认浅/深主题色，其余为常用低饱和与强调色。
    private static let presets: [UInt32] = [
        0x8B2B28, 0x671215, 0xB3261E, 0xD1432F, 0xE07A5F, 0xD98C00, 0xC9A227, 0x6A994E,
        0x2D6A4F, 0x0F766E, 0x1D4ED8, 0x3B5BDB, 0x5B4B8A, 0x7C3AED, 0xA23D8E, 0x4B5563,
    ]

    var body: some View {
        let theme = model.appearance
        Button {
            if !showPanel { syncFromBinding() }
            showPanel.toggle()
        } label: {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(hex: hex))
                .frame(width: 30, height: 22)
                .overlay(shape.stroke(theme.muted.opacity(0.35), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择主题色")
        .accessibilityIdentifier(identifier)
        .popover(isPresented: $showPanel, arrowEdge: .bottom) {
            panel
        }
        .onAppear { syncFromBinding() }
        .onChange(of: hex) { value in
            if Self.rgbHex(hue: hue, saturation: saturation, brightness: brightness) != value {
                let c = Self.hsv(from: value)
                hue = c.h; saturation = c.s; brightness = c.v
            }
            let raw = hexText.replacingOccurrences(of: "#", with: "")
            if raw.count != 6 || UInt32(raw, radix: 16) != value {
                hexText = String(format: "#%06X", value)
            }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            presetGrid
            sliders
            hexRow
        }
        .padding(14)
        .frame(width: 252)
    }

    private var presetGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {
            ForEach(Self.presets, id: \.self) { preset in
                presetSwatch(preset)
            }
        }
    }

    private func presetSwatch(_ preset: UInt32) -> some View {
        let theme = model.appearance
        let selected = preset == hex
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Button { apply(preset) } label: {
            shape
                .fill(Color(hex: preset))
                .frame(width: 22, height: 22)
                .overlay(shape.stroke(selected ? theme.ink : theme.muted.opacity(0.25), lineWidth: selected ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(format: "#%06X", preset))
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 12) {
            ColorGradientSlider(value: Binding(get: { hue }, set: { hue = $0; updateFromSliders() }),
                                gradient: hueGradient)
            ColorGradientSlider(value: Binding(get: { saturation }, set: { saturation = $0; updateFromSliders() }),
                                gradient: saturationGradient)
            ColorGradientSlider(value: Binding(get: { brightness }, set: { brightness = $0; updateFromSliders() }),
                                gradient: brightnessGradient)
        }
    }

    private var saturationGradient: LinearGradient {
        let start: Color = Color(hue: hue, saturation: 0, brightness: brightness)
        let end: Color = Color(hue: hue, saturation: 1, brightness: brightness)
        return LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing)
    }

    private var brightnessGradient: LinearGradient {
        let end: Color = Color(hue: hue, saturation: saturation, brightness: 1)
        return LinearGradient(colors: [.black, end], startPoint: .leading, endPoint: .trailing)
    }

    private var hexRow: some View {
        let theme = model.appearance
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(hex: hex))
                .frame(width: 34, height: 26)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(theme.muted.opacity(0.35), lineWidth: 1))
            TextField("", text: $hexText, prompt: Text("#RRGGBB").foregroundStyle(theme.muted), axis: .vertical)
                .lineLimit(1)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.ink)
                .tint(theme.ink)
                .focusEffectDisabled()
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(theme.sidebar, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(theme.accent, lineWidth: 1))
                .onSubmit { applyHexText() }
                .onChange(of: hexText) { text in applyHexText(text) }
        }
    }

    private var hueGradient: LinearGradient {
        let stops: [Double] = [0, 1.0 / 6, 2.0 / 6, 3.0 / 6, 4.0 / 6, 5.0 / 6, 1.0]
        let colors: [Color] = stops.map { Color(hue: $0, saturation: 1, brightness: 1) }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    private func syncFromBinding() {
        let value = hex
        let c = Self.hsv(from: value)
        hue = c.h; saturation = c.s; brightness = c.v
        hexText = String(format: "#%06X", value)
    }

    private func apply(_ value: UInt32) {
        if hex != value { hex = value }
        let c = Self.hsv(from: value)
        hue = c.h; saturation = c.s; brightness = c.v
        hexText = String(format: "#%06X", value)
    }

    private func updateFromSliders() {
        let value = Self.rgbHex(hue: hue, saturation: saturation, brightness: brightness)
        if hex != value { hex = value }
        hexText = String(format: "#%06X", value)
    }

    private func applyHexText() {
        let raw = hexText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return }
        if value != hex {
            hex = value
            let c = Self.hsv(from: value)
            hue = c.h; saturation = c.s; brightness = c.v
        }
    }

    /// 输入到 6 位有效十六进制时即时生效。
    private func applyHexText(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return }
        if value != hex {
            hex = value
            let c = Self.hsv(from: value)
            hue = c.h; saturation = c.s; brightness = c.v
        }
    }

    /// RGB(0xRRGGBB) → HSV（h/s/v 均为 0...1）。
    private static func hsv(from value: UInt32) -> (h: Double, s: Double, v: Double) {
        let r = Double((value >> 16) & 255) / 255
        let g = Double((value >> 8) & 255) / 255
        let b = Double(value & 255) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    /// HSV（0...1）→ RGB(0xRRGGBB)。
    private static func rgbHex(hue: Double, saturation: Double, brightness: Double) -> UInt32 {
        let h = (hue - hue.rounded(.down)) * 6
        let i = Int(h), f = h - Double(i)
        let p = brightness * (1 - saturation)
        let q = brightness * (1 - f * saturation)
        let t = brightness * (1 - (1 - f) * saturation)
        let (r, g, b): (Double, Double, Double)
        switch ((i % 6) + 6) % 6 {
        case 0: (r, g, b) = (brightness, t, p)
        case 1: (r, g, b) = (q, brightness, p)
        case 2: (r, g, b) = (p, brightness, t)
        case 3: (r, g, b) = (p, q, brightness)
        case 4: (r, g, b) = (t, p, brightness)
        default: (r, g, b) = (brightness, p, q)
        }
        func channel(_ x: Double) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
        return (channel(r) << 16) | (channel(g) << 8) | channel(b)
    }
}

/// 主题色取色面板内的渐变滑条（0...1）。
private struct ColorGradientSlider: View {
    @Binding var value: Double
    let gradient: LinearGradient

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let thumb: CGFloat = 16
            let x = thumb / 2 + CGFloat(min(max(value, 0), 1)) * (width - thumb)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(gradient)
                    .frame(height: 10)
                    .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
                Circle()
                    .fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .overlay(Circle().stroke(Color.black.opacity(0.10), lineWidth: 1))
                    .position(x: x, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                let next = Double((gesture.location.x - thumb / 2) / (width - thumb))
                value = min(max(next, 0), 1)
            })
        }
        .frame(height: 22)
    }
}

/// 画质：默认播放清晰度。
struct QualitySettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "清晰度", footer: "默认清晰度为自动，本集无所选档位时自动匹配最接近画质。") {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(PlaybackQuality.options, id: \.self) { option in
                        let selected = PlaybackQuality.normalize(model.playbackQuality) == option
                        Button {
                            model.playbackQuality = option
                        } label: {
                            SettingsPreviewTile(title: PlaybackQuality.label(option), selected: selected, previewHeight: 72) {
                                QualityPreview(quality: option)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(PlaybackQuality.label(option))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("settings.quality.\(PlaybackQuality.label(option))")
                    }
                }
                .accessibilityIdentifier("settings.quality")
                .padding(.vertical, 2)
            }
        }
    }
}

/// 倍速：默认播放倍速与倍速浮窗两种样式（预览图选择）。
struct SpeedSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "倍速", footer: "长按播放画面可临时 2× 加速，当前倍速高于 2× 时保持当前倍速。") {
                PlaybackSpeedControls(speed: model.speed, accent: model.appearance.accent, identifier: "settings.speed",
                                      title: "倍速", commit: { model.speed = $0 })
                    .padding(.vertical, 4)
            }

            SettingsCard(title: "倍速浮窗", footer: "播放时点击倍速按钮打开；两种浮窗都支持鼠标滚轮精细调速。") {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(SpeedPopupStyle.allCases, id: \.self) { style in
                        let selected = model.speedPopupStyle == style
                        Button {
                            model.speedPopupStyle = style
                        } label: {
                            SpeedPopupStyleTile(style: style, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(style.title)
                        .accessibilityHint(style.hint)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("appearance.speed.\(style.rawValue)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

/// 设置页预览选项卡：上方简易示意图，下方名称；外壳与倍速浮窗预览卡片一致。
private struct SettingsPreviewTile<Preview: View>: View {
    let title: String
    let selected: Bool
    var previewHeight: CGFloat = 74
    @ViewBuilder var preview: () -> Preview
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(theme.dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                preview()
            }
            .frame(height: previewHeight)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            Text(title)
                .font(.system(size: 13, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? theme.accent : theme.ink)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            selected
                ? theme.accent.opacity(theme.dark ? 0.18 : 0.09)
                : (theme.dark ? Color.white.opacity(0.04) : Color.black.opacity(0.025)),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? theme.accent : theme.muted.opacity(0.18), lineWidth: selected ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// 外观模式示意：浅色/深色小窗口，跟随系统为左右半窗拼接。
private struct AppearanceModePreview: View {
    let mode: AppearanceMode

    var body: some View {
        Group {
            switch mode {
            case .system:
                HStack(spacing: 0) {
                    miniWindow(dark: false)
                    miniWindow(dark: true)
                }
            case .light:
                miniWindow(dark: false)
            case .dark:
                miniWindow(dark: true)
            }
        }
        .frame(width: 108, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
        )
    }

    private func miniWindow(dark: Bool) -> some View {
        let bg: Color = dark ? Color(hex: 0x1C1C1E) : Color.white
        let dot: Color = dark ? Color.white.opacity(0.30) : Color.black.opacity(0.16)
        let strong: Color = dark ? Color.white.opacity(0.80) : Color.black.opacity(0.52)
        let weak: Color = dark ? Color.white.opacity(0.24) : Color.black.opacity(0.13)
        return ZStack(alignment: .topLeading) {
            bg
            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(dot).frame(width: 3.5, height: 3.5)
                    }
                }
                Capsule().fill(strong).frame(width: 22, height: 4)
                Capsule().fill(weak).frame(width: 28, height: 3.5)
                Capsule().fill(weak).frame(width: 16, height: 3.5)
                RoundedRectangle(cornerRadius: 2.5).fill(weak).frame(width: 20, height: 10)
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 播放模式示意：沉浸铺满深色画面；传统为主窗口内嵌播放区。
private struct PlaybackModePreview: View {
    let mode: PlaybackMode
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        switch mode {
        case .immersive:
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x3A2420), Color(hex: 0x0D0D10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(0.16), in: Circle())
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        Capsule().fill(theme.accent).frame(width: 34, height: 2.5)
                        Capsule().fill(.white.opacity(0.32)).frame(width: 16, height: 2.5)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .traditional:
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(index == 0 ? theme.accent.opacity(0.85) : theme.muted.opacity(0.28))
                            .frame(width: 16, height: 4.5)
                    }
                }
                .padding(.horizontal, 7)
                .frame(maxHeight: .infinity)
                .background(theme.fill)

                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0x3A2420), Color(hex: 0x0D0D10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 20, height: 20)
                        .background(.white.opacity(0.16), in: Circle())
                    VStack {
                        Spacer()
                        HStack(spacing: 3) {
                            Capsule().fill(theme.accent).frame(width: 24, height: 2)
                            Capsule().fill(.white.opacity(0.3)).frame(width: 10, height: 2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 7)
                        .padding(.bottom, 5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .padding(6)
            }
            .frame(width: 160, height: 60)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(theme.muted.opacity(0.25), lineWidth: 1)
            )
        }
    }
}

/// 画质示意：小屏幕内的像素块越细表示清晰度越高；自动档显示 AUTO。
private struct QualityPreview: View {
    let quality: String
    @EnvironmentObject private var model: AppModel

    private var grid: (cols: Int, rows: Int)? {
        switch quality {
        case "480p": return (4, 2)
        case "720p": return (6, 3)
        case "1080p": return (8, 4)
        default: return nil
        }
    }

    var body: some View {
        let theme = model.appearance
        GeometryReader { geo in
            let screenWidth = min(max(geo.size.width - 8, 72), 104)
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.dark ? Color(hex: 0x2C2C2E) : Color.white)
                    .frame(width: screenWidth, height: 48)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.muted.opacity(0.25), lineWidth: 1)
                    )

                if let grid {
                    VStack(spacing: 1.5) {
                        ForEach(0..<grid.rows, id: \.self) { row in
                            HStack(spacing: 1.5) {
                                ForEach(0..<grid.cols, id: \.self) { col in
                                    RoundedRectangle(cornerRadius: 1.2)
                                        .fill(pixelColor(row: row, col: col, theme: theme))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                        }
                    }
                    .padding(6)
                    .frame(width: screenWidth - 8, height: 40)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .semibold))
                        Text("AUTO")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .tracking(0.6)
                    }
                    .foregroundStyle(theme.accent)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func pixelColor(row: Int, col: Int, theme: ThemeColors) -> Color {
        if (row + col) % 3 == 0 { return theme.accent.opacity(theme.dark ? 0.9 : 0.82) }
        if (row * 2 + col) % 5 == 0 { return theme.muted.opacity(0.55) }
        return theme.muted.opacity(theme.dark ? 0.30 : 0.22)
    }
}

/// 倍速浮窗样式预览卡片：上方为迷你预览图，下方为名称与说明；选中项用主题色描边和淡底。
private struct SpeedPopupStyleTile: View {
    let style: SpeedPopupStyle
    let selected: Bool
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(theme.dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                switch style {
                case .glass: glassPreview(theme)
                case .ruler: rulerPreview(theme)
                }
            }
            .frame(height: 94)
            .frame(maxWidth: .infinity)

            Text(style.title)
                .font(.system(size: 14, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? theme.accent : theme.ink)
            Text(style.hint)
                .font(.system(size: 11))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            selected
                ? theme.accent.opacity(theme.dark ? 0.18 : 0.09)
                : (theme.dark ? Color.white.opacity(0.04) : Color.black.opacity(0.025)),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? theme.accent : theme.muted.opacity(0.18), lineWidth: selected ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func glassPreview(_ theme: ThemeColors) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "gauge.medium")
                Text("倍速")
                Spacer(minLength: 0)
                Text("1.00×")
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white)

            Capsule()
                .fill(.white.opacity(0.22))
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(theme.accent).frame(width: 48, height: 4)
                }

            HStack(spacing: 5) {
                ForEach(["0.5×", "1.0×", "1.5×", "2.0×"], id: \.self) { label in
                    Text(label)
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(label == "1.0×" ? 0.95 : 0.5))
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                        .background(
                            Color.white.opacity(label == "1.0×" ? 0.16 : 0.07),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                }
            }
        }
        .padding(10)
        .frame(width: 176)
        .background(
            LinearGradient(colors: [Color.black.opacity(0.78), Color.black.opacity(0.9)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
    }

    private func rulerPreview(_ theme: ThemeColors) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<17, id: \.self) { index in
                    let center = index == 8
                    Capsule()
                        .fill(center ? theme.accent : Color.white.opacity(index % 4 == 0 ? 0.75 : 0.35))
                        .frame(width: center ? 2.5 : 1.5, height: center ? 22 : (index % 4 == 0 ? 14 : 9))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 24)
            Text("1.00×")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(width: 176)
        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
    }
}

/// Miniature 9:16 home screen preview drawn in each theme's own palette.
private struct ThemeMiniatureArtwork: View {
    let theme: AppTheme
    let dark: Bool
    private var palette: ThemeColors { theme.colors(dark: dark) }
    private static let tones: [Color] = [
        Color(hex: 0x7B3B2C), Color(hex: 0x8A4F62), Color(hex: 0x5B4636),
        Color(hex: 0x3E4A61), Color(hex: 0x2F5D50), Color(hex: 0x7A5C2E), Color(hex: 0x4B3F6B),
    ]

    var body: some View {
        ZStack {
            palette.background
            switch theme {
            case .immersive:
                Self.tones[0]
                LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(.white.opacity(0.85)).frame(width: 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 5)
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(.white).frame(width: 36, height: 4)
                    Capsule().fill(.white.opacity(0.6)).frame(width: 24, height: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 6)
                .padding(.bottom, 16)
                Rectangle()
                    .fill(palette.background)
                    .frame(height: 11)
                    .frame(maxHeight: .infinity, alignment: .bottom)

            case .warm:
                VStack(spacing: 4) {
                    Capsule().fill(palette.soft).frame(height: 7)
                    RoundedRectangle(cornerRadius: 4).fill(Self.tones[5]).frame(height: 24)
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { col in
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(Self.tones[(row * 3 + col) % Self.tones.count])
                                    .aspectRatio(0.72, contentMode: .fit)
                            }
                        }
                    }
                    Spacer(minLength: 2)
                    miniTabBar
                }
                .padding(5)

            case .cards:
                VStack(spacing: 4) {
                    Capsule().fill(palette.surface).frame(height: 7)
                    VStack(alignment: .leading, spacing: 2.5) {
                        Capsule().fill(palette.accent).frame(maxWidth: .infinity).scaleEffect(x: 0.68, anchor: .leading).frame(height: 3)
                        Capsule().fill(palette.muted.opacity(0.35)).frame(maxWidth: .infinity).scaleEffect(x: 0.85, anchor: .leading).frame(height: 3)
                        Capsule().fill(palette.muted.opacity(0.35)).frame(maxWidth: .infinity).scaleEffect(x: 0.58, anchor: .leading).frame(height: 3)
                    }
                    .padding(4)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 4))
                    HStack(spacing: 3) {
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3).fill(Self.tones[5])
                            RoundedRectangle(cornerRadius: 3).fill(Self.tones[2]).frame(height: 24)
                        }
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3).fill(Self.tones[1]).frame(height: 24)
                            RoundedRectangle(cornerRadius: 3).fill(Self.tones[6])
                        }
                    }
                    miniTabBar
                }
                .padding(5)
            }
        }
    }

    private var miniTabBar: some View {
        HStack {
            ForEach(0..<4, id: \.self) { index in
                Spacer(minLength: 0)
                Capsule()
                    .fill(index == 0 ? palette.accent : palette.muted.opacity(0.35))
                    .frame(width: 6, height: 3)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 9)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 3))
    }
}

/// Used by the first-launch theme welcome sheet in `HongguoApp`.
struct ThemePreview: View {
    let theme: AppTheme
    let selected: Bool
    @EnvironmentObject private var model: AppModel
    private var colors: ThemeColors { theme.colors(dark: model.isDark) }

    var body: some View {
        HStack(spacing: 16) {
            ThemeMiniatureArtwork(theme: theme, dark: model.isDark)
                .frame(width: 52, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(colors.muted.opacity(0.2), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 6) {
                Text(theme.name).font(.headline).foregroundStyle(colors.ink)
                Text(theme.subtitle).font(.caption).foregroundStyle(colors.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? colors.accent : colors.muted.opacity(0.4))
        }
        .padding(14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(selected ? colors.accent : colors.muted.opacity(0.12), lineWidth: selected ? 2 : 1)
        )
    }
}

/// 播放设置（macOS）：播放模式。播放行为固定为默认配置，不再提供开关。
struct PlaybackSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        #if targetEnvironment(macCatalyst)
        let theme = model.appearance
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsCard(title: "播放") {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(PlaybackMode.allCases, id: \.self) { mode in
                            let selected = model.playbackMode == mode
                            Button {
                                model.playbackMode = mode
                            } label: {
                                SettingsPreviewTile(title: mode.label, selected: selected, previewHeight: 76) {
                                    PlaybackModePreview(mode: mode)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(mode.label)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("settings.playbackMode.\(mode.rawValue)")
                        }
                    }
                    .accessibilityIdentifier("settings.playbackMode")
                    .padding(.vertical, 2)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("自动贴合")
                                .font(.body)
                                .foregroundStyle(theme.ink)
                            Text("进入沉浸播放页时，窗口会按视频真实画面比例自动调整大小（只缩不放大；手动调整窗口时按改动的宽或高等比贴合）。推荐页和传统模式不会自动更改窗口。此功能依赖 Hammerspoon，自动贴合可关闭。")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Toggle("自动贴合", isOn: $model.autoFitWindow)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .switchTrailingAligned()
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("settings.autoFit")
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("自动居中")
                                .font(.body)
                                .foregroundStyle(theme.ink)
                            Text("沉浸模式下，自动贴合或手动调整窗口大小后，窗口会在屏幕上居中一次。此功能依赖 Hammerspoon，自动居中可关闭。")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Toggle("自动居中", isOn: $model.autoCenterWindow)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .switchTrailingAligned()
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("settings.autoCenter")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("传统模式保留主窗口，在推荐页的播放区域直接播放剧集。\n沉浸模式全窗口无边框播放，配合 Hammerspoon 模块会按视频真实画面比例自动调整窗口大小，横竖版画面都能贴合、减少黑边。不安装 Hammerspoon 依然可以正常使用，只是窗口无法自动调整大小。播放中也可在控制层切换。")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: hammerspoonGuideURL) {
                        Text("Hammerspoon 安装与 Lua 配置说明（GitHub）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.hammerspoonGuide")
                }
                .padding(.horizontal, 4)
            }
        }
        #else
        EmptyView()
        #endif
    }

    private var hammerspoonGuideURL: URL {
        // 直接把整串交给 URL 解析；对整串 addingPercentEncoding 会把 # 编码成 %23，链接打不开。
        URL(string: "https://github.com/keance1/hongguo-mac/blob/main/README.md#hammerspoon-模块可选")
            ?? URL(string: "https://github.com/keance1/hongguo-mac")!
    }
}

/// 弹幕设置：默认开启官方弹幕、合并相同弹幕。
struct DanmakuSettingsView: View {
    @EnvironmentObject private var model: AppModel

    private var danmakuEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.danmaku.enabled },
            set: { enabled in
                var next = model.danmaku
                next.enabled = enabled
                model.setDanmaku(next)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "弹幕", footer: "合并后，3 秒内相同的弹幕只显示一次，并标注条数。播放时也可在弹幕面板调整。") {
                LabeledSwitchRow(title: "默认开启官方弹幕", isOn: danmakuEnabledBinding)
                    .accessibilityIdentifier("settings.danmaku")
                LabeledSwitchRow(title: "合并相同弹幕", isOn: $model.danmaku.mergeDuplicates)
                    .accessibilityIdentifier("settings.danmakuMerge")
            }
        }
    }
}

/// 账号设置：账号状态概览、同步此后观看进度开关、进度上报状态与手动刷新、登录/导入与退出管理。
struct AccountSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var account = AccountService.shared
    /// 设置窗口（Mac）传入：用同窗口覆盖层展示登录，不走 Catalyst sheet。
    var loginPresenter: (() -> Void)? = nil
    @State private var showLogout = false
    @State private var showLogin = false

    private var statusDotColor: Color? {
        if account.authenticated { return model.appearance.accent }
        if account.hasCredentials { return model.appearance.muted }
        return nil
    }

    private var displayTitle: String {
        if account.authenticated {
            return account.nickname.isEmpty ? "红果用户" : account.nickname
        }
        if account.hasCredentials {
            return account.nickname.isEmpty ? "已保存账号" : account.nickname
        }
        return account.localReadFailed ? "暂时无法读取本机账号" : "未登录红果账号"
    }

    private var displaySubtitle: String {
        if account.authenticated {
            return account.profileID.isEmpty ? "账号已连接" : "红果号 \(account.profileID) · 账号已连接"
        }
        if account.hasCredentials {
            return account.state
        }
        return account.localReadFailed ? "请重新读取登录资料" : "登录后同步收藏与观看历史"
    }

    private var syncToggleFooter: String {
        if account.authenticated {
            return account.progressUploadsEnabled
                ? "当前账号已开启同步。此后实际播放的剧集与进度将自动上报。"
                : "按账号保存，默认关闭。开启后仅同步此后实际播放的进度，不上传本机旧记录。"
        }
        if account.hasCredentials {
            return "重新验证并连接云账号后，可管理观看进度同步。"
        }
        return "登录红果账号后可开启，开启后不会上传本机旧记录。"
    }

    private var uploadStatusSubtitle: String {
        if !account.authenticated {
            return "未连接云账号，播放进度仅保存在当前设备"
        }
        if account.pendingProgressCount > 0 {
            return "还有 \(account.pendingProgressCount) 条观看进度待确认上报"
        }
        if let lastSyncAt = account.lastSyncAt {
            return "最近云端同步：\(Self.formatSyncTime(lastSyncAt))"
        }
        if account.progressUploadsEnabled {
            return "等待新的播放记录触发自动上报"
        }
        return "已暂停上报，本机观看记录不受影响"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let message = account.message {
                HStack(alignment: .top, spacing: 10) {
                    Text(message).font(.subheadline)
                    Spacer(minLength: 0)
                    Button("知道了") { account.clearMessage() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(model.appearance.accent)
                }
                .padding(12)
                .background(model.appearance.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            SettingsCard(title: "账号状态") {
                HStack(spacing: 14) {
                    AccountAvatar(url: account.avatarURL, size: 56) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 50))
                            .foregroundStyle(account.authenticated ? model.appearance.accent : model.appearance.muted)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayTitle)
                            .font(.system(size: 18, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if let dotColor = statusDotColor {
                                Circle().fill(dotColor).frame(width: 7, height: 7)
                            }
                            Text(displaySubtitle)
                                .font(.subheadline)
                                .foregroundStyle(model.appearance.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)

                if account.localReadFailed {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button("重新读取本机账号") { Task { await account.retrySavedAccount() } }
                            .buttonStyle(CompactSecondaryButtonStyle(stroke: model.appearance.accent, foreground: model.appearance.accent, cornerRadius: AppButtonRadius.large))
                    }
                } else if account.hasCredentials {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button {
                            Task { await account.verify() }
                        } label: {
                            HStack(spacing: 6) {
                                Label(account.busy ? "正在验证账号…" : "重新验证已保存账号", systemImage: "checkmark.shield")
                                if account.busy { ProgressView().controlSize(.small) }
                            }
                        }
                        .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
                        .disabled(account.busy)
                    }
                } else {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button {
                            if let loginPresenter { loginPresenter() } else { showLogin = true }
                        } label: {
                            Label("登录", systemImage: "person.crop.circle.badge.plus")
                        }
                        .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
                        .disabled(account.busy)
                        .accessibilityIdentifier("settings.account.login")
                    }
                }

            }
            .accessibilityIdentifier("settings.account")

            SettingsCard(title: "同步与数据", footer: syncToggleFooter) {
                LabeledSwitchRow(title: "同步此后观看进度", isOn: $account.progressUploadsEnabled)
                    .disabled(!account.authenticated || account.busy)
                    .accessibilityIdentifier("settings.account.sync")

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("进度上报状态").font(.body)
                        Text(uploadStatusSubtitle)
                            .font(.caption)
                            .foregroundStyle(account.authenticated && account.pendingProgressCount > 0 ? model.appearance.accent : model.appearance.muted)
                    }
                    Spacer(minLength: 8)
                    if account.authenticated && account.progressUploadsEnabled && account.pendingProgressCount > 0 && !account.busy {
                        Button("立即上报") { account.flushPendingUploads() }
                            .buttonStyle(CompactSecondaryButtonStyle(stroke: model.appearance.accent, foreground: model.appearance.accent, cornerRadius: AppButtonRadius.large))
                            .accessibilityIdentifier("settings.account.flush")
                    } else {
                        Text(account.authenticated ? (account.progressUploadsEnabled ? "自动上报" : "已关闭") : "仅本机")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(account.authenticated && account.progressUploadsEnabled ? model.appearance.accent : model.appearance.muted)
                    }
                }
                .padding(.vertical, 2)

                let canRefresh = (account.authenticated || account.hasCredentials) && !account.busy
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((!account.authenticated && account.hasCredentials) ? "重新验证并刷新账号" : "刷新账号数据")
                        Text(account.busy ? "正在与红果云端同步数据…" : (account.authenticated ? "更新观看历史、收藏、点赞和预约" : (account.hasCredentials ? "恢复网络后可重新验证并刷新数据" : "登录红果账号后可手动刷新")))
                            .font(.caption)
                            .foregroundStyle(model.appearance.muted)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task {
                            if account.authenticated { await account.refresh() } else { await account.verify() }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if account.busy {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("刷新")
                        }
                    }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: model.appearance.accent, foreground: canRefresh ? model.appearance.accent : model.appearance.muted, cornerRadius: AppButtonRadius.large))
                    .disabled(!canRefresh)
                    .accessibilityIdentifier("settings.account.refresh")
                }
            }

            SettingsCard(title: "账号管理", footer: "观看历史与收藏会在登录后自动合并展示。开启同步后，只上传此后的观看进度。账号凭据经加密保存在本机，退出不会删除未登录时的记录。") {
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.authenticated ? "已连接红果账号" : "未登录红果账号")
                        .font(.body.weight(.medium))
                    Text(account.authenticated ? "收藏、观看历史与预约自动合并展示" : "登录红果账号后同步收藏与观看历史")
                        .font(.caption)
                        .foregroundStyle(model.appearance.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if account.authenticated || account.hasCredentials {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button(role: .destructive) { showLogout = true } label: {
                            Label("退出红果账号", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(CompactSecondaryButtonStyle(stroke: Color.red, foreground: Color.red, cornerRadius: AppButtonRadius.large, fontWeight: .regular))
                        .disabled(account.busy)
                        .accessibilityIdentifier("settings.account.logout")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .sheet(isPresented: $showLogin) {
            AccountLoginSheet(model: model, onClose: { showLogin = false })
        }
        .alert("退出红果账号？", isPresented: $showLogout) {
            Button("退出", role: .destructive) { account.logout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后将清理本机加密账号缓存并停止同步，未登录时的本地记录会继续保留。")
        }
    }

    private static let syncDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    private static func formatSyncTime(_ date: Date) -> String {
        syncDateFormatter.string(from: date)
    }
}

/// 存储设置：实时展示视频播放缓存 / 封面图片缓存 / 更新安装包占用，支持单项清理与一键清理全部缓存。
struct StorageSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = UpdateService.shared
    @State private var snapshot = CacheSnapshot()
    @State private var loading = true
    @State private var clearing = false
    @State private var feedback: String?
    @State private var errorMessage: String?

    private var isDownloadingUpdate: Bool {
        updates.phase == .downloading
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "缓存概览") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("当前缓存占用")
                                .font(.caption)
                                .foregroundStyle(model.appearance.muted)
                            Text(loading ? "计算中…" : CacheStorage.formatBytes(snapshot.totalBytes))
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .accessibilityIdentifier("storage.total")
                        }
                        Spacer()
                        Text(snapshot.totalBytes > 0 ? "均可安全清理" : "空间整洁")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(model.appearance.muted)
                    }

                    StorageBreakdownBar(snapshot: snapshot, mediaTint: model.appearance.accent)

                    HStack(spacing: 14) {
                        CacheLegendDot(label: "视频", size: CacheStorage.formatBytes(snapshot.mediaBytes), color: model.appearance.accent)
                        CacheLegendDot(label: "图片", size: CacheStorage.formatBytes(snapshot.imageBytes), color: model.appearance.accent.opacity(0.55))
                        CacheLegendDot(label: "安装包", size: CacheStorage.formatBytes(snapshot.updatesBytes), color: model.appearance.muted)
                    }

                    let canClearAll = !loading && !clearing && snapshot.totalBytes > 0
                    Button {
                        clearAll()
                    } label: {
                        HStack(spacing: 6) {
                            if clearing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "trash")
                            }
                            Text(clearAllLabel(canClearAll: canClearAll))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
                    .disabled(!canClearAll)
                    .accessibilityIdentifier("storage.clearAll")

                    if let feedback {
                        Label(feedback, systemImage: "checkmark.shield.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(model.appearance.accent)
                            .accessibilityIdentifier("storage.feedback")
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.vertical, 2)
            }

            SettingsCard(title: "分类清理", footer: "清理缓存仅删除临时播放、图片与安装包文件，不会移除登录状态、收藏与观看记录。") {
                CacheCategoryRow(
                    title: "视频播放缓存",
                    subtitle: "剧集分段缓冲与预加载文件",
                    bytes: snapshot.mediaBytes,
                    dotColor: model.appearance.accent,
                    enabled: !loading && !clearing && snapshot.mediaBytes > 0,
                    identifier: "storage.clearMedia"
                ) {
                    clearSingle(.media, label: "视频播放缓存")
                }

                CacheCategoryRow(
                    title: "封面图片缓存",
                    subtitle: "首页、榜单与收藏剧集封面",
                    bytes: snapshot.imageBytes,
                    dotColor: model.appearance.accent.opacity(0.55),
                    enabled: !loading && !clearing && snapshot.imageBytes > 0,
                    identifier: "storage.clearImage"
                ) {
                    clearSingle(.image, label: "封面图片缓存")
                }

                CacheCategoryRow(
                    title: "更新安装包",
                    subtitle: isDownloadingUpdate ? "正在下载更新包，暂不可清理" : "已下载待导出或残留的更新包",
                    bytes: snapshot.updatesBytes,
                    dotColor: model.appearance.muted,
                    enabled: !loading && !clearing && !isDownloadingUpdate && snapshot.updatesBytes > 0,
                    identifier: "storage.clearUpdates"
                ) {
                    clearSingle(.updates, label: "更新安装包")
                }
            }
        }
        .task { await measure() }
    }

    private func clearAllLabel(canClearAll: Bool) -> String {
        if clearing { return "正在清理缓存…" }
        if canClearAll { return "一键清理全部缓存（\(CacheStorage.formatBytes(snapshot.totalBytes))）" }
        return "缓存已清空"
    }

    private func measure() async {
        snapshot = await AppCacheStorage.measure()
        loading = false
    }

    private func clearSingle(_ category: CacheCategory, label: String) {
        guard !clearing else { return }
        if category == .updates && isDownloadingUpdate {
            feedback = "更新包正在下载中，暂不可清理"
            return
        }
        let before = snapshot.bytes(for: category)
        guard before > 0 else { return }
        clearing = true
        errorMessage = nil
        Task {
            do {
                let updated = try await AppCacheStorage.clear(category, allowUpdatesCleanup: !isDownloadingUpdate)
                let freed = max(0, before - updated.bytes(for: category))
                snapshot = updated
                feedback = "已清理\(label)（释放 \(CacheStorage.formatBytes(freed > 0 ? freed : before))）"
            } catch {
                errorMessage = friendlyError(error)
                snapshot = await AppCacheStorage.measure()
            }
            clearing = false
        }
    }

    private func clearAll() {
        guard !clearing, snapshot.totalBytes > 0 else { return }
        let before = snapshot.totalBytes
        let allowUpdates = !isDownloadingUpdate
        clearing = true
        errorMessage = nil
        Task {
            do {
                let updated = try await AppCacheStorage.clearAll(allowUpdatesCleanup: allowUpdates)
                let freed = max(0, before - updated.totalBytes)
                snapshot = updated
                feedback = allowUpdates
                    ? "已清理全部缓存（释放 \(CacheStorage.formatBytes(freed))）"
                    : "已清理视频与图片缓存，正在下载的更新包已跳过"
            } catch {
                errorMessage = friendlyError(error)
                snapshot = await AppCacheStorage.measure()
            }
            clearing = false
        }
    }
}

private struct StorageBreakdownBar: View {
    @EnvironmentObject private var model: AppModel
    let snapshot: CacheSnapshot
    let mediaTint: Color

    var body: some View {
        GeometryReader { geometry in
            let segments = activeSegments
            let width = max(0, geometry.size.width)
            let gap: CGFloat = segments.count > 1 ? 2 : 0
            let available = max(0, width - gap * CGFloat(max(0, segments.count - 1)))
            ZStack(alignment: .leading) {
                Capsule().fill(model.appearance.fill)
                if !segments.isEmpty {
                    let weights = normalizedWeights(for: segments)
                    HStack(spacing: gap) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                            Rectangle()
                                .fill(segment.color)
                                .frame(width: available * weights[index])
                        }
                    }
                    .clipShape(Capsule())
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private var activeSegments: [(bytes: Int64, color: Color)] {
        var result: [(Int64, Color)] = []
        if snapshot.mediaBytes > 0 { result.append((snapshot.mediaBytes, mediaTint)) }
        if snapshot.imageBytes > 0 { result.append((snapshot.imageBytes, mediaTint.opacity(0.55))) }
        if snapshot.updatesBytes > 0 { result.append((snapshot.updatesBytes, mediaTint.opacity(0.28))) }
        return result
    }

    private func normalizedWeights(for segments: [(bytes: Int64, color: Color)]) -> [CGFloat] {
        let total = Double(max(1, snapshot.totalBytes))
        let raw = segments.map { max(0.03, Double($0.bytes) / total) }
        let sum = raw.reduce(0, +)
        return raw.map { CGFloat($0 / max(0.001, sum)) }
    }
}

private struct CacheLegendDot: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    let size: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(label) \(size)")
                .font(.caption2)
                .foregroundStyle(model.appearance.muted)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

private struct CacheCategoryRow: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let subtitle: String
    let bytes: Int64
    let dotColor: Color
    let enabled: Bool
    let identifier: String
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(CacheStorage.formatBytes(bytes))
                        .font(.caption)
                        .foregroundStyle(model.appearance.muted)
                        .monospacedDigit()
                }
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(model.appearance.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(bytes > 0 ? "清理" : "已清", action: onClear)
                .font(.caption.weight(.semibold))
                .buttonStyle(CompactSecondaryButtonStyle(stroke: model.appearance.accent, foreground: model.appearance.accent))
                .disabled(!enabled)
                .accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 2)
    }
}
