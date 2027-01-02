import SwiftUI
import AVFoundation
import UIKit
#if targetEnvironment(macCatalyst)
import CoreGraphics
import ObjectiveC
#endif

struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var account = AccountService.shared
    @ObservedObject private var model: AppModel
    @StateObject private var session: PlayerSession
    @StateObject private var surface = PlayerSurface()
    @StateObject private var volumeController = SystemVolumeController()
    #if targetEnvironment(macCatalyst)
    @ObservedObject private var windowPin = WindowPinState.shared
    #endif
    @State private var episodesVisible = false
    @State private var pendingSeason: SeasonPlayback?
    @State private var speedsVisible = false
    @State private var commentsVisible = false
    @State private var moreVisible = false
    @State private var moreSection: PlayerMoreSection? = nil
    /// 短剧详情 over the player; the episode waits paused underneath and goes on when the sheet closes.
    @State private var detailVisible = false
    @State private var resumeAfterDetail = false
    // Page drag: the current picture follows the finger and the neighbouring episode number slides in.
    @State private var pageHeight: CGFloat = 1
    @State private var playerInsets = EdgeInsets()
    @State private var dragOffset: CGFloat = 0
    @State private var dragging = false
    @State private var sliding = false
    @State private var slideTarget: Int?
    @State private var slideCompletionTask: Task<Void, Never>?
    /// 清屏: only the picture remains until a tap brings the controls back.
    @State private var cleanScreen = false
    /// 每次鼠标移动都递增，静止计时据此从最后一次动作重新计时。
    @State private var pointerTick = 0
    /// 竖屏沉浸: hides top status bar in portrait (pinch-out to enter, pinch-in to exit); stays active across episode swipes.
    @State private var portraitImmersive: Bool
    @State private var landscape = false
    @State private var loadingAllowedFor: PlayerLoadingPhase?
    /// Where the progress was when a hold-then-drag began; set while that drag moves the progress.
    @State private var seekDragStart: Double?
    /// Set when the episode changed under a hold-then-drag; the rest of that gesture moves nothing.
    @State private var seekDragAbandoned = false
    /// Active landscape brightness/volume HUD state.
    @State private var gestureHudKind: LandscapeGestureKind?
    @State private var gestureHudLevel: Double = 0
    @State private var verticalGestureActive = false
    @State private var verticalGestureStart: Double = 0
    @State private var gestureHudHideTask: Task<Void, Never>?
    @State private var openLevel: PlayerLevelControl?
    @State private var touchingLevel: PlayerLevelControl?
    @State private var initialFavorite: Bool?
    /// Holding for 2× hides the same elements, for as long as the hold lasts.
    private var chromeHidden: Bool { cleanScreen || session.holding }
    private var playerPanelOpen: Bool { episodesVisible || speedsVisible || commentsVisible || detailVisible || moreVisible }
    private var usingLevelControl: Bool { openLevel != nil || touchingLevel != nil }
    /// Mac 上没有可写的屏幕亮度，音量也有系统按键，这两个按钮在桌面上没有意义。
    private var showLevelControls: Bool { false }
    private var canDragEpisode: Bool {
        scenePhase == .active && !playerPanelOpen && !usingLevelControl && !surface.pipActive && !surface.pipStarting && !session.scrubbing
    }
    private var loadingPhase: PlayerLoadingPhase { PlayerLoadingPhase(ticket: session.playID, rendered: session.rendered) }
    private var showsLoading: Bool { (!session.switchedEpisode && !session.seamlessTransition) || loadingAllowedFor == loadingPhase }
    private let requestID: UUID
    /// 传统模式：播放器嵌在主窗口推荐页的播放区域，不改变窗口、不隐藏主窗口状态栏。
    private let embedded: Bool

    init(request: PlaybackRequest, model: AppModel, embedded: Bool = false) {
        requestID = request.id
        self.embedded = embedded
        self.model = model
        _session = StateObject(wrappedValue: PlayerSession(request: request, app: model, governsWindow: !embedded))
        _portraitImmersive = State(initialValue: model.portraitHideStatusBar)
    }

    #if targetEnvironment(macCatalyst)
    /// Catalyst keeps the window titlebar above full-screen playback, so a pushed page's navigation title
    /// (播放历史 / 我的收藏) would otherwise stay visible over the player. Hide it while the player is up.
    private func setPlayerWindowTitleHidden(_ hidden: Bool) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.titlebar?.titleVisibility = hidden ? .hidden : .visible
    }
    #endif

    var body: some View {
        GeometryReader { geometry in
            let layout = EpisodeCommentsLayout(in: geometry, visible: commentsVisible)
            playbackStage(in: geometry)
                .frame(width: layout.stage.width, height: layout.stage.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottomTrailing) {
                    if commentsVisible {
                        commentsPanel(side: layout.side)
                            .frame(width: layout.drawer.width, height: layout.drawer.height)
                            .transition(layout.transition)
                    }
                }
                .background {
                    // Keep the same layer centered in the area left by the drawer and keyboard.
                    GeometryReader { full in
                        let beside = commentsVisible && layout.side
                        let videoHeight = commentsVisible
                            ? min(full.size.height, layout.stage.height + geometry.safeAreaInsets.top) : full.size.height
                        pages(height: videoHeight)
                            .frame(width: beside ? layout.stage.width : full.size.width)
                            .padding(.leading, beside ? geometry.safeAreaInsets.leading : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .onAppear { updatePlaybackBounds(full.size) }
                            .onChange(of: full.size, perform: updatePlaybackBounds)
                    }.background(.black).ignoresSafeArea().allowsHitTesting(false)
                }
                .onAppear { playerInsets = geometry.safeAreaInsets }
                .onChange(of: geometry.safeAreaInsets) { insets in playerInsets = insets }
        }
        .allowsHitTesting(!speedsVisible)
        .accessibilityHidden(speedsVisible)
        .overlay {
            PlaybackSpeedPopup(isPresented: $speedsVisible, style: $model.speedPopupStyle, speed: model.speed,
                               accent: model.appearance.accent,
                               preview: session.previewSpeed, cancelPreview: session.cancelSpeedPreview,
                               commit: session.setSpeed)
        }
        .modifier(PlayerColorScheme(embedded: embedded))
            #if targetEnvironment(macCatalyst)
            .onAppear {
                if !embedded { setPlayerWindowTitleHidden(true) }
                PlaybackKeyRouter.shared.activatePlayback(
                    step: { direction in
                        revealChrome()
                        if direction > 0 { session.next() } else { session.previous() }
                    },
                    skip: { direction, seconds in
                        revealChrome()
                        session.skip(by: Double(direction) * seconds)
                    },
                    toggle: {
                        revealChrome()
                        session.toggle()
                    },
                    favorite: {
                        revealChrome()
                        model.toggleFavorite(session.detail.drama)
                    }
                )
            }
            .onDisappear {
                PlaybackKeyRouter.shared.clearPlayback()
                if !embedded { setPlayerWindowTitleHidden(false) }
            }
            .task { await watchWindowPointer() }
            #endif
            // Catalyst 上顶部的「时间 + 电池」状态栏，沉浸播放页一律不显示；嵌入主窗口时保留。
            .statusBarHidden(!embedded)
            .persistentSystemOverlays(!embedded && landscape && chromeHidden ? .hidden : .automatic)
            .overlay {
                ZStack {
                    PlayerPanelShell(isPresented: $moreVisible, anchor: .topTrailing,
                                     maxWidth: 400, scrolling: true) { moreSheet }
                    PlayerPanelShell(isPresented: $episodesVisible, anchor: .bottomTrailing,
                                     title: session.detail.episodeCountLabel("全部"), maxHeightRatio: 0.55,
                                     maxWidth: 300, scrolling: true) { episodeSheet }
                    PlayerPanelShell(isPresented: $detailVisible, anchor: .topLeading,
                                     maxHeightRatio: 0.78, maxWidth: 400, fillsHeight: true) { detailSheet }
                }
            }
            .onChange(of: episodesVisible) { visible in if !visible { startPendingSeason() } }
            .onChange(of: detailVisible) { visible in if !visible { detailClosed() } }
            .task {
                session.setSceneActive(scenePhase == .active)
                surface.bind(session)
                session.onSlide = { target in slide(to: target) }; session.start()
            }
            .onDisappear {
                gestureHudHideTask?.cancel()
                slideCompletionTask?.cancel()
                slideCompletionTask = nil
                volumeController.cleanup()
                session.stop()
                surface.unbind()
                if model.playback == nil || model.playback?.id == requestID {
                    InterfaceOrientationLock.lock(InterfaceOrientationLock.free, rotate: false)
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase != .active { speedsVisible = false }
                session.setSceneActive(phase == .active)
                surface.setBackgrounded(phase == .background)
                if phase == .active, !dragging && !sliding { session.releaseGesture() }
            }
            .onChange(of: landscape) { _ in
                speedsVisible = false
                dragCancelled()
                setChrome(false)
                clearLandscapeGestureHud()
            }
            .onChange(of: canDragEpisode) { allowed in if !allowed { dragCancelled() } }
            .onChange(of: showLevelControls) { visible in
                guard !visible else { return }
                if touchingLevel == .volume { volumeController.endGesture() }
                openLevel = nil
                touchingLevel = nil
            }
            .task(id: loadingPhase) { [phase = loadingPhase] in
                guard session.switchedEpisode || session.seamlessTransition else { return }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { loadingAllowedFor = phase }
            }
            // An episode that changes mid-drag (autoplay at the end of a 2× hold, for example) ends that drag. The
            // gesture view's own cancellation can arrive during a view update, where its state change is dropped.
            .onChange(of: session.index) { _ in
                dragCancelled()
                if seekDragStart != nil { seekDragCancelled(); seekDragAbandoned = true }
            }
            // 横屏播放中，鼠标静止 2 秒就把控制层收起来；一动鼠标（pointerTick 变化）就重新计时。
            .task(id: autoHideKey) {
                guard autoHideChromeEnabled, !cleanScreen, !voiceOver, !switchControl, session.isPlaying,
                      !session.scrubbing, !verticalGestureActive, !dragging, !sliding, !playerPanelOpen, !usingLevelControl else { return }
                try? await Task.sleep(for: .seconds(2))
                // 计时期间如果暂停了，就不再收起来：暂停时控制层要一直挂着。
                if !Task.isCancelled, session.isPlaying { setChrome(true) }
            }
            .onChange(of: episodesVisible) { shown in if shown { session.endHold(); clearLandscapeGestureHud() } }
            .onChange(of: speedsVisible) { shown in
                if shown { session.endHold(); clearLandscapeGestureHud() }
                else { session.cancelSpeedPreview() }
            }
            .onChange(of: moreVisible) { shown in if shown { session.endHold(); clearLandscapeGestureHud() } }
            .onChange(of: detailVisible) { shown in if shown { session.endHold(); clearLandscapeGestureHud() } }
            .onChange(of: surface.pipActive) { active in if active { clearLandscapeGestureHud() } }
            .onChange(of: session.app.preloadNext) { _ in session.preferencesChanged() }
            .onChange(of: session.app.autoNext) { _ in session.preferencesChanged() }
            .onChange(of: account.message) { text in
                if let text, !text.isEmpty {
                    session.showNotice(text)
                    account.clearMessage()
                }
            }
            // Anything the viewer has to act on brings the controls back: an error, the end of the last episode, a pause they did not ask for.
            .onChange(of: session.error) { error in if error != nil { setChrome(false) } }
            .onChange(of: session.endMessage) { message in if message != nil { setChrome(false) } }
            .onChange(of: session.isPlaying) { playing in
                if !playing, !session.buffering, !session.preparing, session.rendered, !dragging, !sliding { setChrome(false) }
            }
    }

    private func playbackStage(in geometry: GeometryProxy) -> some View {
        ZStack {
            SystemVolumeBridgeView(controller: volumeController)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if commentsVisible {
                Button(action: closeComments) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭评论")
                .accessibilityIdentifier("player.commentVideo")
            } else {
                playbackControls(in: geometry)
            }
        }.foregroundStyle(.white)
    }

    private func playbackControls(in geometry: GeometryProxy) -> some View {
        ZStack {
            VStack(spacing: 0) {
                // The insets keep touches near the controls from reaching the picture; with the controls gone the whole screen responds.
                Color.clear.frame(height: cleanScreen ? 0 : (geometry.size.height < 420 ? 58 : 64)).allowsHitTesting(false)
                videoGestures
                Color.clear.frame(height: cleanScreen ? 0 : (landscape ? 112 : 118)).allowsHitTesting(false)
            }.ignoresSafeArea(edges: cleanScreen ? .all : []).zIndex(1)
            if let start = seekDragStart, session.duration > 0 {
                SeekDragBadge(target: session.previewPosition, duration: session.duration, delta: session.previewPosition - start)
                    .allowsHitTesting(false).transition(.opacity).zIndex(1.7)
            } else if !landscape, session.scrubbing, session.duration > 0 {
                HStack(spacing: 4) {
                    Text(timeLabel(session.previewPosition)).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                    Text("/ \(timeLabel(session.duration))").font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(model.appearance.accent.shaded(0.22).opacity(0.92), in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 138)
                .allowsHitTesting(false).transition(.opacity).zIndex(1.7)
            } else if let hudKind = gestureHudKind, landscape, !surface.pipActive, !usingLevelControl {
                PlayerGestureHud(kind: hudKind, level: gestureHudLevel)
                    .allowsHitTesting(false).transition(.opacity).zIndex(1.7)
            }
            // 长按加速：控制栏淡出后，顶部中央提示加速进行中；开始拖动时由 SeekDragBadge 接管。
            if session.holding {
                HoldSpeedBadge(speed: session.holdSpeed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 8)
                    .allowsHitTesting(false).transition(.opacity).zIndex(2.5)
            } else if let notice = session.qualityNotice {
                Text(notice).font(.caption.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(model.appearance.accent.shaded(0.22).opacity(0.92), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 8)
                    .allowsHitTesting(false).transition(.opacity).zIndex(2.5)
                    .accessibilityIdentifier("player.qualityNotice")
            }
            LinearGradient(colors: [.black.opacity(0.52), .clear], startPoint: .top, endPoint: .bottom).frame(height: 128).frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea().opacity(chromeHidden ? 0 : 1).allowsHitTesting(false)
            #if targetEnvironment(macCatalyst)
            // 窗口标题栏透明后，顶部可拖拽区域没有边界；用半透明条标出窗口上框，避免误操作。嵌入主窗口时不显示。
            if !embedded {
                WindowDragBar(title: session.detail.drama.title, episode: "第 \(visibleEpisode.index) 集", height: playerInsets.top > 0 ? playerInsets.top : 30, centerTitle: !landscape)
                    .opacity(chromeHidden ? 0 : 1)
                    .zIndex(1.8)
            }
            #endif
            LinearGradient(colors: [.clear, .black.opacity(0.86)], startPoint: .top, endPoint: .bottom).frame(height: landscape ? min(geometry.size.height * 0.45, 280) : 220).frame(maxHeight: .infinity, alignment: .bottom).ignoresSafeArea().opacity(chromeHidden ? 0 : 1).allowsHitTesting(false)
            VStack(spacing: 0) {
                chrome { topBar }
                    .padding(.horizontal, landscape ? 20 : 14)
                    .padding(.top, 6)
                Spacer(minLength: 10)
                if dragging || sliding { EmptyView() }
                else if let error = session.error { errorPanel(error) }
                else if session.preparing {
                    if showsLoading { preparationPanel.allowsHitTesting(false) }
                }
                else if chromeHidden { EmptyView() }
                else if session.buffering || (!session.rendered && session.player != nil) {
                    if showsLoading { ProgressView().tint(.white).scaleEffect(1.4).allowsHitTesting(false) }
                }
                else if !session.isPlaying && session.player != nil {
                    Button(action: session.toggle) {
                        RoundedPlayIcon(size: 64)
                            .frame(width: 84, height: 84)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("继续播放").accessibilityIdentifier("player.resume")
                }
                Spacer(minLength: 10)
                if let end = session.endMessage { chrome { Text(end).font(.caption).foregroundStyle(.white.opacity(0.82)).padding(.bottom, 10) } }
                chrome {
                    landscapeBottomBar(compact: geometry.size.height < 420)
                        .padding(.horizontal, 20)
                        .padding(.bottom, geometry.size.height < 420 ? 12 : 20)
                }
            }.zIndex(2)
                .allowsHitTesting(!sliding)
            chrome { playerActions }
                .padding(.trailing, landscape && geometry.size.height < 312 ? 68 : 12)
                .padding(.bottom, landscape ? 96 : 114)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .opacity(openLevel == .volume ? 0 : 1)
                .allowsHitTesting(!sliding && openLevel == nil)
                .accessibilityHidden(openLevel != nil)
                .zIndex(2.2)
        }
    }

    private func updatePlaybackBounds(_ size: CGSize) {
        pageHeight = max(size.height, 1)
        landscape = size.width > size.height
    }

    private var videoGestures: some View {
        VideoGestureView(
            enabled: !sliding && !playerPanelOpen && !usingLevelControl && (!session.scrubbing || seekDragStart != nil),
            landscape: landscape,
            canSeek: session.player != nil && session.rendered && session.duration > 0 && session.error == nil,
            gestureSettings: model.playerGestures,
            tap: videoTapped,
            pointerEntered: revealChrome,
            pointerMoved: revealChrome,
            pointerExited: hideChromeForPointerExit,
            holdBegan: { seekDragAbandoned = false; session.beginHold() },
            holdEnded: session.endHold,
            dragChanged: dragChanged,
            dragEnded: dragEnded,
            dragCancelled: dragCancelled,
            seekBegan: { seekDragAbandoned = false; seekDragChanged(0) },
            seekChanged: seekDragChanged,
            seekEnded: seekDragEnded,
            seekCancelled: seekDragCancelled,
            portraitEpisodeDirection: { direction in
                guard !landscape, !surface.pipActive else { return }
                if direction > 0 { session.next() } else if direction < 0 { session.previous() }
            },
            wheelEpisodeDirection: { direction in
                guard !surface.pipActive else { return }
                if direction > 0 { session.next() } else if direction < 0 { session.previous() }
            },
            landscapeVerticalBegan: landscapeVerticalBegan,
            landscapeVerticalChanged: landscapeVerticalChanged,
            landscapeVerticalEnded: landscapeVerticalEnded,
            landscapeVerticalCancelled: landscapeVerticalCancelled,
            pinched: { expand in
                guard !landscape else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    if expand {
                        let entering = !portraitImmersive || !cleanScreen
                        portraitImmersive = true
                        setChrome(true)
                        if entering { session.showNotice("已进入竖屏沉浸，双指捏合退出") }
                    } else {
                        let wasImmersive = portraitImmersive
                        portraitImmersive = false
                        setChrome(false)
                        if wasImmersive { session.showNotice("已退出竖屏沉浸") }
                    }
                }
            }
        )
        .accessibilityElement().accessibilityLabel("视频画面").accessibilityHint(videoGestureHint).accessibilityAddTraits(.isButton)
        .accessibilityAction { session.toggle() }
        .accessibilityAction(named: cleanScreen ? "退出清屏" : "清屏播放") { setChrome(!cleanScreen) }
        .accessibilityAction(named: "下一集") { session.next() }
        .accessibilityAction(named: "上一集") { session.previous() }
    }

    /// 单击：清屏态只把控制层唤回来，正常态直接暂停/播放（显隐交给悬停，互不抢）。
    private func videoTapped(at fraction: CGFloat) {
        if cleanScreen { setChrome(false) } else { session.toggle() }
    }

    /// 鼠标悬停或键盘动作都要立刻把控制层拉回来，并从这一刻重新开始算静止。
    private func revealChrome() {
        pointerTick &+= 1
        if cleanScreen { setChrome(false) }
    }

    /// 控制层显隐统一走这里：出现快一点（0.14s easeOut），收起稍缓（0.20s easeIn）。
    private func setChrome(_ hidden: Bool) {
        guard cleanScreen != hidden else { return }
        withAnimation(hidden ? .easeIn(duration: 0.2) : .easeOut(duration: 0.14)) { cleanScreen = hidden }
    }

    /// Mac 桌面窗口里横竖屏都用同一套：指针离开整个窗口就收；别的平台保持横屏才收。
    private var autoHideChromeEnabled: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        landscape
        #endif
    }

    /// 指针离开窗口才收起；只是移到顶部拖拽条仍算在窗口内，不收起。
    private func hideChromeForPointerExit() {
        guard autoHideChromeEnabled, scenePhase == .active,
              !playerPanelOpen, !usingLevelControl, !dragging, !sliding, !session.scrubbing else { return }
        #if targetEnvironment(macCatalyst)
        if pointerIsInsidePlayerWindow() { return }
        #endif
        if !cleanScreen { setChrome(true) }
    }

    #if targetEnvironment(macCatalyst)
    /// AppKit 的 NSWindow/NSEvent 在 Catalyst 不可用，用 CoreGraphics 的窗口列表和全局指针位置
    /// 判断鼠标是否还在整个窗口内（含标题栏/拖拽条）。
    private func playerWindowRect() -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let pid = Int(getpid())
        var best: CGRect?
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width > 80, rect.height > 80 else { continue }
            if best == nil || rect.width * rect.height > best!.width * best!.height { best = rect }
        }
        return best
    }

    private func pointerIsInsidePlayerWindow() -> Bool {
        guard let rect = playerWindowRect(), let location = CGEvent(source: nil)?.location else { return false }
        return rect.contains(location)
    }

    /// UIPointerInteraction 只在内容区回传事件，收不到标题栏/拖拽条里的鼠标移动。
    /// 这里轮询整个窗口范围内的指针：在窗口内移动就重置静止计时，移出窗口才收起。
    private func watchWindowPointer() async {
        var lastPoint: CGPoint?
        var wasInside = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { break }
            guard scenePhase == .active, let rect = playerWindowRect(), let point = CGEvent(source: nil)?.location else {
                wasInside = false
                lastPoint = nil
                continue
            }
            if rect.contains(point) {
                let moved = lastPoint.map { hypot($0.x - point.x, $0.y - point.y) > 1.5 } ?? true
                lastPoint = point
                if !wasInside || moved || CGEventSource.buttonState(.combinedSessionState, button: .left) {
                    wasInside = true
                    revealChrome()
                }
            } else {
                lastPoint = nil
                if wasInside {
                    wasInside = false
                    hideChromeForPointerExit()
                }
            }
        }
    }
    #endif

    // Hold until 2×, then drag sideways to move the progress: the 2× ends, the time shows in the middle and the jump
    // happens on release. Direct landscape seeks share the same preview and commit on release.
    private func seekDragChanged(_ fraction: CGFloat) {
        guard !seekDragAbandoned else { return }
        if seekDragStart == nil {
            let start = session.position
            guard session.beginDragSeek() else { return }
            seekDragStart = start
        }
        guard let start = seekDragStart else { return }
        session.previewPosition = PlayerSession.dragSeekTarget(start: start, duration: session.duration, fraction: Double(fraction))
    }

    private func seekDragEnded(_ fraction: CGFloat) {
        seekDragAbandoned = false
        guard let start = seekDragStart else { return }
        session.previewPosition = PlayerSession.dragSeekTarget(start: start, duration: session.duration, fraction: Double(fraction))
        seekDragStart = nil
        session.endDragSeek(from: start, commit: true)
    }

    private func seekDragCancelled() {
        if seekDragStart == nil, seekDragAbandoned { seekDragAbandoned = false }
        guard let start = seekDragStart else { return }
        seekDragStart = nil
        session.endDragSeek(from: start, commit: false)
    }

    private func landscapeVerticalBegan(_ kind: LandscapeGestureKind) {
        guard landscape, !surface.pipActive, seekDragStart == nil, !session.holding else { return }
        gestureHudHideTask?.cancel()
        gestureHudHideTask = nil
        let start: Double
        switch kind {
        case .brightness:
            start = SystemBrightnessController.currentLevel()
        case .volume:
            volumeController.beginGesture()
            start = volumeController.currentLevel()
        case .horizontalSeek, .switchEpisode:
            return
        }
        verticalGestureStart = start
        verticalGestureActive = true
        gestureHudKind = kind
        gestureHudLevel = start
    }

    private func landscapeVerticalChanged(_ kind: LandscapeGestureKind, _ totalDy: CGFloat) {
        guard verticalGestureActive, landscape else { return }
        let next = PlayerGestureRules.adjustedVerticalLevel(
            startLevel: verticalGestureStart,
            totalDy: Double(totalDy),
            containerHeight: Double(max(pageHeight, 1)),
            maxSpan: 360
        )
        let applied: Double
        switch kind {
        case .brightness:
            applied = SystemBrightnessController.setLevel(next)
        case .volume:
            applied = volumeController.setLevel(next)
        case .horizontalSeek, .switchEpisode:
            return
        }
        gestureHudKind = kind
        gestureHudLevel = applied
    }

    private func landscapeVerticalEnded() {
        guard verticalGestureActive else { return }
        let wasVolume = gestureHudKind == .volume
        verticalGestureActive = false
        if wasVolume { volumeController.endGesture() }
        scheduleGestureHudHide()
    }

    private func landscapeVerticalCancelled() {
        let wasVolume = gestureHudKind == .volume
        verticalGestureActive = false
        if wasVolume { volumeController.endGesture() }
        scheduleGestureHudHide()
    }

    private func scheduleGestureHudHide() {
        gestureHudHideTask?.cancel()
        gestureHudHideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, !verticalGestureActive else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                gestureHudKind = nil
            }
        }
    }

    private func clearLandscapeGestureHud() {
        gestureHudHideTask?.cancel()
        gestureHudHideTask = nil
        if gestureHudKind == .volume { volumeController.endGesture() }
        verticalGestureActive = false
        gestureHudKind = nil
    }

    private func openDetail() {
        resumeAfterDetail = session.isPlaying
        if session.isPlaying { session.pause() }
        detailVisible = true
    }

    private func detailClosed() {
        // Playing an episode from the detail page replaces this player, so nothing resumes behind the new one.
        if resumeAfterDetail, !session.isPlaying, session.app.playback?.id == requestID { session.toggle() }
        resumeAfterDetail = false
    }

    private func openComments() {
        guard !dragging, !sliding, !playerPanelOpen else { return }
        session.endHold()
        clearLandscapeGestureHud()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            commentsVisible = true
        }
    }

    private func closeComments() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            commentsVisible = false
        }
    }

    private var videoGestureHint: String {
        let action = session.isPlaying ? "暂停" : "继续播放"
        return "空格或辅助功能操作可" + action + "，方向键切换上一集或下一集"
    }

    private var autoHideKey: String { "\(landscape)-\(cleanScreen)-\(pointerTick)-\(session.isPlaying)-\(session.scrubbing)-\(verticalGestureActive)-\(dragging || sliding)-\(playerPanelOpen)-\(usingLevelControl)-\(voiceOver || switchControl)" }

    /// 全屏观看 holds landscape; leaving it holds portrait until the player closes, even with the phone held sideways.
    private func enterFullScreen() { InterfaceOrientationLock.lock(.landscape, rotate: true) }
    private var manuallyFullScreen: Bool { landscape && InterfaceOrientationLock.mask == .landscape }
    private func exitFullScreen() { InterfaceOrientationLock.lock(.portrait, rotate: true) }

    /// Controls fade out with the screen and stop taking touches and VoiceOver focus.
    private func chrome(@ViewBuilder content: () -> some View) -> some View {
        content().opacity(chromeHidden ? 0 : 1).allowsHitTesting(!chromeHidden).accessibilityHidden(chromeHidden)
    }

    // MARK: Episode paging

    /// The episode whose page fills most of the screen, so labels change half-way through a drag like a pager.
    private var visibleEpisode: Episode {
        let episodes = session.detail.episodes
        if dragOffset <= -pageHeight / 2 { return episodes[min(slideTarget ?? session.index + 1, episodes.count - 1)] }
        if dragOffset >= pageHeight / 2 { return episodes[max(slideTarget ?? session.index - 1, 0)] }
        return session.episode
    }

    private func pages(height: CGFloat) -> some View {
        let count = session.detail.episodes.count
        let above = slideTarget.flatMap { $0 < session.index ? $0 : nil } ?? session.index - 1
        let below = slideTarget.flatMap { $0 > session.index ? $0 : nil } ?? session.index + 1
        return ZStack {
            if above >= 0 { neighbourPage(above).offset(y: dragOffset - height) }
            currentPage(height: height).offset(y: dragOffset)
            if below < count { neighbourPage(below).offset(y: dragOffset + height) }
        }.frame(maxWidth: .infinity).frame(height: height).clipped()
    }

    private func currentPage(height: CGFloat) -> some View {
        ZStack {
            Color.black
            PlayerSurfaceView(surface: surface, aspectMode: .fit)
            if !landscape, !commentsVisible, !surface.pipActive, !surface.pipStarting,
               scenePhase == .active, session.rendered, session.error == nil,
               session.videoSize.height > session.videoSize.width,
               let player = session.player, let item = player.currentItem {
                PortraitVideoBackdrop(player: player, item: item, videoSize: session.videoSize,
                                      pausedAt: session.isPlaying ? nil : session.position)
                    .id(ObjectIdentifier(item))
            }
            // 弹幕在画面之上、手势层之下：开关和设置都不影响单击、双击与长按手势。
            // 带子从顶部开始（竖屏让出顶栏和底部控制，横屏保留窄顶距），底部信息区不受影响。
            if model.danmaku.enabled, !surface.pipActive, session.duration > 0 {
                let headerPad: CGFloat = landscape ? 5 : max(80, playerInsets.top + 48)
                let footerPad: CGFloat = landscape || commentsVisible ? 0 : max(116, playerInsets.bottom + 98)
                let usableHeight = max(0, height - headerPad - footerPad)
                let band = usableHeight * CGFloat(DanmakuPrefs.coverageFraction(model.danmaku.coverage))
                let slack = CGFloat(18 * DanmakuPrefs.fontScale(model.danmaku.font)) * 0.8
                if band > 0 {
                    DanmakuOverlay(seriesID: session.detail.drama.id, episodeID: session.episode.id,
                        durationSeconds: session.duration, player: session.player,
                        settings: model.danmaku, bandHeight: band)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(band + slack, usableHeight))
                        .padding(.top, headerPad)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            // Fade the picture in once its first frame is on screen; keep the last frame visible during seamless transitions.
            Color.black.opacity((session.rendered || session.seamlessTransition) ? 0 : 1)
                .animation(session.rendered ? Animation.easeOut(duration: 0.24) : nil, value: session.rendered)
            if !session.rendered && !session.seamlessTransition && (dragging || sliding) { EpisodePlaceholder(number: session.episode.index, title: session.detail.drama.title) }
            if surface.pipActive {
                VStack(spacing: 10) { Image(systemName: "pip").font(.system(size: 34)); Text("正在小窗播放").font(.subheadline) }.foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private func neighbourPage(_ index: Int) -> some View {
        ZStack { Color.black; EpisodePlaceholder(number: session.detail.episodes[index].index, title: session.detail.drama.title) }
    }

    private func dragChanged(_ translation: CGFloat, _ inLandscape: Bool) {
        guard inLandscape == landscape, !sliding, canDragEpisode else { return }
        if !dragging { dragging = true; session.holdForGesture() }
        let atFirst = session.index == 0 && translation > 0
        let atLast = session.index + 1 >= session.detail.episodes.count && translation < 0
        dragOffset = atFirst || atLast ? translation * 0.28 : translation
    }

    private func dragEnded(_ dx: CGFloat, _ dy: CGFloat, _ velocity: CGFloat, _ inLandscape: Bool) {
        guard dragging else { return }
        guard inLandscape == landscape, canDragEpisode else { dragCancelled(); return }
        let direction = inLandscape
            ? PlayerGestureRules.episodeDirection(translation: dy, velocity: velocity, height: pageHeight)
            : PlayerGestureRules.portraitEpisodeDirection(dx: dx, dy: dy, velocity: velocity, height: pageHeight)
        let target = session.index + direction
        if direction != 0, session.detail.episodes.indices.contains(target) {
            dragging = false
            commitSlide(to: target)
            return
        }
        dragCancelled()
        if direction == 1 { session.next() } else if direction == -1 { session.previous() }
    }

    private func dragCancelled() {
        guard dragging else { return }
        dragging = false
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { dragOffset = 0 }
        if scenePhase == .active || surface.pipActive { session.releaseGesture() }
    }

    /// Programmatic changes slide in portrait and switch in place in landscape, comments, and PiP.
    private func slide(to target: Int) {
        guard !sliding, !dragging, target != session.index, session.detail.episodes.indices.contains(target) else { return }
        // Keep playback in the same region while comments are open or the video is in full screen or PiP.
        if landscape || surface.pipActive || commentsVisible { session.load(index: target, startAt: 0); return }
        session.holdForGesture()
        commitSlide(to: target)
    }

    private func commitSlide(to target: Int) {
        let destination = target > session.index ? -pageHeight : pageHeight
        let duration = 0.32
        let animation = Animation.easeInOut(duration: duration)
        sliding = true
        slideTarget = target
        if #available(iOS 17, *) {
            withAnimation(animation) { dragOffset = destination } completion: {
                finishSlide(to: target)
            }
        } else {
            withAnimation(animation) { dragOffset = destination }
            // The animation completion overload starts with iOS 17. Keep the same slide duration on iOS 16.
            slideCompletionTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled else { return }
                slideCompletionTask = nil
                finishSlide(to: target)
            }
        }
    }

    private func finishSlide(to target: Int) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            session.load(index: target, startAt: 0)
            dragOffset = 0
            slideTarget = nil
            sliding = false
        }
        if scenePhase != .active || UIApplication.shared.applicationState == .background {
            session.suspend()
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 13) {
            Button {
                if manuallyFullScreen { exitFullScreen() }
                else {
                    session.stop()
                    if embedded { model.playback = nil } else { dismiss() }
                }
            } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 40, height: 44)
            }
            .accessibilityLabel(manuallyFullScreen ? "退出全屏" : "关闭播放器")

            VStack(alignment: .leading, spacing: 2) {
                Button(action: openDetail) {
                    HStack(spacing: 3) {
                        Text("剧集详情").font(.subheadline.weight(.semibold)).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("剧集详情，\(session.detail.drama.title)，第 \(visibleEpisode.index) 集")
                .accessibilityHint("打开短剧详情")
                .accessibilityIdentifier("player.dramaTitle")
                Text("第 \(visibleEpisode.index) 集 / \(session.detail.episodeCountLabel())")
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

            SleepTimerBadge(timer: session.sleepTimer) {
                moreSection = .timer
                moreVisible = true
            }
            #if targetEnvironment(macCatalyst)
            Button { windowPin.toggle() } label: {
                Image(systemName: windowPin.pinned ? "pin.fill" : "pin")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(windowPin.pinned ? model.appearance.accent : .white)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(windowPin.pinned ? "取消置顶" : "置顶窗口")
            .accessibilityIdentifier("player.pin")
            #endif
            Button {
                moreSection = nil
                moreVisible = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多设置")
            .accessibilityIdentifier("player.more")
        }
        .buttonStyle(.plain)
    }

    private var playerActions: some View {
        let favorited = model.isFavorite(session.detail.drama)
        let favoriteBusy = model.isFavoriteBusy(session.detail.drama)
        let initial = initialFavorite ?? favorited
        let favoriteDelta: Int64 = (favorited && !initial) ? 1 : ((!favorited && initial) ? -1 : 0)
        let baseFavorites = session.detail.favorites
        let displayFavorites = baseFavorites > 0 ? max(0, baseFavorites + favoriteDelta) : 0
        let favoriteText = SeriesMetricFormat.railCount(displayFavorites, fallback: favorited ? "已收藏" : "收藏")
        let currentEpisodeCommentCount = session.detail.episodes.indices.contains(session.index)
            ? session.detail.episodes[session.index].commentCount
            : 0
        let commentText = SeriesMetricFormat.railCount(currentEpisodeCommentCount, fallback: "评论")
        return VStack(spacing: 7) {
            Button { model.toggleFavorite(session.detail.drama) } label: {
                VStack(spacing: 3) {
                    if favoriteBusy {
                        ProgressView().tint(.white).frame(height: 28)
                    } else {
                        Image(systemName: favorited ? "star.fill" : "star")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(favorited ? .yellow : .white)
                            .frame(height: 28)
                    }
                    Text(favoriteText)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }.frame(minHeight: 48).frame(width: 52).contentShape(Rectangle())
            }
            .disabled(favoriteBusy)
            .accessibilityLabel(favorited ? "取消收藏" : "收藏")
            .accessibilityIdentifier("player.favorite")

            Button(action: openComments) {
                VStack(spacing: 3) {
                    Image(systemName: "bubble.left").font(.system(size: 24, weight: .semibold)).frame(height: 28)
                    Text(commentText)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }.frame(minHeight: 48).frame(width: 52).contentShape(Rectangle())
            }
            .accessibilityLabel("本集评论")
            .accessibilityIdentifier("player.episodeComments")
        }
        .shadow(color: .black.opacity(0.65), radius: 4, y: 1)
        .buttonStyle(.plain)
        .onAppear { initialFavorite = model.isFavorite(session.detail.drama) }
        .onChange(of: session.detail.drama.id) { _ in initialFavorite = model.isFavorite(session.detail.drama) }
    }

    private var preparationPanel: some View {
        VStack(spacing: 15) { ProgressView().tint(.white).scaleEffect(1.2); Text(session.stage).font(.subheadline); Text("正在准备首帧，无需等待整集下载").font(.caption2).foregroundStyle(.white.opacity(0.5)) }.padding(25).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 20))
    }

    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle").font(.largeTitle)
            Text(message).font(.subheadline).multilineTextAlignment(.center).lineLimit(5)
            HStack(spacing: 12) {
                Button(session.retrySeconds.map { "重试（\($0) 秒）" } ?? "重试", action: session.retry)
                    .monospacedDigit().buttonStyle(PrimaryCapsuleButtonStyle(tint: model.appearance.accent))
                Button("选择其他集") { session.pause(); episodesVisible = true }.buttonStyle(.bordered)
            }
            if session.retrySeconds != nil {
                Button("取消自动重试", action: session.pause).font(.footnote)
            }
        }.padding(16).background(PlayerPanelSkin.card(model.appearance.accent, dark: model.isDark), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(PlayerPanelSkin.border(model.appearance.accent, dark: model.isDark), lineWidth: 1))
    }

    private func landscapeBottomBar(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 13) {
            HStack(spacing: 10) {
                Text(timeLabel(session.scrubbing ? session.previewPosition : session.position)).font(.caption.monospacedDigit()).frame(minWidth: 36)
                ThinPortraitSeekBar(
                    value: session.scrubbing ? session.previewPosition : session.position,
                    duration: session.duration,
                    enabled: session.duration > 0 && session.error == nil,
                    onScrubChanged: { next in
                        if !session.scrubbing { session.setSeeking(true) }
                        session.previewPosition = next
                    },
                    onScrubEnded: { next in
                        session.previewPosition = next
                        if session.scrubbing { session.setSeeking(false) }
                    }
                ).frame(maxWidth: .infinity)
                Text(timeLabel(session.duration)).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).frame(minWidth: 36)
            }
            // 底部控制层所有按钮统一高度 28（原尺寸缩小 30%），宽度随内容自适应（左右各 4pt 内边距）。
            let controlHeight: CGFloat = 28
            let buttonPad: CGFloat = 4
            let controlFont = Font.system(size: 10.5, weight: .semibold)
            let glyphFont = Font.system(size: 11.9, weight: .semibold)
            // 图标与文字视觉放大 1.2 倍；scaleEffect 不参与布局，按钮区域宽度与底栏高度保持不变。
            let glyphScale: CGFloat = 1.2
            // 间距自适应：宽度足够时保持 28（弹幕设置→倍速额外 +10）；宽度不足时按比例压缩，保证所有按钮完整显示。
            // 横竖屏共用同一套布局，仅横屏多出左侧的 上一集/播放/下一集，并把剩余空间放在左右两组之间。
            PlayerBottomBarLayout(flexibleGapAfter: landscape ? 2 : nil,
                                  extraGapAfter: landscape ? 4 : 1,
                                  alignsTrailing: !landscape) {
                if landscape {
                    Button(action: session.previous) { Image(systemName: "backward.end.fill").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.disabled(session.index == 0).accessibilityLabel("上一集")
                    Button(action: session.toggle) { Image(systemName: session.isPlaying ? "pause.fill" : "play.fill").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.disabled(session.player == nil).accessibilityLabel(session.isPlaying ? "暂停" : "播放")
                    Button(action: session.next) { Image(systemName: "forward.end.fill").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.disabled(session.index + 1 >= session.detail.episodes.count).accessibilityLabel("下一集")
                }
                DanmakuToggleButton(enabled: model.danmaku.enabled,
                    onToggle: { var next = model.danmaku; next.enabled.toggle(); session.app.setDanmaku(next) })
                    .scaleEffect(glyphScale)
                Button { speedsVisible = true } label: { Text(PlaybackSpeed.label(model.speed)).font(controlFont).lineLimit(1).fixedSize().scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("播放倍速").accessibilityValue(PlaybackSpeed.label(model.speed)).accessibilityIdentifier("player.speed")
                Button { episodesVisible = true } label: { Label("选集", systemImage: "square.grid.2x2").font(controlFont).lineLimit(1).fixedSize().scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityIdentifier("player.episodes")
                Button(action: togglePlaybackMode) {
                    HStack(spacing: 2) {
                        Image(systemName: model.playbackMode.toggleSymbol)
                        Text(model.playbackMode.toggleText)
                    }
                    .font(controlFont)
                    .lineLimit(1)
                    .fixedSize()
                    .scaleEffect(glyphScale)
                    .frame(height: controlHeight)
                    .padding(.horizontal, buttonPad)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(model.playbackMode.toggleLabel)
                .accessibilityIdentifier("player.toggleMode")
                #if targetEnvironment(macCatalyst)
                Button(action: { MacWindowFullScreen.resize(scale: 0.8) }) { Image(systemName: "minus.magnifyingglass").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("缩小窗口").accessibilityIdentifier("player.windowZoomOut")
                Button(action: { MacWindowFullScreen.resize(scale: 1.2) }) { Image(systemName: "plus.magnifyingglass").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("放大窗口").accessibilityIdentifier("player.windowZoomIn")
                Button(action: { MacWindowFullScreen.toggle() }) { Image(systemName: "arrow.up.left.and.arrow.down.right").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("全屏").accessibilityIdentifier("player.macFullScreen")
                #else
                if landscape {
                    Button(action: exitFullScreen) { Image(systemName: "arrow.down.right.and.arrow.up.left").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("退出全屏").accessibilityIdentifier("player.exitFullScreen")
                } else {
                    Button(action: enterFullScreen) { Image(systemName: "arrow.up.left.and.arrow.down.right").font(glyphFont).scaleEffect(glyphScale).frame(height: controlHeight).padding(.horizontal, buttonPad).contentShape(Rectangle()) }.accessibilityLabel("全屏观看").accessibilityIdentifier("player.fullScreen")
                }
                #endif
            }
            .buttonStyle(.plain)
        }
    }

    private func togglePlaybackMode() {
        model.playbackMode = model.playbackMode == .immersive ? .traditional : .immersive
    }

    private func startPendingSeason() {
        guard let pendingSeason else { return }
        self.pendingSeason = nil
        guard model.playback?.id == requestID, pendingSeason.owner == account.playbackToken,
              !session.offlineOnly, !surface.pipActive, !surface.pipStarting else { return }
        // Save this season against its own drama before looking up the new season's progress.
        session.stop()
        model.play(pendingSeason.detail)
    }

    private var episodeSheet: some View {
        EpisodeSelectionGrid(model: model, detail: session.detail, selected: session.index,
                             inPlayer: true, offlineOnly: session.offlineOnly, scrolls: false,
                             selectSeason: { detail in
            pendingSeason = SeasonPlayback(detail: detail, owner: account.playbackToken)
            episodesVisible = false
        }) { index in
            episodesVisible = false
            if index != session.index { session.go(to: index) }
            else if session.error != nil { session.retry() }
        }
    }

    private func commentsPanel(side: Bool) -> some View {
        let episode = session.episode
        return EpisodeCommentsPanel(seriesID: session.detail.drama.id, episodeID: episode.id,
                                    episodeNumber: episode.index, side: side, onClose: closeComments)
            .id(episode.id)
            .environmentObject(model)
            .environmentObject(library)
    }

    /// The same page the library and home open, themed like them rather than like the dark player.
    private var detailSheet: some View {
        NavigationStack {
            DetailView(drama: session.detail.drama)
                .toolbarBackground(.hidden, for: .navigationBar)
        }
        .environment(\.embeddedPanelTheme, ThemeColors.panel(accent: model.appearance.accent, dark: model.isDark))
        .environment(\.embeddedDetailDepth, 0)
        .tint(model.appearance.accent)
    }

    private var moreSheet: some View {
        PlayerMoreSheet(
            model: model,
            session: session,
            sleepTimer: session.sleepTimer,
            pipPossible: surface.pipPossible,
            pipActive: surface.pipActive,
            portraitImmersive: !landscape && portraitImmersive,
            isPortrait: !landscape,
            section: $moreSection,
            onTogglePiP: {
                if surface.pipActive { surface.stopPictureInPicture() }
                else { surface.startPictureInPicture() }
            },
            onCleanScreen: {
                if landscape {
                    setChrome(true)
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if portraitImmersive {
                            portraitImmersive = false
                            setChrome(false)
                            session.showNotice("已退出竖屏沉浸")
                        } else {
                            portraitImmersive = true
                            setChrome(true)
                            session.showNotice("已进入竖屏沉浸，双指捏合退出")
                        }
                    }
                }
            },
            onDismiss: { moreVisible = false }
        )
    }

}

private struct SeasonPlayback {
    let detail: DramaDetail
    let owner: UUID
}

/// Both library channels can open a picker without starting the player or touching watch progress.
/// 沉浸播放页强制深色；嵌入主窗口时只让播放器自身用深色，不改变主窗口外观。
private struct PlayerColorScheme: ViewModifier {
    let embedded: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if embedded { content.environment(\.colorScheme, .dark) }
        else { content.preferredColorScheme(.dark) }
    }
}

struct LibraryEpisodeSheet: View {
    let drama: Drama
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var account = AccountService.shared
    @State private var detail: DramaDetail?
    @State private var error: String?
    @State private var attempt = 0
    @State private var pendingIndex: Int?
    @State private var pendingSeason: SeasonPlayback?

    var body: some View {
        NavigationStack {
            Group {
                if let detail {
                    let selected = model.visibleHistory.first { $0.id == drama.id }?.resumeIndex(in: detail.episodes) ?? 0
                    EpisodeSelectionGrid(model: model, detail: detail, selected: selected, inPlayer: false, selectSeason: { season in
                        pendingSeason = SeasonPlayback(detail: season, owner: account.playbackToken)
                        dismiss()
                    }) { index in
                        pendingIndex = index
                        dismiss()
                    }
                } else if let error {
                    FailureView(message: error) { attempt += 1 }.padding(20)
                } else {
                    ProgressView("正在获取选集…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appBackground(model.appearance)
            .navigationTitle(detail?.episodeCountLabel("全部") ?? "选集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: attempt) {
            error = nil
            let owner = account.historyOwner
            do {
                let loaded = try await model.libraryDetail(drama)
                guard !Task.isCancelled, owner == account.historyOwner else { return }
                model.updateFollowingDetail(loaded)
                detail = loaded
            } catch {
                if !Task.isCancelled { self.error = friendlyError(error) }
            }
        }
        .onChange(of: account.historyOwner) { _ in pendingIndex = nil; pendingSeason = nil; dismiss() }
        .onDisappear {
            // Wait for the sheet to close before the root presents its full-screen player.
            if let pendingSeason {
                self.pendingSeason = nil
                if account.playbackToken == pendingSeason.owner { model.playFromLibrary(pendingSeason.detail) }
                return
            }
            guard let detail, let index = pendingIndex else { return }
            pendingIndex = nil
            model.playFromLibrary(detail, index: index)
        }
    }
}

private struct EpisodeSelectionGrid: View {
    @ObservedObject var model: AppModel
    let detail: DramaDetail
    let selected: Int
    let inPlayer: Bool
    var offlineOnly = false
    var scrolls = true
    let selectSeason: (DramaDetail) -> Void
    let select: (Int) -> Void
    @ObservedObject private var account = AccountService.shared
    @State private var related: [RelatedWork] = []

    var body: some View {
        let colors = inPlayer ? ThemeColors.panel(accent: model.appearance.accent, dark: model.isDark) : model.appearance
        let baseline = model.followingEntry(for: detail.drama.id)?.baseline
        let grid = VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(detail.drama.title).font(.headline).foregroundStyle(colors.ink).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if detail.episodes.indices.contains(selected) {
                        Text("第 \(detail.episodes[selected].index) 集").font(.caption)
                            .foregroundStyle(colors.muted).fixedSize()
                    }
                }
                if !offlineOnly {
                    SeasonSelector(model: model, detail: detail, works: related, colors: colors, idleStroked: true, onPlay: selectSeason)
                        .id(detail.drama.id)
                    FollowSeriesRow(model: model, detail: detail, colors: colors)
                        .id(account.historyOwner)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 6)], spacing: 6) {
                    ForEach(Array(detail.episodes.enumerated()), id: \.element.id) { index, episode in
                        let current = index == selected
                        Button { select(index) } label: {
                            Text("\(episode.index)").font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                                .foregroundStyle(current ? colors.onAccent : colors.accent)
                                .background(current ? colors.accent : Color.clear,
                                            in: RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                                    .stroke(current ? Color.clear : colors.accent, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .episodeMarker(episode, newAfter: baseline, color: current ? .white : colors.accent)
                    }
                }
        }
        .padding(14)
        return Group {
            if scrolls { ScrollView { grid } } else { grid }
        }
        .background(inPlayer ? Color.clear : colors.background)
        .task(id: detail.drama.id) {
            if !offlineOnly { await loadRelatedWorks(for: detail.drama.id, into: $related) }
        }
    }
}

private struct SeekDragBadge: View {
    @EnvironmentObject private var model: AppModel
    let target: Double
    let duration: Double
    let delta: Double
    var body: some View {
        VStack(spacing: 4) {
            Text("\(timeLabel(target)) / \(timeLabel(duration))").font(.title3.weight(.semibold).monospacedDigit())
            Text("\(delta >= 0 ? "快进" : "快退") \(Int(abs(delta))) 秒").font(.caption).foregroundStyle(.white.opacity(0.75))
        }.padding(.horizontal, 20).padding(.vertical, 12).background(PlayerPanelSkin.card(model.appearance.accent), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine).accessibilityIdentifier("player.dragSeek")
    }
}

private struct EpisodePlaceholder: View {
    let number: Int
    let title: String
    var body: some View {
        VStack(spacing: 6) {
            Text("第 \(number) 集").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white.opacity(0.78))
            Text(title).font(.system(size: 13)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
        }.padding(.horizontal, 40).accessibilityHidden(true)
    }
}

private struct VideoGestureView: UIViewRepresentable {
    let enabled: Bool
    let landscape: Bool
    let canSeek: Bool
    let gestureSettings: PlayerGestureSettings
    /// Where the tap landed across the picture, 0 at the left edge and 1 at the right.
    let tap: (CGFloat) -> Void
    /// 鼠标进入画面或移动时把控制层拉回来，不用点击。
    let pointerEntered: () -> Void
    let pointerMoved: () -> Void
    /// 鼠标离开窗口，控制层立即收起。
    let pointerExited: () -> Void
    let holdBegan: () -> Void
    let holdEnded: () -> Void
    let dragChanged: (CGFloat, Bool) -> Void
    let dragEnded: (CGFloat, CGFloat, CGFloat, Bool) -> Void
    let dragCancelled: () -> Void
    /// A sideways drag as a fraction of the width, negative to the left.
    let seekBegan: () -> Void
    let seekChanged: (CGFloat) -> Void
    let seekEnded: (CGFloat) -> Void
    let seekCancelled: () -> Void
    let portraitEpisodeDirection: (Int) -> Void
    /// Wheel scrolling steps episodes in either layout, so it ignores the portrait-only rule.
    let wheelEpisodeDirection: (Int) -> Void
    /// Landscape vertical swipe for brightness or volume.
    let landscapeVerticalBegan: (LandscapeGestureKind) -> Void
    let landscapeVerticalChanged: (LandscapeGestureKind, CGFloat) -> Void
    let landscapeVerticalEnded: () -> Void
    let landscapeVerticalCancelled: () -> Void
    /// true for fingers moving apart, false for fingers moving together. Fires once per gesture.
    let pinched: (Bool) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let view = PointerHostView(); view.backgroundColor = .clear
        view.pointerDelegate = context.coordinator
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hold(_:))); hold.minimumPressDuration = 0.35; hold.allowableMovement = 18; hold.delegate = context.coordinator
        // 单击直接暂停/播放，不必等双击判定失败；控制层显隐交给悬停。
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))); tap.require(toFail: hold)
        // Portrait vertical pan drives episode paging; landscape pan follows the configured action.
        // Hold and pan are mutually exclusive via delegate checks so 2× acceleration and drag gestures never overlap.
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned(_:))); pan.maximumNumberOfTouches = 1; pan.delegate = context.coordinator
        // Trackpad and mouse wheel scrolling arrives as scroll events, not touches, so the pan
        // above never sees it. This one turns a vertical scroll into an episode step.
        let wheel = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.wheeled(_:)))
        wheel.allowedScrollTypesMask = [.discrete, .continuous]
        wheel.delegate = context.coordinator
        wheel.cancelsTouchesInView = false
        pan.allowedScrollTypesMask = []
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinchChanged(_:)))
        context.coordinator.holdRecognizer = hold
        context.coordinator.panRecognizer = pan
        context.coordinator.wheelRecognizer = wheel
        let hover = UIHoverGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hovered(_:)))
        hover.cancelsTouchesInView = false
        let recognizers: [UIGestureRecognizer] = [hold, tap, pan, pinch, wheel, hover]
        recognizers.forEach { $0.isEnabled = enabled; view.addGestureRecognizer($0) }
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        uiView.gestureRecognizers?.forEach { if $0.isEnabled != enabled { $0.isEnabled = enabled } }
    }
    /// Only the session is told: this runs while SwiftUI tears the player screen down, and writing the screen's
    /// `@State` from here aborts on iOS 18 as an exclusive-access conflict (issue #6). The session's stop covers the rest.
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.parent.holdEnded()
        uiView.gestureRecognizers?.forEach { $0.isEnabled = false }
        uiView.gestureRecognizers?.forEach { uiView.removeGestureRecognizer($0) }
    }
    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate, UIPointerInteractionDelegate {
        var parent: VideoGestureView
        weak var holdRecognizer: UILongPressGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var wheelRecognizer: UIPanGestureRecognizer?
        private var wheelConsumed = true
        private var lastWheelStep: TimeInterval = 0
        private var pinchDecided = false
        /// Where the finger was when the hold began, then where the seek began once it moved past the threshold.
        private var holdAnchorX: CGFloat?
        private var holdSeeking = false
        private var portraitSeeking = false
        private var activeLandscapeKind: LandscapeGestureKind?
        init(_ parent: VideoGestureView) { self.parent = parent }
        @objc func pinchChanged(_ gesture: UIPinchGestureRecognizer) {
            if gesture.state == .began { pinchDecided = false }
            guard gesture.state == .changed, !pinchDecided, gesture.scale >= 1.18 || gesture.scale <= 0.85 else { return }
            pinchDecided = true
            parent.pinched(gesture.scale > 1)
        }
        @objc func tapped(_ gesture: UITapGestureRecognizer) { if let x = fraction(gesture) { parent.tap(x) } }
        /// 悬停事件约每 25ms 一次，压到 200ms：静止判定精度够用，也免得播放页反复重算。
        private var lastPointerReveal: TimeInterval = 0
        private func notePointerMovement() {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastPointerReveal > 0.2 else { return }
            lastPointerReveal = now
            parent.pointerMoved()
        }
        @objc func hovered(_ gesture: UIHoverGestureRecognizer) {
            guard gesture.state == .began || gesture.state == .changed else { return }
            notePointerMovement()
        }
        /// 挂在窗口上，所以指针在任意控件上移动都算，不会因为压在按钮上就断掉静止计时。
        func pointerInteraction(_ interaction: UIPointerInteraction, regionFor request: UIPointerRegionRequest, defaultRegion: UIPointerRegion) -> UIPointerRegion? {
            notePointerMovement()
            return defaultRegion
        }
        func pointerInteraction(_ interaction: UIPointerInteraction, didEnter region: UIPointerRegion) { parent.pointerEntered() }
        func pointerInteraction(_ interaction: UIPointerInteraction, willExit region: UIPointerRegion, animator: UIPointerInteractionAnimating) { parent.pointerExited() }
        private func fraction(_ gesture: UIGestureRecognizer) -> CGFloat? {
            guard let view = gesture.view, view.bounds.width > 0 else { return nil }
            return gesture.location(in: view).x / view.bounds.width
        }
        /// Holding plays at 2×; moving sideways past a small threshold while still holding ends the 2× and moves the progress.
        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 0 else { return }
            let x = gesture.location(in: view).x
            switch gesture.state {
            case .began:
                holdAnchorX = x; holdSeeking = false
                parent.holdBegan()
            case .changed:
                guard let anchor = holdAnchorX else { return }
                if !holdSeeking {
                    guard abs(x - anchor) > Self.seekThreshold else { return }
                    holdSeeking = true; holdAnchorX = x
                    parent.holdEnded()
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                parent.seekChanged((x - (holdAnchorX ?? x)) / view.bounds.width)
            case .ended:
                if holdSeeking { parent.seekEnded((x - (holdAnchorX ?? x)) / view.bounds.width) } else { parent.holdEnded() }
                holdAnchorX = nil; holdSeeking = false
            case .cancelled, .failed:
                if holdSeeking { parent.seekCancelled() }
                parent.holdEnded()
                holdAnchorX = nil; holdSeeking = false
            default: break
            }
        }
        static let seekThreshold: CGFloat = 10
        /// A vertical scroll from a mouse wheel or trackpad steps one episode, never more.
        @objc func wheeled(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            switch gesture.state {
            case .began:
                wheelConsumed = false
                gesture.setTranslation(.zero, in: view)
            case .changed, .ended:
                guard !wheelConsumed else { return }
                let travel = gesture.translation(in: view).y
                guard abs(travel) >= 48 else { return }
                // One notch can arrive as several gestures; a cooldown keeps it to a single step.
                let now = ProcessInfo.processInfo.systemUptime
                guard now - lastWheelStep >= 0.45 else { return }
                lastWheelStep = now
                wheelConsumed = true
                UISelectionFeedbackGenerator().selectionChanged()
                parent.wheelEpisodeDirection(travel < 0 ? 1 : -1)
            default:
                break
            }
        }

        @objc func panned(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            if let kind = activeLandscapeKind {
                switch kind {
                case .horizontalSeek:
                    let width = max(view.bounds.width, 1)
                    switch gesture.state {
                    case .began:
                        gesture.setTranslation(.zero, in: view)
                        UISelectionFeedbackGenerator().selectionChanged()
                        parent.seekBegan()
                    case .changed:
                        parent.seekChanged(gesture.translation(in: view).x / width)
                    case .ended:
                        parent.seekEnded(gesture.translation(in: view).x / width)
                        activeLandscapeKind = nil
                    case .cancelled, .failed:
                        parent.seekCancelled()
                        activeLandscapeKind = nil
                    default: break
                    }
                case .switchEpisode:
                    pageDrag(gesture, in: view, landscape: true)
                    if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
                        activeLandscapeKind = nil
                    }
                case .brightness, .volume:
                    switch gesture.state {
                    case .began:
                        gesture.setTranslation(.zero, in: view)
                        parent.landscapeVerticalBegan(kind)
                    case .changed:
                        parent.landscapeVerticalChanged(kind, gesture.translation(in: view).y)
                    case .ended:
                        parent.landscapeVerticalEnded()
                        activeLandscapeKind = nil
                    case .cancelled, .failed:
                        parent.landscapeVerticalCancelled()
                        activeLandscapeKind = nil
                    default: break
                    }
                }
                return
            }
            if portraitSeeking {
                let width = max(view.bounds.width, 1)
                let height = max(view.bounds.height, 1)
                let translation = gesture.translation(in: view)
                switch gesture.state {
                case .began:
                    gesture.setTranslation(.zero, in: view)
                    UISelectionFeedbackGenerator().selectionChanged()
                    parent.seekBegan()
                case .changed:
                    parent.seekChanged(translation.x / width)
                case .ended:
                    portraitSeeking = false
                    switch PlayerGestureRules.portraitSeekOutcome(dx: Double(translation.x), dy: Double(translation.y), height: Double(height)) {
                    case .commitSeek:
                        parent.seekEnded(translation.x / width)
                    case .cancelSeek:
                        parent.seekCancelled()
                    case .switchEpisode(let direction):
                        parent.seekCancelled()
                        parent.portraitEpisodeDirection(direction)
                    }
                case .cancelled, .failed:
                    portraitSeeking = false
                    parent.seekCancelled()
                default: break
                }
                return
            }
            pageDrag(gesture, in: view, landscape: false)
        }

        private func pageDrag(_ gesture: UIPanGestureRecognizer, in view: UIView, landscape: Bool) {
            switch gesture.state {
            case .began, .changed: parent.dragChanged(gesture.translation(in: view).y, landscape)
            case .ended:
                let translation = gesture.translation(in: view)
                parent.dragEnded(translation.x, translation.y, gesture.velocity(in: view).y, landscape)
            case .cancelled, .failed: parent.dragCancelled()
            default: break
            }
        }
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gesture === wheelRecognizer { return false }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === wheelRecognizer {
                // A wide window puts the player in its landscape layout while the content is
                // still a portrait short drama, so the wheel steps episodes either way.
                return parent.enabled
            }
            if gestureRecognizer === holdRecognizer {
                return (panRecognizer?.state ?? .possible) == .possible
            }
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let holdState = holdRecognizer?.state ?? .possible
            guard holdState == .possible || holdState == .failed else { return false }
            // A second finger makes this a pinch rather than a page drag or a landscape adjustment.
            guard pan.numberOfTouches <= 1 else { return false }
            let translation = pan.translation(in: view)
            if !parent.landscape {
                activeLandscapeKind = nil
                let velocity = pan.velocity(in: view)
                let motion = max(abs(translation.x), abs(translation.y)) > 1 ? translation : velocity
                if abs(motion.y) > abs(motion.x) {
                    portraitSeeking = false
                    return true
                }
                // Deliberate sideways swipe in portrait enters seek preview (avoiding top/bottom system edge zones).
                guard holdState == .possible, parent.canSeek, abs(velocity.x) >= abs(velocity.y) * 1.5 else {
                    portraitSeeking = false
                    return false
                }
                let boundsView = view.window ?? view
                let loc = view.convert(pan.location(in: view), to: boundsView)
                let safe = boundsView.safeAreaInsets
                let allowedY = loc.y >= max(safe.top + 12, 44) && loc.y <= boundsView.bounds.height - max(safe.bottom + 8, 32)
                portraitSeeking = allowedY
                return allowedY
            }
            portraitSeeking = false
            let location = pan.location(in: view)
            let startInView = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            let boundsView = view.window ?? view
            let startInBounds = view.convert(startInView, to: boundsView)
            let safe = boundsView.safeAreaInsets
            guard PlayerGestureRules.mayStartLandscapeDrag(
                downX: Double(startInBounds.x),
                downY: Double(startInBounds.y),
                width: Double(boundsView.bounds.width),
                height: Double(boundsView.bounds.height),
                leftEdge: Double(max(safe.left, 20)),
                rightEdge: Double(max(safe.right, 20)),
                topEdge: Double(max(safe.top + 12, 44)),
                bottomEdge: Double(max(safe.bottom + 8, 32))
            ) else {
                activeLandscapeKind = nil
                return false
            }
            let velocity = pan.velocity(in: view)
            let useTranslation = abs(translation.x) > 1 || abs(translation.y) > 1
            let dx = useTranslation ? Double(translation.x) : Double(velocity.x)
            let dy = useTranslation ? Double(translation.y) : Double(velocity.y)
            guard let kind = PlayerGestureRules.resolveLandscapeGestureKind(
                downX: Double(startInBounds.x),
                width: Double(boundsView.bounds.width),
                dx: dx,
                dy: dy,
                settings: parent.gestureSettings
            ), holdState == .possible || kind == .switchEpisode else {
                activeLandscapeKind = nil
                return false
            }
            if kind == .horizontalSeek && !parent.canSeek {
                activeLandscapeKind = nil
                return false
            }
            activeLandscapeKind = kind
            return true
        }
    }
}


