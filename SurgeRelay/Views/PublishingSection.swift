import SwiftUI

struct PublishingSection: View {
    let module: RelayModule
    @Binding var localOutput: LocalModuleOutputSnapshot?
    @Binding var localOutputError: String?
    @Binding var isPreparingLocalAdoption: Bool

    var onWriteLocalOutput: () -> Void
    var onSyncMissingDeletion: () -> Void
    var onPrepareLocalAdoption: () -> Void
    var onRevealInFinder: () -> Void

    @Environment(AppModel.self) private var model

    private var expectsLocalOutput: Bool {
        PublishCoordinator.shouldPublishStandalone(module, destination: .local)
    }

    private var localPublishedPath: String {
        let root = model.settings.localModuleDirectory(for: module.outputFormat).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !root.isEmpty else { return "" }
        return URL(filePath: root, directoryHint: .isDirectory)
            .appending(path: module.publishedRelativePath)
            .path
    }

    private var currentLocalOutput: LocalModuleOutputSnapshot? {
        localOutput?.path == localPublishedPath ? localOutput : nil
    }

    var body: some View {
        if expectsLocalOutput {
            DetailInfoSection("本地文件") {
                if let error = module.localOutputError {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Design.Palette.error)
                        .textSelection(.enabled)
                        .padding(.vertical, 6)
                }
                detailRow(
                    "文件状态",
                    value: currentLocalOutput?.message ?? "正在检查本地文件…",
                    icon: currentLocalOutput?.systemImage ?? "clock"
                )
                if !localPublishedPath.isEmpty {
                    DetailInfoRow(
                        label: "文件位置",
                        value: localPublishedPath,
                        icon: "doc",
                        monospaced: true,
                        copyValue: localPublishedPath,
                        trailingActionTitle: "在访达中显示",
                        trailingSystemImage: "folder",
                        trailingAction: onRevealInFinder
                    )
                }
                if currentLocalOutput?.state == .missing || (currentLocalOutput?.state == .present && currentLocalOutput?.canAdopt == true && module.hasRemoteUpdateSource) {
                    HStack(spacing: 8) {
                        if currentLocalOutput?.state == .missing {
                            Button("写入本地文件", systemImage: "square.and.arrow.down", action: onWriteLocalOutput)
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(model.isWorking || !model.settings.isLocalPublishingEnabled(for: module.outputFormat))
                                .accessibilityIdentifier("module-detail.write-local-file")
                            Button(
                                module.hasGitHubStorageTarget ? "取消本地存放" : "从列表移除",
                                systemImage: module.hasGitHubStorageTarget ? "folder.badge.minus" : "trash",
                                role: .destructive,
                                action: onSyncMissingDeletion
                            )
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.isWorking)
                            .accessibilityIdentifier("module-detail.sync-missing-local-file")
                        }
                        if let output = currentLocalOutput, output.state == .present,
                           output.canAdopt, module.hasRemoteUpdateSource {
                            Button(
                                isPreparingLocalAdoption ? "正在比较本地文件…" : output.hasManagementHeader ? "修复路径并更新本地文件…" : "接管并更新本地文件…",
                                systemImage: "doc.badge.arrow.up",
                                action: onPrepareLocalAdoption
                            )
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.isWorking || isPreparingLocalAdoption || !model.settings.isLocalPublishingEnabled(for: module.outputFormat))
                            .accessibilityIdentifier("module-detail.adopt-local-file")
                        }
                    }
                    .padding(.vertical, 6)
                }
                if let error = localOutputError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Design.Palette.error)
                        .textSelection(.enabled)
                        .padding(.vertical, 4)
                }
                if !model.settings.isLocalPublishingEnabled(for: module.outputFormat) {
                    Text("\(module.outputFormat.title) 本地存储未开启，请在发布设置中开启后写入。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    // Replicate detailRow helper
    private func detailRow(
        _ label: String,
        value: String,
        icon: String,
        monospaced: Bool = false,
        copyValue: String? = nil
    ) -> some View {
        DetailInfoRow(label: label, value: value, icon: icon, monospaced: monospaced, copyValue: copyValue)
    }
}