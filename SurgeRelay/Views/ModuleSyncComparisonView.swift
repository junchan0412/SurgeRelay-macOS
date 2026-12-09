import SwiftUI

struct ModuleSyncComparisonView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var comparison: ModuleSyncComparison
    @State private var pendingResolution: ModuleSyncResolution?
    @State private var confirmsOverwrite = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                comparison.metadata.comparisonState.title,
                subtitle: "本地 −\(comparison.diff.removedCount) 行 · GitHub +\(comparison.diff.addedCount) 行",
                systemImage: "arrow.left.arrow.right"
            ) {
                Button("重新比较") {
                    Task {
                        do { comparison = try await model.moduleSyncComparison(moduleID: comparison.moduleID) }
                        catch { errorMessage = error.localizedDescription }
                    }
                }
                .controlSize(.small)
                .disabled(model.isWorking)
            }

            if comparison.diff.usesCoarseComparison || comparison.diff.hasFinalNewlineDifference || comparison.diff.isTruncated {
                HStack(spacing: 12) {
                    if comparison.diff.usesCoarseComparison {
                        Text("变化范围较大，按整块删除/新增显示。")
                    }
                    if comparison.diff.hasFinalNewlineDifference {
                        Text("两端末尾换行不同。")
                    }
                    if comparison.diff.isTruncated {
                        Text("已省略超出 2,000 行的差异。")
                    }
                }
                .font(.caption)
                .foregroundStyle(Design.Palette.warning)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Design.Palette.warning.opacity(0.08))
            }

            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(comparison.diff.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: 10) {
                            Text(row.localLine.map(String.init) ?? "–")
                                .foregroundStyle(.tertiary)
                                .frame(width: 48, alignment: .trailing)
                            Text(row.githubLine.map(String.init) ?? "–")
                                .foregroundStyle(.tertiary)
                                .frame(width: 48, alignment: .trailing)
                            Text(row.kind == .added ? "+" : row.kind == .removed ? "−" : " ")
                                .foregroundStyle(row.kind == .added ? Design.Palette.success : row.kind == .removed ? Design.Palette.error : .secondary)
                                .frame(width: 12)
                            Text(String(row.text.prefix(4_000)))
                                .textSelection(.enabled)
                        }
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.vertical, 3)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 840, alignment: .leading)
                        .background(
                            row.kind == .added ? Design.Palette.success.opacity(0.10)
                                : row.kind == .removed ? Design.Palette.error.opacity(0.10)
                                : Color.clear
                        )
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .background(Design.Palette.codeBackground)

            SheetActionFooter {
                Text("不会自动覆盖单边更新；所选版本将保留为当前编辑基线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("本地覆盖 GitHub") { pendingResolution = .localWins; confirmsOverwrite = true }
                    .disabled(model.isWorking || comparison.metadata.comparisonState == .same)
                Button("GitHub 覆盖本地") { pendingResolution = .githubWins; confirmsOverwrite = true }
                    .disabled(model.isWorking || comparison.metadata.comparisonState == .same)
            }
        }
        .frame(minWidth: 920, minHeight: 560)
        .confirmationDialog("确认按所选方向覆盖？", isPresented: $confirmsOverwrite) {
            Button(pendingResolution == .localWins ? "本地覆盖 GitHub" : "GitHub 覆盖本地", role: .destructive) {
                guard let resolution = pendingResolution else { return }
                Task {
                    if await model.resolveModuleSyncConflict(moduleID: comparison.moduleID, resolution: resolution, comparison: comparison) {
                        dismiss()
                    } else {
                        errorMessage = model.presentedError ?? "未完成同步，请重新比较后再试。"
                        model.presentedError = nil
                    }
                }
            }
        } message: {
            Text("执行前将重新核验两端版本；比较后发生变化时会停止，并要求重新比较。")
        }
        .alert("无法完成同步", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }
}