private struct PlayerLoadingPhase: Equatable {
    let ticket: UUID
    let rendered: Bool
}

/// The player owns the timer. Rebuilding the screen must not replace it with a new session's timer.
private struct SleepTimerBadge: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var timer: SleepTimerController
    let open: () -> Void

    var body: some View {
        if let badge = timer.badgeText {
            Button(action: open) {
                Label(badge, systemImage: "moon.zzz.fill")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(model.appearance.accent)
                    .padding(.horizontal, 9).frame(height: 34)
                    .playerCapsule(accent: model.appearance.accent).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("定时关闭，\(badge)")
            .accessibilityIdentifier("player.sleepTimerBadge")
        }
    }
}

private extension View {
    func playerCapsule(accent: Color) -> some View {
        background(PlayerPanelSkin.card(accent), in: Capsule())
            .overlay(Capsule().stroke(PlayerPanelSkin.border(accent), lineWidth: 1))
    }
}





/// 把 UIPointerInteraction 挂到整个窗口上：指针在任意控件上移动、离开窗口都能收到，
/// 不会因为压在按钮上就被判成"离开了画面"。
final class PointerHostView: UIView {
    weak var pointerDelegate: UIPointerInteractionDelegate?
    private weak var hostWindow: UIWindow?
    private var installed: UIPointerInteraction?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else {
            if let installed { hostWindow?.removeInteraction(installed) }
            installed = nil; hostWindow = nil
            return
        }
        guard installed == nil, let pointerDelegate else { return }
        let interaction = UIPointerInteraction(delegate: pointerDelegate)
        window.addInteraction(interaction)
        hostWindow = window
        installed = interaction
    }
}

