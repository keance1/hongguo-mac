// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UIKit

struct UpdateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var service = UpdateService.shared
    @State private var sharing: UpdateShareItem?

    var body: some View {
        Form {
            Section {
                LabeledContent("当前版本", value: "\(service.currentVersion)（\(service.currentBuild)）")
                Button { service.check() } label: {
                    HStack(spacing: 6) {
                        if service.phase == .checking { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                        Text("检查更新")
                    }
                }
                .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
                .disabled(service.busy).accessibilityIdentifier("updates.check")
                Text(service.message).font(.subheadline).foregroundStyle(service.phase == .failed ? Color.red : model.appearance.muted)
                    .accessibilityIdentifier("updates.status")
                if service.phase == .checking { Button("取消检查", role: .cancel) { service.cancel() }.accessibilityIdentifier("updates.cancel") }
                LabeledSwitchRow(title: "启动时检查更新", isOn: $service.checksOnLaunch).accessibilityIdentifier("updates.launchCheck")
                LabeledSwitchRow(title: "参与 Beta 版本更新", isOn: $service.includeBeta).disabled(service.busy).accessibilityIdentifier("updates.betaToggle")
            } header: { Text("版本更新") } footer: {
                Text("开启启动检查后会在后台读取更新说明，发现新版本时弹窗提示；开启 Beta 后会同时检查最新预发布测试版。更新统一从官方 GitHub 获取。")
            }

            if let manifest = service.manifest {
                Section {
                    LabeledContent("版本", value: service.manifestIsBeta ? "\(manifest.version)（\(manifest.build) · Beta）" : "\(manifest.version)（\(manifest.build)）")
                    LabeledContent("系统要求", value: "macOS \(manifest.minimumOSVersion) 及以上")
                    LabeledContent("安装包", value: ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))
                    if let date = UpdateRules.publicationDate(manifest.publishedAt) { LabeledContent("发布于", value: date.formatted(date: .abbreviated, time: .omitted)) }
                    ForEach(Array(manifest.releaseNotes.enumerated()), id: \.offset) { _, note in Text(note).font(.subheadline) }
                    if service.canDownload {
                        Button { service.download() } label: { Label("下载并校验安装包", systemImage: "arrow.down.circle") }
                            .accessibilityIdentifier("updates.download")
                    }
                    if service.phase == .downloading {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: service.progress)
                            Text("\(ByteCountFormatter.string(fromByteCount: service.receivedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))")
                                .font(.caption).foregroundStyle(model.appearance.muted)
                        }
                        Button("取消下载", role: .cancel) { service.cancel() }.accessibilityIdentifier("updates.cancel")
                    }
                    if let file = service.verifiedFile {
                        Label("大小与 SHA-256 校验通过", systemImage: "checkmark.shield.fill").foregroundStyle(model.appearance.accent)
                        Button { sharing = UpdateShareItem(file: file) } label: { Label("导出安装包", systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("updates.export")
                        Button("清理已下载的安装包", role: .destructive) { service.discardFile() }
                    }
                } header: { Text("更新内容") } footer: {
                    #if targetEnvironment(macCatalyst)
                    Text("下载并通过 SHA-256 校验后会自动覆盖安装并重启；自动安装失败时可导出安装包手动处理。")
                    #else
                    Text("此安装包未签名，导出后自行处理。")
                    #endif
                }
            }

        }
        .scrollContentBackground(.hidden).appBackground(model.appearance).tint(model.appearance.accent)
        .navigationTitle("检查更新").navigationBarTitleDisplayMode(.inline).secondaryPage()
        .sheet(item: $sharing) { UpdateShareSheet(file: $0.file) }
        .onChange(of: scenePhase) { phase in if phase == .background { service.cancel() } }
        .onDisappear { service.cancel() }
    }
}

struct UpdateShareItem: Identifiable { let id = UUID(); let file: URL }
struct UpdateShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}

/// 内嵌在 macOS「关于」页卡片下方的版本更新内容（原版本更新页）。
struct UpdateInlineSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var service = UpdateService.shared
    @State private var sharing: UpdateShareItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "版本更新", footer: "开启启动检查后会在后台读取更新说明，发现新版本时弹窗提示；开启 Beta 后会同时检查最新预发布测试版。更新统一从官方 GitHub 获取。") {
                HStack {
                    Text("当前版本").font(.subheadline)
                    Spacer()
                    Text("\(service.currentVersion)（\(service.currentBuild)）")
                        .font(.subheadline).foregroundStyle(model.appearance.muted)
                }
                Divider()
                Button { service.check() } label: {
                    HStack(spacing: 6) {
                        if service.phase == .checking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text("检查更新")
                    }
                }
                .buttonStyle(CompactActionButtonStyle(tint: model.appearance.accent, foreground: model.appearance.onAccent))
                .disabled(service.busy)
                .accessibilityIdentifier("updates.check")

                Text(service.message)
                    .font(.subheadline)
                    .foregroundStyle(service.phase == .failed ? Color.red : model.appearance.muted)
                    .accessibilityIdentifier("updates.status")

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

            if let manifest = service.manifest {
                VStack(alignment: .leading, spacing: 8) {
                    Text("更新内容")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(model.appearance.muted)
                        .padding(.bottom, 2)
                    updateRow("版本", service.manifestIsBeta ? "\(manifest.version)（\(manifest.build) · Beta）" : "\(manifest.version)（\(manifest.build)）")
                    updateRow("系统要求", "macOS \(manifest.minimumOSVersion) 及以上")
                    updateRow("安装包", ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))
                    if let date = UpdateRules.publicationDate(manifest.publishedAt) {
                        updateRow("发布于", date.formatted(date: .abbreviated, time: .omitted))
                    }
                    ForEach(Array(manifest.releaseNotes.enumerated()), id: \.offset) { _, note in
                        Text(note).font(.subheadline).foregroundStyle(model.appearance.ink.opacity(0.86))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if service.canDownload {
                        Button { service.download() } label: { Label("下载并校验安装包", systemImage: "arrow.down.circle") }
                            .accessibilityIdentifier("updates.download")
                    }
                    if service.phase == .downloading {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: service.progress)
                            Text("\(ByteCountFormatter.string(fromByteCount: service.receivedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: Int64(manifest.size), countStyle: .file))")
                                .font(.caption).foregroundStyle(model.appearance.muted)
                        }
                        Button("取消下载", role: .cancel) { service.cancel() }
                            .accessibilityIdentifier("updates.cancel")
                    }
                    if let file = service.verifiedFile {
                        Label("大小与 SHA-256 校验通过", systemImage: "checkmark.shield.fill").foregroundStyle(model.appearance.accent)
                        Button { sharing = UpdateShareItem(file: file) } label: { Label("导出安装包", systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("updates.export")
                        Button("清理已下载的安装包", role: .destructive) { service.discardFile() }
                    }
                    Text(installHint)
                        .font(.system(size: 12))
                        .foregroundStyle(model.appearance.muted)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(item: $sharing) { UpdateShareSheet(file: $0.file) }
    }

    private var installHint: String {
        #if targetEnvironment(macCatalyst)
        return "下载并通过 SHA-256 校验后会自动覆盖安装并重启；自动安装失败时可导出安装包手动处理。"
        #else
        return "此安装包未签名，导出后自行处理。"
        #endif
    }

    private func updateRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(model.appearance.muted)
            Text(value).font(.subheadline).foregroundStyle(model.appearance.ink)
            Spacer(minLength: 0)
        }
    }
}
