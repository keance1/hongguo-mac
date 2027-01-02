import SwiftUI
import Combine
import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case warm, immersive, cards
    var id: String { rawValue }
    var name: String { switch self { case .warm: return "暖白精修"; case .immersive: return "沉浸暗场"; case .cards: return "内容卡片" } }
    var subtitle: String { switch self { case .warm: return "温暖留白，轻松发现好故事"; case .immersive: return "竖屏刷剧，一屏一部好剧"; case .cards: return "榜单与卡片，丰富而有序" } }
    /// The natural mode before the user picks one: 沉浸暗场 is dark, the others light.
    var defaultDark: Bool { self == .immersive }
    func colors(dark: Bool, accent: Color? = nil) -> ThemeColors { ThemeColors(style: self, dark: dark, accent: accent) }
}

/// Whether the interface is light or dark, chosen in 设置 and independent of the layout.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var name: String { switch self { case .system: return "跟随系统"; case .light: return "浅色"; case .dark: return "深色" } }
}

/// A layout in one mode. Every screen reads its colors from here.
struct ThemeColors: Equatable {
    /// Colors for content embedded in a player overlay panel (brown glass skin).
    struct PaintedColors: Equatable {
        let background, surface, ink, muted, accent, soft: Color
    }

    let style: AppTheme
    let dark: Bool
    private var painted: PaintedColors?
    private var accentOverride: Color?

    init(style: AppTheme, dark: Bool) { self.style = style; self.dark = dark }
    init(style: AppTheme, dark: Bool, accent: Color?) {
        self.style = style
        self.dark = dark
        self.accentOverride = accent
    }
    private init(style: AppTheme, dark: Bool, painted: PaintedColors) {
        self.style = style
        self.dark = dark
        self.painted = painted
    }

