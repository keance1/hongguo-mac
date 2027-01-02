import SwiftUI
import UIKit
import UserNotifications

/// 应用菜单「关于有个果」「检查更新…」直接用 UIKit 从最顶层控制器弹出，避免被播放页全屏覆盖层挡住。
@MainActor
final class AppModalCoordinator {
    static let shared = AppModalCoordinator()
    private weak var model: AppModel?
    private weak var library: LibraryStore?
    private weak var aboutVC: UIViewController?
    private weak var updatesVC: UIViewController?

    private init() {}

    func bind(model: AppModel, library: LibraryStore) {
        self.model = model
        self.library = library
    }

    private func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first(where: { !$0.isHidden })
        var vc = window?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }

    func showAbout() {
        guard aboutVC == nil, let top = topController() else { return }
        let host = UIHostingController(rootView: AboutOverlay(onClose: { [weak self] in self?.dismissAbout() }))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        aboutVC = host
        top.present(host, animated: true)
    }

    private func dismissAbout() {
        guard let vc = aboutVC else { return }
        vc.dismiss(animated: true) { [weak self] in self?.aboutVC = nil }
    }

    func showUpdates() {
        guard updatesVC == nil, let model, let library, let top = topController() else { return }
        let root = NavigationStack {
            UpdateView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { AppModalCoordinator.shared.dismissUpdates() }
                    }
                }
        }
        .environmentObject(model)
        .environmentObject(library)
        .frame(width: 420, height: 520)
        let host = UIHostingController(rootView: root)
        host.modalPresentationStyle = .formSheet
        host.preferredContentSize = CGSize(width: 420, height: 520)
        updatesVC = host
        top.present(host, animated: true)
    }

    private func dismissUpdates() {
        guard let vc = updatesVC else { return }
        vc.dismiss(animated: true) { [weak self] in self?.updatesVC = nil }
    }
}

@main
struct HongguoApp: App {
    /// Supplies the orientation lock used by 全屏观看.
    @UIApplicationDelegateAdaptor(HongguoAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var library = LibraryStore.shared
    @ObservedObject private var keyRouter = PlaybackKeyRouter.shared
    @ObservedObject private var keyBindings = KeyBindingStore.shared
    /// The default cache is small; covers are preloaded into it, and are about 50 KB each.
    init() {
        URLCache.shared = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024)
        UNUserNotificationCenter.current().delegate = LocalReservations.shared
    }
    var body: some Scene {
        mainScene
        #if targetEnvironment(macCatalyst)
        WindowGroup("设置", id: MacSettingsWindow.sceneID) {
            SettingsWindowView().environmentObject(model).environmentObject(library)
        }
        .defaultSize(width: 760, height: 560)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private var mainScene: some Scene {
        WindowGroup { RootView().environmentObject(model).environmentObject(library).onAppear { Self.applyMainWindowMinimumSize(); MacWindowFullScreen.normalizeHomeAspect() } }
            .commands { playbackCommands }
    }
    /// 主窗口最小尺寸固定为 300×300；不再随竖屏/横屏切换调整，避免推荐页窗口被系统强制改变尺寸。
    fileprivate static func applyMainWindowMinimumSize() {
        DispatchQueue.main.async {
            let minSize = CGSize(width: 300, height: 300)
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                if scene.sizeRestrictions?.minimumSize != minSize {
                    scene.sizeRestrictions?.minimumSize = minSize
                }
            }
        }
    }
    #else
    private var mainScene: some Scene {
        WindowGroup { RootView().environmentObject(model).environmentObject(library) }
    }
    #endif

