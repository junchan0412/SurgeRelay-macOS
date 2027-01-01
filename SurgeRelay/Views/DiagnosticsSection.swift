import SwiftUI
import AppKit

struct DiagnosticsSection: View {
    let module: RelayModule
    let onOpenPreview: () -> Void
    let loadSyncComparison: () -> Void
    var onEdit: () -> Void = {}

    @Environment(AppModel.self) private var model

    private var failureCacheNote: String { "此模块的缓存和已有输出会保留，其他模块继续独立更新。" }

    var body: some View {
        Group {
            if let error = module.lastError {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Label("最近一次更新失败", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Design.Palette.error)
                        Spacer(minLength: 0)
                        TextCopyButton(text: error, title: "复制错误")
                    }
                    ScrollView {
                        Text(error)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .background(Design.Palette.codeBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityIdentifier("module-detail.error")

                    Text(failureCacheNote)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if UpdateFailureFormatter.isUnavailableSourceFailure(error) {
                        HStack {
                            Button("检查来源 / 替换地址", action: onEdit)
                            Button("保留缓存并暂停自动更新") {
                                Task {
                                    do { try await model.keepCachedModuleAndPauseAutomaticUpdates(moduleID: module.id) }
                                    catch { model.presentedError = error.localizedDescription }
                                }
                            }
                            .disabled(module.contentHash == nil || model.isWorking || module.refreshIntervalMinutes == 0)
                        }.controlSize(.small)
                        Text(module.refreshIntervalMinutes == 0 ? "自动更新已暂停；缓存和已有输出保持不变。" : "暂停仅影响此模块，不删除缓存或输出。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(Design.Palette.error.opacity(0.06), in: RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                        .strokeBorder(Design.Palette.error.opacity(0.28), lineWidth: 1)
                }
            }

            if module.hasOverrideConflict {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Design.Palette.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地编辑冲突")
                            .font(.system(size: 13, weight: .semibold))
                        Text("上游模块已变化，当前仍保留本地编辑。请前往内容页比较并确认。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("前往内容页", action: onOpenPreview)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(14)
                .background(Design.Palette.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                        .strokeBorder(Design.Palette.warning.opacity(0.28), lineWidth: 1)
                }
            }

            if let conflict = module.syncConflict {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Design.Palette.warning)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本地与 GitHub 内容冲突 · \(conflict.comparisonState.title)")
                            .font(.system(size: 13, weight: .semibold))
                        Text("本地：\(conflict.localUpdatedAtText) · GitHub：\(conflict.githubUpdatedAtText)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("比较并处理…", action: loadSyncComparison)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.isWorking)
                }
                .padding(14)
                .background(Design.Palette.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                        .strokeBorder(Design.Palette.warning.opacity(0.28), lineWidth: 1)
                }
            }
        }
    }
}