/// 播放页统一浮层：点遮罩即关，ultraThinMaterial 采样下方画面做轻微模糊。
private enum PlayerPanelAnchor {
    case topLeading, topTrailing, bottomTrailing

    var alignment: Alignment {
        switch self {
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomTrailing: return .bottomTrailing
        }
    }

    var unitPoint: UnitPoint {
        switch self {
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomTrailing: return .bottomTrailing
        }
    }
}

/// 播放页统一浮层：贴在按钮所在的角出现，点遮罩即关，ultraThinMaterial 采样画面做轻微模糊。
private struct PlayerPanelShell<Content: View>: View {
    @Binding var isPresented: Bool
    var anchor: PlayerPanelAnchor = .bottomTrailing
    var title: String?
    var preferredHeight: CGFloat?
    var maxHeightRatio: CGFloat = 0.66
    var maxWidth: CGFloat = 360
    /// 内容可能超出上限的面板（选集、详情）才需要外层滚动；设置类面板贴内容高度。
    var scrolling = false
    /// 自带高度布局的内容（如带 GeometryReader 的详情页）：直接给有界高度，不套 ScrollView。
    var fillsHeight = false
    /// 宽度贴内容（如更多设置侧排按钮）：不强制面板宽度，取内容自然宽度。
    var fitsWidth = false
    @ViewBuilder var content: () -> Content
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 0

