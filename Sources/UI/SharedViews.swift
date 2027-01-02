import SwiftUI

/// Shared skin for every player overlay panel and content embedded in it.
enum PlayerPanelSkin {
    // MARK: 画面上的 HUD 小浮层（拖动进度、手势提示等）：两种外观都保持深色玻璃。
    static func card(_ accent: Color) -> Color { accent.shaded(0.30) }
    static func control(_ accent: Color) -> Color { accent.shaded(0.42) }
    static func border(_ accent: Color) -> Color { accent.blended(with: accent.shaded(0.30), ratio: 0.55) }
    static func hairline(_ accent: Color) -> Color { accent.blended(with: accent.shaded(0.30), ratio: 0.30) }

    // MARK: 浮窗内部：随深浅色模式自适应，全部不透明实色。
    static func background(dark: Bool) -> Color { dark ? Color(hex: 0x1C1C1E) : .white }
    static func card(_ accent: Color, dark: Bool) -> Color { dark ? accent.shaded(0.30) : accent.blended(with: .white, ratio: 0.10) }
    static func control(_ accent: Color, dark: Bool) -> Color { dark ? accent.shaded(0.42) : accent.blended(with: .white, ratio: 0.16) }
    static func border(_ accent: Color, dark: Bool) -> Color { accent }
    static func hairline(_ accent: Color, dark: Bool) -> Color { accent.blended(with: background(dark: dark), ratio: dark ? 0.30 : 0.24) }
    static func ink(dark: Bool) -> Color { dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x1C1C1E) }
    static func muted(dark: Bool) -> Color { dark ? Color(hex: 0xA1A1A6) : Color(hex: 0x8E8E93) }
    /// ink 与浮窗背景的实色混色（替代 .opacity 弱化层级）。
    static func tint(dark: Bool, ratio: Double) -> Color { ink(dark: dark).blended(with: background(dark: dark), ratio: ratio) }
}

private struct EmbeddedPanelThemeKey: EnvironmentKey {
    static let defaultValue: ThemeColors? = nil
}

private struct EmbeddedDetailDepthKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    /// Set when a page is rendered inside a player overlay panel and must follow its skin.
    var embeddedPanelTheme: ThemeColors? {
        get { self[EmbeddedPanelThemeKey.self] }
        set { self[EmbeddedPanelThemeKey.self] = newValue }
    }

    /// 详情页嵌在播放页浮窗时的导航层级：0 为浮窗根页（用紧凑自绘标题），>0 为下级详情页（保留系统返回栏）。
    var embeddedDetailDepth: Int? {
        get { self[EmbeddedDetailDepthKey.self] }
        set { self[EmbeddedDetailDepthKey.self] = newValue }
    }
}

/// 按钮圆角：大圆弧方形 22pt 用于次要按钮；小圆弧方形 8pt 用于主要/组内/其他按钮。
enum AppButtonRadius {
    static let large: CGFloat = 22
    static let regular: CGFloat = 8
}

