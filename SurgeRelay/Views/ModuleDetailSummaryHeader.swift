import AppKit
import SwiftUI

enum DetailItem: String, Sendable {
    case source, path, updated, update, edit, preview

    static let fields: [Self] = [.source, .path, .updated]
    static let actions: [Self] = [.update, .edit, .preview]

    var title: String {
        switch self {
        case .source: "更新来源"
        case .path: "输出路径"
        case .updated: "上次更新"
        case .update: "更新模块"
        case .edit: "编辑配置"
        case .preview: "查看内容"
        }
    }

    static func ordered(_ defaults: [Self], by preference: String) -> [Self] {
        var remaining = defaults
        var result = [Self]()
        for key in preference.split(separator: ",") {
            if let index = remaining.firstIndex(where: { $0.rawValue == key }) {
                result.append(remaining.remove(at: index))
            }
        }
        return result + remaining
    }
}

struct ModuleDetailSummaryHeader: View {
    @AppStorage("ModuleDetail.fields") private var fieldOrder = ""
    @AppStorage("ModuleDetail.actions") private var actionOrder = ""
    private var fields: [DetailItem] { DetailItem.ordered(DetailItem.fields, by: fieldOrder) }
    private var actions: [DetailItem] { DetailItem.ordered(DetailItem.actions, by: actionOrder) }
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
                ForEach(actions, id: \.self) { action in
                    actionButton(action)
                }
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
                ForEach(fields, id: \.self) { field in
                    GridRow {
                        Text(field.title).foregroundStyle(.secondary)
                        if field == .updated {
                            Text(module.lastUpdatedAt?.formatted(date: .abbreviated, time: .standard) ?? "尚未更新")
                        } else {
                            let value = field == .source ? module.updateSourceURL : module.publishedRelativePath
                            Text(value).lineLimit(1).truncationMode(.middle).help(value)
                            Button(field == .source ? "复制来源" : "复制路径") { copyToPasteboard(value) }
                        }
                    }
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
    private func actionButton(_ item: DetailItem) -> some View {
        switch item {
        case .update:
            Button(module.state == .updating ? "正在更新…" : item.title, systemImage: "arrow.clockwise") {
                model.startUpdate(moduleID: module.id)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.updateAdmission(for: module).isAccepted)
            .help(model.updateAdmission(for: module).message)
            .accessibilityIdentifier("module-detail.update")
        case .edit:
            Button(item.title, systemImage: "slider.horizontal.3", action: onEdit)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("module-detail.edit")
        case .preview:
            Button(item.title, systemImage: "curlybraces", action: onOpenPreview)
                .buttonStyle(.bordered)
        default: EmptyView()
        }
    }

    private func priorityMenu(_ title: String, items: [DetailItem], order: Binding<String>) -> some View {
        Menu(title) {
            ForEach(items, id: \.self) { item in
                Button(item.title) {
                    order.wrappedValue = ([item] + items.filter { $0 != item }).map(\.rawValue).joined(separator: ",")
                }.disabled(item == items.first)
            }
        }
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

            Menu("调整详情顺序", systemImage: "arrow.up.arrow.down") {
                priorityMenu("将信息移到首位", items: fields, order: $fieldOrder)
                priorityMenu("将操作移到首位", items: actions, order: $actionOrder)
                Divider()
                Button("恢复默认顺序") { fieldOrder = ""; actionOrder = "" }
            }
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
