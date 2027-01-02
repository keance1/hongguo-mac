// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UIKit

/// 检查更新 / 查看更新：发现新版本后按钮变为「查看更新」，点击打开更新内容弹窗。
struct UpdateActionButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    private var pending: Bool { service.hasPendingUpdate }

    var body: some View {
        Button {
            if pending {
                service.presentDetail()
            } else {
                service.check()
            }
        } label: {
            HStack(spacing: 6) {
                if service.phase == .checking {
                    ProgressView().controlSize(.small)
                } else if pending {
                    Image(systemName: "doc.text.magnifyingglass")
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text(service.phase == .checking ? "检查中…" : (pending ? "查看更新" : "检查更新"))
            }
        }
        .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
        .disabled(service.phase == .checking)
        .accessibilityIdentifier(pending ? "updates.view" : "updates.check")
    }
}

/// 更新状态文字。
struct UpdateStatusText: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    private var text: String {
        switch service.phase {
        case .downloading:
            let pct = Int((min(max(service.progress, 0), 1) * 100).rounded())
            return "正在下载并校验 \(pct)%"
        default:
            return service.message
        }
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(service.phase == .failed ? Color.red : model.appearance.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("updates.status")
    }
}

/// 新版本信息（版本、系统要求、安装包、发布于）；更新说明只在更新弹窗内展示。
struct UpdateMetaRows: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    var body: some View {
        if let manifest = service.manifest {
            VStack(alignment: .leading, spacing: 8) {
                row("版本", service.manifestIsBeta ? "\(manifest.version)（\(manifest.build) · Beta）" : "\(manifest.version)（\(manifest.build)）")
                row("系统要求", "macOS \(manifest.minimumOSVersion) 及以上")
                row("安装包", ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))
                if let date = UpdateRules.publicationDate(manifest.publishedAt) {
                    row("发布于", date.formatted(date: .abbreviated, time: .omitted))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(model.appearance.muted)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(model.appearance.ink)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 更新内容弹窗：展示更新说明与「立即更新」按钮。
/// 用户在弹窗内点「立即更新」后才开始下载；下载校验通过后自动覆盖安装并重启。
struct UpdateDetailOverlay: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared
    @State private var sharing: UpdateShareItem?

    private var theme: ThemeColors { model.appearance }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !service.busy && !service.installing { service.dismissDetail() }
                    }
                card(maxWidth: min(520, geo.size.width - 48), maxHeight: min(520, max(240, geo.size.height - 48)))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .sheet(item: $sharing) { UpdateShareSheet(file: $0.file) }
    }

    private func card(maxWidth: CGFloat, maxHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                bodyContent
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(theme.separator)
            footer
        }
        .frame(width: maxWidth)
        .frame(maxHeight: maxHeight, alignment: .top)
        .background(theme.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.30), radius: 26, y: 10)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("更新内容")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.ink)
            Spacer(minLength: 8)
            if !service.busy && !service.installing {
                Button { service.dismissDetail() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
                .accessibilityIdentifier("updates.detail.close")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var bodyContent: some View {
        if let manifest = service.manifest {
            Text(UpdateService.displayVersion(manifest))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(manifest.releaseNotes.enumerated()), id: \.offset) { _, note in
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 8)
        } else {
            Text(service.message)
                .font(.subheadline)
                .foregroundStyle(theme.muted)
        }
        if service.phase == .downloading {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: service.progress)
                if let manifest = service.manifest {
                    Text("\(ByteCountFormatter.string(fromByteCount: service.receivedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                }
            }
            .padding(.top, 12)
        }
        if service.phase == .ready, service.verifiedFile != nil {
            VStack(alignment: .leading, spacing: 6) {
                Label("大小与 SHA-256 校验通过", systemImage: "checkmark.shield.fill")
                    .font(.subheadline)
                    .foregroundStyle(theme.accent)
                if service.installing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在重启并安装更新…").font(.caption).foregroundStyle(theme.muted)
                    }
                } else if !service.message.isEmpty {
                    Text(service.message)
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 12)
        }
        if service.phase == .failed {
            Text(service.message)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            if service.phase == .downloading {
                Button("取消下载") { service.cancel() }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: theme.accent, foreground: theme.accent))
                    .accessibilityIdentifier("updates.cancel")
            } else if let file = service.verifiedFile {
                if service.installing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在安装…").font(.subheadline).foregroundStyle(theme.muted)
                    }
                } else {
                    Button("稍后") { service.dismissDetail() }
                        .buttonStyle(CompactSecondaryButtonStyle(stroke: theme.accent, foreground: theme.accent))
                    Button { sharing = UpdateShareItem(file: file) } label: {
                        Label("导出安装包", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: theme.accent, foreground: theme.accent))
                    .accessibilityIdentifier("updates.export")
                    Button { service.installVerified() } label: {
                        Label("立即安装", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(CompactActionButtonStyle(tint: theme.accent, foreground: theme.onAccent))
                    .accessibilityIdentifier("updates.installNow")
                }
            } else if service.canDownload {
                Button("稍后") { service.dismissDetail() }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: theme.accent, foreground: theme.accent))
                Button { service.download() } label: {
                    Label("立即更新", systemImage: "arrow.down.circle")
                }
                .buttonStyle(CompactActionButtonStyle(tint: theme.accent, foreground: theme.onAccent))
                .accessibilityIdentifier("updates.install")
            } else {
                Button("关闭") { service.dismissDetail() }
                    .buttonStyle(CompactSecondaryButtonStyle(stroke: theme.accent, foreground: theme.accent))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

/// 检查更新页（设置导航页与旧入口使用）。
struct UpdateView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("当前版本", value: service.currentVersionDisplay)
                UpdateActionButton()
                UpdateStatusText()
                if service.phase == .checking { Button("取消检查", role: .cancel) { service.cancel() }.accessibilityIdentifier("updates.cancel") }
                LabeledSwitchRow(title: "启动时检查更新", isOn: $service.checksOnLaunch).accessibilityIdentifier("updates.launchCheck")
                LabeledSwitchRow(title: "参与 Beta 版本更新", isOn: $service.includeBeta).disabled(service.busy).accessibilityIdentifier("updates.betaToggle")
            } header: { Text("版本更新") } footer: {
                Text("开启启动检查后会在后台读取更新说明，发现新版本时弹窗提示；开启 Beta 后会同时检查最新预发布测试版。更新统一从官方 GitHub 获取。")
            }

            if service.hasPendingUpdate {
                Section {
                    UpdateMetaRows()
                } header: { Text("新版本信息") }
            }
        }
        .scrollContentBackground(.hidden).appBackground(model.appearance).tint(model.appearance.accent)
        .navigationTitle("检查更新").navigationBarTitleDisplayMode(.inline).secondaryPage()
        .overlay {
            if service.showsDetail { UpdateDetailOverlay() }
        }
        .onDisappear { if service.phase == .downloading { service.cancel() } }
    }
}

