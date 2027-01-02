// SPDX-License-Identifier: GPL-3.0-only
// Ported from hongguo-android 0.9.2, DanmakuPanels.kt — the danmaku entry buttons in the
// player's bottom bar and the upgraded two-tab settings sheet (style + blocklist).
import SwiftUI

/// 弹幕开关图标按钮；与播放控制层其他按钮保持同一尺寸，间距由外层自适应布局分配。
struct DanmakuToggleButton: View {
    @EnvironmentObject private var model: AppModel
    let enabled: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            DanmakuGlyph(enabled: enabled, tint: enabled ? model.appearance.accent : PlayerPanelSkin.muted(dark: model.isDark))
                .frame(width: 17, height: 28)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(enabled ? "关闭弹幕" : "开启弹幕")
        .accessibilityIdentifier("player.danmaku")
    }
}

private enum DanmakuPanelTab: Hashable {
    case style
    case blocklist
}

private let coverageVisualFractions: [CGFloat] = [0.22, 0.34, 0.46, 0.60, 1.0]

/// 弹幕设置在窄屏和横屏时也可以滚动访问。
struct DanmakuSettingsPanel: View {
    @ObservedObject var model: AppModel
    var scrolls = true
    @State private var activeTab: DanmakuPanelTab = .style
    @State private var blockInput = ""
    @State private var contentWidth: CGFloat = 340
    private var settings: DanmakuSettings { model.danmaku }