    /// 浮窗深浅色跟随 app 外观，背景用对应模式的边栏颜色。
    private var panelScheme: ColorScheme { model.isDark ? .dark : .light }

    private var panelTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: anchor.unitPoint).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: anchor.alignment) {
                if isPresented {
                    Button { isPresented = false } label: {
                        // 遮罩不改变画面：只负责接住「点外部关闭」的点击
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .accessibilityLabel("关闭面板")

                    panel(in: geo.size)
                        .transition(panelTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? .linear(duration: 0.12)
                       : (isPresented ? .spring(response: 0.31, dampingFraction: 0.88) : .easeOut(duration: 0.16)),
                       value: isPresented)
        }
        .allowsHitTesting(isPresented)
        .accessibilityHidden(!isPresented)
    }

    private func panel(in size: CGSize) -> some View {
        let target = min(preferredHeight ?? size.height * maxHeightRatio, max(size.height - 96, 200))
        return VStack(spacing: 0) {
            if let title {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PlayerPanelSkin.ink(dark: model.isDark))
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 2)
            }
            Group {
                if fillsHeight {
                    // ScrollView 会给子视图无界高度，GeometryReader 会塌成 0；有界高度才量得出布局
                    content()
                        .frame(maxWidth: .infinity)
                        .frame(height: target)
                } else if scrolling {
                    // 滚动面板按内容实际高度收缩，只有超过上限才滚动，避免少量内容下方大片空白。
                    let visibleHeight = contentHeight > 0 ? min(contentHeight, target) : target
                    ScrollView {
                        content()
                            .background(GeometryReader { proxy in
                                Color.clear.preference(key: PanelContentHeightKey.self, value: proxy.size.height)
                            })
                    }
                    .frame(height: visibleHeight)
                    .onPreferenceChange(PanelContentHeightKey.self) { contentHeight = $0 }
                } else {
                    // 设置类面板：只取内容自然高度，不吃高度提案
                    content()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: fitsWidth ? nil : .infinity)
        }
        .environment(\.colorScheme, panelScheme)
        .fixedSize(horizontal: fitsWidth, vertical: false)
        .frame(width: fitsWidth ? nil : min(size.width - 24, maxWidth))
        .background(model.appearance.sidebar)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
        .padding(10)
    }

}