    /// 播放器浮窗专用：背景由浮窗外壳绘制（边栏色），文字/卡片随深浅色模式自适应。
    static func panel(accent: Color, dark: Bool) -> ThemeColors {
        ThemeColors(style: .immersive, dark: dark, painted: PaintedColors(
            background: .clear,
            surface: dark ? Color(hex: 0x2C2C2E) : Color(hex: 0xF2F2F7),
            ink: dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x1C1C1E),
            muted: dark ? Color(hex: 0xB0B0B5) : Color(hex: 0x8E8E93),
            accent: accent,
            soft: accent.blended(with: dark ? Color(hex: 0x1C1C1E) : .white, ratio: dark ? 0.20 : 0.11)
        ))
    }

    /// Apple Music 式成对配色：浅色系统分组灰底 + 纯白卡片；深色炭灰底 + 更浅一档的卡片，避免整窗纯黑。
    /// 三套版式共用同一组颜色，只保留版式差异。
    var background: Color {
        if let painted { return painted.background }
        return dark ? Color(hex: 0x1C1C1E) : .white
    }
    /// 主题色2：浅色固定纯白，深色固定同右侧区域背景；同时用于左侧栏与主按钮底色。
    var sidebar: Color {
        if let painted { return painted.background }
        return dark ? Color(hex: 0x1C1C1E) : .white
    }
    var surface: Color {
        if let painted { return painted.surface }
        return dark ? Color(hex: 0x2C2C2E) : .white
    }
    /// 卡片内控件、输入框、分段轨道底色：普通界面为中性填充；浮窗内由主题色压暗得到。
    var fill: Color {
        if painted != nil { return accent.shaded(0.42) }
        return dark ? Color(hex: 0x3A3A3C) : Color(hex: 0xE5E5EA)
    }
    var ink: Color {
        if let painted { return painted.ink }
        return dark ? .white : .black
    }
    var muted: Color {
        if let painted { return painted.muted }
        return dark ? Color(hex: 0x9A9AA0) : Color(hex: 0x8E8E93)
    }
    var accent: Color {
        if let painted { return painted.accent }
        if let accentOverride { return accentOverride }
        return dark ? Color(hex: ThemeColors.defaultDarkAccent) : Color(hex: ThemeColors.defaultLightAccent)
    }
    /// 浮窗对应的实色背景，用于混色生成不透明淡色。
    var panelBackground: Color { dark ? Color(hex: 0x1C1C1E) : .white }
    /// 次要按钮统一底色：主题色与背景混出的实色淡底（浅色 10%、深色 18%）。
    var accentSoftFill: Color { accent.blended(with: panelBackground, ratio: dark ? 0.18 : 0.10) }
    /// 危险操作（红字）次要按钮的淡色底。
    var dangerSoftFill: Color { Color.red.blended(with: panelBackground, ratio: dark ? 0.18 : 0.10) }
    static let defaultLightAccent: UInt32 = 0x8B2B28
    static let defaultDarkAccent: UInt32 = 0x671215
    /// 选中/强调的淡底（不透明实色）。
    var soft: Color {
        if let painted { return painted.soft }
        return accent.blended(with: panelBackground, ratio: dark ? 0.20 : 0.11)
    }
    /// 主题色实底上的字色：主题色偏浅用黑字，偏深用白字。
    var onAccent: Color { accent.luminance > 0.6 ? .black : .white }
    /// 未选中控件的描边（图1样式）：无填充、实色浅描边。
    var idleStroke: Color {
        if painted != nil { return accent.blended(with: panelBackground, ratio: 0.36) }
        return dark ? Color(hex: 0x48484A) : Color(hex: 0xD1D1D6)
    }
    var separator: Color {
        if painted != nil { return accent.opacity(0.30) }
        return dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06)
    }
    /// Layout checks read as before: `model.appearance == .immersive`.
    static func == (colors: ThemeColors, style: AppTheme) -> Bool { colors.style == style }
}

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }

    /// 取 sRGB 十六进制值，用于把颜色选择器的结果存起来。
    var rgbHex: UInt32? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        func channel(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }

    /// 以当前颜色为基底按亮度比例缩放（<1 压暗、>1 提亮），用于生成同色系的卡片/控件底色。
    func shaded(_ factor: Double) -> Color {
        guard let hex = rgbHex else { return self }
        func channel(_ value: UInt32) -> UInt32 {
            UInt32(max(0, min(255, (Double(value) * factor).rounded())))
        }
        return Color(hex: channel((hex >> 16) & 255) << 16 | channel((hex >> 8) & 255) << 8 | channel(hex & 255))
    }

    /// 与底色按比例混合出完全不透明的实色（ratio = 当前颜色占比），替代 alpha 透明度。
    func blended(with background: Color, ratio: Double) -> Color {
        guard let a = rgbHex, let b = background.rgbHex else { return self }
        func channel(_ x: UInt32, _ y: UInt32) -> UInt32 {
            UInt32(max(0, min(255, (Double(x) * ratio + Double(y) * (1 - ratio)).rounded())))
        }
        return Color(hex: channel((a >> 16) & 255, (b >> 16) & 255) << 16
                          | channel((a >> 8) & 255, (b >> 8) & 255) << 8
                          | channel(a & 255, b & 255))
    }

    /// 相对亮度 0…1，用于在彩色底上决定文字用黑还是白。
    var luminance: Double {
        guard let hex = rgbHex else { return 0 }
        let r = Double((hex >> 16) & 255) / 255
        let g = Double((hex >> 8) & 255) / 255
        let b = Double(hex & 255) / 255
        return 0.299 * r + 0.587 * g + 0.114 * b
    }
}

/// 播放呈现方式：沉浸模式全窗口无边框；传统模式保留主窗口，在推荐页播放区域直接播放。
enum PlaybackMode: String, CaseIterable, Hashable {
    case immersive, traditional

    var label: String {
        switch self {
        case .immersive: return "沉浸模式"
        case .traditional: return "传统模式"
        }
    }

    /// 控制层按钮图标：用来表示要切换到的模式。
    var toggleSymbol: String {
        switch self {
        case .immersive: return "macwindow"
        case .traditional: return "rectangle.fill"
        }
    }

    /// 控制层按钮文字：显示要切换到的模式名称。
    var toggleText: String {
        switch self {
        case .immersive: return "传统"
        case .traditional: return "沉浸"
        }
    }

    var toggleLabel: String {
        switch self {
        case .immersive: return "切换到传统模式"
        case .traditional: return "切换到沉浸模式"
        }
    }
}

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let detail: DramaDetail
    let index: Int
    let position: Double
    let recordsLocalHistory: Bool
    var onClose: (@MainActor (LibraryEntry) -> Void)? = nil
    var feedHandoff: FeedPlaybackHandoff? = nil
    var offlineOnly = false
}

