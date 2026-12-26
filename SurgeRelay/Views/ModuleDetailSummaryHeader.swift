import AppKit
import SwiftUI

struct ModuleDetailSummaryHeader: View {
    @Environment(AppModel.self) private var model
    let module: RelayModule
    let localOutput: LocalModuleOutputSnapshot?
    let onEdit: () -> Void
    var onOpenPreview: () -> Void = {}
    var onShowLint: () -> Void = {}
    var onShowVersionHistory: () -> Void = {}
    var onShowTemplateSave: () -> Void = {}
    var onCompareSync: (() -> Void)? = nil

    private var source: URL? { URL(string: module.updateSourceURL) }
    private var isNative: Bool {
        source.map { module.outputFormat.isNativeOutput(for: $0, sourceFormat: module.sourceFormat) } ?? false
    }

    private var outputTitle: String { module.displayStorageLocationTitle }
    private var outputDetail: String {
        module.hasLocalStorageTarget ? localOutput?.message ?? "正在检查本地文件…" : module.publishedRelativePath
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ModuleIconView(module: module, size: 52)
                VStack(alignment: .leading, spacing: 6) {
                    Text(module.name)
                        .font(Design.pageTitle)
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .help(module.name)
                    HStack(spacing: 10) {
                        StatusPill(state: module.state)
                        Text(module.outputFormat.title).fixedSize()
                        if !module.category.isEmpty {
                            Label(module.category, systemImage: "tag").lineLimit(1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                primaryActions
                Button("查看内容", systemImage: "curlybraces", action: onOpenPreview)
                    .buttonStyle(.bordered)
                Spacer(minLength: 0)
                moreMenu
            }
            .controlSize(.regular)

            if !model.updateAdmission(for: module).isAccepted && !model.isWorking {
                Label(model.updateAdmission(for: module).message, systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("更新来源").foregroundStyle(.secondary)
                    Text(module.updateSourceURL).lineLimit(1).truncationMode(.middle).help(module.updateSourceURL)
                    Button("复制来源") { copyToPasteboard(module.updateSourceURL) }
                }
                GridRow {
                    Text("输出路径").foregroundStyle(.secondary)
                    Text(module.publishedRelativePath).lineLimit(1).truncationMode(.middle).help(module.publishedRelativePath)
                    Button("复制路径") { copyToPasteboard(module.publishedRelativePath) }
                }
                GridRow {
                    Text("上次更新").foregroundStyle(.secondary)
                    Text(module.lastUpdatedAt?.formatted(date: .abbreviated, time: .standard) ?? "尚未更新")
                }
            }.font(.callout).textSelection(.enabled).buttonStyle(.borderless)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(module.initialSource.title) · \(module.sourceFormatDisplayTitle)", systemImage: module.initialSource.systemImage)
                    Label(isNative ? "原生直通" : "通过 Script-Hub 转换为 \(module.outputFormat.title)", systemImage: "arrow.triangle.2.circlepath")
                    Label(outputDetail, systemImage: module.displayStorageLocationSystemImage).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                HStack(spacing: 10) {
                    Text(source?.isFileURL == true ? "本地源文件" : source?.host() ?? "尚未配置")
                        .lineLimit(1).truncationMode(.middle)
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                    Text(outputTitle)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(12)
            .background(Design.Palette.elevated, in: RoundedRectangle(cornerRadius: Design.Radius.medium))
        }
    }

    @ViewBuilder
    private var primaryActions: some View {
        Button(module.state == .updating ? "正在更新…" : "更新模块", systemImage: "arrow.clockwise") {
            model.startUpdate(moduleID: module.id)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!model.updateAdmission(for: module).isAccepted)
        .help(model.updateAdmission(for: module).message)
        .accessibilityIdentifier("module-detail.update")

        Button("编辑配置", systemImage: "slider.horizontal.3", action: onEdit)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("module-detail.edit")
    }

    private var moreMenu: some View {
        Menu {
            Button("版本历史", systemImage: "clock.arrow.circlepath", action: onShowVersionHistory)
                .disabled(model.isWorking)
            Button("发布检查", systemImage: "checkmark.shield", action: onShowLint)
                .disabled(model.isWorking)
            Divider()
            Button("发布此模块", systemImage: "square.and.arrow.up") {
                model.preflight = PublishCheck(selected: [module.id])
            }
            .disabled(model.isWorking)

            if module.hasLocalStorageTarget {
                Button("在访达中显示", systemImage: "folder") {
                    revealInFinder()
                }
            }

            if let onCompareSync {
                Button("比较本地与 GitHub…", systemImage: "arrow.left.arrow.right", action: onCompareSync)
                    .disabled(model.isWorking)
            }

            Divider()

            Button("拷贝更新地址", systemImage: "link") {
                copyToPasteboard(module.updateSourceURL)
            }
            .disabled(module.updateSourceURL.isEmpty)

            Button("拷贝输出路径", systemImage: "doc.on.doc") {
                copyToPasteboard(module.publishedRelativePath)
            }
            .disabled(module.publishedRelativePath.isEmpty)

            Divider()

            Button("保存为模块模板…", systemImage: "square.on.square", action: onShowTemplateSave)
                .disabled(model.isWorking)
        } label: {
            Label("更多操作", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.borderedButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多模块操作")
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func revealInFinder() {
        let root = model.settings.localModuleDirectory(for: module.outputFormat)
        guard !root.isEmpty else { return }
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        let fileURL = rootURL.appendingPathComponent(module.publishedRelativePath)
        let folderURL = fileURL.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else if FileManager.default.fileExists(atPath: folderURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([folderURL])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([rootURL])
        }
    }
}