/// 主要按钮 CTA：主题色实底 + 对比字，小圆弧方形。
struct PrimaryCapsuleButtonStyle: ButtonStyle {
    let tint: Color
    var foreground: Color = .white
    var stroke: Color = .clear
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(tint.opacity(configuration.isPressed ? 0.82 : 1), in: shape)
            .overlay(shape.stroke(stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 设置页内的小型主操作按钮：小圆弧方形，宽高随文字自适应。
struct CompactActionButtonStyle: ButtonStyle {
    let tint: Color
    var foreground: Color = .white
    var cornerRadius: CGFloat = AppButtonRadius.regular
    var stroke: Color = .clear
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(tint.opacity(configuration.isPressed ? 0.82 : 1), in: shape)
            .overlay(shape.stroke(stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 次要按钮：无填充 + 实色描边 + 文字色，大圆弧方形 22pt，宽高随文字自适应。
struct CompactSecondaryButtonStyle: ButtonStyle {
    let stroke: Color
    let foreground: Color
    var cornerRadius: CGFloat = AppButtonRadius.large
    var fontWeight: Font.Weight = .semibold
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .font(.system(size: 13.5, weight: fontWeight))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(Color.clear, in: shape)
            .overlay(shape.stroke(stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 统一刷新按钮外观：纯文字、主题色、无填充描边、大圆弧方形 22pt。
struct RefreshBoxLabel: View {
    var title: String = "刷新"
    var font: Font = .system(size: 13.5, weight: .semibold)
    var minHeight: CGFloat = 36
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
        Text(title)
            .font(font)
            .foregroundStyle(theme.accent)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .background(Color.clear, in: shape)
            .overlay(shape.stroke(theme.accent, lineWidth: 1))
            .contentShape(shape)
    }
}

struct RefreshBoxButton: View {
    var title: String = "刷新"
    var font: Font = .system(size: 13.5, weight: .semibold)
    var minHeight: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefreshBoxLabel(title: title, font: font, minHeight: minHeight)
        }
        .buttonStyle(.plain)
    }
}

/// 设置行：文字居左、开关居右并贴齐容器最右。
struct LabeledSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.body)
                .foregroundStyle(model.appearance.ink)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .switchTrailingAligned()
        }
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// Mac Catalyst 的开关视觉主体比布局框右侧内缩约 7pt，向右补偿后与同行文字、按钮的右边缘对齐。
    func switchTrailingAligned() -> some View {
        offset(x: 7)
    }
}

struct PosterView: View {
    let drama: Drama
    var ratio: CGFloat = 0.7
    var body: some View {
        GeometryReader { geometry in
            AsyncImage(url: URL(string: drama.coverURL)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else {
                    ZStack {
                        LinearGradient(colors: [Color(hex: 0x8E8E93).opacity(0.55), Color(hex: 0x48484A).opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        VStack(spacing: 8) { Image(systemName: "film").font(.title); Text(drama.title).font(.caption).multilineTextAlignment(.center).lineLimit(3) }.foregroundStyle(.white.opacity(0.9)).padding(12)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .aspectRatio(ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
    }
}

private struct HomeScoresKey: EnvironmentKey {
    static let defaultValue: [String: Double] = [:]
}

extension EnvironmentValues {
    var homeScores: [String: Double] {
        get { self[HomeScoresKey.self] }
        set { self[HomeScoresKey.self] = newValue }
    }
}

struct SeriesScoreBadge: View {
    let drama: Drama
    @Environment(\.homeScores) private var scores

    var body: some View {
        if let score = drama.score ?? scores[drama.id], score > 0, score <= 10 {
            let value = score.formatted(.number.precision(.fractionLength(0...1)))
            HStack(spacing: 3) {
                Image(systemName: "star.fill").font(.system(size: 9))
                Text(value).font(.system(size: 11, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.black.opacity(0.76), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("评分 \(value) 分")
            .accessibilityIdentifier("drama.score.\(drama.id)")
            .allowsHitTesting(false)
        }
    }
}

struct DramaPoster: View {
    let drama: Drama
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PosterView(drama: drama)
                .overlay(alignment: .topTrailing) { SeriesScoreBadge(drama: drama).padding(6) }
                .overlay(alignment: .bottomTrailing) {
                    if drama.episodeCount > 0 { Text("全 \(drama.episodeCount) 集").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 4).background(.black.opacity(0.62), in: Capsule()).padding(7) }
                }
            Text(drama.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(model.appearance.ink).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Library lists use the 剧场 grid: three posters across on a phone, more on wider screens such as
/// the unfolded iPhone Duo, so posters keep a phone-like size instead of stretching.
let threePosterColumns = [GridItem(.adaptive(minimum: 100, maximum: 150), spacing: 12, alignment: .top)]

struct SearchEntry: View {
    var title = "搜索剧名，发现好故事"
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var submitted: String?
    @FocusState private var focused: Bool
    private var canSubmit: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.body.weight(.medium)).foregroundStyle(model.appearance.muted)
            TextField("", text: $query, prompt: Text(title).foregroundStyle(model.appearance.muted), axis: .vertical)
                .lineLimit(1)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .foregroundStyle(model.appearance.ink)
                .tint(model.appearance.accent)
                .submitLabel(.search)
                .focused($focused)
                .focusEffectDisabled()
                .onSubmit(submit)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(model.appearance.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索词")
            }
            Button(action: submit) {
                Text("搜索").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(model.appearance.accent)
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .accessibilityLabel("搜索短剧")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(model.appearance.dark ? model.appearance.fill : Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(EditorialPalette.cardBorder(dark: model.appearance.dark), lineWidth: 1)
        )
        .navigationDestination(forItem: $submitted) { SearchView(initialQuery: $0) }
    }
    private func submit() {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        focused = false
        submitted = value
    }
}

struct FailureView: View {
    let message: String
    let retry: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.embeddedPanelTheme) private var embeddedTheme
    private var theme: ThemeColors { embeddedTheme ?? model.appearance }
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 27)).foregroundStyle(theme.muted)
            Text(message).font(.subheadline).foregroundStyle(theme.muted).multilineTextAlignment(.center).textSelection(.enabled)
            Button("重新加载", action: retry).buttonStyle(PrimaryCapsuleButtonStyle(tint: theme.accent, foreground: theme.onAccent))
        }.frame(maxWidth: .infinity).padding(24).background(theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.embeddedPanelTheme) private var embeddedTheme
    private var theme: ThemeColors { embeddedTheme ?? model.appearance }
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 38, weight: .light)).foregroundStyle(theme.accent.opacity(0.7))
            Text(title).font(.headline).foregroundStyle(theme.ink)
            Text(message).font(.subheadline).foregroundStyle(theme.muted).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 46).padding(.horizontal, 20)
    }
}

struct LoadMoreView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var loader: CatalogLoader
    /// Retries a failed page; the list requests the others itself while scrolling (`CatalogLoader.itemAppeared`).
    let action: () -> Void
    var body: some View {
        Group {
            if loader.isLoading { ProgressView(loader.error ?? "正在寻找好故事…").frame(maxWidth: .infinity).padding(20) }
            else if let error = loader.error { FailureView(message: error, retry: action) }
            else if loader.hasMore { ProgressView().frame(maxWidth: .infinity).padding(20) }
            else if !loader.dramas.isEmpty { Text("已经看到最后一部了").font(.caption).foregroundStyle(model.appearance.muted).frame(maxWidth: .infinity).padding(20) }
        }
    }
}

/// 长按临时加速的屏幕提示，沉浸信息流与全屏播放器共用；按住期间显示，松手淡出。
struct HoldSpeedBadge: View {
    var speed: Float = 2
    var body: some View {
        let label = PlaybackSpeed.label(speed)
        Label("\(label) 临时加速中", systemImage: "forward.fill").font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 13).padding(.vertical, 8).background(.black.opacity(0.5), in: Capsule())
            .accessibilityElement(children: .combine).accessibilityLabel("\(label) 临时加速播放中")
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil
    @EnvironmentObject private var model: AppModel
    @Environment(\.embeddedPanelTheme) private var embeddedTheme
    private var theme: ThemeColors { embeddedTheme ?? model.appearance }
    var body: some View {
        HStack(alignment: .firstTextBaseline) { Text(title).font(.title3.bold()).foregroundStyle(theme.ink); if let subtitle { Text(subtitle).font(.caption).foregroundStyle(theme.muted) }; Spacer() }
    }
}

/// Compact in-content title row for tab roots, which hide the system navigation bar (its large title left a tall empty band).
struct TabHeader<Trailing: View>: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) { Text(title).font(.largeTitle.bold()).foregroundStyle(model.appearance.ink).accessibilityAddTraits(.isHeader); Spacer(minLength: 0); trailing }
    }
}
extension TabHeader where Trailing == EmptyView { init(title: String) { self.init(title: title) { EmptyView() } } }


extension View {
    @ViewBuilder
    func navigationDestination<Item: Hashable, Destination: View>(
        forItem item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        if #available(iOS 17.0, *) {
            navigationDestination(item: item, destination: destination)
        } else {
            navigationDestination(isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            )) {
                if let value = item.wrappedValue { destination(value) }
            }
        }
    }

    func appBackground(_ theme: ThemeColors) -> some View { self.background(theme.background.ignoresSafeArea()).toolbarBackground(theme.background, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar) }
    /// 二级页与一级页一样保留底部标签栏（TabView 默认结构，不隐藏 tabBar）。
    func secondaryPage() -> some View { self }
    /// Tab roots draw their own header; a zero-height inset keeps scrolled content from showing under the status bar.
    func tabRoot(_ theme: ThemeColors) -> some View {
        self.toolbar(.hidden, for: .navigationBar).safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(theme.background) }
    }
}

/// Wrapping horizontal chip layout used by danmaku blocklist and search history.
struct WrapFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                maxLineWidth = max(maxLineWidth, x - spacing)
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        maxLineWidth = max(maxLineWidth, max(0, x - spacing))
        return CGSize(width: proposal.width ?? maxLineWidth, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
