import SwiftUI

struct ModuleEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let module: RelayModule?
    private let baseline: ModuleDraft
    @State private var confirmsCancel = false
    @State private var continuedDuplicate: ModuleDraft?
    @State private var duplicateToView: UUID?
    @State private var duplicateToEdit: RelayModule?
    @State private var draft: ModuleDraft
    @State private var localError: String?
    @State private var isSubmitting = false
    @State private var isAdvancedExpanded: Bool
    @State private var nameLookup: Task<Void, Never>?
    @State private var autofilledName: String?
    @State private var showsNewFolderDialog = false
    @State private var newFolderName = ""

    private var isNativeModule: Bool {
        guard let url = URL(string: draft.sourceURL), !draft.sourceURL.isEmpty else {
            return false
        }
        return draft.outputFormat.isNativeOutput(for: url, sourceFormat: draft.sourceFormat)
    }

    private var customIconInputIsInvalid: Bool {
        draft.normalizedCustomIconURL != nil && draft.customIconPreviewURL == nil
    }

    private var hasCustomIconInput: Bool {
        draft.normalizedCustomIconURL != nil
    }

    private var iconURLHint: String {
        if customIconInputIsInvalid {
            return "请输入完整的 HTTP/HTTPS 图标地址。"
        }
        return "留空时保留来源图标；填写后用于模块显示，并按输出客户端支持的格式写入产物。"
    }

    init(module: RelayModule?, defaultStorageLocation: ModuleStorageLocation = .gitHub, initialDraft: ModuleDraft? = nil) {
        self.module = module
        baseline = initialDraft ?? module.map(ModuleDraft.init(module:)) ?? ModuleDraft(defaultStorageLocation: defaultStorageLocation)
        _draft = State(initialValue: baseline)
        _isAdvancedExpanded = State(
            initialValue: initialDraft.map { $0.scriptHubOptions != ScriptHubOptions() }
                ?? module.map { $0.scriptHubOptions != ScriptHubOptions() } ?? false
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                module == nil ? "添加模块" : "编辑模块",
                subtitle: module == nil ? "粘贴更新地址后，系统会尝试自动填写模块名称。" : "更改更新地址不会改变输出路径和订阅地址。",
                systemImage: module == nil ? "plus.square.on.square" : "slider.horizontal.3"
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sourceSection
                    if module == nil, continuedDuplicate != draft, let existing = draft.duplicate(in: model.modules) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("来源或输出路径与“\(existing.name)”重复", systemImage: "exclamationmark.triangle").foregroundStyle(Design.Palette.warning)
                            Text("同一来源可选择其他输出客户端，重名文件会自动编号。查看已有模块将关闭当前草稿。")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("查看已有模块") { duplicateToView = existing.id }
                                Button("编辑已有模块") { duplicateToEdit = existing }
                                Picker("输出客户端", selection: $draft.outputFormat) {
                                    ForEach(ModuleOutputFormat.allCases) { Text($0.title).tag($0) }
                                }.fixedSize()
                                Button("继续添加") { continuedDuplicate = draft }
                            }
                        }
                    }
                    basicInfoSection
                    editorPreviewCard
                    publishingSection
                    refreshPolicySection
                    DisclosureGroup("自定义图标") {
                        iconSection.padding(.top, 10)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    advancedEditorSection
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.visible)
            .background(Design.Palette.canvas)
            .task(id: [draft.outputFormat.rawValue] + draft.storageTargets.map(\.rawValue).sorted()) {
                await model.refreshModuleOutputFolders(preserving: draft.outputFolder, outputFormat: draft.outputFormat)
            }
            .onChange(of: draft.sourceURL) { _, newValue in
                autofillName(from: newValue)
            }
            .task { if module == nil { autofillName(from: draft.sourceURL) } }

            SheetActionFooter {
                Button("取消", role: .cancel) { if draft == baseline { dismiss() } else { confirmsCancel = true } }
                Spacer()
                Button(model.isWorking ? "加入待处理队列" : module == nil ? "添加" : "保存") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("module-editor.save")
            }
        }
        .frame(width: 680, height: 700)
        .background(Design.Palette.canvas)
        .disabled(isSubmitting)
        .interactiveDismissDisabled(isSubmitting || draft != baseline)
        .sheet(item: $duplicateToEdit) { existing in
            ModuleEditorView(module: existing).environment(model)
        }
        .alert("放弃草稿并查看已有模块？", isPresented: Binding(
            get: { duplicateToView != nil }, set: { if !$0 { duplicateToView = nil } }
        ), presenting: duplicateToView) { id in
            Button("放弃并查看", role: .destructive) { dismiss(); model.requestSelection(id) }
            Button("继续编辑", role: .cancel) {}
        }
        .alert("保存模块配置更改？", isPresented: $confirmsCancel) {
            Button("保存") { save() }
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .onDisappear { nameLookup?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("module-editor.root")
        .alert("无法保存", isPresented: Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )) {
            Button("好", role: .cancel) { localError = nil }
        } message: {
            Text(localError ?? "")
        }
        .alert("新建存放文件夹", isPresented: $showsNewFolderDialog) {
            TextField("文件夹名称", text: $newFolderName)
            Button("创建") { createFolder() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(draft.storageTargets.contains(.local)
                ? "将在本地模块根目录下创建文件夹。"
                : "GitHub 不支持空文件夹；该路径会先保存为选项，发布模块时自动创建。")
        }
    }

    private var editorPreviewTitle: String {
        let value = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未命名模块" : value
    }

    private var editorPreviewSubtitle: String {
        var parts = [draft.outputFormat.title, draftRelationship.storageTitle, draftRelationship.initialSource.title]
        let category = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if !category.isEmpty { parts.append(category) }
        return parts.joined(separator: " · ")
    }

    private var draftRelationship: ModuleDraftRelationshipPresentation {
        ModuleDraftRelationshipPlanner.presentation(
            draft: draft,
            existingModule: module,
            publishToLocal: model.settings.isLocalPublishingEnabled(for: draft.outputFormat),
            publishToGitHub: model.settings.publishToGitHub
        )
    }

    private var previewPublishedRelativePath: String {
        draft.publishedRelativePath()
    }

    private var outputPathNotice: ModuleOutputPathNotice? {
        ModuleOutputPathInspector.notice(
            for: previewPublishedRelativePath,
            modules: model.modules,
            editingModuleID: module?.id
        )
    }

    private var displayedIconPreviewURL: URL? {
        if let customIconPreviewURL = draft.customIconPreviewURL { return customIconPreviewURL }
        guard !hasCustomIconInput else { return nil }
        return module?.iconURL.flatMap(URL.init(string:))
    }

    private var iconSourceTitle: String {
        if customIconInputIsInvalid { return "图标地址需检查" }
        if hasCustomIconInput { return "自定义图标" }
        if module?.iconURL != nil { return "来源图标" }
        return "默认图标"
    }

    private var editorPreviewCard: some View {
        ModuleEditorPreviewCard(
            title: editorPreviewTitle,
            subtitle: editorPreviewSubtitle,
            publishedRelativePath: previewPublishedRelativePath,
            iconURL: displayedIconPreviewURL,
            iconIsInvalid: customIconInputIsInvalid,
            iconSourceTitle: iconSourceTitle
        )
    }

    private var basicInfoSection: some View {
        ModuleEditorBasicInfoSection(
            name: $draft.name,
            moduleDescription: $draft.moduleDescription,
            storageTargets: $draft.storageTargets,
            category: $draft.category,
            outputFolder: $draft.outputFolder,
            initialSource: draftRelationship.initialSource,
            relationshipHint: draftRelationship.hint,
            relationshipIsWarning: draftRelationship.isWarning,
            commonCategories: model.commonCategories,
            folders: model.moduleOutputFolderOptions(
                storageLocation: draft.storageTargets.contains(.local) ? .local : .gitHub,
                preserving: draft.outputFolder,
                outputFormat: draft.outputFormat
            ),
            onCreateFolder: presentNewFolderDialog
        )
    }

    private var iconSection: some View {
        ModuleEditorIconSection(
            iconURL: $draft.iconURL,
            displayedIconPreviewURL: displayedIconPreviewURL,
            hasCustomIconInput: hasCustomIconInput,
            customIconInputIsInvalid: customIconInputIsInvalid,
            iconURLHint: iconURLHint
        )
    }

    private var publishingSection: some View {
        ModuleEditorPublishingSection(
            outputFileName: $draft.outputFileName,
            outputFormat: $draft.outputFormat,
            publishedRelativePath: previewPublishedRelativePath,
            outputPathNotice: outputPathNotice
        )
    }

    private var refreshPolicySection: some View {
        ModuleEditorSection("刷新策略") {
            ModuleEditorControlRow("刷新间隔", icon: "clock.arrow.circlepath") {
                Picker("刷新间隔", selection: Binding(
                    get: { draft.refreshIntervalMinutes ?? -1 },
                    set: { draft.refreshIntervalMinutes = $0 < 0 ? nil : $0 }
                )) {
                    Text("继承全局（\(ModuleRefreshPlanner.intervalTitle(model.settings.refreshIntervalMinutes))）").tag(-1)
                    ForEach([0, 5, 15, 60, 360, 1_440], id: \.self) { minutes in
                        Text(ModuleRefreshPlanner.intervalTitle(minutes)).tag(minutes)
                    }
                    if let minutes = draft.refreshIntervalMinutes, ![0, 5, 15, 60, 360, 1_440].contains(minutes) {
                        Text(ModuleRefreshPlanner.intervalTitle(minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240, alignment: .leading)
                .accessibilityIdentifier("module-editor.refresh-interval")
            }
            Text("失败后自动退避 1–60 分钟。手动更新可跳过普通退避，但遵守服务器 Retry-After；单独设置的间隔可覆盖全局手动模式。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
        }
    }

    private var sourceSection: some View {
        ModuleEditorSourceSection(
            sourceURL: $draft.sourceURL,
            sourceFormat: $draft.sourceFormat
        )
    }

    private var advancedEditorSection: some View {
        ModuleEditorConversionSection(
            isAdvancedExpanded: $isAdvancedExpanded,
            scriptHubOptions: $draft.scriptHubOptions,
            isNativeModule: isNativeModule
        )
    }

    private func presentNewFolderDialog() {
        newFolderName = ""
        showsNewFolderDialog = true
    }

    private func autofillName(from urlString: String) {
        nameLookup?.cancel()
        guard draft.name.isEmpty || draft.name == autofilledName else { return }
        let requestedName = draft.name
        nameLookup = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled, draft.name == requestedName else { return }
            guard let resolved = await ModuleEditorSourceNameLookup.autofillName(from: urlString) else { return }
            guard !Task.isCancelled, draft.name == requestedName, draft.sourceURL == urlString else { return }
            draft.name = resolved
            autofilledName = resolved
        }
    }

    private func save() {
        guard !isSubmitting else { return }
        isSubmitting = true
        nameLookup?.cancel()
        Task { @MainActor in
            var snapshot = draft
            if module == nil, snapshot.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || snapshot.name == autofilledName,
               let resolved = await ModuleEditorSourceNameLookup.autofillName(from: snapshot.sourceURL) {
                snapshot.name = resolved
                draft.name = resolved
            }
            defer { isSubmitting = false }
            do { try await model.enqueueModuleSave(moduleID: module?.id, draft: snapshot); dismiss() }
            catch { localError = error.localizedDescription }
        }
    }

    private func createFolder() {
        do {
            let folder = try model.createModuleOutputFolder(
                named: newFolderName,
                storageLocation: draft.storageTargets.contains(.local) ? .local : .gitHub,
                outputFormat: draft.outputFormat
            )
            draft.outputFolder = folder
        } catch {
            localError = error.localizedDescription
        }
    }
}