@MainActor
final class TabSelection: ObservableObject {
    @Published var index = 0
    @Published var libraryVisit = 0
    /// 每次点击侧栏标签自增，推荐页据此暂停正在播放的预览视频。
    @Published var tabClickTick = 0
}

@MainActor
final class AppModel: ObservableObject {
    @Published var theme: AppTheme { didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme"); recommendationPreloads.clear() } }
    /// 「内容」标签页临时强制的内容卡片主题，不写入设置。
    @Published var themeOverride: AppTheme?
    /// nil until the user picks a mode; defaults to following the system appearance.
    @Published var appearanceMode: AppearanceMode? { didSet { UserDefaults.standard.set(appearanceMode?.rawValue, forKey: "appearanceMode") } }
    /// 浅色/深色外观各自的主题色，存 RGB 十六进制值。
    @Published var lightAccentHex: UInt32 { didSet { UserDefaults.standard.set(Int(lightAccentHex), forKey: "accentLightHex") } }
    @Published var darkAccentHex: UInt32 { didSet { UserDefaults.standard.set(Int(darkAccentHex), forKey: "accentDarkHex") } }
    /// 沉浸暗场's video feed stays dark in every mode, including its status bar and tab bar.
    @Published var feedOnScreen = false
    @Published var autoNext: Bool { didSet { UserDefaults.standard.set(autoNext, forKey: "autoNext") } }
    @Published var automaticPictureInPicture: Bool { didSet { UserDefaults.standard.set(automaticPictureInPicture, forKey: "automaticPictureInPicture") } }
    @Published var portraitHideStatusBar: Bool { didSet { UserDefaults.standard.set(portraitHideStatusBar, forKey: "portraitHideStatusBar") } }
    let recommendationPreloads = RecommendationPreloads()
    @Published var preloadRecommend: Bool {
        didSet {
            UserDefaults.standard.set(preloadRecommend, forKey: "preloadRecommend")
            if !preloadRecommend { recommendationPreloads.clear() }
        }
    }
    @Published var preloadNext: Bool { didSet { UserDefaults.standard.set(preloadNext, forKey: "preloadNext") } }
    @Published var speedPopupStyle: SpeedPopupStyle {
        didSet { UserDefaults.standard.set(speedPopupStyle.rawValue, forKey: "speedPopupStyle") }
    }
    @Published var playbackMode: PlaybackMode {
        didSet {
            UserDefaults.standard.set(playbackMode.rawValue, forKey: "playbackMode")
            // 进入传统模式：停止自动贴合；只有之前可能贴合过（自动贴合开启）时才恢复默认 16:9。
            if playbackMode == .traditional {
                PlayerBridge.deactivate()
                if autoFitWindow { PlayerBridge.resetWindowRatio() }
            }
        }
    }
    @Published var autoFitWindow: Bool {
        didSet {
            UserDefaults.standard.set(autoFitWindow, forKey: "autoFitWindow")
            PlayerBridge.setAutoFit(autoFitWindow)
        }
    }
    @Published var autoCenterWindow: Bool {
        didSet {
            UserDefaults.standard.set(autoCenterWindow, forKey: "autoCenterWindow")
            PlayerBridge.setAutoCenter(autoCenterWindow)
        }
    }
    @Published var speed: Float { didSet { UserDefaults.standard.set(speed, forKey: "speed") } }
    @Published var feedAspectMode: FeedPicture { didSet { feedAspectMode.store(in: .standard) } }
    @Published var playbackQuality: String {
        didSet {
            recommendationPreloads.clear()
            let normalized = PlaybackQuality.normalize(playbackQuality)
            if normalized != playbackQuality { playbackQuality = normalized; return }
            UserDefaults.standard.set(normalized, forKey: "playbackQuality")
        }
    }
    /// 弹幕参数快照；每一项落盘一次，键名与 Android 端保持同一语义（coverage 用千分数）。
    @Published var danmaku: DanmakuSettings { didSet { danmaku.store(in: .standard) } }
    /// 横屏播放手势偏好；竖屏保持原有上下滑切集与长按后拖动调进度。
    @Published var playerGestures: PlayerGestureSettings { didSet { playerGestures.store(in: .standard) } }
    @Published private(set) var searchHistory: [String] {
        didSet { UserDefaults.standard.set(searchHistory, forKey: "search_history") }
    }
    let tabSelection = TabSelection()
    @Published var systemDark = UITraitCollection.current.userInterfaceStyle == .dark
    @Published var playback: PlaybackRequest? {
        didSet {
            if playback == nil {
                PlayerBridge.deactivate()
                // 只有沉浸播放页由 Hammerspoon 接管过窗口，退出时恢复默认 16:9；传统模式嵌在主窗口里，不碰窗口尺寸。
                if playbackMode == .immersive && autoFitWindow { PlayerBridge.resetWindowRatio() }
            }
        }
    }
    @Published var openingDramaID: String?
    @Published var openError: String?
    private var openTask: Task<Void, Never>?
    let library = LibraryStore.shared
    let follows = FollowingStore(owner: AccountService.shared.historyOwner)
    private var followingObservers = Set<AnyCancellable>()
    var currentMode: AppearanceMode { appearanceMode ?? .system }
    private var modeDark: Bool {
        switch currentMode { case .system: return systemDark; case .light: return false; case .dark: return true }
    }
    var isDark: Bool { modeDark }
    var appearance: ThemeColors {
        (themeOverride ?? theme).colors(
            dark: isDark,
            accent: Color(hex: isDark ? darkAccentHex : lightAccentHex)
        )
    }
    /// Applied to the window directly: `preferredColorScheme(nil)` does not reliably return to the system after an explicit value.
    var windowStyle: UIUserInterfaceStyle { currentMode == .system ? .unspecified : (isDark ? .dark : .light) }
    private var windowScene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }
    private var observingSystemAppearance = false