struct UpdateShareItem: Identifiable { let id = UUID(); let file: URL }
struct UpdateShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}

/// macOS 设置「关于」页内嵌的版本更新卡片：只显示当前版本与更新信息，不内联展示更新说明。
struct UpdateInlineSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "版本更新", footer: "开启启动检查后会在后台读取更新说明，发现新版本时弹窗提示；开启 Beta 后会同时检查最新预发布测试版。更新统一从官方 GitHub 获取。") {
                HStack {
                    Text("当前版本").font(.subheadline)
                    Spacer()
                    Text(service.currentVersionDisplay)
                        .font(.subheadline).foregroundStyle(model.appearance.muted)
                }
                Divider()
                UpdateActionButton()
                UpdateStatusText()
                if service.phase == .checking {
                    Button("取消检查", role: .cancel) { service.cancel() }
                        .accessibilityIdentifier("updates.cancel")
                }
                Divider()
                LabeledSwitchRow(title: "启动时检查更新", isOn: $service.checksOnLaunch)
                    .accessibilityIdentifier("updates.launchCheck")
                LabeledSwitchRow(title: "参与 Beta 版本更新", isOn: $service.includeBeta)
                    .disabled(service.busy)
                    .accessibilityIdentifier("updates.betaToggle")
            }

            if service.hasPendingUpdate {
                VStack(alignment: .leading, spacing: 10) {
                    UpdateMetaRows()
                    Text("点击「查看更新」查看更新内容并立即更新。")
                        .font(.system(size: 12))
                        .foregroundStyle(model.appearance.muted)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// 菜单栏「检查更新…」弹层：窗口内独立卡片，内容可滚动，不穿透到后方视频。
struct UpdatesModalOverlay: View {
    let onClose: () -> Void
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var service = UpdateService.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .contentShape(Rectangle())
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("检查更新")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(model.appearance.ink)
                        Spacer(minLength: 8)
                        Button("完成", action: onClose)
                            .buttonStyle(CompactSecondaryButtonStyle(stroke: model.appearance.accent, foreground: model.appearance.accent))
                            .accessibilityIdentifier("updates.modal.close")
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    Divider().overlay(model.appearance.separator)
                    ScrollView {
                        UpdateInlineSettingsView()
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                    }
                }
                .frame(width: min(500, geo.size.width - 48))
                .frame(maxHeight: max(240, geo.size.height - 48), alignment: .top)
                .background(model.appearance.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(model.appearance.separator, lineWidth: 1))
                .shadow(color: .black.opacity(0.30), radius: 26, y: 10)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                if service.showsDetail { UpdateDetailOverlay() }
            }
        }
    }
}
