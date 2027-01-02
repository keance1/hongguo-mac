// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Drag on the stationary button relative to the last touch, even after reaching a limit.
struct PlayerLevelPress {
    let wasOpen: Bool
    private(set) var level: Double
    private(set) var held = false
    private(set) var dragged = false
    private var lastY: CGFloat = 0
    private var excess: CGFloat = 0

    init(level: Double, wasOpen: Bool) {
        self.level = min(max(level, 0), 1)
        self.wasOpen = wasOpen
    }

    var keepOpenOnRelease: Bool { !dragged && !wasOpen }
    var offset: CGFloat { 4 * excess / (16 + abs(excess)) }

    mutating func hold() { held = true }

    mutating func move(to y: CGFloat) {
        var delta = y - lastY
        if !dragged {
            let slop: CGFloat = held ? 4 : 8
            guard abs(delta) > slop else { return }
            delta += delta < 0 ? slop : -slop
            dragged = true
        }
        lastY = y
        let target = level - Double(delta / 140)
        level = min(max(target, 0), 1)
        if target < 0 || target > 1 {
            excess = (excess.sign == delta.sign ? excess : 0) + CGFloat(level - target) * 140
        } else {
            excess = 0
        }
    }

    static func trackLevel(at y: CGFloat, height: CGFloat) -> Double {
        guard height > 0 else { return 0 }
        return min(max(1 - Double(y / height), 0), 1)
    }
}

#if os(iOS)
import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Reads and writes screen brightness on the active window scene without using deprecated `UIScreen.main`.
@MainActor
enum SystemBrightnessController {
    private static var activeScreen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })?.screen ?? scenes.first?.screen
    }

    static func currentLevel() -> Double {
        Double(min(max(activeScreen?.brightness ?? 0.5, 0), 1))
    }

    @discardableResult
    static func setLevel(_ level: Double) -> Double {
        let clamped = min(max(level, 0), 1)
        activeScreen?.brightness = CGFloat(clamped)
        return clamped
    }
}

/// Bridges landscape volume drags to the system output volume through an offscreen `MPVolumeView`.
/// Keeps the view hidden outside active drags so physical hardware volume buttons still display Apple's HUD.
@MainActor
final class SystemVolumeController: ObservableObject {
    let volumeView: MPVolumeView
    private var hideTask: Task<Void, Never>?

    init() {
        let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 100, height: 40))
        view.showsVolumeSlider = true
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        view.isHidden = true
        volumeView = view
    }

    private var slider: UISlider? {
        volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    func currentLevel() -> Double {
        let output = Double(AVAudioSession.sharedInstance().outputVolume)
        if output.isFinite {
            return min(max(output, 0), 1)
        }
        return Double(min(max(slider?.value ?? 0.5, 0), 1))
    }

    func beginGesture() {
        hideTask?.cancel()
        hideTask = nil
        volumeView.isHidden = false
    }

    @discardableResult
    func setLevel(_ level: Double) -> Double {
        let clamped = min(max(level, 0), 1)
        if let slider {
            slider.setValue(Float(clamped), animated: false)
            slider.sendActions(for: .valueChanged)
        }
        return clamped
    }

    func endGesture() {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.volumeView.isHidden = true
        }
    }

    func cleanup() {
        hideTask?.cancel()
        hideTask = nil
        volumeView.isHidden = true
    }
}

/// Mounts the offscreen `MPVolumeView` inside the player view hierarchy so its internal slider is always ready.
struct SystemVolumeBridgeView: UIViewRepresentable {
    let controller: SystemVolumeController

    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: .zero)
        host.backgroundColor = .clear
        host.isUserInteractionEnabled = false
        host.clipsToBounds = false
        if controller.volumeView.superview !== host {
            controller.volumeView.removeFromSuperview()
            host.addSubview(controller.volumeView)
        }
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if controller.volumeView.superview !== uiView {
            controller.volumeView.removeFromSuperview()
            uiView.addSubview(controller.volumeView)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        uiView.subviews.forEach { $0.removeFromSuperview() }
    }
}

enum PlayerLevelControl: String {
    case brightness, volume

    var label: String { self == .brightness ? "亮度" : "音量" }
}

/// Center overlay shown while dragging brightness or volume during landscape full-screen playback.
struct PlayerGestureHud: View {
    @EnvironmentObject private var model: AppModel
    let kind: LandscapeGestureKind
    let level: Double

    private var clamped: Double { min(max(level, 0), 1) }
    private var percent: Int { Int((clamped * 100).rounded()) }

    private var title: String {
        switch kind {
        case .brightness: return "亮度"
        case .volume: return "音量"
        case .horizontalSeek, .switchEpisode: return ""
        }
    }

    private var symbol: String {
        switch kind {
        case .brightness:
            return percent <= 35 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if percent == 0 { return "speaker.slash.fill" }
            if percent < 34 { return "speaker.wave.1.fill" }
            if percent < 67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .horizontalSeek, .switchEpisode:
            return "forward.fill"
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 20)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.86))
                Text("\(percent)%")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .frame(minWidth: 38, alignment: .trailing)
            }
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.24))
                    .frame(width: 126, height: 4)
                Capsule()
                    .fill(model.appearance.accent)
                    .frame(width: max(0, 126 * clamped), height: 4)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) \(percent)%")
        .accessibilityIdentifier("player.gestureHud")
    }
}
#endif
