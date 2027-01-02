// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// Profile avatar; the placeholder stays while loading, without an avatar, or when the image fails.
struct AccountAvatar<Placeholder: View>: View {
    let url: String
    let size: CGFloat
    @ViewBuilder var placeholder: Placeholder
    var body: some View {
        AsyncImage(url: URL(string: url)) { phase in
            if let image = phase.image { image.resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle()) }
            else { placeholder }
        }.accessibilityHidden(true)
    }
}

enum ReservationChange {
    case local(RelatedWork)
    case removeLocal(Drama)
    case reserve(RelatedWork, owner: UUID, source: AccountRules.ReservationSource = .standard)
    case cancel(Drama, owner: UUID, source: AccountRules.ReservationSource = .standard)

    var title: String {
        switch self {
        case .local: return "在本机预约这部作品？"
        case .removeLocal: return "取消本机预约？"
        case .reserve: return "预约这部作品？"
        case .cancel: return "取消这部作品的预约？"
        }
    }

    var confirmationMessage: String {
        switch self {
        case .local(let work):
            return "《\(work.drama.title)》将保存在这台设备的「我的预约」中。登录后不会自动上传。"
        case .removeLocal(let drama):
            return "仅取消本机对《\(drama.title)》的预约，账号中的预约不受影响。"
        case .reserve(let work, _, _):
            let release = work.releaseText.isEmpty ? "" : "（\(work.releaseText)）"
            return "将在红果账号中预约《\(work.drama.title)》\(release)，可在我的预约查看。"
        case .cancel(let drama, _, _):
            return "将在红果账号中取消《\(drama.title)》的预约。"
        }
    }
}

extension View {
    @MainActor
    func reservationConfirmation(_ change: Binding<ReservationChange?>, account: AccountService) -> some View {
        alert(change.wrappedValue?.title ?? "预约", isPresented: Binding(get: { change.wrappedValue != nil },
              set: { if !$0 { change.wrappedValue = nil } }), presenting: change.wrappedValue) { action in
            switch action {
            case .local(let work):
                Button("本机预约") { LocalReservations.shared.add(work) }
                Button("取消", role: .cancel) { }
            case .removeLocal(let drama):
                Button("取消本机预约", role: .destructive) { LocalReservations.shared.remove(drama) }
                Button("保留预约", role: .cancel) { }
            case .reserve(let work, let owner, let source):
                Button("预约") { Task { await account.reserve(work, expectedOwner: owner, source: source) } }
                Button("取消", role: .cancel) { }
            case .cancel(let drama, let owner, let source):
                Button("取消预约", role: .destructive) { Task { await account.cancelReservation(drama.id, expectedOwner: owner, source: source) } }
                Button("保留预约", role: .cancel) { }
            }
        } message: { action in
            Text(action.confirmationMessage)
        }
        .onChange(of: account.playbackToken) { _ in change.wrappedValue = nil }
    }
}

struct ReservationCancelButton: View {
    let drama: Drama
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Text("取消预约")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .accessibilityLabel("取消《\(drama.title)》的预约")
    }
}

/// QR and SMS login state. One `WebLogin` per attempt; switching methods or leaving the page cancels it.
@MainActor
final class WebLoginModel: ObservableObject {
    enum PhoneStep { case idle, codeSent }
    @Published private(set) var qrImage: UIImage?
    @Published private(set) var qrRemaining = 0
    @Published private(set) var phoneStep = PhoneStep.idle
    @Published private(set) var phoneMasked = ""
    @Published private(set) var smsRemaining = 0
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    private var login: WebLogin?
    private var phoneLogin: AppPhoneLogin?
    private var task: Task<Void, Never>?
    private var countdown: Task<Void, Never>?