    var body: some View {
        Group {
            if scrolls {
                if #available(iOS 16.4, *) {
                    ScrollView { options }.scrollBounceBehavior(.basedOnSize)
                } else {
                    ScrollView { options }
                }
            } else {
                options
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 两个开关单独子卡片，行距缩到约 0.3 倍（12 → 4）
            VStack(spacing: 4) {
                HStack(spacing: 12) {
                    Text("弹幕开关")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                    Spacer(minLength: 8)
                    Toggle("弹幕开关", isOn: Binding(get: { settings.enabled }, set: { model.setDanmaku(settings.copy(enabled: $0)) }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(model.appearance.accent)
                        .fixedSize()
                        .switchTrailingAligned()
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: 12) {
                    Text("合并相同弹幕")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                    Spacer(minLength: 8)
                    Toggle("合并相同弹幕", isOn: $model.danmaku.mergeDuplicates)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .fixedSize()
                        .switchTrailingAligned()
                        .tint(model.appearance.accent)
                        .accessibilityHint("3 秒内相同的弹幕只显示一次，并标注条数")
                        .accessibilityIdentifier("player.danmakuMerge")
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(PlayerPanelSkin.hairline(model.appearance.accent, dark: model.isDark), lineWidth: 1))
            headerBar
            Group {
                switch activeTab {
                case .style:
                    styleTab
                case .blocklist:
                    blocklistTab
                }
            }
            .animation(.easeInOut(duration: 0.16), value: activeTab)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { contentWidth = max(220, proxy.size.width - 36) }
                    .onChange(of: proxy.size.width) { width in
                        contentWidth = max(220, width - 36)
                    }
            }
        )
        .accessibilityIdentifier("player.danmakuPanel")
    }

    private var headerBar: some View {
        let blockLabel = settings.blockedWords.isEmpty ? "屏蔽词" : "屏蔽词 \(settings.blockedWords.count)"
        return HStack(spacing: 8) {
            HStack(spacing: 10) {
                headerTabButton(title: "显示样式", tab: .style, identifier: "player.danmakuTabStyle")
                headerTabButton(title: blockLabel, tab: .blocklist, identifier: "player.danmakuTabBlock")
            }

            Spacer(minLength: 4)

            Button {
                // 只重置显示参数，开关状态和屏蔽词列表保持用户当前的选择。
                model.setDanmaku(DanmakuSettings(enabled: settings.enabled, mergeDuplicates: settings.mergeDuplicates,
                                                blockedWords: settings.blockedWords))
            } label: {
                let resetShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                Text("重置")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(model.appearance.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color.clear, in: resetShape)
                    .overlay(resetShape.stroke(model.appearance.accent, lineWidth: 1))
                    .contentShape(resetShape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("恢复弹幕默认设置")
            .accessibilityIdentifier("player.danmakuReset")
        }
    }

    private func headerTabButton(title: String, tab: DanmakuPanelTab, identifier: String) -> some View {
        let active = activeTab == tab
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                activeTab = tab
            }
        } label: {
            let tabShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
            Text(title)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? model.appearance.onAccent : model.appearance.accent)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? model.appearance.accent : Color.clear, in: tabShape)
                .overlay(tabShape.stroke(active ? Color.clear : model.appearance.accent, lineWidth: 1))
                .contentShape(tabShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private var styleTab: some View {
        let enabled = settings.enabled
        return VStack(alignment: .leading, spacing: 12) {
            DanmakuCoveragePicker(selected: settings.coverage, enabled: enabled) {
                model.setDanmaku(settings.copy(coverage: $0))
            }

            VStack(spacing: 6) {
                DanmakuSliderRow(label: "字体大小", labels: DanmakuPrefs.fontLabels, selected: settings.font, enabled: enabled) {
                    model.setDanmaku(settings.copy(font: $0))
                }
                Divider().overlay(PlayerPanelSkin.hairline(model.appearance.accent, dark: model.isDark))
                DanmakuSliderRow(
                    label: "不透明度",
                    labels: DanmakuPrefs.opacityLabels,
                    selected: DanmakuPrefs.opacityIndex(settings.opacity),
                    enabled: enabled
                ) {
                    model.setDanmaku(settings.copy(opacity: DanmakuPrefs.opacitySteps[$0]))
                }
                Divider().overlay(PlayerPanelSkin.hairline(model.appearance.accent, dark: model.isDark))
                DanmakuSliderRow(label: "移动速度", labels: DanmakuPrefs.speedLabels, selected: settings.speed, enabled: enabled) {
                    model.setDanmaku(settings.copy(speed: $0))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)

            if contentWidth >= 306 {
                let spacing: CGFloat = 10
                let available = max(296, contentWidth - spacing)
                HStack(alignment: .top, spacing: spacing) {
                    DanmakuInlineSegment(
                        label: "文字效果",
                        labels: DanmakuPrefs.effectLabels,
                        selected: settings.effect,
                        enabled: enabled,
                        previewEffect: true
                    ) {
                        model.setDanmaku(settings.copy(effect: $0))
                    }
                    .frame(width: available * 1.45 / 2.45)

                    DanmakuInlineSegment(
                        label: "弹幕密度",
                        labels: DanmakuPrefs.densityLabels,
                        selected: settings.density,
                        enabled: enabled,
                        previewEffect: false
                    ) {
                        model.setDanmaku(settings.copy(density: $0))
                    }
                    .frame(width: available * 1.0 / 2.45)
                }
            } else {
                VStack(spacing: 8) {
                    DanmakuInlineSegment(
                        label: "文字效果",
                        labels: DanmakuPrefs.effectLabels,
                        selected: settings.effect,
                        enabled: enabled,
                        previewEffect: true
                    ) {
                        model.setDanmaku(settings.copy(effect: $0))
                    }
                    DanmakuInlineSegment(
                        label: "弹幕密度",
                        labels: DanmakuPrefs.densityLabels,
                        selected: settings.density,
                        enabled: enabled,
                        previewEffect: false
                    ) {
                        model.setDanmaku(settings.copy(density: $0))
                    }
                }
            }
        }
        .opacity(enabled ? 1 : 0.52)
    }

    private var blocklistTab: some View {
        let words = settings.blockedWords
        let canAdd = !blockInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && words.count < DanmakuPrefs.maxBlockedWords
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("输入关键词（逗号分隔可批量添加）", text: $blockInput)
                    .font(.system(size: 13))
                    .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                    .tint(model.appearance.accent)
                    .submitLabel(.done)
                    .onSubmit(addBlockedWords)
                    .onChange(of: blockInput) { value in
                        if value.count > 120 { blockInput = String(value.prefix(120)) }
                    }
                    .accessibilityIdentifier("player.danmakuBlockInput")

                Button(action: addBlockedWords) {
                    Text("添加")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(canAdd ? model.appearance.onAccent : PlayerPanelSkin.muted(dark: model.isDark))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(canAdd ? model.appearance.accent : model.appearance.soft,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canAdd)
                .accessibilityLabel("添加屏蔽词")
                .accessibilityIdentifier("player.danmakuBlockAdd")
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 4)

            HStack {
                HStack(spacing: 6) {
                    Text("已添加屏蔽词")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: settings.enabled ? 0.76 : 0.46))
                    Text("\(words.count)/\(DanmakuPrefs.maxBlockedWords)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.62))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(PlayerPanelSkin.control(model.appearance.accent, dark: model.isDark), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Spacer()
                if !words.isEmpty {
                    Button("清空") {
                        model.setDanmaku(settings.copy(blockedWords: []))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.appearance.accent)
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空弹幕屏蔽词")
                    .accessibilityIdentifier("player.danmakuBlockClear")
                }
            }

            if words.isEmpty {
                Text("包含屏蔽词的弹幕会自动隐藏，不区分大小写，最多支持 \(DanmakuPrefs.maxBlockedWords) 条。")
                    .font(.system(size: 12))
                    .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 18)
            } else {
                WrapFlowLayout(spacing: 7) {
                    ForEach(words, id: \.self) { word in
                        Button {
                            model.setDanmaku(settings.copy(blockedWords: words.filter { $0 != word }))
                        } label: {
                            HStack(spacing: 5) {
                                Text(word)
                                    .font(.system(size: 12))
                                    .foregroundStyle(model.appearance.accent)
                                    .lineLimit(1)
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(model.appearance.accent)
                            }
                            .padding(.leading, 11)
                            .padding(.trailing, 8)
                            .padding(.vertical, 5)
                            .background(Color.clear, in: RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                                .stroke(model.appearance.accent, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除屏蔽词 \(word)")
                    }
                }
                .accessibilityIdentifier("player.danmakuBlockList")
            }
        }
    }

    private func addBlockedWords() {
        let parsed = DanmakuPrefs.parseBlockedInput(blockInput)
        guard !parsed.isEmpty else { return }
        model.setDanmaku(settings.copy(blockedWords: DanmakuPrefs.normalizeBlockedWords(settings.blockedWords + parsed)))
        blockInput = ""
    }
}

/// 5 格可视化迷你屏占比选择器。
private struct DanmakuCoveragePicker: View {
    @EnvironmentObject private var model: AppModel
    let selected: Int
    let enabled: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        let labels = DanmakuPrefs.coverageLabels
        let safeSelected = min(max(selected, 0), labels.count - 1)
        let valueText = labels[safeSelected] == "全屏" ? "全屏" : "\(labels[safeSelected]) 屏"

        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("屏幕占比")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.78))
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(enabled ? model.appearance.accent : PlayerPanelSkin.muted(dark: model.isDark))
            }

            HStack(spacing: 7) {
                ForEach(labels.indices, id: \.self) { index in
                    let active = index == safeSelected
                    let fillFraction = index < coverageVisualFractions.count ? coverageVisualFractions[index] : 0.34
                    Button { onSelect(index) } label: {
                        VStack(spacing: 4) {
                            Canvas { context, size in
                                let outer = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3)
                                context.fill(outer, with: .color(PlayerPanelSkin.tint(dark: model.isDark, ratio: active ? 0.12 : 0.06)))

                                let bandHeight = max(3.5, size.height * fillFraction)
                                let band = Path(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: bandHeight), cornerRadius: 2.5)
                                if active {
                                    context.fill(band, with: .linearGradient(
                                        Gradient(colors: [model.appearance.accent, model.appearance.accent]),
                                        startPoint: CGPoint(x: 0, y: 0),
                                        endPoint: CGPoint(x: size.width, y: 0)
                                    ))
                                } else {
                                    context.fill(band, with: .color(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.28)))
                                }

                                let lineColor = PlayerPanelSkin.tint(dark: model.isDark, ratio: active ? 0.85 : 0.42)
                                let y1 = max(2, bandHeight * 0.45)
                                var line1 = Path()
                                line1.move(to: CGPoint(x: 3, y: y1))
                                line1.addLine(to: CGPoint(x: size.width * 0.56, y: y1))
                                context.stroke(line1, with: .color(lineColor), lineWidth: 1.2)

                                if fillFraction >= 0.42 {
                                    let y2 = bandHeight * 0.78
                                    var line2 = Path()
                                    line2.move(to: CGPoint(x: size.width * 0.32, y: y2))
                                    line2.addLine(to: CGPoint(x: size.width - 3, y: y2))
                                    context.stroke(line2, with: .color(lineColor), lineWidth: 1.2)
                                }

                                context.stroke(
                                    outer,
                                    with: .color(active ? model.appearance.accent : PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.22)),
                                    lineWidth: 0.8
                                )
                            }
                            .frame(width: 28, height: 17)

                            Text(labels[index])
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? model.appearance.onAccent : model.appearance.accent)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(active ? model.appearance.accent : Color.clear,
                                    in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                            .stroke(active ? Color.clear : model.appearance.accent, lineWidth: 1))
                        .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .accessibilityLabel("屏幕占比 \(labels[index])")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }
}