    #if targetEnvironment(macCatalyst)
    /// Bare arrow keys only reach the app as menu commands; SwiftUI owns the menu bar here.
    @CommandsBuilder private var playbackCommands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于有个果") { AppModalCoordinator.shared.showAbout() }
            Button("检查更新…") { AppModalCoordinator.shared.showUpdates() }
        }
        CommandGroup(replacing: .appSettings) {
            Button("设置…") { MacSettingsWindow.show(model: model, library: library) }
                .keyboardShortcut(keyBindings.combo(for: .settings).shortcut)
        }
        CommandGroup(after: .sidebar) {
            Button("显示 / 隐藏侧边栏") { Self.toggleSidebar() }
                .keyboardShortcut(keyBindings.combo(for: .toggleSidebar).shortcut)
        }
        CommandMenu("播放控制") {
            Button("上一集") { keyRouter.step(-1) }
                .keyboardShortcut(keyBindings.combo(for: .previousEpisode).shortcut)
            Button("下一集") { keyRouter.step(1) }
                .keyboardShortcut(keyBindings.combo(for: .nextEpisode).shortcut)
            Button("快退 3 秒") { keyRouter.skip(-1) }
                .keyboardShortcut(keyBindings.combo(for: .skipBackward).shortcut)
                .disabled(!keyRouter.playbackActive)
            Button("快进 3 秒") { keyRouter.skip(1) }
                .keyboardShortcut(keyBindings.combo(for: .skipForward).shortcut)
                .disabled(!keyRouter.playbackActive)
            Button("暂停 / 播放") { keyRouter.togglePlay() }
                .keyboardShortcut(keyBindings.combo(for: .togglePlay).shortcut)
                .disabled(!keyRouter.playbackActive)
            Button("收藏本集") { keyRouter.toggleFavorite() }
                .keyboardShortcut(keyBindings.combo(for: .toggleFavorite).shortcut)
                .disabled(!keyRouter.playbackActive)
            Divider()
            Button("播放当前视频") { keyRouter.playFromFeed() }
                .keyboardShortcut(keyBindings.combo(for: .playCurrent).shortcut)
                .disabled(keyRouter.playbackActive)
            Divider()
            Button("置顶窗口") { WindowPinState.shared.toggle() }
                .keyboardShortcut(keyBindings.combo(for: .pinWindow).shortcut)
            Button("全屏 / 退出全屏") { MacWindowFullScreen.toggle() }
                .keyboardShortcut(keyBindings.combo(for: .toggleFullScreen).shortcut)
            Button("放大窗口") { MacWindowFullScreen.resize(scale: 1.2) }
                .keyboardShortcut(keyBindings.combo(for: .zoomInWindow).shortcut)
            Button("缩小窗口") { MacWindowFullScreen.resize(scale: 0.8) }
                .keyboardShortcut(keyBindings.combo(for: .zoomOutWindow).shortcut)
            Button("沉浸 / 传统模式切换") {
                model.playbackMode = model.playbackMode == .immersive ? .traditional : .immersive
            }
            .keyboardShortcut(keyBindings.combo(for: .togglePlaybackMode).shortcut)
        }
    }
    #endif

    /// 主窗口侧边栏折叠状态与侧栏「设置」按钮共用同一存储键。
    static func toggleSidebar() {
        let key = "macSidebar.collapsed"
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: key), forKey: key)
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @AppStorage("hasChosenTheme") private var hasChosenTheme = false
    @State private var welcomeVisible = false
    @State private var pendingTheme = AppTheme.immersive
    @ObservedObject private var reservations = LocalReservations.shared

    var body: some View {
        RootTabView(selection: model.tabSelection)
        .fullScreenCover(item: immersivePlayback) { request in PlayerScreen(request: request, model: model).id(request.id).environmentObject(model).environmentObject(library) }
        .overlay { openingOverlay }
        .alert("暂时无法播放", isPresented: openErrorVisible) { Button("好") { model.openError = nil } } message: { Text(model.openError ?? "") }
        .sheet(isPresented: $welcomeVisible, onDismiss: { hasChosenTheme = true }) { themeWelcome }
        .onChange(of: model.windowStyle) { _ in model.applyWindowStyle() }
        .onAppear {
            #if targetEnvironment(macCatalyst)
            CatalystFocusRing.disable()
            #endif
            AppModalCoordinator.shared.bind(model: model, library: library)
            model.startAppearanceTracking()
            if !hasChosenTheme { pendingTheme = model.theme; welcomeVisible = true }
        }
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
        #if targetEnvironment(macCatalyst)
        .onReceive(NotificationCenter.default.publisher(for: MacSettingsWindow.requestNotification)) { _ in
            openWindow(id: MacSettingsWindow.sceneID)
        }
        #endif
    }

    /// 只有沉浸模式走全屏呈现；切到传统模式时关闭 cover 但保留正在播放的剧集。
    private var immersivePlayback: Binding<PlaybackRequest?> {
        Binding(
            get: { model.playbackMode == .immersive ? model.playback : nil },
            set: { newValue in
                if newValue == nil, model.playbackMode == .immersive { model.playback = nil }
            }
        )
    }

    @ViewBuilder private var openingOverlay: some View {
        if model.openingDramaID != nil { ZStack { Color.black.opacity(0.12).ignoresSafeArea(); ProgressView("正在获取选集…").padding(23).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19)) } }
    }
    private var openErrorVisible: Binding<Bool> { Binding(get: { model.openError != nil }, set: { if !$0 { model.openError = nil } }) }
    private var updatePromptDeferred: Bool { welcomeVisible || model.playback != nil || reservations.showReservations }

    private var themeWelcome: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 18) { Text("选择喜欢的界面风格").font(.title2.bold()).foregroundStyle(model.appearance.ink); Text("三种风格，同样精彩。之后可在「我的 › 软件设置 › 外观设置」随时切换。").font(.subheadline).foregroundStyle(model.appearance.muted); ForEach(AppTheme.allCases) { theme in Button { pendingTheme = theme } label: { ThemePreview(theme: theme, selected: pendingTheme == theme) }.buttonStyle(.plain) }; Button { model.theme = pendingTheme; hasChosenTheme = true; welcomeVisible = false } label: { Text("开始发现好故事").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(PrimaryCapsuleButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent)); Button("暂不选择，保持当前风格") { hasChosenTheme = true; welcomeVisible = false }.font(.caption).frame(maxWidth: .infinity).foregroundStyle(model.appearance.muted) }.padding(22) }.background(model.appearance.background).toolbar { ToolbarItem(placement: .confirmationAction) { Button("稍后") { hasChosenTheme = true; welcomeVisible = false } } }
        }.presentationDragIndicator(.visible)
    }
}