    /// Persisted before each request, so cancelling, changing the number or restarting cannot send early.
    private static let retryKey = "smsRetryAt"
    private var retryAt: Date {
        get { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: Self.retryKey)) }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: Self.retryKey) }
    }

    init() { startSMSCountdown() }

    func cancel() {
        task?.cancel(); task = nil
        login?.cancel(); login = nil
        phoneLogin?.cancel(); phoneLogin = nil
        qrImage = nil; qrRemaining = 0; phoneStep = .idle; phoneMasked = ""; busy = false; message = nil
    }
    /// The account connection has ended; its outcome is shown by `AccountService.message`, not as lasting progress here.
    func clearProgress() { message = nil }
    func startQR(onSuccess: @escaping (String) -> Void) {
        cancel()
        let session = WebLogin(); login = session
        busy = true
        task = Task { [weak self] in
            do {
                let qr = try await session.qr()
                guard let self, !Task.isCancelled else { return }
                self.qrImage = UIImage(data: qr.image); self.qrRemaining = qr.lifetime; self.busy = false
                guard self.qrImage != nil else { throw HGError.message("登录二维码格式无效") }
                var tick = 0
                while self.qrRemaining > 0 {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                    self.qrRemaining -= 1; tick += 1
                    // Poll every two seconds, like the Android client.
                    guard tick % 2 == 0 else { continue }
                    if try await session.poll() {
                        self.busy = true; self.message = "已确认扫码，正在验证登录…"
                        let cookie = try await session.credentials()
                        guard !Task.isCancelled else { return }
                        self.finish(cookie, onSuccess); return
                    }
                }
                self.message = "二维码已过期，请刷新"
            } catch is CancellationError {
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.busy = false; self.qrRemaining = 0; self.message = Self.describe(error)
            }
        }
    }
    func sendSMS(_ phone: String) {
        guard !busy, Date() >= retryAt else { return }
        guard (try? WebLoginRules.phone(phone)) != nil else { message = "请输入有效手机号"; return }
        busy = true; message = nil
        task = Task { [weak self] in
            do {
                guard let self else { return }
                let session: AppPhoneLogin
                if let existing = self.phoneLogin {
                    session = existing
                } else {
                    let identity = try await AccountService.smsDevice()
                    try Task.checkCancellation()
                    session = AppPhoneLogin(identity: identity) { base, query, body, device in
                        let signed = try await ProtocolSigner.shared.signedRequest(baseURL: base, query: query, body: body, device: device)
                        return (signed.url, signed.headers)
                    }
                    self.phoneLogin = session
                }
                try Task.checkCancellation()
                self.retryAt = Date().addingTimeInterval(60); self.startSMSCountdown()
                let sent = try await session.send(phone)
                guard !Task.isCancelled else { return }
                self.busy = false; self.phoneStep = .codeSent; self.phoneMasked = sent.masked
                self.retryAt = max(self.retryAt, Date().addingTimeInterval(TimeInterval(sent.retry))); self.startSMSCountdown()
            } catch is CancellationError {
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.busy = false; self.message = Self.describe(error)
                self.phoneStep = .idle
            }
        }
    }
    func verifySMS(_ code: String, onSuccess: @escaping (AccountCredentials) -> Void) {
        guard !busy, let session = phoneLogin else { return }
        busy = true; message = nil
        task = Task { [weak self] in
            do {
                let credentials = try await session.verify(code)
                guard let self, !Task.isCancelled else { return }
                self.cancel(); self.message = "手机号已验证，正在连接云账号…"
                onSuccess(credentials)
            } catch is CancellationError {
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.busy = false; self.message = Self.describe(error)
                let failure = error as? WebLoginFailure
                // Only a definitely rejected code lets the user type another; otherwise a new code is needed.
                if failure?.canRetryCode != true { self.phoneStep = .idle }
            }
        }
    }
    private func startSMSCountdown() {
        countdown?.cancel()
        smsRemaining = max(0, Int(retryAt.timeIntervalSinceNow.rounded(.up)))
        countdown = Task { [weak self] in
            while let self, self.smsRemaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self.smsRemaining = max(0, Int(self.retryAt.timeIntervalSinceNow.rounded(.up)))
            }
        }
    }
    private func finish(_ cookie: String, _ onSuccess: (String) -> Void) {
        let message = "官网已登录，正在连接云账号…"
        cancel(); self.message = message
        onSuccess(cookie)
    }
    private static func describe(_ error: Error) -> String {
        if error is HGError || error is WebLoginFailure { return error.localizedDescription }
        return "网络请求未完成，请检查网络后重试。"
    }
}