private struct PanelContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}


#if targetEnvironment(macCatalyst)
/// 通过 AppKit 运行时切换当前 NSWindow 的 macOS 系统全屏；Catalyst 没有公开的对应 API。
@MainActor
enum MacWindowFullScreen {
    /// 当前 key 窗口（Mac Catalyst 下就是承载 App 的 NSWindow）。
    static func currentWindow() -> AnyObject? {
        guard let appClass = NSClassFromString("NSApplication") else { return nil }
        let sharedSel = NSSelectorFromString("sharedApplication")
        typealias SharedFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        let sharedIMP = class_getMethodImplementation(object_getClass(appClass), sharedSel)
        guard let app = unsafeBitCast(sharedIMP, to: SharedFn.self)(appClass, sharedSel) else { return nil }
        var target = app.value(forKey: "keyWindow") ?? app.value(forKey: "mainWindow")
        if target == nil { target = (app.value(forKey: "windows") as? [AnyObject])?.first }
        return target as AnyObject?
    }

    static func toggle() {
        guard let window = currentWindow() else { return }
        let sel = NSSelectorFromString("toggleFullScreen:")
        typealias ToggleFn = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let toggleIMP = class_getMethodImplementation(type(of: window), sel)
        unsafeBitCast(toggleIMP, to: ToggleFn.self)(window, sel, nil)
    }