/// 精简版关于卡片：完整山楂图标、版本、简介、链接与检查更新/关闭按钮。
private struct AboutCard: View {
    @EnvironmentObject private var model: AppModel
    let onClose: () -> Void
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
        let theme = model.appearance
        VStack(spacing: 7) {
            Image("HawthornLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("有个果 for macOS")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(theme.ink)
            Text("macOS 版 · \(version) (\(build))")
                .font(.system(size: 11))
                .foregroundStyle(theme.muted)
            Divider().overlay(theme.separator).padding(.vertical, 3)
            VStack(spacing: 1) {
                Text("为桌面提供更好体验")
                Text("基于 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 修改")
            }
            .font(.system(size: 11))
            .multilineTextAlignment(.center)
            .foregroundStyle(theme.muted)
            .tint(theme.accent)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                Image(systemName: "doc.text")
                    .font(.system(size: 9, weight: .semibold))
                Text("GPL-3.0 开源许可")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(theme.muted)
            .accessibilityLabel("GPL-3.0 开源许可")
            Link(destination: URL(string: "https://github.com/keance1/hongguo-mac")!) {
                HStack(spacing: 4) {
                    Image(systemName: "link")
                    Text("github.com/keance1/hongguo-mac")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.accent)
            }
            .accessibilityLabel("GitHub 地址 github.com/keance1/hongguo-mac")
            if let statusText {
                Text(statusText)
                    .font(.system(size: 11))
                    .foregroundStyle(updates.phase == .failed ? Color.red : theme.muted)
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
                .tint(theme.accent)
                .disabled(updates.phase == .checking)
                .accessibilityIdentifier("about.checkUpdates")
                Button(action: onClose) {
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
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.26), radius: 24, y: 10)
        .padding(20)
        .sheet(item: $sharing) { UpdateShareSheet(file: $0.file) }
    }
}

private struct AboutOverlay: View {
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .onTapGesture(perform: onClose)
            AboutCard(onClose: onClose)
        }
    }
}