private enum LoginMethod: String, CaseIterable, Identifiable {
    case phone = "手机验证码", qr = "扫码登录"
    var id: String { rawValue }
}

struct AccountLoginMethods: View {
    @ObservedObject var login: WebLoginModel
    let disabled: Bool
    let completedPhone: (AccountCredentials) -> Void
    let completed: (String) -> Void
    /// true 时嵌在 List 中作为 Section；弹窗内直接铺在 ScrollView 中传 false。
    var inSection = true
    @EnvironmentObject private var model: AppModel
    @State private var method = LoginMethod.phone
    // Phone number and one-time code stay in view memory only.
    @State private var draft = PhoneDraft()
    @State private var phoneText = ""
    @State private var showRegionPicker = false
    @State private var customCountryCode = ""
    @State private var code = ""
    @State private var resending = false
    @State private var submitted = false
    @FocusState private var codeFocused: Bool

    var body: some View {
        Group {
            if inSection {
                Section { content }
            } else {
                content
            }
        }
        .disabled(disabled)
        .onChange(of: login.busy) { busy in if !busy { resending = false; submitted = false } }
    }

    private var content: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ForEach(LoginMethod.allCases) { option in
                    let selected = method == option
                    let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
                    Button {
                        guard method != option else { return }
                        method = option
                        login.cancel(); code = ""
                        if option == .qr { login.startQR(onSuccess: completed) }
                    } label: {
                        Text(option.rawValue)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                            .foregroundStyle(selected ? model.appearance.onAccent : model.appearance.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(selected ? model.appearance.accent : model.appearance.soft, in: shape)
                            .contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            switch method {
            case .phone: if codeStep { codeForm } else { phoneForm }
            case .qr: qrForm
            }
            if let message = login.message { Text(message).font(.footnote).foregroundStyle(model.appearance.accent).frame(maxWidth: .infinity, alignment: .leading) }
        }.padding(.vertical, 6).buttonStyle(.plain)
    }

    /// Stays on the code step while a resend or verification is in flight.
    private var codeStep: Bool { login.phoneStep == .codeSent || (login.busy && (resending || submitted)) }

    /// 主要按钮：主题色实底 + onAccent 字，小圆弧方形 8；禁用时 soft 淡底 + muted 字，无描边。
    private func primary(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.regular, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(enabled ? model.appearance.onAccent : model.appearance.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(enabled ? model.appearance.accent : model.appearance.soft, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    /// 次要按钮：无填充 + 主题色实色描边 + 主题色字，大圆弧方形 22。
    private func secondary(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(enabled ? model.appearance.accent : model.appearance.muted)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .background(Color.clear, in: shape)
                .overlay(shape.stroke(enabled ? model.appearance.accent : model.appearance.muted, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    /// 输入框容器：与评论输入框一致（sidebar 底色 + 主题色 1pt 边框 + 圆角 12）。
    private func fieldContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(model.appearance.sidebar, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(model.appearance.accent, lineWidth: 1))
    }

    @ViewBuilder private var phoneForm: some View {
        fieldContainer {
            HStack(spacing: 10) {
                Button { showRegionPicker = true } label: {
                    HStack(spacing: 3) {
                        Text("+\(draft.country)").font(.subheadline.weight(.semibold)).foregroundStyle(model.appearance.ink)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(model.appearance.muted)
                    }
                    .padding(.vertical, 6)
                }
                .disabled(login.busy)
                .accessibilityLabel("选择国家或地区区号")
                .accessibilityValue("+\(draft.country)")
                .accessibilityIdentifier("account.phoneRegion")
                TextField("", text: $phoneText, prompt: Text("手机号").foregroundStyle(model.appearance.muted), axis: .vertical)
                    .lineLimit(1)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(model.appearance.ink)
                    .tint(model.appearance.ink)
                    .focusEffectDisabled()
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .disabled(login.busy)
                    .accessibilityIdentifier("account.phoneNumber")
                    // Replacing "00" with "+" mid-keystroke can discard the remaining digits
                    // from the keyboard. Parse immediately, then format only after typing settles.
                    .task(id: phoneText) { [value = phoneText] in
                        guard !Task.isCancelled, phoneText == value else { return }
                        guard value != draft.number else { return }
                        draft.update(value)
                        guard value != draft.number else { return }
                        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                        guard !Task.isCancelled, phoneText == value else { return }
                        phoneText = draft.number
                    }
                if !phoneText.isEmpty && !login.busy {
                    Button { phoneText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(model.appearance.muted) }.accessibilityLabel("清空手机号")
                }
            }
        }
        .sheet(isPresented: $showRegionPicker) { phoneRegionSheet }
        if let hint = draft.hint {
            Text(hint).font(.footnote).foregroundStyle(model.appearance.accent).frame(maxWidth: .infinity, alignment: .leading)
        }
        primary(login.busy ? "正在发送…" : login.smsRemaining > 0 ? "\(login.smsRemaining) 秒后可重新获取" : "获取验证码",
                enabled: !login.busy && draft.valid && draft.number == phoneText && login.smsRemaining == 0) { login.sendSMS(draft.forSending) }
    }

    private var phoneRegionSheet: some View {
        NavigationStack {
            List {
                Section("自定义区号") {
                    HStack(spacing: 8) {
                        Text("+").foregroundStyle(model.appearance.muted)
                        TextField("1-4 位区号，如 852", text: $customCountryCode)
                            .keyboardType(.numberPad)
                            .onChange(of: customCountryCode) { value in
                                let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(4))
                                if digits != value { customCountryCode = digits }
                            }
                        Button("使用") {
                            draft.select(customCountryCode)
                            phoneText = draft.number
                            showRegionPicker = false
                        }
                        .disabled(!PhoneDraft.validRegion(customCountryCode))
                    }
                }
                Section("常用国家 / 地区") {
                    ForEach(PhoneDraft.regions, id: \.code) { region in
                        Button {
                            draft.select(region.code)
                            phoneText = draft.number
                            showRegionPicker = false
                        } label: {
                            HStack {
                                Text(region.name).foregroundStyle(model.appearance.ink)
                                Spacer()
                                Text("+\(region.code)").foregroundStyle(model.appearance.muted)
                                if draft.country == region.code {
                                    Image(systemName: "checkmark").foregroundStyle(model.appearance.accent)
                                }
                            }
                        }
                        .accessibilityIdentifier("account.region.\(region.code)")
                    }
                }
            }
            .navigationTitle("选择区号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showRegionPicker = false } } }
        }
    }

    @ViewBuilder private var codeForm: some View {
        HStack {
            Text("验证码已发送至 \(login.phoneMasked.isEmpty ? WebLoginRules.masked(draft.forSending) : login.phoneMasked)").font(.footnote).foregroundStyle(model.appearance.muted)
            Spacer()
            secondary("更换手机号") { login.cancel(); code = "" }
        }
        fieldContainer {
            TextField("", text: $code, prompt: Text("短信验证码").foregroundStyle(model.appearance.muted), axis: .vertical)
                .lineLimit(1)
                .textFieldStyle(.plain)
                .font(.title3.monospacedDigit())
                .multilineTextAlignment(.center)
                .foregroundStyle(model.appearance.ink)
                .tint(model.appearance.ink)
                .focusEffectDisabled()
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($codeFocused)
                .disabled(login.busy)
                .onChange(of: code) { value in let digits = String(value.filter(\.isNumber).prefix(8)); if digits != value { code = digits } }
        }.onAppear { codeFocused = true }
        primary(submitted ? "正在验证…" : "验证并登录", enabled: !login.busy && code.count >= 4) {
            submitted = true; login.verifySMS(code, onSuccess: completedPhone); code = ""
        }
        secondary(resending ? "正在重新发送…" : login.smsRemaining > 0 ? "\(login.smsRemaining) 秒后可重新获取" : "没收到？重新获取",
                  enabled: !(login.busy || login.smsRemaining > 0)) {
            resending = true; code = ""; login.sendSMS(draft.forSending)
        }
    }

    @ViewBuilder private var qrForm: some View {
        ZStack {
            if let image = login.qrImage {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 210, height: 210)
                    .opacity(login.qrRemaining > 0 ? 1 : 0.3).accessibilityLabel("红果账号登录二维码")
            } else if login.busy { ProgressView() }
        }.frame(maxWidth: .infinity, minHeight: 210)
        Text(login.qrImage == nil ? "用另一台设备上的红果 App 扫码确认" : login.qrRemaining > 0 ? "用另一台设备上的红果 App 扫码并确认 · \(login.qrRemaining) 秒" : "二维码已过期，请刷新")
            .font(.footnote).foregroundStyle(model.appearance.muted).multilineTextAlignment(.center)
        HStack(spacing: 10) {
            primary(login.qrImage == nil ? "获取二维码" : "刷新二维码", enabled: !(login.busy && login.qrImage == nil)) {
                login.startQR(onSuccess: completed)
            }
            if let image = login.qrImage {
                let shareShape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                ShareLink(item: Image(uiImage: image), preview: SharePreview("红果登录二维码", image: Image(uiImage: image))) {
                    Text("保存或分享")
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(model.appearance.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.clear, in: shareShape)
                        .overlay(shareShape.stroke(model.appearance.accent, lineWidth: 1))
                        .contentShape(shareShape)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 登录弹窗内容（设置窗口内同窗口覆盖层 / iOS sheet 共用）：手机验证码 / 扫码登录。
struct AccountLoginCard: View {
    @ObservedObject var model: AppModel
    var onClose: () -> Void
    /// true 时包一层 ScrollView（sheet 宿主）；设置窗口覆盖层传 false，按内容自然高度显示。
    var scrolls: Bool = true
    @StateObject private var account = AccountService.shared
    @StateObject private var webLogin = WebLoginModel()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("登录红果账号")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(model.appearance.ink)
                HStack {
                    let shape = RoundedRectangle(cornerRadius: AppButtonRadius.large, style: .continuous)
                    Button(action: close) {
                        Text("关闭")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(model.appearance.accent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 32)
                            .background(Color.clear, in: shape)
                            .overlay(shape.stroke(model.appearance.accent, lineWidth: 1))
                            .contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("account.login.close")
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 10)

            if scrolls {
                ScrollView { loginForm }
            } else {
                loginForm
            }
        }
        .background(model.appearance.background)
        .onChange(of: account.authenticated) { ok in
            if ok { close() }
        }
        .onDisappear { webLogin.cancel() }
        .accessibilityIdentifier("account.loginSheet")
    }

    private var loginForm: some View {
        AccountLoginMethods(
            login: webLogin,
            disabled: account.busy,
            completedPhone: { credentials in
                Task { await account.importCredentials(credentials); webLogin.clearProgress() }
            },
            completed: { cookie in
                Task { await account.importCookie(cookie); webLogin.clearProgress() }
            },
            inSection: false
        )
        .environmentObject(model)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func close() {
        webLogin.cancel()
        onClose()
    }
}

/// 以 sheet 呈现的登录弹窗（iOS 路径）；Mac 设置窗口改用同窗口覆盖层，避免 Catalyst sheet 关不掉。
struct AccountLoginSheet: View {
    @ObservedObject var model: AppModel
    var onClose: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AccountLoginCard(model: model) {
            if let onClose { onClose() } else { dismiss() }
        }
    }
}
