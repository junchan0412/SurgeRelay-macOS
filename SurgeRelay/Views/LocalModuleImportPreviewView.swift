import AppKit
import SwiftUI

struct LocalModuleImportPreviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedCandidateIDs: Set<String>
    @State private var candidates: [LocalModuleScanCandidate]
    @State private var skippedFiles: [LocalModuleScanSkippedFile]
    @State private var skippedSearchText = ""
    @State private var skippedReason = "全部"
    @State private var isImporting = false
    @State private var isRefreshing = false
    @State private var refreshError: String?
    @State private var editedFields: [String: Set<WritableKeyPath<LocalModuleScanCandidate, String>>] = [:]
    @State private var destinations: [String: ModuleOutputFormat] = [:]
    @State private var sourceWatcher = LocalSourceWatcher()

    init(
        candidates: [LocalModuleScanCandidate],
        skippedFiles: [LocalModuleScanSkippedFile],
        selectedCandidateIDs: Binding<Set<String>>
    ) {
        _candidates = State(initialValue: candidates)
        _skippedFiles = State(initialValue: skippedFiles)
        _selectedCandidateIDs = selectedCandidateIDs
    }

    private var selectedCandidates: [LocalModuleScanCandidate] {
        candidates.filter { selectedCandidateIDs.contains($0.id) }.map { item in
            var copy = item
            copy.outputFormat = destinations[item.id] ?? item.outputFormat
            return copy
        }
    }

    private var hasInvalidSelection: Bool {
        selectedCandidates.contains { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var selfAuthoredCandidateCount: Int {
        candidates.filter { $0.initialSource == .selfAuthored }.count
    }

    private var subscribedCandidateCount: Int {
        candidates.filter { $0.initialSource.isSubscribed }.count
    }

    private var remoteCandidateCount: Int {
        candidates.filter { $0.initialSource.isRemote }.count
    }

    private var managedOutputCandidateCount: Int {
        candidates.filter(\.wasManagedPublishedOutput).count
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                "导入本地模块",
                subtitle: refreshError ?? LocalModuleImportPlanner.scanStatus(
                    for: LocalModuleScanReport(candidates: candidates, skippedFiles: skippedFiles)),
                systemImage: "folder.badge.plus"
            ) {
                Button(isRefreshing ? "刷新中…" : "刷新") {
                    Task { await refreshCandidates() }
                }
                .controlSize(.small)
                .disabled(isRefreshing || isImporting || model.isWorking)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    importSummaryStrip
                    if !candidates.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("可导入模块")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 2)
                            ForEach(candidates) { candidate in
                                importCandidateCard(candidate: candidate)
                            }
                        }
                    }
                    if !skippedFiles.isEmpty {
                        skippedFilesSection
                    }
                    if candidates.isEmpty && skippedFiles.isEmpty {
                        ContentUnavailableView("没有可导入文件", systemImage: "folder")
                            .frame(maxWidth: .infinity, minHeight: 240)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.visible)
            .background(Design.Palette.canvas)

            SheetActionFooter {
                Button("全选") {
                    selectedCandidateIDs = Set(candidates.map(\.id))
                }
                .controlSize(.small)
                Button("全不选") {
                    selectedCandidateIDs.removeAll()
                }
                .controlSize(.small)
                Spacer()
                Text(selectionSummary)
                    .font(.caption)
                    .foregroundStyle(hasInvalidSelection ? Design.Palette.error : .secondary)
                Button("取消", role: .cancel) { dismiss() }
                    .disabled(isImporting)
                Button(isImporting ? "正在导入…" : "导入所选") {
                    Task { await importSelectedCandidates() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedCandidates.isEmpty || hasInvalidSelection || isImporting || model.isWorking)
            }
        }
        .frame(width: 760, height: 560)
        .task(id: directoryWatchKey) {
            let paths = LocalSourceSyncPlanner.minimalDirectorySet(ModuleOutputFormat.allCases.compactMap { format in
                let storage = model.settings.localStorage(for: format)
                guard storage.isEnabled, !storage.directory.isEmpty else { return nil }
                return LocalSourceSyncPlanner.canonicalDirectoryPath(storage.directory)
            })
            let events = sourceWatcher.start(paths: paths)
            await refreshCandidates()
            if let events {
                for await _ in events {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    await refreshCandidates()
                }
            }
        }
        .onChange(of: model.isWorking) { _, isWorking in
            if !isWorking { Task { await refreshCandidates() } }
        }
        .onDisappear { sourceWatcher.stop() }
    }

    private var importSummaryStrip: some View {
        HStack(spacing: 8) {
            MetadataPill("\(candidates.count) 个可导入", systemImage: "doc.text", tint: Design.Palette.accent)
            if selfAuthoredCandidateCount > 0 {
                MetadataPill("\(selfAuthoredCandidateCount) 个自写", systemImage: "pencil.and.outline")
            }
            if subscribedCandidateCount > 0 {
                MetadataPill("\(subscribedCandidateCount) 个订阅", systemImage: "link")
            }
            if remoteCandidateCount > 0 {
                MetadataPill("\(remoteCandidateCount) 个远程", systemImage: "globe")
            }
            if managedOutputCandidateCount > 0 {
                MetadataPill("\(managedOutputCandidateCount) 个 Relay 输出", systemImage: "arrow.triangle.2.circlepath")
            }
            MetadataPill("\(selectedCandidates.count) 个已选", systemImage: "checkmark.circle", tint: Design.Palette.success)
            if !skippedFiles.isEmpty {
                MetadataPill("\(skippedFiles.count) 个跳过", systemImage: "exclamationmark.triangle", tint: Design.Palette.warning)
            }
            Spacer(minLength: 0)
        }
    }

    private var selectionSummary: String {
        if hasInvalidSelection { return "已选择项需要填写名称" }
        guard !candidates.isEmpty else { return "没有可导入文件" }
        return "已选择 \(selectedCandidates.count) / \(candidates.count)"
    }

    private var skippedFilesSection: some View {
        DetailInfoSection("已跳过（\(skippedFiles.count)）") {
            DisclosureGroup("查看跳过原因") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("搜索文件路径或原因", text: $skippedSearchText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .accessibilityIdentifier("local-import.skipped-search")
                    Picker("跳过原因", selection: $skippedReason) {
                        Text("全部").tag("全部")
                        ForEach(Set(skippedFiles.map(\.reason)).sorted(), id: \.self) { reason in
                            Text(reason).tag(reason)
                        }
                    }.controlSize(.small)
                    if filteredSkippedFiles.isEmpty {
                        Text("没有匹配的跳过项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(skippedReasonGroups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(group.reason) · \(group.files.count)")
                                    .font(.system(size: 11, weight: .semibold))
                                ForEach(group.files) { file in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "minus.circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                        Text(file.relativePath)
                                            .font(.system(size: 11, design: .monospaced))
                                            .textSelection(.enabled)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
        }
    }

    private func importCandidateCard(candidate: LocalModuleScanCandidate) -> some View {
        let isSelected = selectedCandidateIDs.contains(candidate.id)
        return HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: selectionBinding(forID: candidate.id))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(candidate.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名模块" : candidate.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                    Picker("客户端", selection: Binding(get: { destinations[candidate.id] ?? candidate.outputFormat },
                        set: { destinations[candidate.id] = $0 })) {
                        ForEach(ModuleOutputFormat.allCases.filter { format in
                            format == candidate.outputFormat || (model.settings.isLocalPublishingEnabled(for: format) &&
                                LocalSourcePathResolver.canonicalDirectoryURL(for: model.settings.localModuleDirectory(for: format)) ==
                                LocalSourcePathResolver.canonicalDirectoryURL(for: candidate.rootDirectoryPath ?? "") &&
                                LocalModuleScanner.accepts(URL(fileURLWithPath: candidate.relativePath), outputFormat: format))
                        }) { Text($0.title).tag($0) }
                    }.fixedSize().help("仅可选择共用此目录且兼容原文件格式的客户端")
                    Spacer()
                    Text(candidate.localStorageRelativePath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Text("名称")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("模块名称", text: textBinding(forID: candidate.id, keyPath: \.name))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    }
                    HStack(spacing: 6) {
                        Text("标签")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("可选分类", text: textBinding(forID: candidate.id, keyPath: \.category))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 150)
                    }
                }
                .disabled(!isSelected)

                if model.modules.contains(where: { ModuleSourceIdentity.matches($0.updateSourceURL, candidate.sourceURL) || $0.publishedRelativePath == candidate.relativePath }) ||
                    candidates.contains(where: { $0.id != candidate.id && ModuleSourceIdentity.matches($0.sourceURL, candidate.sourceURL) }) {
                    Label("来源或文件路径重复，请核对客户端和所选项目", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Text(candidate.sourceURL.removingPercentEncoding ?? candidate.sourceURL)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if candidate.wasManagedPublishedOutput {
                    Label(candidate.scriptHubSubscription == nil ? "Surge Relay 输出 · 本地文件来源"
                        : "Surge Relay 输出 · 已恢复订阅来源", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.accent)
                    if let managedPath = candidate.managedPublishedRelativePath,
                       LocalSourcePathResolver.pathIdentity(managedPath)
                        != LocalSourcePathResolver.pathIdentity(candidate.localStorageRelativePath) {
                        Text("原输出路径：\(managedPath)；本机路径：\(candidate.localStorageRelativePath)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Text("导入只会在本机建立管理记录，不会改写 iCloud 中的原文件。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Design.Palette.surface, in: RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                .strokeBorder(isSelected ? Design.Palette.accent.opacity(0.45) : Design.Palette.stroke, lineWidth: 1)
        }
        .opacity(isSelected ? 1 : 0.62)
    }

    private var filteredSkippedFiles: [LocalModuleScanSkippedFile] {
        let query = skippedSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return skippedFiles.filter {
            (skippedReason == "全部" || $0.reason == skippedReason)
                && (query.isEmpty || $0.relativePath.localizedCaseInsensitiveContains(query)
                    || $0.reason.localizedCaseInsensitiveContains(query))
        }
    }

    private var skippedReasonGroups: [LocalModuleSkippedReasonGroup] {
        Dictionary(grouping: filteredSkippedFiles, by: \.reason)
            .map { LocalModuleSkippedReasonGroup(reason: $0.key, files: $0.value) }
            .sorted {
                if $0.files.count != $1.files.count { return $0.files.count > $1.files.count }
                return $0.reason.localizedStandardCompare($1.reason) == .orderedAscending
            }
    }

    private func selectionBinding(forID id: String) -> Binding<Bool> {
        Binding(
            get: { selectedCandidateIDs.contains(id) },
            set: { isSelected in
                if isSelected {
                    selectedCandidateIDs.insert(id)
                } else {
                    selectedCandidateIDs.remove(id)
                }
            }
        )
    }

    private func textBinding(forID id: String, keyPath: WritableKeyPath<LocalModuleScanCandidate, String>) -> Binding<String> {
        Binding(
            get: { candidates.first(where: { $0.id == id })?[keyPath: keyPath] ?? "" },
            set: {
                guard let index = candidates.firstIndex(where: { $0.id == id }) else { return }
                editedFields[id, default: []].insert(keyPath)
                candidates[index][keyPath: keyPath] = $0
            }
        )
    }

    private var directoryWatchKey: String {
        ModuleOutputFormat.allCases.map { format in
            let storage = model.settings.localStorage(for: format)
            return "\(format.rawValue):\(storage.isEnabled):\(storage.directory)"
        }.joined(separator: "|") + ":\(model.moduleRevision)"
    }

    private func refreshCandidates() async {
        guard !isImporting, !model.isWorking else { return }
        let watchKey = directoryWatchKey
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let report = try await model.scanExistingLocalModules(reportsProgress: false)
            guard !Task.isCancelled, watchKey == directoryWatchKey else { return }
            let previous = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
            candidates = report.candidates.map { scanned in
                var candidate = scanned
                if let fields = editedFields[candidate.id], let draft = previous[candidate.id],
                   draft.rootDirectoryPath == candidate.rootDirectoryPath {
                    for keyPath in fields { candidate[keyPath: keyPath] = draft[keyPath: keyPath] }
                }
                return candidate
            }
            let retainedIDs = Set(candidates.compactMap { candidate in
                previous[candidate.id]?.rootDirectoryPath == candidate.rootDirectoryPath ? candidate.id : nil
            })
            destinations = destinations.filter { retainedIDs.contains($0.key) }
            selectedCandidateIDs.formIntersection(retainedIDs)
            editedFields = editedFields.filter { retainedIDs.contains($0.key) }
            skippedFiles = report.skippedFiles
            refreshError = nil
        } catch is CancellationError {
        } catch {
            refreshError = "刷新失败：\(error.localizedDescription)"
        }
    }

    private func importSelectedCandidates() async {
        let selected = selectedCandidates
        guard !selected.isEmpty, !hasInvalidSelection else { return }
        isImporting = true
        await model.importLocalModules(selected)
        isImporting = false
        dismiss()
    }
}

private struct LocalModuleSkippedReasonGroup: Identifiable {
    let reason: String
    let files: [LocalModuleScanSkippedFile]

    var id: String { reason }
}

struct ModuleLinksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var links = ""
    @State private var rows: [Row] = []
    @State private var error: String?
    @State private var busy = false
    private struct Row: Identifiable {
        let id = UUID()
        var draft: ModuleDraft
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(rows.isEmpty ? "批量添加链接 · 每行一个 HTTP 或 HTTPS 地址" : "导入预览 · \(rows.count) 个模块").font(.headline)
            if rows.isEmpty {
                TextEditor(text: $links).font(.body.monospaced()).border(.secondary.opacity(0.3))
            } else {
                List($rows) { $row in
                    VStack(alignment: .leading) {
                        Text(row.draft.sourceURL).font(.caption).lineLimit(1).truncationMode(.middle)
                        HStack {
                            TextField("模块名称", text: $row.draft.name)
                            TextField("标签", text: $row.draft.category)
                            Picker("客户端", selection: $row.draft.outputFormat) {
                                ForEach(ModuleOutputFormat.allCases) { Text($0.title).tag($0) }
                            }.labelsHidden().fixedSize()
                            Picker("存放", selection: $row.draft.storageLocation) {
                                ForEach(ModuleStorageLocation.allCases) { Text($0.title).tag($0) }
                            }.labelsHidden().fixedSize()
                            Button("移除") { rows.removeAll { $0.id == row.id } }.buttonStyle(.borderless)
                        }
                        if let duplicate = row.draft.duplicate(in: model.modules) {
                            Text("来源或路径与“\(duplicate.name)”重复").foregroundStyle(.orange)
                        } else if rows.contains(where: { $0.id != row.id && (ModuleSourceIdentity.matches($0.draft.sourceURL, row.draft.sourceURL) || $0.draft.publishedRelativePath() == row.draft.publishedRelativePath()) }) {
                            Text("本批次有相同来源或路径，请核对客户端及名称").foregroundStyle(.orange)
                        }
                    }.padding(.vertical, 4)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button("取消", role: .cancel) { dismiss() }
                Spacer()
                if rows.isEmpty {
                    Button("预览") {
                        let items = links.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        let drafts = items.map { link in
                            var draft = ModuleDraft(defaultStorageLocation: .preferredDefault(publishToLocal: model.settings.publishToLocal))
                            draft.sourceURL = link
                            draft.name = FilenameSanitizer.suggestedName(from: link)
                            return Row(draft: draft)
                        }
                        guard !drafts.isEmpty, drafts.allSatisfy({ $0.draft.validationIssue == nil && URL(string: $0.draft.sourceURL)?.isFileURL == false }) else {
                            error = "请逐行填写有效的 HTTP 或 HTTPS 地址。"; return
                        }
                        rows = drafts
                        error = nil
                    }.buttonStyle(.borderedProminent)
                } else {
                    Button("返回链接") { rows = []; error = nil }
                    Button("确认添加") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await model.enqueueBatch(rows.map { (nil, $0.draft) }); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(22).frame(width: 740, height: 490).disabled(busy).interactiveDismissDisabled(busy)
    }
}
