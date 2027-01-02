// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

private enum NewDramaCalendarTab: String, CaseIterable, Identifiable {
    case today = "近 7 天上新"
    case recent14 = "近 14 天"
    case upcoming = "即将上线"
    var id: String { rawValue }
}

private enum UpcomingCalendarScope: String, CaseIterable, Identifiable {
    case official = "官方预约榜"
    case mine = "我的预约"
    var id: String { rawValue }
}

/// Official new dramas (today / 7d / 14d by online time), public upcoming reservation board, and signed-in reservation schedule.
struct NewDramaCalendarView: View {
    @EnvironmentObject private var model: AppModel
    /// 内嵌在「我的」页时不再自带滚动容器与返回按钮，内容直接接在页面里。
    var embedded: Bool = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = AccountService.shared
    @ObservedObject private var local = LocalReservations.shared
    @StateObject private var loader = CatalogLoader()
    @State private var tab: NewDramaCalendarTab = .upcoming
    @State private var genre = "comic_series"
    @State private var upcomingScope: UpcomingCalendarScope = .mine
    @State private var upcomingEntries: [UpcomingRankEntry] = []
    @State private var upcomingPage = 0
    @State private var upcomingTotalPages = 0
    @State private var upcomingLoading = false
    @State private var upcomingError: String?
    @State private var upcomingFailedPage = 1
    @State private var upcomingTask: Task<Void, Never>?
    @State private var reservationChange: ReservationChange?
    private let genres = [("comic_series", "漫剧"), ("ai_series", "AI 剧")]

    init(showReservations: Bool = false, embedded: Bool = false) {
        self.embedded = embedded
        _tab = State(initialValue: .upcoming)
        _upcomingScope = State(initialValue: showReservations || embedded ? .mine : .official)
    }

