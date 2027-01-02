// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// A late release date updates the existing button without replacing the episode grid.
@MainActor
func loadRelatedWorks(for id: String, into works: Binding<[RelatedWork]>) async {
    works.wrappedValue = []
    guard let rows = try? await DramaAPI.shared.related(id: id), !Task.isCancelled else { return }
    works.wrappedValue = rows
    for work in rows.filter(\.upcoming).prefix(3) {
        guard !Task.isCancelled else { return }
        guard let text = try? await DramaAPI.shared.upcomingRelease(id: work.id, title: work.drama.title),
              !text.isEmpty, !Task.isCancelled,
              let index = works.wrappedValue.firstIndex(where: { $0.id == work.id }) else { continue }
        works.wrappedValue[index].releaseText = text
    }
}

struct SeasonSelector: View {
    let model: AppModel
    let detail: DramaDetail
    let works: [RelatedWork]
    let colors: ThemeColors
    var idleStroked: Bool = false
    let onPlay: (DramaDetail) -> Void

    @ObservedObject private var account = AccountService.shared
    @ObservedObject private var localReservations = LocalReservations.shared
    @State private var reservationChange: ReservationChange?
    @State private var selected: String?
    @State private var error: String?
    @State private var maxButtonHeight: CGFloat = 0

    var body: some View {
        let choices = RelatedWorks.seasonChoices(currentID: detail.drama.id, title: detail.drama.title, works: works)
        if let current = choices.first(where: { $0.work == nil }) {
            VStack(alignment: .leading, spacing: 8) {
                Text("共 \(choices.count) 季 · 当前第 \(current.number) 季")
                    .font(.caption.weight(.medium)).foregroundStyle(colors.muted)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(choices) { choice in
                                seasonButton(choice, minHeight: maxButtonHeight)
                                    .background(GeometryReader { geometry in
                                        Color.clear.preference(key: SeasonButtonHeightKey.self, value: geometry.size.height)
                                    })
                                    .id(choice.number)
                            }
                        }
                        .onPreferenceChange(SeasonButtonHeightKey.self) { height in
                            if height > maxButtonHeight { maxButtonHeight = height }
                        }
                        .background(HorizontalWheelScroller())
                    }
                    .onAppear { proxy.scrollTo(current.number, anchor: .center) }
                }
                if let error { Text(error).font(.caption).foregroundStyle(colors.muted) }
            }
            .accessibilityIdentifier("season.selector")
            .reservationConfirmation($reservationChange, account: account)
            .task(id: selected) {
                guard let selected, let work = choices.compactMap(\.work).first(where: { $0.id == selected && !$0.upcoming }) else { return }
                let owner = account.playbackToken
                defer { if self.selected == selected { self.selected = nil } }
                do {
                    let loaded = try await model.libraryDetail(work.drama)
                    guard !Task.isCancelled, owner == account.playbackToken, self.selected == selected,
                          loaded.drama.id == selected else { return }
                    guard !loaded.episodes.isEmpty else { error = "这一季暂时没有可播放的剧集"; return }
                    onPlay(loaded)
                } catch {
                    if !Task.isCancelled, owner == account.playbackToken { self.error = friendlyError(error) }
                }
            }
            .onChange(of: account.playbackToken) { _ in selected = nil; error = nil }
        }
    }

    private func seasonButton(_ choice: SeasonChoice, minHeight: CGFloat = 0) -> some View {
        let current = choice.work == nil
        let upcoming = choice.work?.upcoming == true
        let reserved = choice.work.map { account.authenticated ? account.isReserved($0.id) : localReservations.contains($0.id) } ?? false
        let action = reserved ? "取消预约" : (account.authenticated ? "预约" : "本机预约")
        return Button {
            guard let work = choice.work else { return }
            error = nil
            if !work.upcoming {
                selected = work.id
            } else if account.authenticated {
                let owner = account.playbackToken
                reservationChange = reserved ? .cancel(work.drama, owner: owner) : .reserve(work, owner: owner)
            } else {
                reservationChange = reserved ? .removeLocal(work.drama) : .local(work)
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("第 \(choice.number) 季").font(.caption.weight(.semibold))
                        .foregroundStyle(current ? colors.onAccent : colors.accent)
                    if let work = choice.work, upcoming {
                        Text(work.releaseText.isEmpty ? "待上线" : work.releaseText)
                            .font(.caption2).foregroundStyle(colors.muted)
                    }
                }
                if upcoming {
                    Text(action).font(.caption2.weight(.semibold)).foregroundStyle(current ? colors.onAccent : colors.accent)
                } else if let selected, choice.work?.id == selected {
                    ProgressView().controlSize(.small).tint(current ? colors.onAccent : colors.accent)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(minHeight: minHeight)
            .background(current ? colors.accent : (idleStroked ? Color.clear : colors.soft),
                        in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                .stroke(idleStroked && !current ? colors.accent : Color.clear, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!(current || selected != nil || (upcoming && account.authenticated && account.busy)))
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("season.\(choice.number)")
    }
}


private struct SeasonButtonHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// 给所在横向 ScrollView 增加鼠标滚轮横向滚动支持（Mac Catalyst 的横向 ScrollView 默认不响应垂直滚轮）。
private struct HorizontalWheelScroller: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.attach(from: uiView)
    }

    static func dismantleUIView(_ uiView: HostView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var scrollView: UIScrollView?
        private weak var outerScrollView: UIScrollView?
        private var wheel: UIPanGestureRecognizer?

        func attach(from view: UIView) {
            guard let scroll = ancestorScroll(of: view) else { return }
            if scroll === scrollView, wheel != nil { return }
            detach()
            scrollView = scroll
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
            pan.allowedScrollTypesMask = [.continuous, .discrete]
            pan.cancelsTouchesInView = false
            pan.delegate = self
            scroll.addGestureRecognizer(pan)
            wheel = pan
        }

        func detach() {
            if let wheel { wheel.view?.removeGestureRecognizer(wheel) }
            outerScrollView?.panGestureRecognizer.isEnabled = true
            outerScrollView = nil
            wheel = nil
            scrollView = nil
        }

        private func outerScroll() -> UIScrollView? {
            var current = scrollView?.superview
            while let candidate = current {
                if let scroll = candidate as? UIScrollView { return scroll }
                current = candidate.superview
            }
            return nil
        }

        private func ancestorScroll(of view: UIView) -> UIScrollView? {
            var current = view.superview
            while let candidate = current {
                if let scroll = candidate as? UIScrollView { return scroll }
                current = candidate.superview
            }
            return nil
        }

        @objc private func handleWheel(_ gesture: UIPanGestureRecognizer) {
            guard let scroll = scrollView else { return }
            switch gesture.state {
            case .began:
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                // 暂禁外层纵向滚动视图的手势，避免滚季数时页面跟着上下滚。
                if let outer = outerScroll() {
                    outerScrollView = outer
                    outer.panGestureRecognizer.isEnabled = false
                }
            case .changed:
                let translation = gesture.translation(in: scroll)
                gesture.setTranslation(.zero, in: scroll)
                let delta = abs(translation.y) >= abs(translation.x) ? translation.y : translation.x
                guard delta != 0 else { return }
                let maxX = max(0, scroll.contentSize.width - scroll.bounds.width)
                guard maxX > 0 else { return }
                let x = min(max(scroll.contentOffset.x + delta, 0), maxX)
                scroll.setContentOffset(CGPoint(x: x, y: scroll.contentOffset.y), animated: false)
            case .ended, .cancelled, .failed:
                outerScrollView?.panGestureRecognizer.isEnabled = true
                outerScrollView = nil
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }
    }

    final class HostView: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                coordinator?.detach()
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.coordinator?.attach(from: self)
                }
            }
        }
    }
}
