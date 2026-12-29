import SwiftUI
import UserNotifications

/// 原生「关于」面板无法放入完整品牌图与自定义内容，改为自绘关于卡片，由应用菜单「关于有个果」打开。
@MainActor
final class AboutPresenter: ObservableObject {
    static let shared = AboutPresenter()
    @Published var visible = false
    private init() {}
    func show() { visible = true }
}

/// 应用菜单「检查更新…」与我的页共用检查更新页面，菜单命令触发时以弹层呈现。
@MainActor
final class UpdatePresenter: ObservableObject {
    static let shared = UpdatePresenter()
    @Published var visible = false
    private init() {}
    func show() { visible = true }
}

@main
struct HongguoApp: App {
    /// Supplies the orientation lock used by 全屏观看.
    @UIApplicationDelegateAdaptor(HongguoAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var library = LibraryStore.shared
    @ObservedObject private var keyRouter = PlaybackKeyRouter.shared
    /// The default cache is small; covers are preloaded into it, and are about 50 KB each.
    init() {
        URLCache.shared = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024)
        UNUserNotificationCenter.current().delegate = LocalReservations.shared
    }
    var body: some Scene {
        WindowGroup { RootView().environmentObject(model).environmentObject(library) }
        #if targetEnvironment(macCatalyst)
        .commands { playbackCommands }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Bare arrow keys only reach the app as menu commands; SwiftUI owns the menu bar here.
    @CommandsBuilder private var playbackCommands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于有个果") { AboutPresenter.shared.show() }
            Button("检查更新…") { UpdatePresenter.shared.show() }
        }
        CommandMenu("播放控制") {
            Button("上一集") { keyRouter.step(-1) }
                .keyboardShortcut(.upArrow, modifiers: .option)
            Button("下一集") { keyRouter.step(1) }
                .keyboardShortcut(.downArrow, modifiers: .option)
            Button("快退 3 秒") { keyRouter.skip(-1) }
                .keyboardShortcut(.leftArrow, modifiers: .option)
                .disabled(!keyRouter.playbackActive)
            Button("快进 3 秒") { keyRouter.skip(1) }
                .keyboardShortcut(.rightArrow, modifiers: .option)
                .disabled(!keyRouter.playbackActive)
            Button("暂停 / 播放") { keyRouter.togglePlay() }
                .keyboardShortcut(.space, modifiers: .option)
                .disabled(!keyRouter.playbackActive)
            Button("收藏本集") { keyRouter.toggleFavorite() }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!keyRouter.playbackActive)
            Divider()
            Button("播放当前视频") { keyRouter.playFromFeed() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(keyRouter.playbackActive)
        }
    }
    #endif
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasChosenTheme") private var hasChosenTheme = false
    @State private var welcomeVisible = false
    @State private var pendingTheme = AppTheme.immersive
    @ObservedObject private var reservations = LocalReservations.shared
    @ObservedObject private var about = AboutPresenter.shared
    @ObservedObject private var updateSheet = UpdatePresenter.shared

    var body: some View {
        RootTabView(selection: model.tabSelection)
        .fullScreenCover(item: $model.playback) { request in PlayerScreen(request: request, model: model).id(request.id).environmentObject(library) }
        .overlay { openingOverlay }
        .alert("暂时无法播放", isPresented: openErrorVisible) { Button("好") { model.openError = nil } } message: { Text(model.openError ?? "") }
        .sheet(isPresented: $welcomeVisible, onDismiss: { hasChosenTheme = true }) { themeWelcome }
        .onChange(of: model.windowStyle) { _ in model.applyWindowStyle() }
        .onAppear { model.startAppearanceTracking(); if !hasChosenTheme { pendingTheme = model.theme; welcomeVisible = true } }
        .onChange(of: systemScheme) { _ in model.refreshSystemAppearance() }
        .onChange(of: scenePhase) { phase in
            AccountService.shared.setAppActive(phase == .active)
            if phase != .active { model.recommendationPreloads.clear(); library.flush() }
            else { model.startAppearanceTracking(); AccountService.shared.resumePendingUploads() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            model.recommendationPreloads.clear()
        }
        .modifier(LaunchUpdatePrompt(deferred: updatePromptDeferred))
        .task {
            AccountService.shared.setAppActive(scenePhase == .active)
            await AccountService.shared.restoreAtLaunch()
        }
        .task(id: scenePhase) { if scenePhase == .active { await reservations.refresh() } }
        .sheet(isPresented: Binding(get: { reservations.showReservations && !welcomeVisible && model.playback == nil },
                                    set: { reservations.showReservations = $0 })) {
            NavigationStack { NewDramaCalendarView(showReservations: true) }
                .environmentObject(model).environmentObject(library)
        }
        .overlay { aboutOverlay }
        .sheet(isPresented: $updateSheet.visible) {
            NavigationStack {
                UpdateView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { updateSheet.visible = false } } }
            }
            .environmentObject(model)
            .environmentObject(library)
        }
    }

    @ViewBuilder private var aboutOverlay: some View {
        if about.visible {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .onTapGesture { about.visible = false }
                AboutCard()
            }
            .transition(.opacity)
            .zIndex(100)
        }
    }

    /// 精简版关于卡片：完整山楂图标、版本、简介、链接与检查更新/关闭按钮。
    private struct AboutCard: View {
        @ObservedObject private var about = AboutPresenter.shared
        @ObservedObject private var updates = UpdateService.shared
        @State private var sharing: UpdateShareItem?

        private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0" }
        private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

        private var statusText: String? {
            switch updates.phase {
            case .idle: return nil
            case .checking: return "正在检查更新…"
            case .current: return "当前已是最新版本"
            case .available:
                if let m = updates.manifest { return "发现新版本 \(m.version)（\(m.build)）" }
                return "发现新版本"
            case .downloading: return "正在下载并校验 \(Int((min(max(updates.progress, 0), 1) * 100).rounded()))%"
            case .ready: return "安装包已校验就绪"
            case .unsupported, .failed: return updates.message
            }
        }

        private var primaryTitle: String {
            switch updates.phase {
            case .checking: return "检查中…"
            case .available: return "下载并校验"
            case .downloading: return "取消下载"
            case .ready: return "导出安装包"
            default: return "检查更新"
            }
        }

        private func primaryAction() {
            switch updates.phase {
            case .checking: break
            case .available: updates.download()
            case .downloading: updates.cancel()
            case .ready: if let file = updates.verifiedFile { sharing = UpdateShareItem(file: file) }
            default: updates.check()
            }
        }

        var body: some View {
            VStack(spacing: 7) {
                Image("HawthornLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("有个果")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color(.label))
                Text("macOS 版 · \(version) (\(build))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Divider().padding(.vertical, 3)
                Text("基于 OOIUa 原版《有个果》开发的 macOS 版，提供更好的桌面体验。")
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: URL(string: "https://github.com/keance1/hongguo-mac")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "link")
                        Text("github.com/keance1/hongguo-mac")
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .accessibilityLabel("GitHub 地址 github.com/keance1/hongguo-mac")
                if let statusText {
                    Text(statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(updates.phase == .failed ? Color.red : Color.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button(action: primaryAction) {
                        Text(primaryTitle)
                            .font(.system(size: 12, weight: .medium))
                            .frame(minWidth: 78, minHeight: 26)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0xE8663C))
                    .disabled(updates.phase == .checking)
                    .accessibilityIdentifier("about.checkUpdates")
                    Button { about.visible = false } label: {
                        Text("关闭")
                            .font(.system(size: 12, weight: .medium))
                            .frame(minWidth: 50, minHeight: 26)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("about.close")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(width: 264)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.26), radius: 24, y: 10)
            .padding(20)
            .sheet(item: $sharing) { UpdateShareSheet(file: $0.file) }
        }
    }

    @ViewBuilder private var openingOverlay: some View {
        if model.openingDramaID != nil { ZStack { Color.black.opacity(0.12).ignoresSafeArea(); ProgressView("正在获取选集…").padding(23).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19)) } }
    }
    private var openErrorVisible: Binding<Bool> { Binding(get: { model.openError != nil }, set: { if !$0 { model.openError = nil } }) }
    private var updatePromptDeferred: Bool { welcomeVisible || model.playback != nil || reservations.showReservations }

    private var themeWelcome: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 18) { Text("选择喜欢的界面风格").font(.title2.bold()).foregroundStyle(model.appearance.ink); Text("三种风格，同样精彩。之后可在「我的 › 软件设置 › 外观设置」随时切换。").font(.subheadline).foregroundStyle(model.appearance.muted); ForEach(AppTheme.allCases) { theme in Button { pendingTheme = theme } label: { ThemePreview(theme: theme, selected: pendingTheme == theme) }.buttonStyle(.plain) }; Button { model.theme = pendingTheme; hasChosenTheme = true; welcomeVisible = false } label: { Text("开始发现好故事").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(.borderedProminent).tint(model.appearance.accent); Button("暂不选择，保持当前风格") { hasChosenTheme = true; welcomeVisible = false }.font(.caption).frame(maxWidth: .infinity).foregroundStyle(model.appearance.muted) }.padding(22) }.background(model.appearance.background).toolbar { ToolbarItem(placement: .confirmationAction) { Button("稍后") { hasChosenTheme = true; welcomeVisible = false } } }
        }.presentationDragIndicator(.visible)
    }
}