    private var todayWeekdayLabel: String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let index = Calendar.current.component(.weekday, from: Date()) - 1
        return names[max(0, min(6, index))]
    }

    private var schedule: [ReservationListing] {
        ReservationListing.merge(local.entries, cloud: account.authenticated ? account.reservations : [])
    }

    private func refreshSchedule(manual: Bool) async {
        async let deviceRefresh: Void = local.refresh(manual: manual)
        if account.authenticated && !account.busy { await account.refresh() }
        await deviceRefresh
    }

    var body: some View {
        Group {
            if embedded {
                VStack(spacing: 0) {
                    heroHeader
                    calendarBody
                }
            } else {
                VStack(spacing: 0) {
                    heroHeader
                    ScrollView {
                        calendarBody
                    }
                    .refreshable {
                        if tab == .upcoming {
                            if upcomingScope == .official {
                                loadUpcoming(page: 1, force: true)
                            } else {
                                await refreshSchedule(manual: true)
                            }
                        } else {
                            loadRecent(reset: true)
                        }
                    }
                }
                .background(model.appearance.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
                .secondaryPage()
            }
        }
        .onDisappear { upcomingTask?.cancel() }
        .task(id: "\(tab.rawValue)-\(genre)-\(upcomingScope.rawValue)") {
            if tab == .upcoming {
                if upcomingScope == .official {
                    if upcomingPage == 0 && upcomingError == nil { loadUpcoming(page: 1, force: false) }
                } else {
                    await refreshSchedule(manual: false)
                }
            } else {
                loadRecent(reset: true)
            }
        }
        .reservationConfirmation($reservationChange, account: account)
    }

    @ViewBuilder
    private func headerRefreshLabel(_ text: String) -> some View {
        RefreshBoxLabel(
            title: text,
            font: embedded ? .subheadline.weight(.semibold) : .system(size: 15, weight: .semibold),
            minHeight: embedded ? 34 : 36
        )
    }


    private var heroHeader: some View {
        EditorialHeroHeader(
            onBack: { dismiss() },
            showsBack: !embedded,
            showsBackground: !embedded,
            horizontalPadding: embedded ? 0 : 16,
            center: {
                VStack(alignment: .center, spacing: 2) {
                    Text("新剧上新")
                        .font(.system(size: 17, weight: .black))
                        .foregroundStyle(embedded ? model.appearance.ink : EditorialPalette.heroInk(model.appearance))
                    Text("\(todayWeekdayLabel)上新 · 热剧排期抢先看")
                        .font(.system(size: 11))
                        .foregroundStyle(embedded ? model.appearance.muted : EditorialPalette.heroSubtleInk(model.appearance))
                }
            },
            trailing: {
                if tab == .upcoming && upcomingScope == .mine {
                    Button { Task { await refreshSchedule(manual: true) } } label: {
                        headerRefreshLabel("刷新")
                    }
                    .buttonStyle(.plain)
                    .disabled(local.refreshing || account.busy)
                    .accessibilityLabel(local.refreshing ? "正在刷新排期" : "刷新排期")
                } else if tab == .upcoming {
                    Button { loadUpcoming(page: 1, force: true) } label: {
                        headerRefreshLabel("刷新")
                    }
                    .buttonStyle(.plain)
                    .disabled(upcomingLoading)
                    .accessibilityLabel("刷新官方预约榜")
                } else {
                    Button { loadRecent(reset: true) } label: {
                        headerRefreshLabel("刷新")
                    }
                    .buttonStyle(.plain)
                    .disabled(loader.isLoading)
                    .accessibilityLabel("刷新新剧")
                }
            },
            bottom: {
                EditorialSlidingPillBar(
                    items: NewDramaCalendarTab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    style: .tag,
                    equalWidth: true
                )
                .padding(.horizontal, embedded ? 0 : 16)
            }
        )
    }

    private var calendarBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            if tab != .upcoming {
                HStack(spacing: 8) {
                    ForEach(genres, id: \.0) { value, title in
                        EditorialTagChip(title: title, selected: genre == value) { genre = value }
                    }
                    Spacer(minLength: 0)
                }
                recentGrid
            } else {
                upcomingContent
            }
        }
        .padding(.horizontal, embedded ? 0 : 16)
        .padding(.top, 14)
        .padding(.bottom, embedded ? 0 : 24)
    }

    private func loadRecent(reset: Bool) {
        let selectedGenre = genre
        let days = tab == .today ? "days_7" : "days_14"
        let filters: [String: String] = ["sort": "online_time", "days": days]
        loader.load(reset: reset) { offset in
            try await DramaAPI.shared.browse(genre: selectedGenre, filters: filters, offset: offset, onlyToday: false)
        }
    }

    private func loadUpcoming(page: Int, force: Bool) {
        if upcomingLoading && !force { return }
        upcomingTask?.cancel()
        upcomingLoading = true
        upcomingError = nil
        upcomingFailedPage = page
        upcomingTask = Task {
            do {
                let result = try await DramaAPI.shared.upcomingRank(page: page)
                try Task.checkCancellation()
                if page == 1 {
                    upcomingEntries = result.entries
                } else {
                    let known = Set(upcomingEntries.map(\.id))
                    upcomingEntries += result.entries.filter { !known.contains($0.id) }
                }
                upcomingPage = result.page
                upcomingTotalPages = result.totalPages
                upcomingLoading = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                upcomingLoading = false
                upcomingError = friendlyError(error)
            }
        }
    }

    @ViewBuilder private var recentGrid: some View {
        if loader.isLoading && loader.dramas.isEmpty {
            ProgressView("正在加载新剧…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        } else if let error = loader.error, loader.dramas.isEmpty {
            FailureView(message: error) { loadRecent(reset: true) }
        } else if loader.dramas.isEmpty {
            EmptyStateView(
                symbol: "calendar",
                title: "暂无近期新剧",
                message: "可以切换分类或稍后刷新。"
            )
        } else {
            LazyVGrid(columns: threePosterColumns, spacing: 16) {
                ForEach(loader.dramas) { drama in
                    NavigationLink { DetailView(drama: drama) } label: {
                        EditorialPosterTile(
                            drama: drama,
                            badge: tab == .today ? "新上" : nil
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear { loader.itemAppeared(drama) { loadRecent(reset: false) } }
                }
            }
            LoadMoreView(loader: loader) { loadRecent(reset: false) }
        }
    }

    @ViewBuilder private var upcomingContent: some View {
        let myCount = schedule.count
        HStack(spacing: 8) {
            EditorialTagChip(title: "官方预约榜", selected: upcomingScope == .official) {
                upcomingScope = .official
            }
            EditorialTagChip(
                title: myCount > 0 ? "我的预约 (\(myCount))" : "我的预约",
                selected: upcomingScope == .mine
            ) {
                upcomingScope = .mine
            }
            Spacer(minLength: 0)
        }

        if let message = local.message ?? account.message, !message.isEmpty {
            HStack(spacing: 8) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(model.appearance.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("知道了") { if local.message != nil { local.message = nil } else { account.clearMessage() } }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(model.appearance.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(model.appearance.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }

        if upcomingScope == .official {
            officialUpcomingBoard
        } else {
            myUpcomingSchedule
        }
    }

    @ViewBuilder private var officialUpcomingBoard: some View {
        if upcomingLoading && upcomingEntries.isEmpty {
            ProgressView("正在加载官方预约榜…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        } else if let error = upcomingError, upcomingEntries.isEmpty {
            FailureView(message: error) { loadUpcoming(page: upcomingFailedPage, force: true) }
        } else if upcomingPage > 0 && upcomingEntries.isEmpty {
            EmptyStateView(symbol: "calendar", title: "暂无待上线作品", message: "可以刷新榜单或稍后查看。")
        } else {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(upcomingEntries.enumerated()), id: \.element.id) { index, entry in
                    officialUpcomingRow(
                        entry: entry,
                        showConnector: index < upcomingEntries.count - 1,
                        reserved: account.authenticated ? account.isReserved(entry.id) : local.contains(entry.id)
                    )
                    .onAppear {
                        if index >= upcomingEntries.count - 3 && upcomingPage > 0 && upcomingPage < upcomingTotalPages && !upcomingLoading && upcomingError == nil {
                            loadUpcoming(page: upcomingPage + 1, force: false)
                        }
                    }
                }
                if let error = upcomingError {
                    FailureView(message: error) { loadUpcoming(page: upcomingFailedPage, force: true) }
                } else if upcomingLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(16)
                }
            }
        }
    }

    private func officialUpcomingRow(entry: UpcomingRankEntry, showConnector: Bool, reserved: Bool) -> some View {
        let publishText = entry.expectedPublishText.isEmpty ? "待公布上线时间" : entry.expectedPublishText
        let stamp = parseScheduleTearOff(publishText)
        let highlighted = stamp.bottom == "明日" || stamp.bottom == "今日"

        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(stamp.top)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(highlighted ? .white : model.appearance.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2.5)
                        .background(highlighted ? model.appearance.accent : model.appearance.fill)
                    Text(stamp.bottom)
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(highlighted ? model.appearance.accent : model.appearance.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .frame(width: 46)
                .background(model.appearance.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(highlighted ? EditorialPalette.accentBorder(model.appearance) : EditorialPalette.cardBorder(dark: model.appearance.dark), lineWidth: 1)
                )

                if showConnector {
                    Capsule()
                        .fill(EditorialPalette.cardBorder(dark: model.appearance.dark))
                        .frame(width: 1.5)
                        .frame(minHeight: 42, maxHeight: .infinity)
                }
            }

            HStack(alignment: .top, spacing: 11) {
                PosterView(drama: entry.drama)
                    .frame(width: 68)

                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.drama.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(model.appearance.ink)
                        .lineLimit(2)

                    Text(publishText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(model.appearance.accent)
                        .lineLimit(1)

                    if !entry.tags.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(Array(entry.tags.prefix(2)), id: \.self) { tag in
                                Text(tag)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(model.appearance.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(model.appearance.fill, in: Capsule())
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if !entry.subscribeText.isEmpty {
                            Text(entry.subscribeText)
                                .font(.caption2)
                                .foregroundStyle(model.appearance.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            let work = RelatedWork(drama: entry.drama, season: "预告", upcoming: true,
                                                   seasonNumber: 0, releaseText: entry.expectedPublishText)
                            if account.authenticated {
                                let source = AccountRules.ReservationSource.calendar(tags: entry.tags)
                                reservationChange = reserved
                                    ? .cancel(entry.drama, owner: account.playbackToken, source: source)
                                    : .reserve(work, owner: account.playbackToken, source: source)
                            } else {
                                reservationChange = reserved ? .removeLocal(entry.drama) : .local(work)
                            }
                        } label: {
                            let actionShape = RoundedRectangle(cornerRadius: reserved ? AppButtonRadius.large : AppButtonRadius.regular, style: .continuous)
                            Text(reserved ? "取消预约" : (account.authenticated ? "预约" : "本机预约"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(reserved ? model.appearance.accent : model.appearance.onAccent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(reserved ? Color.clear : model.appearance.accent, in: actionShape)
                                .overlay(actionShape.stroke(reserved ? model.appearance.accent : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(account.authenticated ? account.busy : local.readFailed)
                        .accessibilityLabel(reserved ? "取消《\(entry.drama.title)》的预约" : "预约《\(entry.drama.title)》")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(11)
            .background(model.appearance.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(EditorialPalette.cardBorder(dark: model.appearance.dark), lineWidth: 1)
            )
        }
    }

    @ViewBuilder private var myUpcomingSchedule: some View {
        if local.readFailed || !account.authenticated || local.refreshing {
            VStack(alignment: .leading, spacing: 8) {
                if local.readFailed {
                    Button("重新读取本机预约") { Task { await local.refresh() } }
                }
                if local.refreshing { ProgressView("正在刷新排期…").font(.caption) }
            }
            .padding(14)
            .background(model.appearance.surface, in: RoundedRectangle(cornerRadius: 14))
        }

        let rows = schedule
        let upcoming = rows.filter { !$0.item.online }.sorted {
            let l = $0.item.publishAt ?? 0, r = $1.item.publishAt ?? 0
            if (l > 0) != (r > 0) { return l > 0 }
            return l < r
        }
        let online = rows.filter { $0.item.online }
        Group {
            if upcoming.isEmpty && online.isEmpty {
                EmptyStateView(
                    symbol: "calendar",
                    title: account.busy ? "正在同步预约排期…" : "暂无预约中的新剧",
                    message: "在「官方预约榜」或剧集详情页预约待上线作品后，这里会按上线日期自动分组展示。"
                )
            } else {
                let groups = groupedUpcoming(upcoming)
                ForEach(groups, id: \.heading) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(model.appearance.accent).frame(width: 7, height: 7)
                            Text(group.heading).font(.subheadline.bold()).foregroundStyle(model.appearance.ink)
                            Text("\(group.items.count) 部").font(.caption).foregroundStyle(model.appearance.muted)
                        }
                        LazyVGrid(columns: threePosterColumns, spacing: 16) {
                            ForEach(group.items) { item in
                                reservationTile(item)
                            }
                        }
                    }
                }
                if !online.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(model.appearance.accent).frame(width: 7, height: 7)
                            Text("已上线预约作品").font(.subheadline.bold()).foregroundStyle(model.appearance.ink)
                            Text("\(online.count) 部").font(.caption).foregroundStyle(model.appearance.muted)
                        }
                        LazyVGrid(columns: threePosterColumns, spacing: 16) {
                            ForEach(online) { item in
                                reservationTile(item)
                            }
                        }
                    }
                }
            }
        }
    }

    private func reservationTile(_ row: ReservationListing) -> some View {
        let item = row.item
        return VStack(alignment: .leading, spacing: 4) {
            if item.canOpen {
                NavigationLink { DetailView(drama: item.drama) } label: {
                    EditorialPosterTile(drama: item.drama, badge: "已上线", badgeColor: model.appearance.accent, caption: "已上线 · 点击观看")
                }.buttonStyle(.plain)
            } else if item.online {
                EditorialPosterTile(drama: item.drama, badge: "已上线", badgeColor: model.appearance.accent, caption: "已上线")
            } else {
                let label = releaseLabel(item.publishText, publishAtMs: item.publishAt ?? 0)
                EditorialPosterTile(drama: item.drama, badge: "预约", caption: label.isEmpty ? "待公布上线时间" : label)
            }
            Text(row.cloud == nil ? "本机" : (row.local == nil ? "账号" : "本机 · 账号"))
                .font(.caption2).foregroundStyle(model.appearance.muted)
            if let record = row.local, let cloud = row.cloud {
                Menu {
                    Button("取消本机预约", role: .destructive) { reservationChange = .removeLocal(record.drama) }
                    Button("取消账号预约", role: .destructive) {
                        reservationChange = .cancel(cloud.drama, owner: account.playbackToken)
                    }.disabled(account.busy)
                } label: {
                    Text("取消预约").font(.caption.weight(.semibold)).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                ReservationCancelButton(drama: item.drama, disabled: row.cloud != nil && account.busy) {
                    if let record = row.local { reservationChange = .removeLocal(record.drama) }
                    else if let cloud = row.cloud { reservationChange = .cancel(cloud.drama, owner: account.playbackToken) }
                }
            }
        }
    }

    private func groupedUpcoming(_ items: [ReservationListing]) -> [(heading: String, items: [ReservationListing])] {
        var order: [String] = []
        var map: [String: [ReservationListing]] = [:]
        for item in items {
            let key = releaseDateHeading(item.item.publishText, publishAtMs: item.item.publishAt ?? 0)
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(item)
        }
        return order.map { ($0, map[$0] ?? []) }
    }
}