    func applyWindowStyle() {
        let style = windowStyle
        windowScene?.windows.forEach { $0.overrideUserInterfaceStyle = style }
        if style == .unspecified { refreshSystemAppearance() }
    }
    /// The scene's traits ignore the windows' override, so this always reads the real system setting.
    func refreshSystemAppearance() {
        let dark = (windowScene?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark
        if dark != systemDark { systemDark = dark }
    }
    func startAppearanceTracking() {
        refreshSystemAppearance()
        applyWindowStyle()
        guard #available(iOS 17.0, *), !observingSystemAppearance, let windowScene else { return }
        observingSystemAppearance = true
        windowScene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindowScene, _: UITraitCollection) in
            self?.refreshSystemAppearance()
        }
    }

    init() {
        let defaults = UserDefaults.standard
        // 启动时先把外部桥接状态压回"不在播放页"，
        // 免得上次异常退出留下的 active 让外部工具以为还在播放页。
        PlayerBridge.deactivate()
        theme = AppTheme(rawValue: defaults.string(forKey: "theme") ?? AppTheme.immersive.rawValue) ?? .immersive
        // 默认浅色外观；用户改过则沿用保存值。
        appearanceMode = defaults.string(forKey: "appearanceMode").flatMap(AppearanceMode.init) ?? .light
        lightAccentHex = (defaults.object(forKey: "accentLightHex") as? Int).map { UInt32(truncatingIfNeeded: $0) } ?? ThemeColors.defaultLightAccent
        darkAccentHex = (defaults.object(forKey: "accentDarkHex") as? Int).map { UInt32(truncatingIfNeeded: $0) } ?? ThemeColors.defaultDarkAccent
        // 播放行为固定（原「播放行为」卡片已移除）：自动连播、推荐预加载、下一集预加载开启，
        // 自动画中画与竖屏隐藏状态栏关闭，不受历史偏好影响。
        autoNext = true
        automaticPictureInPicture = false
        portraitHideStatusBar = false
        preloadRecommend = true
        preloadNext = true
        let saved = defaults.float(forKey: "speed")
        speed = PlaybackSpeed.normalize(saved)
        speedPopupStyle = defaults.string(forKey: "speedPopupStyle").flatMap(SpeedPopupStyle.init(rawValue:)) ?? .ruler
        playbackMode = defaults.string(forKey: "playbackMode").flatMap(PlaybackMode.init(rawValue:)) ?? .traditional
        let savedAutoFit = defaults.object(forKey: "autoFitWindow") as? Bool ?? true
        autoFitWindow = savedAutoFit
        PlayerBridge.setAutoFit(savedAutoFit)
        let savedAutoCenter = defaults.object(forKey: "autoCenterWindow") as? Bool ?? true
        autoCenterWindow = savedAutoCenter
        PlayerBridge.setAutoCenter(savedAutoCenter)
        feedAspectMode = FeedPicture.load(from: defaults)
        playbackQuality = PlaybackQuality.normalize(defaults.string(forKey: "playbackQuality"))
        danmaku = DanmakuSettings.load(from: defaults)
        playerGestures = PlayerGestureSettings.load(from: defaults)
        searchHistory = (defaults.stringArray(forKey: "search_history") ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(15)
            .map { $0 }
        follows.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &followingObservers)
        Publishers.Merge(library.objectWillChange, AccountService.shared.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncFollowingHistory() }
            .store(in: &followingObservers)
        syncFollowingHistory()
    }

    func recordSearchHistory(_ query: String) {
        let clean = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !clean.isEmpty else { return }
        var next = searchHistory.filter { $0.caseInsensitiveCompare(clean) != .orderedSame }
        next.insert(clean, at: 0)
        searchHistory = Array(next.prefix(15))
    }

    func removeSearchHistory(_ term: String) {
        searchHistory.removeAll { $0 == term }
    }

    func clearSearchHistory() {
        searchHistory = []
    }

    /// Stores every danmaku preference at once; values are clamped before they reach disk.
    func setDanmaku(_ next: DanmakuSettings) { danmaku = next.normalized() }

    func progress(for id: String) -> LibraryEntry? {
        let account = AccountService.shared
        return library.visibleHistory(owner: account.historyOwner, cloud: account.history).first { $0.id == id }
            ?? library.favorites.first { $0.id == id }
    }

    /// Unified favorite state: guest uses device storage; signed-in merges cloud and pre-login device favorites.
    func isFavorite(_ drama: Drama) -> Bool {
        let account = AccountService.shared
        return library.isFavorite(drama) || (account.historyOwner != nil && account.isFavorite(drama))
    }

    func isFavoriteBusy(_ drama: Drama) -> Bool {
        AccountService.shared.favoriteBusyIDs.contains(drama.id)
    }

    func isFavoritePending(_ drama: Drama) -> Bool {
        AccountService.shared.pendingFavorites.contains(drama.id)
    }

    var visibleFavorites: [LibraryEntry] {
        let account = AccountService.shared
        guard let owner = account.historyOwner else { return library.favorites }
        let history = library.visibleHistory(owner: owner, cloud: account.history)
        return library.visibleFavorites(cloud: account.favorites, progress: history)
    }

    /// Toggles the single unified favorite: signed-in writes go to cloud; removing clears both cloud and local.
    func toggleFavorite(_ drama: Drama) {
        let account = AccountService.shared
        if account.pendingFavorites.contains(drama.id) {
            Task { await account.refresh() }
            return
        }
        if isFavorite(drama) {
            removeFavorite(drama)
        } else if account.authenticated {
            Task { await account.setFavorite(drama, add: true) }
        } else {
            library.toggleFavorite(drama)
        }
    }

    func removeFavorite(_ drama: Drama) {
        let account = AccountService.shared
        let onDevice = library.isFavorite(drama)
        let inAccount = account.historyOwner != nil && (account.isFavorite(drama) || account.pendingFavorites.contains(drama.id))
        if onDevice { library.removeFavorite(id: drama.id) }
        if inAccount {
            if account.authenticated {
                Task { await account.setFavorite(drama, add: false) }
            } else if !onDevice {
                openError = "当前未连接红果账号，请重新验证后再取消该收藏。"
            }
        }
    }

    func play(_ detail: DramaDetail, index: Int? = nil, resume: LibraryEntry? = nil, recordsLocalHistory: Bool? = nil,
              feedPreview: FeedPreview? = nil,
              useFavoriteProgress: Bool = true, offlineOnly: Bool = false,
              onClose: (@MainActor (LibraryEntry) -> Void)? = nil) {
        guard !detail.episodes.isEmpty else { openError = "这部剧暂时没有可播放剧集。"; return }
        if !offlineOnly { updateFollowingDetail(detail) }
        let entry = resume ?? (useFavoriteProgress ? progress(for: detail.drama.id) : nil)
        let selected = index ?? entry?.resumeIndex(in: detail.episodes) ?? 0
        let bounded = min(max(selected, 0), detail.episodes.count - 1)
        let savedPosition = entry.map { !$0.completed && ($0.episodeID == detail.episodes[bounded].id || $0.episodeIndex == detail.episodes[bounded].index) ? $0.position : 0 } ?? 0
        recommendationPreloads.clear(keeping: detail.drama.id)
        // 传统模式在主窗口推荐页的播放区域播放，从其它标签点播放也切回推荐页。
        if playbackMode == .traditional, tabSelection.index != 0 { tabSelection.index = 0 }
        let handoff = feedPreview?.makeHandoff(for: detail, episodeID: detail.episodes[bounded].id, quality: playbackQuality)
        playback = PlaybackRequest(detail: detail, index: bounded, position: savedPosition,
                                   recordsLocalHistory: recordsLocalHistory ?? (resume == nil), onClose: onClose,
                                   feedHandoff: handoff, offlineOnly: offlineOnly)
    }

    func play(_ drama: Drama, resume: LibraryEntry? = nil) {
        loadPlaybackDetail(drama) { [weak self] detail in
            self?.play(detail, resume: resume, recordsLocalHistory: true)
        }
    }

    func loadPlaybackDetail(_ drama: Drama, onLoad: @escaping @MainActor (DramaDetail) -> Void) {
        openTask?.cancel()
        let owner = AccountService.shared.historyOwner
        if followingEntry(for: drama.id) == nil,
           let detail = recommendationPreloads.cachedDetail(for: drama.id, owner: owner) {
            openingDramaID = nil
            onLoad(detail)
            return
        }
        openingDramaID = drama.id
        openTask = Task { [weak self] in
            do {
                guard let self else { return }
                let detail = try await self.libraryDetail(drama)
                try Task.checkCancellation()
                self.openingDramaID = nil
                if AccountService.shared.historyOwner == owner { onLoad(detail) }
            } catch is CancellationError { }
            catch {
                guard !Task.isCancelled else { return }
                self?.openingDramaID = nil
                self?.openError = friendlyError(error)
            }
        }
    }
}