/// 紧凑步进滑块：支持平滑拖动与点按直达档位。
private struct DanmakuSliderRow: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    let labels: [String]
    let selected: Int
    let enabled: Bool
    let onSelect: (Int) -> Void

    @State private var isDragging = false
    @State private var dragFraction: CGFloat = 0

    var body: some View {
        let count = max(2, labels.count)
        let lastIndex = count - 1
        let safeSelected = min(max(selected, 0), lastIndex)
        let fraction = isDragging ? dragFraction : CGFloat(safeSelected) / CGFloat(lastIndex)

        VStack(spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.76))
                Spacer()
                Text(labels[safeSelected])
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(enabled ? model.appearance.accent : PlayerPanelSkin.muted(dark: model.isDark))
            }

            GeometryReader { proxy in
                let thumbRadius: CGFloat = 7
                let usableWidth = max(1, proxy.size.width - thumbRadius * 2)
                let activeX = thumbRadius + usableWidth * min(max(fraction, 0), 1)
                let centerY = proxy.size.height / 2

                ZStack {
                    Capsule()
                        .fill(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.14))
                        .frame(height: 4)
                        .padding(.horizontal, thumbRadius)

                    HStack(spacing: 0) {
                        Capsule()
                            .fill(LinearGradient(colors: [model.appearance.accent, model.appearance.accent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, usableWidth * min(max(fraction, 0), 1)), height: 4)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, thumbRadius)

                    ForEach(0..<count, id: \.self) { index in
                        let stepFraction = CGFloat(index) / CGFloat(lastIndex)
                        let stepX = thumbRadius + usableWidth * stepFraction
                        Circle()
                            .fill(index <= safeSelected ? PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.9) : PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.28))
                            .frame(width: 4, height: 4)
                            .position(x: stepX, y: centerY)
                    }

                    ZStack {
                        Circle()
                            .fill(PlayerPanelSkin.ink(dark: model.isDark))
                            .frame(width: thumbRadius * 2, height: thumbRadius * 2)
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        Circle()
                            .fill(model.appearance.accent)
                            .frame(width: 5, height: 5)
                    }
                    .position(x: activeX, y: centerY)
                    .animation(isDragging ? nil : .spring(response: 0.24, dampingFraction: 0.82), value: safeSelected)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard enabled else { return }
                            isDragging = true
                            let raw = (value.location.x - thumbRadius) / usableWidth
                            let clamped = min(max(raw, 0), 1)
                            dragFraction = clamped
                            let snapped = Int((clamped * CGFloat(lastIndex)).rounded())
                            if snapped != safeSelected {
                                onSelect(snapped)
                            }
                        }
                        .onEnded { value in
                            guard enabled else { return }
                            let raw = (value.location.x - thumbRadius) / usableWidth
                            let clamped = min(max(raw, 0), 1)
                            let snapped = Int((clamped * CGFloat(lastIndex)).rounded())
                            isDragging = false
                            if snapped != safeSelected {
                                onSelect(snapped)
                            }
                        }
                )
            }
            .frame(height: 26)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(labels[safeSelected])
            .accessibilityAdjustableAction { direction in
                guard enabled else { return }
                switch direction {
                case .increment:
                    if safeSelected < lastIndex { onSelect(safeSelected + 1) }
                case .decrement:
                    if safeSelected > 0 { onSelect(safeSelected - 1) }
                @unknown default:
                    break
                }
            }
        }
    }
}

