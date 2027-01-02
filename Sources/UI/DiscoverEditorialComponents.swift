// SPDX-License-Identifier: GPL-3.0-only
// Ported from hongguo-android 0.9.2, DiscoverEditorialComponents.kt & TabMotion.kt —
// unified Scheme-A cinema editorial primitives shared by Discover, Search, Rank, and New Drama Calendar.
import SwiftUI

/// Warm cinema hero gradient tokens tuned for light and dark appearance modes.
enum EditorialPalette {
    /// 英雄区标题色：浅色模式英雄区是主题色到白的渐变，改用深色字。
    static func heroInk(_ theme: ThemeColors) -> Color {
        theme.dark ? .white : theme.ink
    }

    /// 英雄区副标题色。
    static func heroSubtleInk(_ theme: ThemeColors) -> Color {
        theme.dark ? Color.white.opacity(0.78) : theme.muted
    }

    static func cardBorder(dark: Bool) -> Color {
        dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    static func accentBorder(_ theme: ThemeColors) -> Color {
        theme.accent.opacity(theme.dark ? 0.42 : 0.34)
    }

    /// 榜单名次数字：前 3 名用主题色，其余用次要文字色，避免金银铜额外色相。
    static func rankMedalColor(_ rank: Int, theme: ThemeColors) -> Color {
        rank <= 3 ? theme.accent : theme.muted
    }
}

/// Spring sliding-pill segmented tab bar (mirrors Android TabMotion.kt `slidingPill`).
/// 规则：普通分段用胶囊 + 强调色实心选中；`.rounded` 用圆角矩形轨道与选项；`.settings` 为描边选中样式。
struct EditorialSlidingPillBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var style: PillStyle = .surface
    var equalWidth: Bool = false
    /// 未选中态改次要按钮描边样式（播放页浮窗内用）。
    var idleStroke: Bool = false