extension AppModel {
    var visibleHistory: [LibraryEntry] {
        let account = AccountService.shared
        return library.visibleHistory(owner: account.historyOwner, cloud: account.history)
    }

    var following: [FollowingEntry] {
        follows.owner == AccountService.shared.historyOwner ? follows.entries : []
    }

    func followingEntry(for id: String) -> FollowingEntry? {
        following.first { $0.id == id }
    }

    func libraryDetail(_ drama: Drama) async throws -> DramaDetail {
        let latest = followingEntry(for: drama.id)?.drama.episodeCount ?? 0
        return try await DramaAPI.shared.detail(drama: drama, minimumEpisodeIndex: latest)
    }

    private func syncFollowingHistory() {
        let owner = AccountService.shared.historyOwner
        if follows.owner != owner {
            follows.selectOwner(owner)
        }
        if following.contains(where: { $0.newEpisodeCount > 0 }) {
            follows.merge([:], history: visibleHistory)
        }
    }

    func toggleFollowing(_ detail: DramaDetail) {
        guard follows.owner == AccountService.shared.historyOwner else { return }
        follows.toggle(detail)
    }

    func updateFollowingDetail(_ detail: DramaDetail) {
        guard followingEntry(for: detail.drama.id) != nil else { return }
        follows.merge([detail.drama.id: detail], history: visibleHistory)
    }

