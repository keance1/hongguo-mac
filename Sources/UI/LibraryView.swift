// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct LibraryView: View {
    var visit = 0
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var account = AccountService.shared
    @ObservedObject private var localReservations = LocalReservations.shared
    @AppStorage("libraryChannelOrder") private var savedOrder = ""
    @State private var section = LibraryChannel.order(UserDefaults.standard.string(forKey: "libraryChannelOrder") ?? "")[0]
    @State private var page: CGFloat?
    @State private var editing = false
    @State private var episodes: Drama?
    private var owner: String? { account.historyOwner }
    private var channels: [LibraryChannel] { LibraryChannel.order(savedOrder) }
    private var colors: ThemeColors { model.appearance }

    var body: some View {
        VStack(spacing: 6) {
            header
            pages
        }
        .appBackground(colors).navigationTitle("片单").tabRoot(colors)
        .onChange(of: visit) { _ in reset() }
        .onChange(of: section) { _ in editing = false }
        .onChange(of: owner) { _ in reset(); episodes = nil }
        .task(id: owner) { if owner != nil { await account.backfillPlaceholderFavoritesIfNeeded() } }
        .sheet(item: $episodes) { LibraryEpisodeSheet(drama: $0) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            ChannelStrip(items: channels, selection: channelBinding, prefix: "library",
                         page: page, title: { $0.title })
            Spacer(minLength: 0)
            if section == .favorites || section == .history {
                LibraryActions(favorites: section == .favorites, owner: owner, editing: $editing)
            }
        }
        .foregroundStyle(colors.ink).buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.top, 6)
    }

    private var channelBinding: Binding<LibraryChannel> {
        Binding(get: { section }, set: { next in
            if next != section {
                editing = false
                withAnimation(.easeInOut(duration: 0.28)) { section = next }
            }
        })
    }

    @ViewBuilder private var pages: some View {
        if editing {
            content(section)
        } else {
            TabView(selection: $section) {
                ForEach(channels) { item in
                    content(item)
                        .background(GeometryReader { geo in
                            let width = max(1, geo.size.width)
                            let offset = geo.frame(in: .named("libraryPager")).minX / width
                            let index = CGFloat(channels.firstIndex(of: item) ?? 0)
                            Color.clear.preference(key: LibraryPagePosition.self,
                                                   value: abs(offset) <= 0.5 ? index - offset : nil)
                        })
                        .tag(item)
                }
            }
            .id(savedOrder)
            .tabViewStyle(.page(indexDisplayMode: .never))
            .coordinateSpace(name: "libraryPager")
            .onPreferenceChange(LibraryPagePosition.self) { value in
                guard let value else { return }
                let fraction = abs(value - value.rounded())
                page = fraction > 0.001 ? min(max(value, 0), CGFloat(channels.count - 1)) : nil
            }
        }
    }

    @ViewBuilder private func content(_ channel: LibraryChannel) -> some View {
        switch channel {
        case .overview:
            LibraryOverviewSection(history: model.visibleHistory, favorites: model.visibleFavorites, following: model.following,
                                   released: ReservationListing.playable(localReservations.entries, cloud: account.reservations, owner: owner),
                                   onChannel: { channelBinding.wrappedValue = $0 }, onEpisodes: { episodes = $0 })
        case .favorites, .history:
            ScrollView {
                LibraryGrid(favorites: channel == .favorites, owner: owner, editing: $editing)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
    }

    private func reset() {
        editing = false
        page = nil
        section = channels[0]
    }
}

private struct LibraryPagePosition: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

private struct LibraryGrid: View {
    let favorites: Bool
    let owner: String?
    @Binding var editing: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var account = AccountService.shared
    private var entries: [LibraryEntry] {
        if !favorites { return library.visibleHistory(owner: owner, cloud: account.history) }
        guard let owner, owner == account.historyOwner else { return library.favorites }
        return model.visibleFavorites
    }

    var body: some View {
        let entries = self.entries
        VStack(alignment: .leading, spacing: 20) {
                if let error = library.storageError { FailureView(message: error) { library.reload() } }
                if let owner {
                    let scoped = library.historyStore(for: owner)
                    if let error = scoped.storageError { FailureView(message: error) { scoped.reload() } }
                    ForEach(account.listErrors.filter { $0.contains(favorites ? "收藏" : "历史") }, id: \.self) { message in
                        FailureView(message: message) { Task { await account.refresh() } }
                    }
                }
                if entries.isEmpty && !library.storageLocked { EmptyStateView(symbol: favorites ? "star" : "clock.arrow.circlepath", title: favorites ? "把喜欢的故事留在这里" : "从一部好剧开始", message: favorites ? "在首页、详情或播放器中点星标收藏。" : "开始播放后，这里会记住看到哪一集。") }
                else {
                    LazyVGrid(columns: threePosterColumns, spacing: 18) { ForEach(entries) { entry in libraryCell(entry) } }
                }
                if owner == nil && !entries.isEmpty { Text("未登录时收藏与历史各最多保留 200 部，登录红果账号后可跨设备同步。").font(.caption).lineSpacing(4).foregroundStyle(model.appearance.muted).padding(.top, 12) }
        }
        .onChange(of: entries.isEmpty) { empty in if empty { editing = false } }
        .task(id: "\(favorites)-\(owner ?? "")") {
            if favorites, owner != nil { await account.backfillPlaceholderFavoritesIfNeeded() }
        }
    }

    private func libraryCell(_ entry: LibraryEntry) -> some View {
        let busy = favorites && model.isFavoriteBusy(entry.drama)
        let follow = owner == account.historyOwner ? model.followingEntry(for: entry.id) : nil
        let drama = follow?.drama ?? entry.drama
        let progress = favorites ? (model.visibleHistory.first { $0.id == entry.id } ?? entry) : entry
        return Button { model.play(drama, resume: progress.episodeIndex > 0 ? progress : nil) } label: {
            LibraryProgressPoster(drama: drama, progress: progress, following: follow, favorite: favorites)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if editing {
                Button(role: .destructive) { if favorites { model.removeFavorite(entry.drama) } else { library.removeFromVisibleHistory(entry, owner: owner) } } label: {
                    Image(systemName: "minus.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .red).frame(width: 44, height: 44)
                        .opacity(busy ? 0.45 : 1)
                }
                .disabled(busy)
                .accessibilityLabel(favorites ? "取消收藏\(entry.drama.title)" : "移除\(entry.drama.title)的观看记录")
            }
        }
    }
}

private struct LibraryActions: View {
    let favorites: Bool
    let owner: String?
    @Binding var editing: Bool
    @State private var confirmClear = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var account = AccountService.shared
    private var theme: ThemeColors { model.appearance }
    private var entries: [LibraryEntry] {
        if favorites { return owner == nil ? library.favorites : model.visibleFavorites }
        return library.visibleHistory(owner: owner, cloud: account.history)
    }
    private var canClearAll: Bool { !favorites || owner == nil }

    var body: some View {
        HStack(spacing: 8) {
            if editing && canClearAll && !entries.isEmpty {
                Button("清空", role: .destructive) { confirmClear = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.red)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .buttonStyle(.plain)
            }
            if !entries.isEmpty {
                Button(editing ? "完成" : "管理") { editing.toggle() }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 34)
                    .buttonStyle(.plain)
            }
        }
        .alert(favorites ? "清空全部收藏？" : "从本机清空观看历史？", isPresented: $confirmClear) { Button("确认清空", role: .destructive) { if favorites { library.clearFavorites() } else { library.clearVisibleHistory(entries, owner: owner) }; editing = false }; Button("取消", role: .cancel) {} } message: { Text(favorites ? "将移除当前全部收藏，观看历史会保留。" : "仅影响这台设备，账号云端历史将保留。") }
    }
}

/// 播放历史 opened from 我的 or 继续观看: a page of that tab, so going back returns there and the tab bar stays put.
/// A signed-in account's history comes first unless the entry was about this device's records.
struct PlayHistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = AccountService.shared
    @State private var showLocal: Bool
    @State private var editing = false
    private var showsAccount: Bool { account.historyOwner != nil && !showLocal }

    init(startLocal: Bool = false) { _showLocal = State(initialValue: startLocal) }

    var body: some View {
        VStack(spacing: 0) {
            EditorialHeroHeader(onBack: { dismiss() }, center: {
                Text("播放历史")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(EditorialPalette.heroInk(model.appearance))
            }, trailing: {
                LibraryActions(favorites: false, owner: showsAccount ? account.historyOwner : nil, editing: $editing)
            }, bottom: {
                if account.authenticated {
                    EditorialSlidingPillBar(items: [false, true], selection: $showLocal,
                                            title: { $0 ? "本机" : "全部" },
                                            style: .hero, equalWidth: true)
                        .padding(.horizontal, 16)
                }
            })
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LibraryGrid(favorites: false, owner: showsAccount ? account.historyOwner : nil, editing: $editing)
                }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
            }
        }
        .appBackground(model.appearance).toolbar(.hidden, for: .navigationBar).secondaryPage()
        .onChange(of: showsAccount) { _ in editing = false }
    }
}

struct FavoritesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = AccountService.shared
    @State private var editing = false

    var body: some View {
        VStack(spacing: 0) {
            EditorialHeroHeader(onBack: { dismiss() }, center: {
                Text("我的收藏")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(EditorialPalette.heroInk(model.appearance))
            }, trailing: {
                HStack(spacing: 8) {
                    if account.authenticated {
                        Button { Task { await account.refresh() } } label: {
                            RefreshBoxLabel(font: .system(size: 15, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(account.busy)
                        .accessibilityLabel("刷新云端收藏")
                    }
                    LibraryActions(favorites: true, owner: account.historyOwner, editing: $editing)
                }
            }, bottom: {
                EmptyView()
            })
            ScrollView {
                LibraryGrid(favorites: true, owner: account.historyOwner, editing: $editing)
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
            }
        }
        .refreshable { if account.authenticated { await account.refresh() } }
        .appBackground(model.appearance).toolbar(.hidden, for: .navigationBar).secondaryPage()
    }
}
