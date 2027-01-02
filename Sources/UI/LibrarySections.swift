// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

private func indexedByDrama<T: Identifiable>(_ items: [T]) -> [String: T] where T.ID == String {
    Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
}

struct LibraryProgressPoster: View {
    let drama: Drama
    let progress: LibraryEntry
    let following: FollowingEntry?
    let favorite: Bool
    @EnvironmentObject private var model: AppModel

    private var caption: String {
        let count = drama.episodeCount
        if let following, following.serializing != false {
            if following.isCaughtUp(progress) { return "已追平" }
            if favorite { return "更新至 \(count) 集" }
        }
        if progress.episodeIndex > 0 {
            if count == 0 { return progress.progressLabel ?? "第 \(progress.episodeIndex) 集" }
            if progress.completed && progress.episodeIndex >= count { return "全剧已看完" }
            return "看至 \(progress.episodeIndex)/\(count) 集"
        }
        return count > 0 ? "全 \(count) 集" : "查看剧集"
    }

    private var spokenCaption: String {
        guard progress.episodeIndex > 0 else { return caption }
        if following?.isCaughtUp(progress) == true { return caption }
        let state = progress.completed ? "已看完" : "看到"
        return "\(state)第 \(progress.episodeIndex) 集"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PosterView(drama: drama)
                .overlay(alignment: .bottomLeading) {
                    Text(caption).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                        .padding(.horizontal, 6).padding(.bottom, 9)
                }
                .overlay(alignment: .bottom) {
                    if progress.episodeIndex > 0 && drama.episodeCount > 0 {
                        let fraction = min(1, max(0.03, CGFloat(progress.episodeIndex) / CGFloat(drama.episodeCount)))
                        GeometryReader { bar in
                            Color.white.opacity(0.4)
                            model.appearance.accent.frame(width: bar.size.width * fraction)
                        }.frame(height: 3)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13))
            Text(drama.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(model.appearance.ink)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(drama.title)，\(spokenCaption)")
    }
}

struct LibraryOverviewSection: View {
    let history: [LibraryEntry]
    let favorites: [LibraryEntry]
    let following: [FollowingEntry]
    let released: [Drama]
    let onChannel: (LibraryChannel) -> Void
    let onEpisodes: (Drama) -> Void
    @EnvironmentObject private var model: AppModel
    private var theme: ThemeColors { model.appearance }