private struct RootTabView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var selection: TabSelection

    var body: some View {
        Group {
            #if targetEnvironment(macCatalyst)
            macLayout
            #else
            tabLayout
            #endif
        }
        .onAppear { syncThemeOverride() }
        .onChange(of: selection.index) { index in
            if index != 0 { model.recommendationPreloads.clear() }
            syncThemeOverride()
        }
        .tint(model.appearance.accent)
        .environment(\.colorScheme, model.isDark ? .dark : .light)
    }

    /// 推荐固定使用“沉浸暗场”，内容固定使用“内容卡片”，不随主题设置改变；其余标签用用户设置的主题。
    private func syncThemeOverride() {
        let target: AppTheme?
        switch selection.index {
        case 0: target = .immersive
        case 1: target = .cards
        default: target = nil
        }
        if model.themeOverride != target { model.themeOverride = target }
    }

    private var tabLayout: some View {
        TabView(selection: Binding(get: { selection.index }, set: { index in
            selection.tabClickTick &+= 1
            if index == 3 { selection.libraryVisit += 1 }
            selection.index = index
        })) {
            stack { HomeView() }.tabItem {
                Image(systemName: "sparkles")
                Text("推荐")
            }.tag(0)
            stack { HomeView() }.tabItem {
                Image(systemName: "square.grid.2x2")
                Text("内容")
            }.tag(1)
            stack { DiscoverView() }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .explore, selected: selection.index == 2, theme: model.theme))
                Text("发现")
            }.tag(2)
            stack { LibraryView(visit: selection.libraryVisit) }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .videoLibrary, selected: selection.index == 3, theme: model.theme))
                Text("片单")
            }.tag(3)
            stack { MyView() }.tabItem {
                Image(uiImage: AppTabIcons.image(for: .person, selected: selection.index == 4, theme: model.theme))
                Text("我的")
            }.tag(4)
        }
        .toolbarBackground(model.appearance.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        #if targetEnvironment(macCatalyst)
        // Catalyst 窗口标题「有个果」会挤占标题栏，窄窗口时把四个标签挤到右边；根页面隐藏标题文字让标签栏居中。
        .onAppear { setRootWindowTitleHidden() }
        .onChange(of: selection.index) { _ in setRootWindowTitleHidden() }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// macOS 桌面布局：左侧固定侧栏（完整山楂 Logo、四个导航按钮、左下角设置），右侧为内容区，不使用玻璃效果。
    private var macLayout: some View {
        HStack(spacing: 0) {
            MacSidebar(selection: selection)
            Rectangle()
                .fill(model.appearance.separator)
                .frame(width: 1)
                .ignoresSafeArea(edges: .top)
            ZStack {
                let homeVisible = selection.index == 0 || selection.index == 1
                macStack(index: 0) { HomeView() }.opacity(homeVisible ? 1 : 0)
                    .allowsHitTesting(homeVisible).accessibilityHidden(!homeVisible)
                macStack(index: 2) { DiscoverView() }.opacity(selection.index == 2 ? 1 : 0)
                    .allowsHitTesting(selection.index == 2).accessibilityHidden(selection.index != 2)
                macStack(index: 3) { LibraryView(visit: selection.libraryVisit) }.opacity(selection.index == 3 ? 1 : 0)
                    .allowsHitTesting(selection.index == 3).accessibilityHidden(selection.index != 3)
                macStack(index: 4) { MyView() }.opacity(selection.index == 4 ? 1 : 0)
                    .allowsHitTesting(selection.index == 4).accessibilityHidden(selection.index != 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(model.appearance.background.ignoresSafeArea())
        .onAppear {
            setRootWindowTitleHidden()
            DispatchQueue.main.async { MacSettingsWindow.observeMainWindow() }
        }
        .onChange(of: selection.index) { _ in setRootWindowTitleHidden() }
        .onChange(of: model.playback != nil) { playing in
            // 播放页 fullScreenCover 关闭后系统会恢复窗口标题，需要重新隐藏。
            if !playing { reassertTitlebar() }
        }
    }

    /// 播放页退出后系统会恢复窗口标题，高频盯住标题栏一秒，变回 visible 就立即隐藏。
    private func reassertTitlebar() {
        setRootWindowTitleHidden()
        Task { @MainActor in
            for _ in 0..<70 {
                try? await Task.sleep(nanoseconds: 16_000_000)
                setRootWindowTitleHidden()
            }
        }
    }

    private func macStack<Content: View>(index: Int, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .background(StackNavProbe(index: index).frame(width: 0, height: 0))
                .navigationDestination(for: Drama.self) { DetailView(drama: $0) }
        }
    }
    #endif

    private func stack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content().navigationDestination(for: Drama.self) { DetailView(drama: $0) } }
    }

    #if targetEnvironment(macCatalyst)
    private func setRootWindowTitleHidden() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if scene?.titlebar?.titleVisibility != .hidden { scene?.titlebar?.titleVisibility = .hidden }
    }
    #endif
}

