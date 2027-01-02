// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
#if targetEnvironment(macCatalyst)
import ObjectiveC
#endif

enum SpeedPopupStyle: String, CaseIterable {
    case glass, ruler

    var title: String {
        switch self {
        case .glass: return "传统滑块"
        case .ruler: return "滚动刻度"
        }
    }

    /// 倍速浮窗内切换按钮使用更短的标签。
    var switchTitle: String {
        switch self {
        case .glass: return "传统"
        case .ruler: return "刻度"
        }
    }

    var symbol: String {
        switch self {
        case .glass: return "slider.horizontal.3"
        case .ruler: return "ruler"
        }
    }

    var hint: String {
        switch self {
        case .glass: return "在传统滑块上左右拖动调节倍速"
        case .ruler: return "左右滚动刻度，精细调整倍速"
        }
    }
}

/// A material overlay keeps the video playing on the same AVPlayerLayer in both orientations.
struct PlaybackSpeedPopup: View {
    @Binding var isPresented: Bool
    @Binding var style: SpeedPopupStyle
    let speed: Float
    var accent: Color = Color(hex: 0xB46855)
    let preview: (Float) -> Void
    let cancelPreview: () -> Void
    let commit: (Float) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @State private var wheelSpeed = SpeedWheelBox()

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .scale(scale: 0.84, anchor: .bottomTrailing)
            .combined(with: .offset(y: 12)).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if isPresented {
                    backdrop.transition(.opacity)
                    panel(in: geometry.size)
                        .transition(transition)
                        .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? .linear(duration: 0.12) :
                (isPresented ? .spring(response: 0.31, dampingFraction: 0.88) : .easeOut(duration: 0.16)),
                value: isPresented)
        }
        .allowsHitTesting(isPresented)
        .accessibilityHidden(!isPresented)
        .onChange(of: speed) { wheelSpeed.value = $0 }
        .onChange(of: isPresented) { shown in
            if shown { startWheel() } else { stopWheel() }
        }
        .onAppear { if isPresented { startWheel() } }
        .onDisappear { stopWheel() }
    }

    private func startWheel() {
        wheelSpeed.value = speed
        #if targetEnvironment(macCatalyst)
        SpeedWheelMonitor.shared.start { direction in
            let next = clamped(wheelSpeed.value + Float(direction) * PlaybackSpeed.step)
            guard next != wheelSpeed.value else { return }
            wheelSpeed.value = next
            commit(next)
        }
        #endif
    }

    private func stopWheel() {
        #if targetEnvironment(macCatalyst)
        SpeedWheelMonitor.shared.stop()
        #endif
    }

    private func clamped(_ raw: Float) -> Float {
        PlaybackSpeed.normalize(min(PlaybackSpeed.range.upperBound, max(PlaybackSpeed.range.lowerBound, raw)))
    }

    private var backdrop: some View {
        Button(action: dismiss) {
            Color.clear
                .contentShape(Rectangle())
        }
        .ignoresSafeArea()
        .buttonStyle(.plain)
        .accessibilityLabel("关闭倍速弹窗")
        .accessibilityIdentifier("player.speed.dismiss")
    }

    private func panel(in size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return PlaybackSpeedControls(
            speed: speed, accent: accent, identifier: "player.speed",
            style: style, availableHeight: size.height, preview: preview, cancelPreview: cancelPreview,
            commit: commit, dismiss: dismiss, styleSwitch: { style = $0 }
        )
        .frame(width: min(max(size.width - 24, 0), 340))
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
        .background(model.appearance.sidebar)
        .clipShape(shape)
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
        .contentShape(shape)
        .accessibilityAction(.escape, dismiss)
        .padding(.horizontal, 12)
        .padding(.bottom, min(64, max(8, size.height - 236)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private func dismiss() {
        cancelPreview()
        isPresented = false
    }
}

/// 鼠标滚轮/触控板滚动调速：鼠标滚轮一格 0.01×，触控板按位移累计。
@MainActor
final class SpeedWheelBox {
    var value: Float = 1
}

#if targetEnvironment(macCatalyst)
/// AppKit 的 NSEvent 在 Catalyst 不可直接引用，通过运行时安装本地滚轮监听。
@MainActor
final class SpeedWheelMonitor {
    static let shared = SpeedWheelMonitor()
    private var token: AnyObject?
    private var onStep: ((Int) -> Void)?
    private var preciseRemainder: CGFloat = 0

    func start(onStep: @escaping (Int) -> Void) {
        self.onStep = onStep
        preciseRemainder = 0
        guard token == nil, let cls = NSClassFromString("NSEvent") else { return }
        let sel = NSSelectorFromString("addLocalMonitorForEventsMatchingMask:handler:")
        guard let imp = class_getMethodImplementation(object_getClass(cls), sel) else { return }
        typealias AddFn = @convention(c) (AnyObject, Selector, UInt, AnyObject) -> AnyObject?
        let block: @convention(block) (AnyObject) -> AnyObject? = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return nil
        }
        token = unsafeBitCast(imp, to: AddFn.self)(cls as AnyObject, sel, UInt(1 << 22), unsafeBitCast(block, to: AnyObject.self))
    }

    func stop() {
        onStep = nil
        guard let token else { return }
        self.token = nil
        guard let cls = NSClassFromString("NSEvent") else { return }
        let sel = NSSelectorFromString("removeMonitor:")
        typealias RemoveFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        guard let imp = class_getMethodImplementation(object_getClass(cls), sel) else { return }
        unsafeBitCast(imp, to: RemoveFn.self)(cls as AnyObject, sel, token)
    }

    private func handle(_ event: AnyObject) {
        guard let cls = object_getClass(event) else { return }
        typealias DoubleFn = @convention(c) (AnyObject, Selector) -> Double
        typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
        let preciseSel = NSSelectorFromString("hasPreciseScrollingDeltas")
        let deltaSel = NSSelectorFromString("scrollingDeltaY")
        guard let preciseIMP = class_getMethodImplementation(cls, preciseSel),
              let deltaIMP = class_getMethodImplementation(cls, deltaSel) else { return }
        let precise = unsafeBitCast(preciseIMP, to: BoolFn.self)(event, preciseSel)
        let delta = unsafeBitCast(deltaIMP, to: DoubleFn.self)(event, deltaSel)
        guard delta != 0 else { return }
        if precise {
            preciseRemainder += CGFloat(delta)
            let threshold: CGFloat = 12
            while abs(preciseRemainder) >= threshold {
                let direction = preciseRemainder > 0 ? 1 : -1
                preciseRemainder -= CGFloat(direction) * threshold
                onStep?(direction)
            }
        } else {
            // 普通鼠标滚轮：每个离散滚动事件就是一格。
            onStep?(delta > 0 ? 1 : -1)
        }
    }
}
#endif

/// The gesture owns its draft. Its automatic reset also restores the saved speed after an interrupted drag.
struct PlaybackSpeedControls: View {
    let speed: Float
    let accent: Color
    let identifier: String
    var title = "播放倍速"
    var style: SpeedPopupStyle?
    var availableHeight: CGFloat = 0
    var preview: ((Float) -> Void)?
    var cancelPreview: (() -> Void)?
    let commit: (Float) -> Void
    var dismiss: (() -> Void)?
    var styleSwitch: ((SpeedPopupStyle) -> Void)?

    @GestureState private var draft: Float?
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var model: AppModel

    private var current: Float { draft ?? speed }
    private var fraction: CGFloat {
        CGFloat((current - PlaybackSpeed.range.lowerBound) / (PlaybackSpeed.range.upperBound - PlaybackSpeed.range.lowerBound))
    }
    private var ink: Color {
        let base: Color = style == nil ? Color.primary : PlayerPanelSkin.ink(dark: model.isDark)
        return base
    }

    var body: some View {
        Group {
            switch style {
            case .glass: glassCard
            case .ruler: rulerCard
            case nil: inlineControls
            }
        }
        .buttonStyle(.plain)
        .onChange(of: draft) { value in
            if let value, scenePhase == .active { preview?(value) }
            else { cancelPreview?() }
        }
        .onChange(of: scenePhase) { phase in if phase != .active { cancelPreview?() } }
        .onDisappear { cancelPreview?() }
    }

    private var glassCard: some View {
        VStack(spacing: 10) {
            cardHeader(to: .ruler)
            stepRow
            track(height: 44)
            HStack(spacing: 0) {
                ForEach(1...6, id: \.self) { index in
                    if index != 1 { Spacer(minLength: 0) }
                    Text(PlaybackSpeed.label(Float(index) / 2)).frame(width: 28)
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.72))
            .frame(height: 14)
            .padding(.horizontal, 16)
            .accessibilityHidden(true)
            presets.padding(.top, 2)
        }
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private var rulerCard: some View {
        VStack(spacing: 10) {
            cardHeader(to: .glass)
            stepRow
            track(height: 68)
            presets.padding(.top, 2)
        }
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private func cardHeader(to target: SpeedPopupStyle) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "speedometer")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.92))
            Spacer(minLength: 6)
            styleSwitchButton(to: target)
        }
        .padding(.horizontal, 16)
    }

    private var stepRow: some View {
        HStack(spacing: 6) {
            stepButton(increase: false, showAmount: true)
            Spacer(minLength: 0)
            readout(size: 38, color: ink)
            Spacer(minLength: 0)
            stepButton(increase: true, showAmount: true)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func styleSwitchButton(to target: SpeedPopupStyle) -> some View {
        if let styleSwitch {
            let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
            Button {
                styleSwitch(target)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: target.symbol)
                        .font(.system(size: 12, weight: .semibold))
                    Text(target.switchTitle)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(model.appearance.onAccent)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(accent, in: shape)
                .contentShape(shape)
            }
            .accessibilityLabel(target.switchTitle)
            .accessibilityIdentifier("\(identifier).style.\(target.rawValue)")
        }
    }

    private var inlineControls: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                readout(size: 22, color: accent)
            }
            HStack(spacing: 8) {
                stepButton(increase: false, showAmount: true)
                track(height: 44)
                stepButton(increase: true, showAmount: true)
            }
            presets
        }
    }

    private func readout(size: CGFloat, color: Color) -> some View {
        Text(PlaybackSpeed.label(current))
            .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .accessibilityIdentifier("\(identifier).value")
    }

    private func stepButton(increase: Bool, showAmount: Bool = false) -> some View {
        let enabled = increase ? current < PlaybackSpeed.range.upperBound : current > PlaybackSpeed.range.lowerBound
        return Button { adjust(increase) } label: {
            Group {
                if showAmount {
                    Text(increase ? "+0.01" : "−0.01").font(.system(size: 13, weight: .medium).monospacedDigit())
                } else {
                    Image(systemName: increase ? "plus" : "minus").font(.system(size: 17, weight: .medium))
                }
            }
            .foregroundStyle(enabled ? accent : PlayerPanelSkin.muted(dark: model.isDark))
            .frame(width: showAmount ? 58 : 50)
            .padding(.vertical, 10)
            .background(Color.clear, in: RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                .stroke(enabled ? accent : PlayerPanelSkin.muted(dark: model.isDark), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous))
        }
        .disabled(!enabled || draft != nil)
        .accessibilityLabel(increase ? "提高 0.01 倍" : "降低 0.01 倍")
        .accessibilityIdentifier("\(identifier).\(increase ? "plus" : "minus")")
    }

    private var presets: some View {
        HStack(spacing: 6) {
            ForEach(PlaybackSpeed.presets, id: \.self) { value in
                preset(value)
            }
        }
        .padding(.horizontal, style == nil ? 0 : 16)
        .frame(height: 38)
    }

    private func preset(_ value: Float) -> some View {
        presetChip(value, selected: current == value)
    }

    private func presetChip(_ value: Float, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        let isPopup = style != nil
        return Button {
            commit(value)
            dismiss?()
        } label: {
            Text(PlaybackSpeed.label(value))
                .font(.system(size: 13, weight: selected ? .semibold : .medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? model.appearance.onAccent : accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected ? accent : (isPopup ? Color.clear : model.appearance.soft), in: shape)
                .overlay(shape.stroke(isPopup && !selected ? accent : Color.clear, lineWidth: 1))
                .contentShape(shape)
        }
        .disabled(draft != nil)
        .accessibilityIdentifier("\(identifier).\(PlaybackSpeed.label(value))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func adjust(_ increase: Bool) {
        commit(clamp(current + (increase ? PlaybackSpeed.step : -PlaybackSpeed.step)))
    }

    private func clamp(_ raw: Float) -> Float {
        PlaybackSpeed.normalize(min(PlaybackSpeed.range.upperBound, max(PlaybackSpeed.range.lowerBound, raw)))
    }

    private func track(height: CGFloat) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            Group {
                if style == .ruler {
                    SpeedRuler(value: current, accent: accent, inkColor: PlayerPanelSkin.ink(dark: model.isDark), dark: model.isDark)
                } else {
                    horizontalBar(size: size)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(adjustmentGesture(in: size))
        }
        .padding(.horizontal, 16)
        .frame(height: height)
        .accessibilityElement()
        .accessibilityIdentifier("\(identifier).slider")
        .accessibilityLabel(title)
        .accessibilityValue(PlaybackSpeed.label(current))
        .accessibilityAdjustableAction { direction in adjust(direction == .increment) }
    }

    private func adjustmentGesture(in size: CGSize) -> some Gesture {
        // Once the ruler has moved, returning the finger to its origin must restore the initial rate.
        // A tap on the scale, on the other hand, selects the mark under the finger.
        DragGesture(minimumDistance: style == .ruler ? 4 : 0)
            .updating($draft) { gesture, state, _ in
                state = rate(at: gesture, size: size)
            }
            .onEnded { gesture in
                if scenePhase == .active, let value = rate(at: gesture, size: size) { commit(value) }
            }
            .exclusively(before: SpatialTapGesture().onEnded { tap in
                guard style == .ruler, scenePhase == .active else { return }
                commit(rulerRate(offset: tap.location.x - size.width / 2))
            })
    }

    private func rulerRate(offset: CGFloat) -> Float {
        clamp(speed + Float(offset / SpeedRuler.spacing) * PlaybackSpeed.step)
    }

    private func rate(at gesture: DragGesture.Value, size: CGSize) -> Float? {
        let position: CGFloat
        if style == .ruler {
            let delta = gesture.translation
            if abs(delta.height) > 6 && abs(delta.height) > abs(delta.width) { return nil }
            return rulerRate(offset: -delta.width)
        }
        position = (gesture.location.x - 12) / max(1, size.width - 24)
        let range = PlaybackSpeed.range
        return clamp(range.lowerBound + Float(position) * (range.upperBound - range.lowerBound))
    }

    private func horizontalBar(size: CGSize) -> some View {
        let length = max(0, size.width - 24)
        return ZStack(alignment: .leading) {
            Capsule().fill(style == nil ? PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.18) : PlayerPanelSkin.control(accent, dark: model.isDark)).frame(width: length, height: 5)
            Capsule().fill(accent).frame(width: fraction * length, height: 5)
            Circle().fill(Color.white)
                .frame(width: 19, height: 19)
                .background(Circle().fill(accent.blended(with: PlayerPanelSkin.background(dark: model.isDark), ratio: 0.20)).padding(-4))
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                .offset(x: fraction * length - 9.5)
        }
    }
}

