// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 独立设置窗口的分类：侧栏按钮即原设置页各卡片的标题。
enum SettingsWindowCategory: String, CaseIterable, Identifiable {
    case account
    case general
    case shortcuts
    case stats
    case downloads
    case storage
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .account: return "账号"
        case .general: return "通用"
        case .shortcuts: return "快捷键"
        case .stats: return "统计"
        case .downloads: return "下载"
        case .storage: return "存储"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .account: return "person.crop.circle"
        case .general: return "gearshape"
        case .shortcuts: return "keyboard"
        case .stats: return "chart.bar.xaxis"
        case .downloads: return "arrow.down.circle"
        case .storage: return "internaldrive"
        case .about: return "info.circle"
        }
    }
}

/// macOS 独立设置窗口内容：左侧分类按钮，右侧显示对应卡片的设置内容。
struct SettingsWindowView: View {
    /// 侧栏标签字号；侧栏宽度按 8× 字号与主窗口保持同比例。
    private static let sidebarFontSize: CGFloat = 14
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @State private var selection: SettingsWindowCategory = .account
    @State private var showLogin = false
    @ObservedObject private var updates = UpdateService.shared

    var body: some View {
        let theme = model.appearance
        ZStack {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(SettingsWindowCategory.allCases) { category in
                    Button {
                        selection = category
                    } label: {
                        categoryRow(category, theme: theme)
                    }
                    .buttonStyle(.plain)
                    .help(category.title)
                    .accessibilityLabel(category.title)
                    .accessibilityIdentifier("settings.window.\(category.rawValue)")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .frame(width: Self.sidebarFontSize * 9)
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                Rectangle()
                    .fill(theme.sidebar)
                    .ignoresSafeArea(edges: .top)
            }

            Rectangle()
                .fill(theme.separator)
                .frame(width: 1)
                .ignoresSafeArea(edges: .top)

            GeometryReader { pane in
                NavigationStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(selection.title)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                content
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 4)
                            .padding(.bottom, 24)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.background)
                    .navigationDestination(for: Drama.self) { DetailView(drama: $0) }
                }
                .environment(\.settingsPaneSize, CGSize(width: max(1, pane.size.width - 40), height: max(1, pane.size.height - 84)))
                .id(selection)
            }
        }
        if showLogin {
            // 遮罩吞掉点击但不关闭：只有「关闭」按钮或登录成功才收起。
            Color.black.opacity(0.35).ignoresSafeArea()
                .contentShape(Rectangle())
                .accessibilityHidden(true)
            AccountLoginCard(model: model, onClose: { showLogin = false }, scrolls: false)
                .frame(width: 480)
                .background(theme.background)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.separator, lineWidth: 1))
                .shadow(color: .black.opacity(0.30), radius: 26, y: 10)
        }
        if updates.showsDetail { UpdateDetailOverlay() }
        }
        .background(theme.background)
        .tint(theme.accent)
        .environment(\.colorScheme, model.isDark ? .dark : .light)
        .frame(minWidth: 640, minHeight: 460)
        .settingsWindowTitlebar()
        #if targetEnvironment(macCatalyst)
        .onAppear { MacSettingsTitlebar.setDark(model.isDark) }
        .onChange(of: model.isDark) { dark in MacSettingsTitlebar.setDark(dark) }
        #endif
    }

    @ViewBuilder
    private var content: some View {
        switch selection {
        case .account:
            AccountSettingsView(loginPresenter: { showLogin = true })
        case .general:
            GeneralSettingsView()
        case .shortcuts:
            ShortcutsSettingsView()
        case .stats:
            StatisticsSettingsView()
        case .downloads:
            DownloadsSettingsView()
        case .storage:
            StorageSettingsView()
        case .about:
            AboutSettingsView(includesUpdates: true)
        }
    }

    private func categoryRow(_ category: SettingsWindowCategory, theme: ThemeColors) -> some View {
        let selected = selection == category
        return HStack(spacing: 10) {
            Image(systemName: category.symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 22, height: 22)
            Text(category.title)
                .font(.system(size: Self.sidebarFontSize, weight: selected ? .bold : .medium))
                .tracking(category.title.count == 2 ? Self.sidebarFontSize : 0)
                .lineLimit(1)
                .frame(width: Self.sidebarFontSize * 3, alignment: .leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(selected ? theme.onAccent : theme.ink.opacity(0.86))
        .padding(.horizontal, 10)
        .frame(height: 38)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected ? theme.accent : Color.clear,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private extension View {
    @ViewBuilder
    func settingsWindowTitlebar() -> some View {
        #if targetEnvironment(macCatalyst)
        background(WindowSceneReader { scene in
            Task { @MainActor in MacSettingsTitlebar.install(scene: scene) }
        })
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
/// 设置窗口的红绿灯右侧显示「设置」标题，纯展示不可点击。
@MainActor
enum MacSettingsTitlebar {
    private static var installedScene: ObjectIdentifier?
    private static var host: UIHostingController<SettingsTitlebarView>?
    private static var delegate: SettingsToolbarDelegate?
    private static var isDark = false
    private static let title = "设置"

    /// 设置窗口跟随应用外观（浅色/深色/跟随系统）更新红绿灯右侧的「设置」文字颜色。
    static func setDark(_ dark: Bool) {
        isDark = dark
        host?.rootView = SettingsTitlebarView(text: title, isDark: dark)
        host?.overrideUserInterfaceStyle = dark ? .dark : .light
        syncWindowBackground(dark: dark)
    }

    /// 标题栏透明，透出与内容区一致的窗口底色；侧栏底色向上延伸到标题栏左侧，使其与侧栏同色。
    private static func syncWindowBackground(dark: Bool) {
        guard let appClass = NSClassFromString("NSApplication") else { return }
        let sharedSel = NSSelectorFromString("sharedApplication")
        typealias SharedFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        guard let meta = object_getClass(appClass),
              let sharedIMP = class_getMethodImplementation(meta, sharedSel),
              let app = unsafeBitCast(sharedIMP, to: SharedFn.self)(appClass, sharedSel),
              let windows = app.value(forKey: "windows") as? [AnyObject],
              let window = windows.first(where: { ($0.value(forKey: "title") as? String) == title }) else { return }
        let transparentSel = NSSelectorFromString("setTitlebarAppearsTransparent:")
        if window.responds(to: transparentSel),
           let imp = class_getMethodImplementation(type(of: window), transparentSel) {
            typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(imp, to: SetBool.self)(window, transparentSel, true)
        }
        let rgb: (CGFloat, CGFloat, CGFloat) = dark ? (28.0 / 255.0, 28.0 / 255.0, 30.0 / 255.0) : (255.0 / 255.0, 255.0 / 255.0, 255.0 / 255.0)
        let colorSel = NSSelectorFromString("colorWithSRGBRed:green:blue:alpha:")
        guard let colorClass = NSClassFromString("NSColor"),
              let colorIMP = class_getMethodImplementation(object_getClass(colorClass), colorSel) else { return }
        typealias MakeColor = @convention(c) (AnyClass, Selector, CGFloat, CGFloat, CGFloat, CGFloat) -> AnyObject?
        guard let color = unsafeBitCast(colorIMP, to: MakeColor.self)(colorClass, colorSel, rgb.0, rgb.1, rgb.2, 1) else { return }
        window.setValue(color, forKey: "backgroundColor")
    }

    static func install(scene: UIWindowScene) {
        if scene.title != title { scene.title = title }
        let id = ObjectIdentifier(scene)
        if installedScene == id, scene.titlebar?.toolbar?.identifier == NSToolbar.Identifier("hongguo.mac.settings") { return }
        guard let titlebar = scene.titlebar else { return }

        let controller = UIHostingController(rootView: SettingsTitlebarView(text: title, isDark: isDark))
        controller.overrideUserInterfaceStyle = isDark ? .dark : .light
        controller.view.backgroundColor = .clear
        controller.view.frame = CGRect(x: 0, y: 0, width: 48, height: 28)
        controller.view.invalidateIntrinsicContentSize()
        host = controller

        let item = NSUIViewToolbarItem(itemIdentifier: NSToolbarItem.Identifier("hongguo.settings.title"), uiView: controller.view)
        item.label = title
        item.isBordered = false
        item.isEnabled = false

        let toolbarDelegate = SettingsToolbarDelegate(item: item)
        delegate = toolbarDelegate

        let toolbar = NSToolbar(identifier: NSToolbar.Identifier("hongguo.mac.settings"))
        toolbar.delegate = toolbarDelegate
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false

        titlebar.toolbarStyle = .unifiedCompact
        titlebar.separatorStyle = .none
        titlebar.titleVisibility = .hidden
        titlebar.toolbar = toolbar
        installedScene = id
        DispatchQueue.main.async { syncWindowBackground(dark: isDark) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { syncWindowBackground(dark: isDark) }
    }
}

private struct SettingsTitlebarView: View {
    let text: String
    let isDark: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isDark ? Color.white : Color.black)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 28, alignment: .leading)
            .allowsHitTesting(false)
    }
}

private final class SettingsToolbarDelegate: NSObject, NSToolbarDelegate {
    let item: NSToolbarItem
    init(item: NSToolbarItem) { self.item = item }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        itemIdentifier == item.itemIdentifier ? item : nil
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [item.itemIdentifier] }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [item.itemIdentifier] }
}

/// 取得设置窗口所在的 UIWindowScene，用于给该窗口安装标题栏。
private struct WindowSceneReader: UIViewControllerRepresentable {
    let onScene: (UIWindowScene) -> Void

    func makeUIViewController(context: Context) -> Helper { Helper(onScene: onScene) }
    func updateUIViewController(_ controller: Helper, context: Context) {}

    final class Helper: UIViewController {
        let onScene: (UIWindowScene) -> Void
        init(onScene: @escaping (UIWindowScene) -> Void) {
            self.onScene = onScene
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if let scene = view.window?.windowScene { onScene(scene) }
        }
    }
}

/// 独立设置窗口：走 SwiftUI 的第二个 WindowGroup 场景；已打开时只前置已有窗口，不再新建。
@MainActor
enum MacSettingsWindow {
    static let sceneID = "settings"
    static let requestNotification = Notification.Name("hongguo.openSettings")
    private static var pendingOpenUntil: TimeInterval = 0
    private static var closeObserver: NSObjectProtocol?

    /// 主窗口关闭时，设置窗口一并关闭。
    static func observeMainWindow() {
        guard closeObserver == nil, let main = appWindows()?.first(where: { title(of: $0) == "有个果" }) else { return }
        closeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("NSWindowWillCloseNotification"), object: main, queue: .main
        ) { _ in closeSettingsWindows() }
    }

    private static func closeSettingsWindows() {
        // 走 UIKit 场景销毁关闭设置窗口，避免用 IMP 强转调用 AppKit 的 performClose: 触发 ObjC 异常。
        let settingsScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.title == "设置" }
        for scene in settingsScenes {
            UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
        }
    }

    private static func title(of window: AnyObject) -> String? {
        window.value(forKey: "title") as? String
    }

    private static func appWindows() -> [AnyObject]? {
        guard let appClass = NSClassFromString("NSApplication") else { return nil }
        let sharedSel = NSSelectorFromString("sharedApplication")
        typealias SharedFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        guard let sharedIMP = class_getMethodImplementation(object_getClass(appClass), sharedSel),
              let app = unsafeBitCast(sharedIMP, to: SharedFn.self)(appClass, sharedSel) else { return nil }
        return app.value(forKey: "windows") as? [AnyObject]
    }

    static func show(model: AppModel, library: LibraryStore) {
        // 设置窗口仍连接着：只把它带回前台，绝不再开新窗口。
        if let scene = existingSettingsScene() {
            if bringToFront() { return }
            UIApplication.shared.requestSceneSessionActivation(scene.session, userActivity: nil, options: nil, errorHandler: nil)
            return
        }
        if bringToFront() { return }
        // 窗口尚在创建中时忽略连点，避免同一轮触发多个窗口。
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= pendingOpenUntil else { return }
        pendingOpenUntil = now + 1.5
        NotificationCenter.default.post(name: requestNotification, object: nil)
    }

    /// 除主窗口外还连接着的窗口场景就是设置窗口。
    private static func existingSettingsScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let main = scenes.first { $0.title != "设置" }
        return scenes.first { scene in
            if let main { return scene !== main }
            return scene !== scenes.first
        }
    }

    @discardableResult
    private static func bringToFront() -> Bool {
        guard let windows = appWindows() else { return false }
        typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
        typealias FrontFn = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let visibleSel = NSSelectorFromString("isVisible")
        let frontSel = NSSelectorFromString("makeKeyAndOrderFront:")
        for window in windows where title(of: window) == "设置" {
            let windowClass: AnyClass = type(of: window)
            guard let visibleIMP = class_getMethodImplementation(windowClass, visibleSel),
                  let frontIMP = class_getMethodImplementation(windowClass, frontSel) else { continue }
            let visible = unsafeBitCast(visibleIMP, to: BoolFn.self)(window, visibleSel)
            guard visible else { continue }
            unsafeBitCast(frontIMP, to: FrontFn.self)(window, frontSel, nil)
            return true
        }
        return false
    }
}
#endif


