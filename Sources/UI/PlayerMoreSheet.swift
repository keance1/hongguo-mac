// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// Softly rounded, background-free play triangle matching the official short-drama paused style.
struct RoundedPlayTriangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 64.0
        let sy = rect.height / 64.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var path = Path()
        path.move(to: pt(25.79, 14.51))
        path.addLine(to: pt(48.21, 27.49))
        path.addQuadCurve(to: pt(48.21, 36.51), control: pt(56, 32))
        path.addLine(to: pt(25.79, 49.49))
        path.addQuadCurve(to: pt(18, 45), control: pt(18, 54))
        path.addLine(to: pt(18, 19))
        path.addQuadCurve(to: pt(25.79, 14.51), control: pt(18, 10))
        path.closeSubpath()
        return path
    }
}

struct RoundedPlayIcon: View {
    var size: CGFloat = 64
    var opacity: Double = 0.80

    var body: some View {
        RoundedPlayTriangleShape()
            .fill(Color.white.opacity(opacity))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.38), radius: 10, y: 3)
    }
}

/// Ultra-thin 2pt player progress bar (portrait and landscape) that thickens to 4pt with a thumb while dragging.
struct ThinPortraitSeekBar: View {
    let value: Double
    let duration: Double
    let enabled: Bool
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    @State private var dragging = false
    @EnvironmentObject private var model: AppModel

    private var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(value / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = width * fraction
            let trackHeight: CGFloat = dragging ? 4 : 2
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(model.appearance.accent)
                    .opacity(enabled ? 1 : 0.35)
                    .frame(width: max(0, fillWidth), height: trackHeight)
                if dragging {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                        .offset(x: min(max(0, fillWidth - 6), max(0, width - 12)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard enabled, duration > 0 else { return }
                        if !dragging { dragging = true }
                        let ratio = min(max(Double(gesture.location.x / width), 0), 1)
                        onScrubChanged(ratio * duration)
                    }
                    .onEnded { gesture in
                        guard dragging else { return }
                        let ratio = min(max(Double(gesture.location.x / width), 0), 1)
                        dragging = false
                        onScrubEnded(ratio * duration)
                    }
            )
            .animation(.easeOut(duration: 0.14), value: dragging)
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("播放进度")
        .accessibilityValue(duration > 0 ? "\(Int(fraction * 100))%" : "0%")
        .accessibilityAdjustableAction { direction in
            guard enabled, duration > 0 else { return }
            let step = max(5, duration * 0.05)
            let next = direction == .increment ? min(duration, value + step) : max(0, value - step)
            onScrubChanged(next)
            onScrubEnded(next)
        }
    }
}

enum PlayerMoreSection: Equatable {
    case timer
    case timerCustom
    case quality
    case download
    case danmaku
    case cast
}

struct PlayerMoreSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject var session: PlayerSession
    @ObservedObject var sleepTimer: SleepTimerController
    let pipPossible: Bool
    let pipActive: Bool
    var portraitImmersive: Bool = false
    var isPortrait: Bool = true
    @Binding var section: PlayerMoreSection?
    let onTogglePiP: () -> Void
    let onCleanScreen: () -> Void
    let onDismiss: () -> Void

    @State private var customTab: CustomTimerTab = .duration
    @State private var customDurHours = 0
    @State private var customDurMinutes = 45
    @State private var customClockHour = 23
    @State private var customClockMinute = 30
    private let tileSpacing: CGFloat = 12

    private enum CustomTimerTab { case duration, clock }

    private var accent: Color { model.appearance.accent }
    private var isCatalyst: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("更多设置")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                Spacer()
                HStack(spacing: 4) {
                    Button { toggleSection(.cast) } label: {
                        Image(systemName: "airplayvideo")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("投屏")
                    .accessibilityIdentifier("player.dlna")

                    Button {
                        onDismiss()
                        onTogglePiP()
                    } label: {
                        Image(systemName: pipActive ? "pip.exit" : "pip.enter")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(pipPossible ? accent : PlayerPanelSkin.muted(dark: model.isDark))
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!pipPossible)
                    .accessibilityLabel(pipActive ? "退出小窗" : "小窗播放")
                    .accessibilityIdentifier("player.more.pip")
                }
            }
            .padding(.bottom, 20)

