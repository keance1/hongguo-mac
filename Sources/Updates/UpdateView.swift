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
                Picker("更新线路", selection: $service.route) {
                    ForEach(UpdateRoute.allCases) { route in Text(route.title).tag(route) }
                }.disabled(service.busy).accessibilityIdentifier("updates.route")
                Button { service.check() } label: {
                    HStack { Label("检查更新", systemImage: "arrow.clockwise"); Spacer(); if service.phase == .checking { ProgressView() } }
                }.disabled(service.busy).accessibilityIdentifier("updates.check")
                Text(service.message).font(.subheadline).foregroundStyle(service.phase == .failed ? Color.red : model.appearance.muted)
                    .accessibilityIdentifier("updates.status")
                if let route = service.usedRoute { Text("本次使用：\(route.title)").font(.caption).foregroundStyle(.secondary) }
                if service.phase == .checking { Button("取消检查", role: .cancel) { service.cancel() }.accessibilityIdentifier("updates.cancel") }
                Toggle("启动时检查更新", isOn: $service.checksOnLaunch).accessibilityIdentifier("updates.launchCheck")
                Toggle("参与 Beta 版本更新", isOn: $service.includeBeta).disabled(service.busy).accessibilityIdentifier("updates.betaToggle")
            } header: { Text("版本更新") } footer: {
                Text("开启启动检查后会在后台读取更新说明，发现新版本时弹窗提示；开启 Beta 后会同时检查最新预发布测试版。自动线路依次尝试官方 GitHub、gh-proxy、ghfast 和 gh.monlor；手动线路使用所选服务。")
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
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Button("取消下载", role: .cancel) { service.cancel() }.accessibilityIdentifier("updates.cancel")
                    }
                    if let file = service.verifiedFile {
                        Label("大小与 SHA-256 校验通过", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                        Button { sharing = UpdateShareItem(file: file) } label: { Label("导出安装包", systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("updates.export")
                        Button("清理已下载的安装包", role: .destructive) { service.discardFile() }
                    }
                } header: { Text("更新内容") } footer: {
                    Text("此安装包未签名，导出后自行处理。")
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

private struct UpdateShareItem: Identifiable { let id = UUID(); let file: URL }
private struct UpdateShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}