#if targetEnvironment(macCatalyst)
/// 左侧栏：顶部折叠按钮，四个导航按钮 + 底部设置（同级别页面）；可折叠为仅显示图标。底部署名区在设置上方。纯色底，不用玻璃效果。
private struct MacSidebar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject var selection: TabSelection
    @AppStorage("macSidebar.collapsed") private var collapsed = false

    private struct Item {
        let index: Int
        let title: String
        let symbol: String?
        let kind: AppTabIconKind?
    }
    private let items: [Item] = [
        Item(index: 0, title: "推荐", symbol: "sparkles", kind: nil),
        Item(index: 1, title: "内容", symbol: "square.grid.2x2", kind: nil),
        Item(index: 2, title: "发现", symbol: nil, kind: .explore),
        Item(index: 3, title: "片单", symbol: nil, kind: .videoLibrary),
        Item(index: 4, title: "我的", symbol: nil, kind: .person),
    ]
    /// 侧栏展开宽度与导航文字字号同比例（8× 字号）。
    private static let navFontSize: CGFloat = 15
    private var expandedWidth: CGFloat { Self.navFontSize * 9 }
    private let collapsedWidth: CGFloat = 52

    var body: some View {
        let theme = model.appearance
        GeometryReader { geo in
            VStack(alignment: collapsed ? .center : .leading, spacing: 0) {
                VStack(spacing: 4) {
                    ForEach(items, id: \.index) { item in
                        Button {
                            MacStackPop.shared.popToRoot()
                            selection.tabClickTick &+= 1
                            if item.index == 3 { selection.libraryVisit += 1 }
                            selection.index = item.index
                        } label: {
                            navRow(item, theme: theme)
                        }
                        .buttonStyle(.plain)
                        .help(item.title)
                        .accessibilityLabel(item.title)
                        .accessibilityIdentifier("sidebar.tab.\(item.index)")
                    }
                }
                .padding(.horizontal, 10)
                // 侧栏本身已在安全区（标题栏下方）内，留 13pt 与右侧内容顶栏齐平。
                .padding(.top, 13)

                Spacer(minLength: 0)

            // 深浅色切换、折叠、设置，竖向排列。
            VStack(spacing: collapsed ? 2 : 6) {
                Button {
                    model.appearanceMode = model.isDark ? .light : .dark
                } label: {
                    sidebarActionGlyph(model.isDark ? "sun.max" : "moon", theme: theme)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isDark ? "浅色模式" : "深色模式")
                .accessibilityIdentifier("sidebar.appearance.toggle")

                Button {
                    collapsed.toggle()
                } label: {
                    sidebarActionGlyph("sidebar.left", theme: theme)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(collapsed ? "展开侧边栏" : "折叠侧边栏")
                .accessibilityIdentifier("sidebar.collapse")

                Button {
                    MacSettingsWindow.show(model: model, library: library)
                } label: {
                    sidebarActionGlyph("gearshape", theme: theme)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置")
                .accessibilityIdentifier("sidebar.settings")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.bottom, 14)
            }
            .frame(width: collapsed ? collapsedWidth : expandedWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                Rectangle()
                    .fill(theme.sidebar)
                    .ignoresSafeArea()
            }
        }
        .frame(width: collapsed ? collapsedWidth : expandedWidth)
    }

    @ViewBuilder
    private func navRow(_ item: Item, theme: ThemeColors) -> some View {
        let selected = selection.index == item.index
        HStack(spacing: 12) {
            Group {
                if let symbol = item.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                } else if let kind = item.kind {
                    Image(uiImage: AppTabIcons.image(for: kind, selected: selected, theme: model.theme))
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                }
            }
            .frame(width: 20, height: 20)
            if !collapsed {
                Text(item.title)
                    .font(.system(size: 15, weight: selected ? .bold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(selected ? theme.onAccent : theme.ink.opacity(0.86))
        .padding(.horizontal, collapsed ? 8 : 12)
        .frame(height: 42)
        .frame(maxWidth: collapsed ? nil : .infinity, alignment: .leading)
        .background(selected ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func sidebarActionGlyph(_ symbol: String, theme: ThemeColors) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(theme.ink.opacity(0.86))
            .frame(width: 38, height: 38)
            .contentShape(Rectangle())
    }
}

/// 记录各标签页 NavigationStack 背后的导航控制器；侧栏点击标签时把所有标签页弹回根页面。
final class MacStackPop {
    static let shared = MacStackPop()
    private final class Box { weak var nav: UINavigationController?; init(_ nav: UINavigationController?) { self.nav = nav } }
    private var navs: [Int: Box] = [:]

    func register(_ nav: UINavigationController?, index: Int) {
        guard let nav else { return }
        if navs[index]?.nav === nav { return }
        navs[index] = Box(nav)
    }

    func popToRoot() {
        for box in navs.values { box.nav?.popToRootViewController(animated: false) }
    }
}

/// 挂在每个标签页根视图上，用来拿到该页 NavigationStack 的导航控制器。
private struct StackNavProbe: UIViewControllerRepresentable {
    let index: Int
    func makeUIViewController(context: Context) -> StackProbeController {
        let controller = StackProbeController()
        controller.index = index
        return controller
    }
    func updateUIViewController(_ controller: StackProbeController, context: Context) {
        controller.index = index
        controller.registerIfNeeded()
    }
}

private final class StackProbeController: UIViewController {
    var index = 0
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); registerIfNeeded() }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); registerIfNeeded() }
    override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); registerIfNeeded() }
    func registerIfNeeded() {
        guard let navigationController else { return }
        MacStackPop.shared.register(navigationController, index: index)
    }
}
#endif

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