            mainButtons

            if section != nil {
                sectionContent
                    .padding(10)
                    .background(Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(PlayerPanelSkin.hairline(accent, dark: model.isDark), lineWidth: 1))
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(Color.clear)
        .accessibilityIdentifier("player.moreSheet")
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .timer: timerContent
        case .timerCustom: timerCustomContent
        case .quality: qualityContent
        case .download: downloadContent
        case .danmaku: danmakuContent
        case .cast: castContent
        case nil: EmptyView()
        }
    }

    // MARK: - Main View

    private var mainButtons: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 功能块：一行 2 个按钮铺满宽度，行列间距均为 12；浮窗宽度与剧集详情一致。
            LazyVGrid(columns: [GridItem(.flexible(), spacing: tileSpacing),
                                GridItem(.flexible(), spacing: tileSpacing)],
                      spacing: tileSpacing) {
                SideTileButton(
                    icon: "moon.zzz",
                    title: sleepTimer.badgeText ?? "定时关闭",
                    active: sleepTimer.isActive || section == .timer || section == .timerCustom,
                    id: "player.more.sleepTimer"
                ) {
                    toggleSection(.timer)
                }

                SideTileButton(
                    icon: "slider.horizontal.3",
                    title: "清晰度",
                    active: section == .quality,
                    id: "player.more.quality"
                ) {
                    toggleSection(.quality)
                }

                SideTileButton(icon: "arrow.down.circle", title: "下载", active: section == .download,
                               id: "player.download") {
                    toggleSection(.download)
                }
                .disabled(session.offlineOnly)

                SideTileButton(icon: "text.bubble", title: "弹幕设置", active: section == .danmaku,
                               id: "player.more.danmaku") {
                    toggleSection(.danmaku)
                }

                // Mac 桌面窗口里没有清屏/竖屏沉浸入口；iOS 竖屏仍保留沉浸切换。
                if isPortrait && !isCatalyst {
                    SideTileButton(
                        icon: "arrow.up.left.and.arrow.down.right",
                        title: portraitImmersive ? "退出沉浸" : "竖屏沉浸",
                        active: portraitImmersive,
                        id: "player.more.cleanScreen"
                    ) {
                        onDismiss()
                        onCleanScreen()
                    }
                }
            }
        }
    }

    private func toggleSection(_ target: PlayerMoreSection) {
        withAnimation(.easeInOut(duration: 0.18)) {
            section = section == target ? nil : target
        }
    }

    // MARK: - Sleep Timer Subview

    private var timerContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Text(sleepTimer.detailedStatusText)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(sleepTimer.isActive ? accent : PlayerPanelSkin.muted(dark: model.isDark))
                    .lineLimit(1)
            }

            // 文字按钮：一行 2 个，尺寸随文字自适应；选中 = 主题色实底。
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                timerChip("不开启", selected: sleepTimer.mode == .off) {
                    sleepTimer.setOff()
                }
                timerChip("播完本集", selected: sleepTimer.mode == .endOfEpisode) {
                    sleepTimer.setEndOfEpisode()
                }
                ForEach(SleepTimerRules.presetMinutes, id: \.self) { mins in
                    timerChip("\(mins) 分钟", selected: sleepTimer.activePresetMinutes == mins) {
                        sleepTimer.setPresetMinutes(mins)
                    }
                }
                timerChip("自定义…", selected: sleepTimer.customLabel != nil) {
                    withAnimation(.easeInOut(duration: 0.18)) { section = .timerCustom }
                }
                .accessibilityIdentifier("player.sleepTimer.custom")
            }
            .padding(10)

            // Finish current episode after countdown toggle card
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("计时结束播完当前集再关闭")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                        Text(sleepTimer.mode == .endOfEpisode
                             ? "当前已选「播完本集关闭」，无需叠加"
                             : (sleepTimer.finishCurrentEpisodeAfterCountdown ? "倒计时归零后，等该集播完再自动暂停" : "倒计时归零后立即暂停播放"))
                            .font(.caption2)
                            .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                    }
                    Spacer()
                    Toggle("", isOn: $sleepTimer.finishCurrentEpisodeAfterCountdown)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(accent)
                        .fixedSize()
                        .switchTrailingAligned()
                        .accessibilityIdentifier("player.sleepTimer.finishEpisode")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 3)
                .opacity(sleepTimer.mode == .endOfEpisode ? 0.45 : 1)
            }
        }
    }

    /// 组内文字按钮：未选中 = 淡底 + 主题色字，选中 = 主题色实底 + 对比字，大圆弧方形。
    private func timerChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? model.appearance.onAccent : accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(selected ? accent : Color.clear, in: shape)
                .overlay(shape.stroke(selected ? Color.clear : accent, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom Sleep Timer Subview

    private var timerCustomContent: some View {
        let durClamped = SleepTimerRules.clampCustomDuration(hours: customDurHours, minutes: customDurMinutes)
        let clockInfo = SleepTimerRules.clockDeadline(from: Date(), hour: customClockHour, minute: customClockMinute)
        let clockRemMins = max(1, Int(round(Double(SleepTimerRules.remainingSeconds(until: clockInfo.deadline, from: Date())) / 60.0)))
        let clockRemStr = clockRemMins >= 60 ? "\(clockRemMins / 60) 小时 \(clockRemMins % 60) 分钟" : "\(clockRemMins) 分钟"

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { section = .timer }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.caption.weight(.bold))
                        Text("返回").font(.subheadline)
                    }
                    .foregroundStyle(PlayerPanelSkin.tint(dark: model.isDark, ratio: 0.8))
                }
                .buttonStyle(.plain)
                Spacer()
                Text("自定义关闭时间")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                Spacer()
                Color.clear.frame(width: 44, height: 1)
            }

            HStack(spacing: 4) {
                let tabShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                Button { customTab = .duration } label: {
                    Text("按倒计时长")
                        .font(.caption.weight(customTab == .duration ? .semibold : .regular))
                        .foregroundStyle(customTab == .duration ? model.appearance.onAccent : accent)
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(customTab == .duration ? accent : Color.clear, in: tabShape)
                        .overlay(tabShape.stroke(customTab == .duration ? Color.clear : accent, lineWidth: 1))
                        .contentShape(tabShape)
                }
                .buttonStyle(.plain)

                Button { customTab = .clock } label: {
                    Text("按指定时刻")
                        .font(.caption.weight(customTab == .clock ? .semibold : .regular))
                        .foregroundStyle(customTab == .clock ? model.appearance.onAccent : accent)
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(customTab == .clock ? accent : Color.clear, in: tabShape)
                        .overlay(tabShape.stroke(customTab == .clock ? Color.clear : accent, lineWidth: 1))
                        .contentShape(tabShape)
                }
                .buttonStyle(.plain)
            }
            .padding(4)

            if customTab == .duration {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        stepperBox(label: "小时", value: "\(customDurHours)") {
                            customDurHours = max(0, customDurHours - 1)
                            if customDurHours == 0 && customDurMinutes == 0 { customDurMinutes = 5 }
                        } onPlus: {
                            customDurHours = min(5, customDurHours + 1)
                            if customDurHours == 5 { customDurMinutes = 0 }
                        }
                        stepperBox(label: "分钟", value: String(format: "%02d", customDurMinutes)) {
                            let next = SleepTimerRules.clampCustomDuration(hours: customDurHours, minutes: customDurMinutes - 5)
                            customDurHours = next.hours; customDurMinutes = next.minutes
                        } onPlus: {
                            let next = SleepTimerRules.clampCustomDuration(hours: customDurHours, minutes: customDurMinutes + 5)
                            customDurHours = next.hours; customDurMinutes = next.minutes
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach([(0, 20, "20分"), (0, 45, "45分"), (1, 30, "1.5小时"), (2, 0, "2小时")], id: \.2) { h, m, title in
                            let selected = customDurHours == h && customDurMinutes == m
                            let chipShape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                            Button {
                                customDurHours = h; customDurMinutes = m
                            } label: {
                                Text(title)
                                    .font(.caption2.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? model.appearance.onAccent : accent)
                                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                                    .background(selected ? accent : Color.clear, in: chipShape)
                                    .overlay(chipShape.stroke(selected ? Color.clear : accent, lineWidth: 1))
                                    .contentShape(chipShape)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(10)
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        stepperBox(label: "时", value: String(format: "%02d", customClockHour)) {
                            customClockHour = (customClockHour + 23) % 24
                        } onPlus: {
                            customClockHour = (customClockHour + 1) % 24
                        }
                        Text(":").font(.title2.bold()).foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                        stepperBox(label: "分", value: String(format: "%02d", customClockMinute)) {
                            let total = (customClockHour * 60 + customClockMinute - 5 + 1440) % 1440
                            customClockHour = total / 60; customClockMinute = total % 60
                        } onPlus: {
                            let total = (customClockHour * 60 + customClockMinute + 5) % 1440
                            customClockHour = total / 60; customClockMinute = total % 60
                        }
                    }
                    Text("将在 \(clockInfo.label) 暂停（约 \(clockRemStr)后）")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                }
                .padding(10)
            }

            let durText = durClamped.hours > 0
                ? "\(durClamped.hours) 小时\(durClamped.minutes > 0 ? " \(durClamped.minutes) 分钟" : "")"
                : "\(durClamped.totalMinutes) 分钟"

            Button {
                if customTab == .duration {
                    sleepTimer.setCustomDuration(hours: customDurHours, minutes: customDurMinutes)
                } else {
                    sleepTimer.setCustomClock(hour: customClockHour, minute: customClockMinute)
                }
                withAnimation(.easeInOut(duration: 0.18)) { section = .timer }
            } label: {
                Text(customTab == .duration ? "确认开启（\(durText)后关闭）" : "确认开启（\(clockInfo.label) 关闭）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.appearance.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("player.sleepTimer.customConfirm")
        }
    }

    // MARK: - Quality Subview

    private var qualityContent: some View {
        let current = PlaybackQuality.normalize(model.playbackQuality)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Text(session.qualityLabel)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                    .lineLimit(1)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(PlaybackQuality.options, id: \.self) { option in
                    timerChip(PlaybackQuality.label(option), selected: current == option) {
                        session.setQuality(option)
                    }
                    .disabled(session.offlineOnly)
                    .opacity(session.offlineOnly ? 0.45 : 1)
                }
            }
            .padding(10)

            if session.offlineOnly {
                Text("离线播放使用已下载的清晰度。")
                    .font(.caption2)
                    .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                    .padding(.horizontal, 4)
            } else if session.downloadedDefinition != nil {
                Text("切换清晰度将改为在线播放。")
                    .font(.caption2)
                    .foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Inline Download & Danmaku

    private var downloadContent: some View {
        EpisodeDownloadPicker(detail: session.detail, initial: session.index, inline: true) {
            section = nil
        }
    }

    private var danmakuContent: some View {
        DanmakuSettingsPanel(model: model, scrolls: false)
    }

    private var castContent: some View {
        TVPlaybackView(session: session) { section = nil }
    }

    private func stepperBox(label: String, value: String, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.caption2).foregroundStyle(PlayerPanelSkin.muted(dark: model.isDark))
            HStack(spacing: 12) {
                let boxShape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                Button(action: onMinus) {
                    Image(systemName: "minus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .frame(width: 28, height: 28)
                        .background(Color.clear, in: boxShape)
                        .overlay(boxShape.stroke(accent, lineWidth: 1))
                        .contentShape(boxShape)
                }
                .buttonStyle(.plain)
                Text(value)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                    .frame(minWidth: 30)
                Button(action: onPlus) {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .frame(width: 28, height: 28)
                        .background(Color.clear, in: boxShape)
                        .overlay(boxShape.stroke(accent, lineWidth: 1))
                        .contentShape(boxShape)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// 更多设置功能块按钮：三列等宽，内容居中。
private struct SideTileButton: View {
    let icon: String
    let title: String
    let active: Bool
    var enabled = true
    let id: String
    let action: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(!enabled ? PlayerPanelSkin.muted(dark: model.isDark)
                            : (active ? model.appearance.onAccent : model.appearance.accent))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(active ? model.appearance.accent : Color.clear, in: shape)
            .overlay(shape.stroke(active ? Color.clear : model.appearance.accent, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }
}
