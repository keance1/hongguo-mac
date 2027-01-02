// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 「我的」页：3/4 宽「继续观看」卡片（完整海报、数据、剧情介绍、下一季）与右侧纵向排列的收藏/历史卡片，下方内嵌新剧上新。
struct MyView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var account = AccountService.shared
    @State private var showLogin = false

    private var visibleHistory: [LibraryEntry] {
        library.visibleHistory(owner: account.historyOwner, cloud: account.history)
    }

    var body: some View {
        ZStack {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 640 || (geometry.size.width >= 600 && geometry.size.width > geometry.size.height)
            let contentWidth = max(1, geometry.size.width - 40)
            let gutter: CGFloat = 20
            let rowHeight: CGFloat = wide ? 268 : 236
            let tileHeight: CGFloat = wide ? (rowHeight - 12) / 2 : 122
            let leftWidth = max(1, (contentWidth - gutter) * 0.75)
            let rightWidth = max(1, contentWidth - gutter - leftWidth)
            let history = visibleHistory

            ScrollView {
                VStack(spacing: 16) {
                    TabHeader(title: "我的") {
                        HStack(spacing: 10) {
                            if !account.authenticated {
                                Button { showLogin = true } label: {
                                    Text("登录")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(model.appearance.onAccent)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 36)
                                        .background(model.appearance.accent, in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                                        .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("登录红果账号")
                                .accessibilityIdentifier("my.login")
                            }
                            #if !targetEnvironment(macCatalyst)
                            NavigationLink { SettingsView() } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "gearshape")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("设置")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(model.appearance.accent)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .background(model.appearance.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("设置")
                            .accessibilityIdentifier("my.settings")
                            #endif
                        }
                    }

                    if wide {
                        HStack(alignment: .top, spacing: gutter) {
                            continueWatchingCard(latest: history.first)
                                .frame(width: leftWidth, height: rowHeight)
                            VStack(spacing: 12) {
                                statTile(
                                    title: "我的收藏",
                                    count: model.visibleFavorites.count,
                                    symbol: "star.fill",
                                    tint: model.appearance.accent,
                                    destination: FavoritesView()
                                )
                                .frame(height: tileHeight)
                                statTile(
                                    title: "观看历史",
                                    count: history.count,
                                    symbol: "clock.arrow.circlepath",
                                    tint: model.appearance.accent,
                                    destination: PlayHistoryView()
                                )
                                .frame(height: tileHeight)
                            }
                            .frame(width: rightWidth)
                        }
                    } else {
                        continueWatchingCard(latest: history.first)
                            .frame(height: rowHeight)
                        VStack(spacing: 12) {
                            statTile(
                                title: "我的收藏",
                                count: model.visibleFavorites.count,
                                symbol: "star.fill",
                                tint: model.appearance.accent,
                                destination: FavoritesView()
                            )
                            .frame(height: tileHeight)
                            statTile(
                                title: "观看历史",
                                count: history.count,
                                symbol: "clock.arrow.circlepath",
                                tint: model.appearance.accent,
                                destination: PlayHistoryView()
                            )
                            .frame(height: tileHeight)
                        }
                    }

                    NewDramaCalendarView(showReservations: true, embedded: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
        }
        if showLogin {
            Color.black.opacity(0.35).ignoresSafeArea()
                .contentShape(Rectangle())
                .accessibilityHidden(true)
            AccountLoginCard(model: model, onClose: { showLogin = false }, scrolls: false)
                .frame(width: 480)
                .background(model.appearance.background)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(model.appearance.separator, lineWidth: 1))
                .shadow(color: .black.opacity(0.30), radius: 26, y: 10)
        }
        }
        .navigationTitle("我的")
        .appBackground(model.appearance)
        .tabRoot(model.appearance)
    }

    private func continueWatchingCard(latest: LibraryEntry?) -> some View {
        ContinueWatchingSurface(entry: latest) {
            if let latest {
                model.play(latest.drama, resume: latest)
            } else {
                model.tabSelection.index = 0
            }
        }
        .accessibilityIdentifier("my.continueWatching")
    }

    private func statTile<Destination: View>(
        title: String,
        count: Int,
        symbol: String,
        tint: Color,
        destination: Destination
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                destination
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Image(systemName: symbol)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(model.appearance.ink)
                        .lineLimit(1)
                    Text("\(count) 部")
                        .font(.subheadline)
                        .foregroundStyle(model.appearance.muted)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("my.stat.\(title)")

            Spacer(minLength: 6)

            SyncStatusButton(title: title)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(model.appearance.dark ? Color(hex: 0x3A3A3C) : Color(hex: 0xE5E5EA), lineWidth: 1)
        )
    }
}