#if targetEnvironment(macCatalyst)
/// Catalyst 的 UITextField 在聚焦时会画系统矩形聚焦框（AppKit 的 `_focusRingType`）。
/// 这里把它的返回值固定成 NSFocusRingTypeNone，搜索框只保留自定义胶囊描边。
enum CatalystFocusRing {
    private static let install: Void = {
        let original = NSSelectorFromString("_focusRingType")
        let replacement = #selector(UITextField.hg_focusRingType)
        guard let originalMethod = class_getInstanceMethod(UITextField.self, original),
              let replacementMethod = class_getInstanceMethod(UITextField.self, replacement) else { return }
        method_exchangeImplementations(originalMethod, replacementMethod)
    }()

    static func disable() { _ = install }
}

extension UITextField {
    @objc fileprivate func hg_focusRingType() -> UInt { 1 }
}
#endif

// MARK: - 可自定义快捷键

/// 可在设置窗口「快捷键」里修改的菜单快捷键动作。
enum ShortcutAction: String, CaseIterable, Identifiable {
    case settings
    case toggleSidebar
    case previousEpisode
    case nextEpisode
    case skipBackward
    case skipForward
    case togglePlay
    case toggleFavorite
    case playCurrent
    case pinWindow
    case toggleFullScreen
    case zoomInWindow
    case zoomOutWindow
    case togglePlaybackMode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .settings: return "打开设置"
        case .toggleSidebar: return "显示 / 隐藏侧边栏"
        case .previousEpisode: return "上一集"
        case .nextEpisode: return "下一集"
        case .skipBackward: return "快退 3 秒"
        case .skipForward: return "快进 3 秒"
        case .togglePlay: return "暂停 / 播放"
        case .toggleFavorite: return "收藏本集"
        case .playCurrent: return "播放当前视频"
        case .pinWindow: return "置顶窗口"
        case .toggleFullScreen: return "全屏 / 退出全屏"
        case .zoomInWindow: return "放大窗口"
        case .zoomOutWindow: return "缩小窗口"
        case .togglePlaybackMode: return "沉浸 / 传统模式切换"
        }
    }
}