    enum PillStyle {
        case surface
        case hero
        /// 头像区/英雄区上的圆角矩形分段（比胶囊更方）。
        case rounded
        /// 标签样式：胶囊标签，选中强调色实心，未选中填充底 + 细分隔线，无外层轨道。
        case tag
        /// 设置页/侧栏内使用的中性轨道。
        case sidebar
        /// 设置页选项：与倍速浮窗预览按钮一致的描边选中样式。
        case settings
        /// 组内规则：选中次要按钮（淡底 + 主题色字），未选中主要按钮（无填充 + 浅描边）。
        case primary
    }

    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        let itemShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        HStack(spacing: 8) {
            ForEach(items, id: \.self) { item in
                let active = item == selection
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        selection = item
                    }
                } label: {
                    Text(title(item))
                        .font(.subheadline.weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.onAccent : theme.accent)
                        .lineLimit(1)
                        .frame(maxWidth: equalWidth ? .infinity : nil)
                        .padding(.horizontal, equalWidth ? 8 : 13)
                        .padding(.vertical, 9)
                        .background(active ? theme.accent : (idleStroke ? Color.clear : theme.soft), in: itemShape)
                        .overlay(itemShape.stroke(idleStroke && !active ? theme.accent : Color.clear, lineWidth: 1))
                        .contentShape(itemShape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}

/// Visual quick-entry card used on the Discover page for 上新日历 & 热门榜单.
struct DiscoverQuickEntryCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(model.appearance.dark ? 0.20 : 0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(model.appearance.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(model.appearance.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.appearance.muted.opacity(0.75))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            LinearGradient(
                colors: [
                    tint.opacity(model.appearance.dark ? 0.12 : 0.07),
                    model.appearance.surface,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(EditorialPalette.cardBorder(dark: model.appearance.dark), lineWidth: 1)
        )
    }
}

/// Compact rounded capsule chip used for inline Discover tags and actor sub-boards.
/// 筛选标签用胶囊，选中项以强调色实心填充。
struct EditorialTagChip: View {
    let title: String
    let selected: Bool
    var leadingSymbol: String? = nil
    var badgeCount: Int = 0
    /// 紧凑模式：供内容页筛选栏一行 6 个小按钮使用。
    var compact: Bool = false
    let action: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 5) {
                if let leadingSymbol {
                    Image(systemName: leadingSymbol)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: compact ? 12 : 13, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(compact ? 0.8 : 1)
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10.5, weight: .bold))
                }
            }
            .foregroundStyle(selected ? model.appearance.onAccent : model.appearance.accent)
            .padding(.horizontal, compact ? 10 : 13)
            .frame(minHeight: compact ? 28 : 34)
            .background(selected ? model.appearance.accent : model.appearance.soft, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Editorial 7:10 poster tile with soft bottom scrim, optional badge, episode caption, and crisp 2-line title.
struct EditorialPosterTile: View {
    let drama: Drama
    var badge: String? = nil
    var badgeColor: Color? = nil
    var caption: String? = nil
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let bottomText = caption ?? (drama.episodeCount > 0 ? "全 \(drama.episodeCount) 集" : nil)
        VStack(alignment: .leading, spacing: 7) {
            PosterView(drama: drama)
                .overlay(alignment: .bottom) {
                    if bottomText != nil {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.72)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                        .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(badgeColor ?? model.appearance.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let bottomText, !bottomText.isEmpty {
                        Text(bottomText)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.bottom, 6)
                    }
                }

            Text(drama.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(model.appearance.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 子页面头部背景：与右侧内容区共用同一背景色，深浅色模式一致。
struct EditorialHeroBackground: View {
    let theme: ThemeColors

    var body: some View {
        theme.background.ignoresSafeArea(edges: .top)
    }
}

struct EditorialHeroIcon: View {
    let symbol: String
    let size: CGFloat
    /// 放在无底色的页面上时改用主题墨色与浅底，避免浅色模式下白图标不可见。
    var onPlainBackground: Bool = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let theme = model.appearance
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(onPlainBackground ? theme.ink : EditorialPalette.heroInk(theme))
            .frame(width: 36, height: 36)
    }
}

/// Shared navigation and tab header for Rank and New Drama Calendar.
struct EditorialHeroHeader<Center: View, Trailing: View, Bottom: View>: View {
    let onBack: () -> Void
    var showsBack: Bool = true
    var showsBackground: Bool = true
    var horizontalPadding: CGFloat = 16
    private let center: () -> Center
    private let trailing: () -> Trailing
    private let bottom: () -> Bottom
    @EnvironmentObject private var model: AppModel

    init(
        onBack: @escaping () -> Void,
        showsBack: Bool = true,
        showsBackground: Bool = true,
        horizontalPadding: CGFloat = 16,
        @ViewBuilder center: @escaping () -> Center,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder bottom: @escaping () -> Bottom
    ) {
        self.onBack = onBack
        self.showsBack = showsBack
        self.showsBackground = showsBackground
        self.horizontalPadding = horizontalPadding
        self.center = center
        self.trailing = trailing
        self.bottom = bottom
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                HStack {
                    if showsBack {
                        Button(action: onBack) {
                            EditorialHeroIcon(symbol: "chevron.left", size: 16)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回")
                    }

                    Spacer()

                    trailing()
                }

                center()
                    .padding(.horizontal, showsBack ? 46 : 0)
            }
            .padding(.horizontal, horizontalPadding)

            bottom()
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background {
            if showsBackground { EditorialHeroBackground(theme: model.appearance) }
        }
    }
}

extension EditorialHeroHeader where Trailing == EmptyView {
    init(
        onBack: @escaping () -> Void,
        @ViewBuilder center: @escaping () -> Center,
        @ViewBuilder bottom: @escaping () -> Bottom
    ) {
        self.init(onBack: onBack, center: center, trailing: { EmptyView() }, bottom: bottom)
    }
}

/// Horizontal poster strip with big italic rank numerals (1/2/3 metallic colors), shared by Home Cards & Search Trending.
struct EditorialRankPosterStrip: View {
    let dramas: [Drama]
    var cardWidth: CGFloat = 102
    var showEpisodeBadge: Bool = true
    var identifierPrefix: String = "rank.strip"
    var homeViewport: CGRect?
    var onVisibility: ((String, CGPoint?) -> Void)?
    @EnvironmentObject private var model: AppModel

    private func numeralColor(at index: Int) -> Color {
        // 排行数字压在封面暗色渐层上，统一白色避免引入额外色相。
        index < 3 ? Color.white.opacity(0.95) : Color.white.opacity(0.72)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(dramas.enumerated()), id: \.element.id) { index, drama in
                    NavigationLink { DetailView(drama: drama) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PosterView(drama: drama)
                                .frame(width: cardWidth)
                                .overlay(alignment: .bottom) {
                                    LinearGradient(
                                        colors: [.clear, .black.opacity(0.78)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .frame(height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 13))
                                    .allowsHitTesting(false)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if showEpisodeBadge && drama.episodeCount > 0 {
                                        Text("\(drama.episodeCount)集")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5.5)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .padding(6)
                                    }
                                }
                                .overlay(alignment: .bottomTrailing) { SeriesScoreBadge(drama: drama).padding(6) }
                                .overlay(alignment: .bottomLeading) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 28, weight: .black).italic())
                                        .foregroundStyle(numeralColor(at: index))
                                        .shadow(color: .black.opacity(0.65), radius: 5, y: 2)
                                        .padding(.leading, 7)
                                        .padding(.bottom, 2)
                                }

                            Text(drama.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(model.appearance.ink)
                                .lineLimit(1)
                        }
                        .frame(width: cardWidth, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(identifierPrefix).\(drama.id)")
                    .homeCardVisibility(drama.id, viewport: homeViewport, update: onVisibility)
                }
            }
        }
    }
}