private struct RootTabView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var selection: TabSelection

    var body: some View {
        TabView(selection: Binding(get: { selection.index }, set: { index in
            if index == 2 { selection.libraryVisit += 1 }
            selection.index = index
        })) {
            stack { HomeView() }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .home, selected: selection.index == 0, theme: model.theme))
                Text("首页")
            }.tag(0)
            stack { DiscoverView() }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .explore, selected: selection.index == 1, theme: model.theme))
                Text("发现")
            }.tag(1)
            stack { LibraryView(visit: selection.libraryVisit) }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .videoLibrary, selected: selection.index == 2, theme: model.theme))
                Text("片单")
            }.tag(2)
            stack { MyView() }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .person, selected: selection.index == 3, theme: model.theme))
                Text("我的")
            }.tag(3)
        }
        .onChange(of: selection.index) { if $0 != 0 { model.recommendationPreloads.clear() } }
        .tint(model.appearance.accent)
        .toolbarBackground(model.appearance.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        #if targetEnvironment(macCatalyst)
        // Catalyst 窗口标题「有个果」会挤占标题栏，窄窗口时把四个标签挤到右边；根页面隐藏标题文字让标签栏居中。
        .onAppear { setRootWindowTitleHidden() }
        .onChange(of: selection.index) { _ in setRootWindowTitleHidden() }
        #endif
        .environment(\.colorScheme, model.isDark ? .dark : .light)
    }

    private func stack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content().navigationDestination(for: Drama.self) { DetailView(drama: $0) } }
    }

    #if targetEnvironment(macCatalyst)
    private func setRootWindowTitleHidden() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.titlebar?.titleVisibility = .hidden
    }
    #endif
}