/// 一个快捷键组合：按键名（小写字符或 space/return/up/down/left/right）+ 修饰键。
struct KeyCombo: Codable, Equatable {
    var key: String
    var command = false
    var option = false
    var control = false
    var shift = false

    static let defaults: [ShortcutAction: KeyCombo] = [
        .settings: KeyCombo(key: ",", command: true),
        .toggleSidebar: KeyCombo(key: "\\", command: true),
        .previousEpisode: KeyCombo(key: "up", option: true),
        .nextEpisode: KeyCombo(key: "down", option: true),
        .skipBackward: KeyCombo(key: "left", option: true),
        .skipForward: KeyCombo(key: "right", option: true),
        .togglePlay: KeyCombo(key: "space", option: true),
        .toggleFavorite: KeyCombo(key: "d", command: true),
        .playCurrent: KeyCombo(key: "return", command: true),
        .pinWindow: KeyCombo(key: "p", command: true, shift: true),
        .toggleFullScreen: KeyCombo(key: "f", command: true, control: true),
        .zoomInWindow: KeyCombo(key: "=", command: true),
        .zoomOutWindow: KeyCombo(key: "-", command: true),
        .togglePlaybackMode: KeyCombo(key: "t", command: true, shift: true),
    ]

    var hasModifier: Bool { command || option || control || shift }

    var display: String {
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        switch key {
        case "space": text += "Space"
        case "return": text += "↩"
        case "up": text += "↑"
        case "down": text += "↓"
        case "left": text += "←"
        case "right": text += "→"
        default: text += key.uppercased()
        }
        return text
    }

    var eventModifiers: EventModifiers {
        var value: EventModifiers = []
        if command { value.insert(.command) }
        if option { value.insert(.option) }
        if control { value.insert(.control) }
        if shift { value.insert(.shift) }
        return value
    }

    var keyEquivalent: KeyEquivalent {
        switch key {
        case "space": return .space
        case "return": return .return
        case "up": return .upArrow
        case "down": return .downArrow
        case "left": return .leftArrow
        case "right": return .rightArrow
        default: return KeyEquivalent(Character(key.lowercased()))
        }
    }

    var shortcut: KeyboardShortcut { KeyboardShortcut(keyEquivalent, modifiers: eventModifiers) }

    static func from(key: UIKey) -> KeyCombo? {
        let flags = key.modifierFlags
        var name: String
        switch key.keyCode {
        case .keyboardSpacebar: name = "space"
        case .keyboardReturnOrEnter, .keypadEnter: name = "return"
        case .keyboardUpArrow: name = "up"
        case .keyboardDownArrow: name = "down"
        case .keyboardLeftArrow: name = "left"
        case .keyboardRightArrow: name = "right"
        default:
            name = key.charactersIgnoringModifiers.lowercased()
        }
        guard !name.isEmpty else { return nil }
        let combo = KeyCombo(
            key: name,
            command: flags.contains(.command),
            option: flags.contains(.alternate),
            control: flags.contains(.control),
            shift: flags.contains(.shift)
        )
        return combo.hasModifier ? combo : nil
    }
}