    var body: some View {
        GeometryReader { geometry in
            let columns = min(6, max(3, Int((geometry.size.width - 22) / 107)))
            let items = LibraryOverviewItems(history: history, following: following, favorites: favorites, released: released, columns: columns)
            let watched = indexedByDrama(history)
            let followed = indexedByDrama(following)
            ScrollView {
                VStack(spacing: 8) {
                    if !items.watching.isEmpty {
                        posters(items.watching, columns: columns, followed: followed, watching: true)
                    }
                    if !following.isEmpty {
                        updates(items.updates, watched: watched)
                    }
                    if !items.released.isEmpty {
                        reservations(items.released, columns: columns)
                    }
                    if !items.favorites.isEmpty {
                        posters(items.favorites, columns: columns, followed: followed, watching: false)
                    }
                    if items.watching.isEmpty && items.released.isEmpty && items.favorites.isEmpty && following.isEmpty {
                        if !history.isEmpty { heading("观看历史", channel: .history) }
                        EmptyStateView(symbol: "rectangle.stack", title: history.isEmpty ? "片单还是空的" : "最近看的剧都看完了",
                                       message: "看过的剧、收藏和追更会在这里汇总。")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder private func heading(_ title: String, channel: LibraryChannel? = nil, note: String? = nil, highlight: Bool = false) -> some View {
        if let channel {
            Button { onChannel(channel) } label: {
                headingLabel(title, link: "全部\(channel.title)", note: note, highlight: highlight)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("library.overview.all.\(channel.rawValue)")
        } else {
            headingLabel(title, link: "", note: note, highlight: highlight, showsLink: false)
        }
    }

    private func headingLabel(_ title: String, link: String, note: String? = nil, highlight: Bool = false, showsLink: Bool = true) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.headline).foregroundStyle(theme.ink)
            if let note {
                Text(note).font(.caption.weight(.medium)).foregroundStyle(highlight ? theme.accent : theme.muted)
            }
            Spacer(minLength: 0)
            if showsLink {
                Text(link).font(.caption).foregroundStyle(theme.muted)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(theme.muted)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func reservations(_ dramas: [Drama], columns: Int) -> some View {
        VStack(spacing: 0) {
            NavigationLink { NewDramaCalendarView(showReservations: true) } label: {
                headingLabel("预约已上线", link: "全部预约")
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("library.overview.all.reservations")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)) {
                ForEach(dramas) { drama in
                    NavigationLink { DetailView(drama: drama) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PosterView(drama: drama, ratio: 0.82)
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                            Text(drama.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("library.overview.reservation.\(drama.id)")
                }
            }
        }
    }

    private func posters(_ entries: [LibraryEntry], columns: Int, followed: [String: FollowingEntry], watching: Bool) -> some View {
        VStack(spacing: 0) {
            heading(watching ? "继续观看" : "最近收藏", channel: watching ? .history : .favorites)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)) {
                ForEach(entries) { entry in
                    let show = followed[entry.id]
                    let drama = show?.drama ?? entry.drama
                    Button {
                        if watching { model.playFromLibrary(drama) } else { onEpisodes(drama) }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PosterView(drama: drama, ratio: 0.82)
                                .overlay(alignment: .bottom) {
                                    if watching { watchProgress(entry, total: drama.episodeCount) }
                                }
                                .overlay(alignment: .topLeading) {
                                    if watching, let show, show.newEpisodeCount > 0 {
                                        NewEpisodesBadge(count: show.newEpisodeCount).padding(5)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                            Text(drama.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("library.overview.\(watching ? "resume" : "favorite").\(drama.id)")
                }
            }
        }
    }

    private func watchProgress(_ entry: LibraryEntry, total: Int) -> some View {
        let episode = max(1, entry.episodeIndex + (entry.completed ? 1 : 0))
        let fraction = total > 0 ? min(1, max(0.03, CGFloat(entry.episodeIndex) / CGFloat(total))) : 0.05
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "play.fill").font(.system(size: 10))
                Text("第 \(episode) 集").font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            GeometryReader { bar in
                Capsule().fill(.white.opacity(0.32))
                Capsule().fill(theme.accent).frame(width: bar.size.width * fraction)
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 8).padding(.bottom, 7).padding(.top, 20)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom))
    }

    private func updates(_ entries: [FollowingEntry], watched: [String: LibraryEntry]) -> some View {
        let count = following.filter { $0.newEpisodeCount > 0 }.count
        let caughtUp = following.allSatisfy { $0.isCaughtUp(watched[$0.id]) }
        let note = count > 0 ? "\(count) 部有更新" : (caughtUp ? "已全部追平" : "暂无更新")
        return VStack(spacing: 0) {
            heading("追更动态", note: note, highlight: count > 0)
            if !entries.isEmpty {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        if entry.id != entries.first?.id { Divider().padding(.leading, 56) }
                        Button { model.playFromLibrary(entry.drama) } label: {
                            HStack(spacing: 10) {
                                PosterView(drama: entry.drama, ratio: 0.76).frame(width: 46)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.drama.title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink).lineLimit(1)
                                    ViewThatFits(in: .horizontal) {
                                        HStack(spacing: 4) {
                                            Text("更新至 \(entry.drama.episodeCount) 集").foregroundStyle(theme.accent)
                                            Text("· 新增 \(entry.newEpisodeCount) 集")
                                        }
                                        .fixedSize()
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("更新至 \(entry.drama.episodeCount) 集").foregroundStyle(theme.accent)
                                            Text("新增 \(entry.newEpisodeCount) 集")
                                        }
                                    }
                                    .font(.caption).foregroundStyle(theme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                LibraryPlayPill(title: entry.resumeLabel(watched[entry.id])).fixedSize()
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("library.overview.update.\(entry.id)")
                    }
                }
                .padding(.horizontal, 12)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            }
        }
    }
}

private struct NewEpisodesBadge: View {
    let count: Int
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let theme = model.appearance
        Text("新增 \(count) 集").font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(theme.dark ? theme.background : .white)
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct LibraryPlayPill: View {
    let title: String
    var caughtUp = false
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let theme = model.appearance
        HStack(spacing: 4) {
            Image(systemName: caughtUp ? "clock.arrow.circlepath" : "play.fill").font(.system(size: 11))
            Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(caughtUp ? theme.ink : theme.accent)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(caughtUp ? theme.background : theme.soft, in: Capsule())
    }
}