/// 底部行内分段胶囊（文字效果带实时预览，弹幕密度紧跟右侧或窄屏折行）。
private struct DanmakuInlineSegment: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    let labels: [String]
    let selected: Int
    let enabled: Bool
    let previewEffect: Bool
    let onSelect: (Int) -> Void


    var body: some View {
        let safeSelected = min(max(selected, 0), labels.count - 1)
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.72))
                .lineLimit(1)

            HStack(spacing: 6) {
                ForEach(labels.indices, id: \.self) { index in
                    let active = index == safeSelected
                    let segShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            onSelect(index)
                        }
                    } label: {
                        effectLabel(labels[index], index: index, active: active)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(active ? model.appearance.accent : Color.clear, in: segShape)
                            .overlay(segShape.stroke(active ? Color.clear : model.appearance.accent, lineWidth: 1))
                            .contentShape(segShape)
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .accessibilityLabel("\(label) \(labels[index])")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    private func effectLabel(_ text: String, index: Int, active: Bool) -> some View {
        let base = Text(text)
            .font(.system(size: 12, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? model.appearance.onAccent : model.appearance.accent)
            .lineLimit(1)
        if previewEffect && index == DanmakuPrefs.effectStroke {
            base.shadow(color: .black.opacity(0.95), radius: 1.2, x: 0, y: 0)
        } else if previewEffect && index == DanmakuPrefs.effectShadow {
            base.shadow(color: .black.opacity(0.85), radius: 2.2, x: 1.2, y: 1.5)
        } else {
            base
        }
    }
}

private extension DanmakuSettings {
    func copy(enabled: Bool? = nil, coverage: Int? = nil, font: Int? = nil, opacity: Int? = nil, effect: Int? = nil, speed: Int? = nil, density: Int? = nil, blockedWords: [String]? = nil) -> DanmakuSettings {
        DanmakuSettings(enabled: enabled ?? self.enabled, mergeDuplicates: mergeDuplicates,
                        coverage: coverage ?? self.coverage, font: font ?? self.font,
                        opacity: opacity ?? self.opacity, effect: effect ?? self.effect, speed: speed ?? self.speed,
                        density: density ?? self.density, blockedWords: blockedWords ?? self.blockedWords)
    }
}

/// 弹幕开关的「弹」字形图标，与 Android 的 DanmakuGlyph 同一形状语义。
struct DanmakuGlyph: View {
    let enabled: Bool
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.2).strokeBorder(tint, lineWidth: enabled ? 1.3 : 0.9)
                .background(RoundedRectangle(cornerRadius: 3.2).fill(enabled ? tint.opacity(0.16) : .clear))
                .frame(width: 14, height: 12.6)
            Text("弹").font(.system(size: 7.7, weight: .bold)).foregroundStyle(tint)
            if enabled {
                Image(systemName: "checkmark").font(.system(size: 4.2, weight: .bold)).foregroundStyle(.white)
                    .offset(x: 5, y: 5.6)
            }
        }
    }
}