/// 快捷键绑定：UserDefaults 持久化，修改后菜单立即刷新。
@MainActor
final class KeyBindingStore: ObservableObject {
    static let shared = KeyBindingStore()
    @Published private(set) var combos: [ShortcutAction: KeyCombo]
    private let storageKey = "macKeyBindings.v1"

    private init() {
        var loaded = KeyCombo.defaults
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
            for (raw, combo) in decoded {
                if let action = ShortcutAction(rawValue: raw) { loaded[action] = combo }
            }
        }
        combos = loaded
    }

    func combo(for action: ShortcutAction) -> KeyCombo {
        combos[action] ?? KeyCombo.defaults[action] ?? KeyCombo(key: " ", command: true)
    }

    func set(_ combo: KeyCombo, for action: ShortcutAction) {
        combos[action] = combo
        save()
    }

    func resetAll() {
        combos = KeyCombo.defaults
        save()
    }

    private func save() {
        var raw: [String: KeyCombo] = [:]
        for (action, combo) in combos { raw[action.rawValue] = combo }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

/// 设置窗口「快捷键」页：列出每个动作的当前快捷键，点击后按键录制新组合。
struct ShortcutsSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var store = KeyBindingStore.shared
    @State private var recording: ShortcutAction?

    var body: some View {
        let theme = model.appearance
        VStack(alignment: .leading, spacing: 12) {
            SettingsCard(title: "快捷键", footer: "点击当前快捷键后按下新的组合键（需包含 ⌘、⌥、⌃ 或 ⇧ 之一），按 Esc 取消本次修改。") {
                VStack(spacing: 0) {
                    ForEach(Array(ShortcutAction.allCases.enumerated()), id: \.element) { index, action in
                        HStack(spacing: 12) {
                            Text(action.title)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.ink)
                            Spacer(minLength: 12)
                            Button {
                                recording = recording == action ? nil : action
                            } label: {
                                Text(recording == action ? "按下新快捷键…" : store.combo(for: action).display)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .frame(minWidth: 88, minHeight: 26)
                                    .background(
                                        recording == action ? theme.soft : theme.sidebar,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(theme.accent.opacity(0.45), lineWidth: 1))
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(action.title) 快捷键 \(store.combo(for: action).display)")
                            .accessibilityIdentifier("shortcut.\(action.rawValue)")
                        }
                        .frame(minHeight: 33)
                        if index < ShortcutAction.allCases.count - 1 {
                            Divider().overlay(theme.separator)
                        }
                    }
                }
            }

            Button("恢复默认快捷键") {
                store.resetAll()
                recording = nil
            }
            .buttonStyle(CompactActionButtonStyle(tint: theme.accent, foreground: theme.onAccent, cornerRadius: AppButtonRadius.regular))
            .accessibilityIdentifier("shortcut.resetAll")
        }
        .background {
            if let recording {
                ShortcutKeyCaptureView(active: true) { key in
                    handleKey(key, action: recording)
                }
                .frame(width: 1, height: 1)
                .opacity(0.01)
            }
        }
    }

    private func handleKey(_ key: UIKey, action: ShortcutAction) -> Bool {
        if key.keyCode == .keyboardEscape {
            recording = nil
            return true
        }
        if let combo = KeyCombo.from(key: key) {
            store.set(combo, for: action)
            recording = nil
        }
        return true
    }
}

/// 录制快捷键：成为第一响应者后拦截按键并回调。
private struct ShortcutKeyCaptureView: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        var onKey: ((UIKey) -> Bool)?
        override var canBecomeFirstResponder: Bool { true }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var handled = false
            for press in presses {
                if let key = press.key, onKey?(key) == true { handled = true }
            }
            if !handled { super.pressesBegan(presses, with: event) }
        }
    }

    let active: Bool
    let onKey: (UIKey) -> Bool

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onKey = onKey
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onKey = onKey
        DispatchQueue.main.async {
            if active {
                if !controller.isFirstResponder { controller.becomeFirstResponder() }
            } else if controller.isFirstResponder {
                controller.resignFirstResponder()
            }
        }
    }
}
