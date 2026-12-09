import SwiftUI

struct LocalOutputAdoptionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var review: LocalOutputAdoptionReview
    @State private var isConfirming = false
    @State private var isPreparing = false
    @State private var errorMessage: String?

    private var targetPath: String {
        URL(filePath: review.targetDirectory, directoryHint: .isDirectory)
            .appending(path: review.relativePath).path
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                "接管并更新本地文件",
                subtitle: "确认后会先备份现有本地文件，再写入当前转换产物并纳入受管清单。",
                systemImage: "doc.badge.arrow.up"
            ) {
                MetadataPill("−\(review.diff.removedCount) / +\(review.diff.addedCount) 行")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(targetPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if review.diff.usesCoarseComparison {
                    Text("变化较大，按整块删除和新增显示。")
                        .font(.caption).foregroundStyle(Design.Palette.warning)
                }
                if review.diff.hasFinalNewlineDifference {
                    Text("文件末尾换行不同。")
                        .font(.caption).foregroundStyle(Design.Palette.warning)
                }
                if review.diff.rows.isEmpty, !review.diff.hasFinalNewlineDifference {
                    Text("正文内容一致。").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Design.Palette.canvas)

            Divider()

            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(review.diff.rows.enumerated()), id: \.offset) { _, row in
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
                        .frame(minWidth: 760, alignment: .leading)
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

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Design.Palette.error)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }

            SheetActionFooter {
                Button("重新比较") { Task { await prepare() } }
                    .disabled(model.isWorking || isPreparing || isConfirming)
                Text(review.diff.isTruncated ? "差异已截断显示；写入使用完整内容" : "左列为原文件行号，右列为更新后行号")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isPreparing || isConfirming)
                Button(isConfirming ? "正在备份并写入…" : "备份并接管更新") {
                    Task { await confirm() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isWorking || isPreparing || isConfirming)
                .accessibilityIdentifier("local-output-adoption.confirm")
            }
        }
        .frame(minWidth: 840, minHeight: 560)
        .interactiveDismissDisabled(isPreparing || isConfirming)
    }

    private func prepare() async {
        isPreparing = true
        errorMessage = nil
        defer { isPreparing = false }
        do {
            review = try await model.prepareLocalOutputAdoption(moduleID: review.moduleID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func confirm() async {
        isConfirming = true
        errorMessage = nil
        defer { isConfirming = false }
        do {
            try await model.confirmLocalOutputAdoption(review)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}