/// Launch-time update prompt, held while `deferred` (theme welcome or player on screen) so it never hides behind them.
private struct LaunchUpdatePrompt: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let deferred: Bool
    @State private var release: UpdateManifest?
    @State private var sheetVisible = false

    private var alertVisible: Binding<Bool> {
        Binding(get: { release != nil && !deferred }, set: { if !$0 { release = nil } })
    }
    private func summary(_ manifest: UpdateManifest) -> String {
        let heading = "\(manifest.version)（\(manifest.build)）已发布，当前为 \(UpdateService.shared.currentVersion)。"
        return ([heading] + manifest.releaseNotes.prefix(4).map { "• " + $0 }).joined(separator: "\n")
    }
    func body(content: Content) -> some View {
        content
            .alert("发现新版本", isPresented: alertVisible, presenting: release) { manifest in
                Button("查看更新") { release = nil; sheetVisible = true }
                Button("忽略此版本") { UpdateService.shared.ignore(manifest); release = nil }
                Button("稍后", role: .cancel) { release = nil }
            } message: { manifest in Text(summary(manifest)) }
            .sheet(isPresented: $sheetVisible) {
                NavigationStack { UpdateView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheetVisible = false } } } }
                    .environmentObject(model)
            }
            .task {
                // Delay automatic launch update check so cold-start feed and preview playback get full network priority.
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                release = await UpdateService.shared.checkOnLaunch()
            }
    }
}



/// Menu commands fire with no view in scope, so both screens hand their handlers here.
@MainActor
final class PlaybackKeyRouter: ObservableObject {
    static let shared = PlaybackKeyRouter()

    var playbackStep: ((Int) -> Void)?
    var playbackSkip: ((Int, Double) -> Void)?
    var playbackToggle: (() -> Void)?
    var playbackFavorite: (() -> Void)?

    /// The feed pages from view-local state, so it reacts to these ticks instead of a captured closure.
    @Published private(set) var feedTick = 0
    @Published private(set) var feedDirection = 0
    /// 首页按 ⌘↩ 播放当前这条视频；用计数触发，免得闭包captured住旧的 current。
    @Published private(set) var feedPlayTick = 0
    /// 播放页在场时左右键才有意义；首页只看上下翻视频。
    @Published private(set) var playbackActive = false

    private var lastDirection = 0
    private var lastEvent: TimeInterval = 0
    private var lastStep: TimeInterval = 0

    func step(_ direction: Int) {
        if let playbackStep {
            playbackStep(direction)
        } else {
            feedDirection = direction
            feedTick &+= 1
        }
    }

    /// A tap skips three seconds; a held key repeats and every repeat steps ten.
    func skip(_ direction: Int) {
        guard let playbackSkip else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let holding = lastDirection == direction && now - lastEvent < 0.6
        lastDirection = direction
        lastEvent = now
        if holding, now - lastStep < 0.4 { return }
        lastStep = now
        playbackSkip(direction, holding ? 10 : 3)
    }

    func activatePlayback(step: @escaping (Int) -> Void, skip: @escaping (Int, Double) -> Void,
                          toggle: @escaping () -> Void, favorite: @escaping () -> Void) {
        playbackStep = step
        playbackSkip = skip
        playbackToggle = toggle
        playbackFavorite = favorite
        playbackActive = true
    }

    func togglePlay() { playbackToggle?() }
    func toggleFavorite() { playbackFavorite?() }
    func playFromFeed() { feedPlayTick &+= 1 }

    func clearPlayback() {
        playbackStep = nil
        playbackSkip = nil
        playbackToggle = nil
        playbackFavorite = nil
        playbackActive = false
    }
}