    /// 置顶窗口：NSWindow.level 设为 NSFloatingWindowLevel(3)；取消时恢复 NSNormalWindowLevel(0)。
    static func setPinned(_ pinned: Bool) {
        guard let window = currentWindow() else { return }
        let sel = NSSelectorFromString("setLevel:")
        typealias LevelFn = @convention(c) (AnyObject, Selector, Int) -> Void
        let imp = class_getMethodImplementation(type(of: window), sel)
        unsafeBitCast(imp, to: LevelFn.self)(window, sel, pinned ? 3 : 0)
    }

    /// 启动时把主窗口（推荐页）规范为 16:9 比例，只执行一次；之后推荐页/传统模式不再自动改窗口。
    private static var normalizedHomeAspect = false
    static func normalizeHomeAspect() {
        guard !normalizedHomeAspect else { return }
        normalizedHomeAspect = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let window = currentWindow(), let value = window.value(forKey: "frame") as? NSValue else { return }
            let frame = value.cgRectValue
            let ratio = 16.0 / 9.0
            guard frame.width > 64, frame.height > 64, abs(frame.width / frame.height - ratio) / ratio >= 0.01 else { return }
            let screenWidth = UIScreen.main.bounds.width
            let width = (frame.width >= 900 ? frame.width : min(1280, max(960, screenWidth - 80))).rounded()
            let height = (width / ratio).rounded()
            let x = (frame.midX - width / 2).rounded()
            let y = (frame.midY - height / 2).rounded()
            window.setValue(NSValue(cgRect: CGRect(x: x, y: y, width: width, height: height)), forKey: "frame")
        }
    }

    /// 以窗口中心为锚点等比缩放：放大 ×1.2，缩小 ×0.8。
    static func resize(scale: CGFloat) {
        guard let window = currentWindow(), let value = window.value(forKey: "frame") as? NSValue else { return }
        let frame = value.cgRectValue
        guard frame.width > 0, frame.height > 0 else { return }
        let size = CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        let origin = CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2)
        window.setValue(NSValue(cgRect: CGRect(origin: origin, size: size)), forKey: "frame")
    }
}