    func playFromLibrary(_ drama: Drama) {
        loadPlaybackDetail(drama) { [weak self] in self?.playFromLibrary($0) }
    }

    func playFromLibrary(_ detail: DramaDetail, index: Int? = nil) {
        let resume = visibleHistory.first { $0.id == detail.drama.id }
        play(detail, index: index, resume: resume, recordsLocalHistory: true, useFavoriteProgress: false)
    }

}

func friendlyError(_ error: Error) -> String {
    if let error = error as? URLError {
        if error.code == .notConnectedToInternet { return "网络未连接，请检查网络后重试。" }
        if error.code == .timedOut { return "请求超时，请稍后重试。" }
    }
    let value = error.localizedDescription
    return value.isEmpty ? "暂时无法加载，请稍后重试。" : value
}

func timeLabel(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "00:00" }
    let value = max(0, Int(seconds))
    return String(format: "%02d:%02d", value / 60, value % 60)
}

extension LibraryEntry {
    var progressLabel: String? {
        guard !episodeID.isEmpty, episodeIndex > 0 else { return nil }
        if seriesCompleted { return "全剧已看完" }
        if completed { return "第 \(episodeIndex) 集已看完 · 接着看下一集" }
        return "第 \(episodeIndex) 集 · \(timeLabel(position))"
    }
}