private struct SpeedRuler: View {
    // One hundredth of playback speed moves the ruler by 2.6 points.
    static let spacing: CGFloat = 2.6
    let value: Float
    let accent: Color
    let inkColor: Color
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            let mid = size.width / 2
            let selected = CGFloat(value / PlaybackSpeed.step)
            for tick in stride(from: 50, through: 300, by: 5) {
                let x = mid + (CGFloat(tick) - selected) * Self.spacing
                guard x >= 0 && x <= size.width else { continue }
                let major = tick.isMultiple(of: 25)
                let height: CGFloat = major ? 29 : (tick.isMultiple(of: 10) ? 18 : 11)
                let alpha = major ? 0.68 : (tick.isMultiple(of: 10) ? 0.44 : 0.27)
                var mark = Path()
                mark.move(to: CGPoint(x: x, y: 47 - height))
                mark.addLine(to: CGPoint(x: x, y: 47))
                context.stroke(mark, with: .color(inkColor.blended(with: PlayerPanelSkin.background(dark: dark), ratio: alpha)), lineWidth: major ? 2 : 1.5)
                if major {
                    let label = Text(PlaybackSpeed.label(Float(tick) / 100))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundColor(inkColor.blended(with: PlayerPanelSkin.background(dark: dark), ratio: 0.62))
                    context.draw(label, at: CGPoint(x: x, y: 61))
                }
            }
            var needle = Path()
            needle.move(to: CGPoint(x: mid, y: 8))
            needle.addLine(to: CGPoint(x: mid, y: 51))
            context.stroke(needle, with: .color(accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            var tip = Path()
            tip.move(to: CGPoint(x: mid - 6, y: 8))
            tip.addLine(to: CGPoint(x: mid + 6, y: 8))
            tip.addLine(to: CGPoint(x: mid, y: 16))
            tip.closeSubpath()
            context.fill(tip, with: .color(accent))
        }
        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing)
            .scaleEffect(x: 1.3, y: 1))
    }
}