/// 播放控制层置顶按钮的全局状态（窗口级）。
@MainActor
final class WindowPinState: ObservableObject {
    static let shared = WindowPinState()
    @Published private(set) var pinned = false

    func toggle() {
        pinned.toggle()
        MacWindowFullScreen.setPinned(pinned)
    }
}

/// Translucent strip marking the window's draggable top frame in the player overlay.
private struct WindowDragBar: View {
    let title: String
    let episode: String
    let height: CGFloat
    var centerTitle: Bool = false

    var body: some View {
        Rectangle()
            .fill(Color.black.opacity(0.28))
            .frame(height: height)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.16)).frame(height: 0.5)
            }
            .overlay {
                Text("\(title) \(episode)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .padding(.leading, centerTitle ? 0 : 90)
                    .padding(.trailing, centerTitle ? 0 : 14)
                    .padding(.horizontal, centerTitle ? 90 : 0)
                    .frame(maxWidth: .infinity, alignment: centerTitle ? .center : .leading)
                    .frame(maxHeight: height, alignment: .center)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif


/// 播放器底部控制层自适应间距布局：优先保持最大间距 28（弹幕设置→倍速额外 +10）；
/// 宽度不足时按比例压缩间距，保证按钮不被裁切。横屏把多余宽度放到「播放组 / 其余按钮」之间，
/// 竖屏整体靠右对齐。
struct PlayerBottomBarLayout: Layout {
    var maxSpacing: CGFloat = 28
    var extraGap: CGFloat = 10
    var flexibleGapAfter: Int? = nil
    var extraGapAfter: Int? = nil
    var alignsTrailing = false
    var minSpacing: CGFloat = 2

    private func sizes(_ subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = sizes(subviews)
        let n = s.count
        let sum = s.reduce(0) { $0 + $1.width }
        let natural = sum + CGFloat(max(n - 1, 0)) * maxSpacing + (n > 1 ? extraGap : 0)
        return CGSize(width: proposal.width ?? natural, height: s.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = sizes(subviews)
        let n = s.count
        guard n > 0 else { return }
        let sum = s.reduce(0) { $0 + $1.width }
        let natural = sum + CGFloat(max(n - 1, 0)) * maxSpacing + (n > 1 ? extraGap : 0)
        var base: CGFloat
        var extra: CGFloat
        var leftover: CGFloat = 0
        if bounds.width >= natural {
            base = maxSpacing
            extra = n > 1 ? extraGap : 0
            leftover = bounds.width - natural
        } else {
            let weight = CGFloat(max(n - 1, 0)) + (n > 1 ? extraGap / maxSpacing : 0)
            let raw = weight > 0 ? (bounds.width - sum) / weight : 0
            base = min(maxSpacing, max(minSpacing, raw))
            extra = base * extraGap / maxSpacing
        }
        let gaps = CGFloat(max(n - 1, 0)) * base + (n > 1 ? extra : 0)
        var x: CGFloat
        if flexibleGapAfter == nil && alignsTrailing {
            x = bounds.maxX - sum - gaps
        } else {
            x = bounds.minX
        }
        for i in 0..<n {
            let size = s[i]
            subviews[i].place(at: CGPoint(x: x, y: bounds.minY + (bounds.height - size.height) / 2),
                              anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width
            if i < n - 1 {
                var gap = base
                if i == extraGapAfter { gap += extra }
                if i == flexibleGapAfter { gap += max(0, leftover) }
                x += gap
            }
        }
    }
}
