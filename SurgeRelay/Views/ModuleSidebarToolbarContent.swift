import SwiftUI

struct ModuleSidebarToolbarContent: View {
    @Environment(AppModel.self) private var model
    @Binding var isBatchSelecting: Bool
    @Binding var batchSelectedModuleIDs: Set<UUID>
    let visibleIDs: Set<UUID>
    @State private var addingMany = false
    let editBatch: () -> Void
    let isScanningLocalModules: Bool
    let addModule: () -> Void
    let scanLocalModules: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                addModuleButton
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    updateAllButton
                    publishAllButton
                    moreActionsMenu
                }
            }

            if isBatchSelecting {
                HStack(spacing: 8) {
                    Text("已选 \(batchSelectedModuleIDs.count) 个")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("modules.selected-count")
                    Spacer(minLength: 0)
                    Button("取消") {
                        isBatchSelecting = false
                        batchSelectedModuleIDs.removeAll()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                    publishSelectedButton
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button("修改…", action: editBatch)
                        .controlSize(.small)
                        .disabled(batchSelectedModuleIDs.isEmpty || model.isWorking)
                        .accessibilityIdentifier("modules.batch-category")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Design.Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $addingMany) { ModuleLinksSheet().environment(model) }
        .accessibilityIdentifier("modules.actions")
    }

    private var addModuleButton: some View {
        Button(action: addModule) {
            Label("添加模块", systemImage: "plus")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundStyle(Design.Palette.accent)
                .hoverHighlight()
        }
        .buttonStyle(.plain)
        .help("添加模块")
        .accessibilityLabel("添加模块")
        .accessibilityIdentifier("modules.add")
    }

    private var updateAllButton: some View {
        Button {
            model.startUpdateAll()
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
                .hoverHighlight()
        }
        .buttonStyle(.plain)
        .disabled(!model.updateAdmission.isAccepted)
        .opacity(model.updateAdmission.isAccepted ? 1 : 0.4)
        .help(model.updateAdmission.isAccepted ? "更新全部模块（⇧⌘R）" : model.updateAdmission.message)
        .accessibilityLabel("更新全部")
        .accessibilityIdentifier("modules.update-all")
    }

    private var publishAllButton: some View {
        Button {
            publishAllAction()
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
                .hoverHighlight()
        }
        .buttonStyle(.plain)
        .keyboardShortcut("p", modifiers: [.command, .shift])
        .disabled(model.isWorking)
        .opacity(model.isWorking ? 0.4 : 1)
        .help(publishAllHelp)
        .accessibilityLabel("发布到 GitHub")
        .accessibilityIdentifier("modules.publish-all")
    }

    private var moreActionsMenu: some View {
        Menu {
            Group {
                batchSelectionButton
                if isBatchSelecting {
                    selectAllButton
                    clearSelectionButton
                }
                Divider()
                Button("批量添加链接…") { addingMany = true }
                scanLocalModulesButton
            }
            .labelStyle(.titleAndIcon)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
                .hoverHighlight()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多操作")
        .accessibilityLabel("更多模块操作")
        .accessibilityIdentifier("modules.more-actions")
    }

    private var batchSelectionButton: some View {
        Button {
            isBatchSelecting.toggle()
            if !isBatchSelecting { batchSelectedModuleIDs.removeAll() }
        } label: {
            Label(isBatchSelecting ? "结束选择" : "批量选择", systemImage: isBatchSelecting ? "checkmark.circle" : "checklist")
        }
        .disabled(model.isWorking)
        .help(isBatchSelecting ? "结束多选并清除已勾选模块" : "进入多选模式，勾选需要修改或发布的模块")
        .accessibilityLabel(isBatchSelecting ? "结束多选" : "进入多选")
        .accessibilityIdentifier("modules.toggle-batch-selection")
    }

    private var publishSelectedButton: some View {
        Button {
            model.preflight = PublishCheck(selected: batchSelectedModuleIDs)
        } label: {
            Label("发布所选", systemImage: "arrow.up.doc")
                .font(.system(size: 11, weight: .medium))
        }
        .disabled(
            model.isWorking ||
            batchSelectedModuleIDs.isEmpty
        )
        .help(publishSelectedHelp)
        .accessibilityIdentifier("modules.publish-selected")
    }

    private var selectAllButton: some View {
        Button {
            batchSelectedModuleIDs = visibleIDs
        } label: {
            Label("全选", systemImage: "checkmark.square")
        }
        .disabled(model.isWorking || model.modules.isEmpty)
        .help("勾选当前筛选结果")
        .accessibilityIdentifier("modules.select-all")
    }

    private var clearSelectionButton: some View {
        Button {
            batchSelectedModuleIDs.removeAll()
        } label: {
            Label("清空已选", systemImage: "xmark.square")
        }
        .disabled(model.isWorking || batchSelectedModuleIDs.isEmpty)
        .help("清空已勾选模块")
    }

    private var publishSelectedHelp: String {
        if batchSelectedModuleIDs.isEmpty { return "请选择要发布的模块" }
        if !model.settings.publishToLocal &&
            !(model.settings.publishToGitHub && model.settings.github.isConfigured) {
            return "请先在设置中开启本地发布或 GitHub 发布"
        }
        if model.settings.publishToGitHub,
           model.settings.github.isConfigured,
           !model.settings.publishToLocal,
           !model.modules.contains(where: { batchSelectedModuleIDs.contains($0.id) && $0.hasGitHubStorageTarget }) {
            return "当前勾选的是本地模块；请编辑模块并将“模块存放”改为 GitHub"
        }
        return "只发布勾选模块：本地模块写入本地目录，GitHub 模块推送到 GitHub，不删除其他已发布文件"
    }

    private var scanLocalModulesButton: some View {
        Button {
            scanLocalModules()
        } label: {
            Label("扫描本地模块", systemImage: "folder.badge.plus")
        }
        .disabled(model.isWorking || isScanningLocalModules)
        .help("扫描本地目录的 Surge、Loon、Quantumult X 模块及带订阅来源的 Stash 覆写，并纳入管理")
        .accessibilityIdentifier("modules.scan-local")
    }

    private var publishAllHelp: String {
        if !model.settings.publishToGitHub { return "请在设置中开启 GitHub 发布" }
        if !model.settings.github.isConfigured { return "请先完成 GitHub 发布配置" }
        if !model.githubPublishPlan.hasPublishableModuleSelection {
            return "当前没有 GitHub 存放的可发布模块；请编辑模块并将“模块存放”改为 GitHub"
        }
        return "发布当前所有输出到 GitHub（⇧⌘P）"
    }

    private func publishAllAction() {
        guard model.settings.publishToGitHub, model.settings.github.isConfigured else {
            model.settingsPage = .publishing
            model.presentsSettings = true
            return
        }
        model.preflight = PublishCheck(selected: nil)
    }
}

struct ModuleBatchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ids: Set<UUID>
    let finished: () -> Void
    @State private var edit = ModuleBatchEdit()
    @State private var category = ""
    @State private var setTag = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("批量修改 \(ids.count) 个模块").font(.headline)
            Form {
                HStack {
                    Toggle("修改标签", isOn: $setTag)
                    TextField("留空清除标签", text: $category).disabled(!setTag)
                    Menu("常用") {
                        ForEach(model.commonCategories, id: \.self) { tag in Button(tag) { category = tag; setTag = true } }
                    }.fixedSize()
                }
                Picker("输出客户端", selection: $edit.format) {
                    Text("保持原样").tag(nil as ModuleOutputFormat?)
                    ForEach(ModuleOutputFormat.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Picker("存放位置", selection: $edit.targets) {
                    Text("保持原样").tag(nil as Set<ModuleStorageLocation>?)
                    ForEach(ModuleStorageLocation.allCases) { Text($0.title).tag(Optional(Set([$0]))) }
                    Text("本地和 GitHub").tag(Optional(Set(ModuleStorageLocation.allCases)))
                }
                Picker("刷新间隔", selection: $edit.interval) {
                    Text("保持原样").tag(nil as Int?)
                    Text("继承全局").tag(Optional(-1))
                    ForEach([0, 5, 15, 60, 360, 1440], id: \.self) { Text(ModuleRefreshPlanner.intervalTitle($0)).tag(Optional($0)) }
                }
            }
            Divider()
            Text("变更预览").font(.headline)
            Text(summary.isEmpty ? "请选择要修改的项目" : summary).foregroundStyle(.secondary)
            ScrollView { Text(model.modules.filter { ids.contains($0.id) }.map(\.name).joined(separator: "、")).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 70)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button("取消", role: .cancel) { dismiss() }
                Spacer()
                Button("确认修改") {
                    busy = true
                    edit.category = setTag ? category : nil
                    Task {
                        defer { busy = false }
                        do {
                            let rows = model.modules.filter { ids.contains($0.id) }
                            guard rows.count == ids.count else { throw RelayError.moduleMissing }
                            try await model.enqueueBatch(rows.map { ($0.id, try edit.draft(for: $0)) })
                            finished()
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(.borderedProminent).disabled(summary.isEmpty)
            }
        }.padding(22).frame(width: 470).disabled(busy).interactiveDismissDisabled(busy)
    }

    private var summary: String {
        var parts: [String] = []
        if setTag { parts.append(category.isEmpty ? "清除标签" : "标签改为 \(category)") }
        if let format = edit.format { parts.append("输出为 \(format.title)") }
        if let targets = edit.targets { parts.append("存放到 " + targets.map(\.title).sorted().joined(separator: "、")) }
        if let interval = edit.interval { parts.append(interval == -1 ? "继承全局刷新" : ModuleRefreshPlanner.intervalTitle(interval)) }
        return parts.joined(separator: " · ")
    }
}