/// 收藏/历史卡片底部的同步状态与刷新按钮，两者之间留出可伸缩间距。
private struct SyncStatusButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var account = AccountService.shared
    let title: String

    private var statusText: String {
        if !account.authenticated {
            return account.hasCredentials ? "待连接" : "未登录"
        }
        if account.busy { return "同步中…" }
        if let last = account.lastSyncAt {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M月d日 HH:mm"
            return "已同步 \(formatter.string(from: last))"
        }
        return account.progressUploadsEnabled ? "同步已开" : "已登录"
    }

    private var dotColor: Color {
        if account.busy { return model.appearance.accent.opacity(0.5) }
        if account.authenticated { return model.appearance.accent }
        return model.appearance.muted
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.footnote)
                .foregroundStyle(model.appearance.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 14)
            Button {
                Task { await account.refresh() }
            } label: {
                Text("同步")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(account.authenticated ? model.appearance.accent : model.appearance.muted)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 26)
                    .background(Color.clear, in: RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                        .stroke(model.appearance.accent, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(account.busy || !account.authenticated)
            .accessibilityLabel("同步\(title)")
            .accessibilityIdentifier("my.sync.\(title)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 3/4 宽「继续观看」卡片：海报按卡片高度等比完整显示；右侧为观看进度、收藏/评论/集数/季数、剧情介绍与下一季入口。
private struct ContinueWatchingSurface: View {
    let entry: LibraryEntry?
    let onPlay: () -> Void
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var account = AccountService.shared
    @ObservedObject private var localReservations = LocalReservations.shared
    @State private var favorites: Int64?
    @State private var works: [RelatedWork] = []
    @State private var reservationChange: ReservationChange?

    private var progressFraction: Double? {
        guard let entry else { return nil }
        if entry.seriesCompleted { return 1 }
        if entry.episodeIndex > 0 && entry.drama.episodeCount > 0 {
            return min(1, max(0.04, Double(entry.episodeIndex) / Double(entry.drama.episodeCount)))
        }
        return nil
    }

    private var progressCaption: String {
        guard let entry else { return "还没有观看记录" }
        if entry.seriesCompleted { return "全剧已看完" }
        if entry.episodeIndex > 0 && entry.drama.episodeCount > 0 {
            let percent = min(100, max(1, Int((Double(entry.episodeIndex) * 100.0 / Double(entry.drama.episodeCount)).rounded(.down))))
            return "第 \(entry.episodeIndex) 集 · 已看 \(percent)%"
        }
        return entry.progressLabel ?? "查看剧集"
    }

    private var synopsis: String {
        guard let entry else { return "还没有观看记录，去首页挑一部喜欢的剧开始吧。" }
        let text = entry.drama.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "暂无剧情介绍" : text
    }

    private var favoritesText: String {
        guard let favorites else { return "—" }
        return favorites > 0 ? SeriesMetricFormat.compactWan(favorites) : "0"
    }

    private var commentsText: String {
        guard let entry else { return "0" }
        let count = Int64(entry.drama.commentCount)
        return count > 0 ? SeriesMetricFormat.compactWan(count) : "0"
    }

    private var episodeTotal: Int {
        guard let entry else { return 0 }
        return max(entry.drama.episodeCount, entry.episodeIndex)
    }

    private var seasonCount: Int {
        guard let entry else { return 1 }
        let choices = RelatedWorks.seasonChoices(currentID: entry.drama.id, title: entry.drama.title, works: works)
        if !choices.isEmpty { return choices.count }
        let labelled = works.filter { $0.seasonNumber > 0 }.count
        return max(1, labelled + 1)
    }

    private var nextSeason: RelatedWork? {
        guard let entry else { return nil }
        return RelatedWorks.nextSeason(works, currentID: entry.drama.id, title: entry.drama.title)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let width = geometry.size.width
            // 海报宽度由卡片高度决定（接近 7:10 海报比例），窗口拉宽时海报不再等比放大被上下裁切。
            let posterWidth = min(max(96, height * 0.7), max(96, width * 0.34))
            HStack(spacing: 0) {
                Button(action: onPlay) {
                    poster(width: posterWidth, height: height)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry == nil ? "继续观看" : "继续观看《\(entry?.drama.title ?? "")》")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Button(action: onPlay) {
                            Text("继续观看")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(model.appearance.onAccent)
                                .padding(.horizontal, 20)
                                .frame(minHeight: 44)
                                .background(model.appearance.accent, in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry == nil ? "继续观看" : "继续观看《\(entry?.drama.title ?? "")》")
                        .accessibilityIdentifier("my.continueWatching.play")
                        Text(progressCaption)
                            .font(.footnote)
                            .foregroundStyle(model.appearance.muted)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    Text(entry?.drama.title ?? "还没有观看记录")
                        .font(.title3.bold())
                        .foregroundStyle(model.appearance.ink)
                        .lineLimit(1)
                    if let fraction = progressFraction {
                        GeometryReader { bar in
                            ZStack(alignment: .leading) {
                                Capsule().fill(model.appearance.fill)
                                Capsule().fill(model.appearance.accent)
                                    .frame(width: max(4, bar.size.width * fraction))
                            }
                        }
                        .frame(height: 4)
                    }
                    metaRow
                    Text(synopsis)
                        .font(.subheadline)
                        .lineSpacing(3)
                        .foregroundStyle(model.appearance.ink.opacity(0.76))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 0)

                    if let next = nextSeason {
                        nextSeasonRow(next)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: entry?.id) { await loadMeta() }
        .reservationConfirmation($reservationChange, account: account)
    }

    private var metaRow: some View {
        HStack(spacing: 12) {
            metaItem(symbol: "heart.fill", text: "收藏 \(favoritesText)")
            metaItem(symbol: "bubble.right.fill", text: "评论 \(commentsText)")
            metaItem(symbol: "rectangle.stack.fill", text: episodeTotal > 0 ? "全 \(episodeTotal) 集" : "集数待定")
            metaItem(symbol: "square.stack.fill", text: "共 \(seasonCount) 季")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }

    private func metaItem(symbol: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.appearance.accent.opacity(0.9))
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(model.appearance.muted)
                .monospacedDigit()
        }
    }

    private func nextSeasonRow(_ next: RelatedWork) -> some View {
        let reservedNow = account.authenticated ? account.isReserved(next.id) : localReservations.contains(next.id)
        let actionTitle = reservedNow ? "取消预约" : (account.authenticated ? "预约" : "本机预约")
        return HStack(spacing: 8) {
            PosterView(drama: next.drama)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("下一季 · \(next.season.isEmpty ? "相关作品" : next.season)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(model.appearance.accent)
                    .lineLimit(1)
                Text(next.upcoming ? (next.releaseText.isEmpty ? next.drama.title : next.releaseText) : next.drama.title)
                    .font(.caption2)
                    .foregroundStyle(model.appearance.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if next.upcoming {
                Button {
                    if account.authenticated {
                        reservationChange = reservedNow
                            ? .cancel(next.drama, owner: account.playbackToken)
                            : .reserve(next, owner: account.playbackToken)
                    } else {
                        reservationChange = reservedNow ? .removeLocal(next.drama) : .local(next)
                    }
                } label: {
                    Text(actionTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(reservedNow ? model.appearance.muted : model.appearance.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(reservedNow ? model.appearance.soft : model.appearance.accent, in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(account.authenticated ? account.busy : localReservations.readFailed)
                .accessibilityLabel(reservedNow ? "取消《\(next.drama.title)》的预约" : "预约《\(next.drama.title)》")
            } else {
                NavigationLink { DetailView(drama: next.drama) } label: {
                    Text("观看下一季")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(model.appearance.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(model.appearance.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func poster(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let entry {
                AsyncImage(url: URL(string: entry.drama.coverURL)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [model.appearance.fill, model.appearance.fill.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            } else {
                model.appearance.fill
                    .overlay {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(model.appearance.accent)
                    }
            }
        }
        .frame(width: width, height: height)
        .background(model.appearance.fill)
        .clipped()
    }

    private func loadMeta() async {
        works = []
        favorites = nil
        guard let drama = entry?.drama else { return }
        await loadRelatedWorks(for: drama.id, into: $works)
        guard !Task.isCancelled else { return }
        if let detail = try? await DramaAPI.shared.detail(drama: drama), !Task.isCancelled {
            favorites = detail.favorites
        }
    }
}
