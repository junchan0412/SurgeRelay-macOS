import SwiftUI
import AppKit

struct ModuleDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var argumentInfo = ModuleArgumentInfo()
    @State private var localOutput: LocalModuleOutputSnapshot?
    @State private var localOutputAdoption: LocalOutputAdoptionReview?
    @State private var isPreparingLocalAdoption = false
    @State private var localOutputError: String?
    @State private var syncComparison: ModuleSyncComparison?
    @State private var showsVersionHistory = false
    @State private var showsLint = false
    @State private var showsTemplateName = false
    @State private var templateName = ""
    let module: RelayModule
    let onEdit: () -> Void
    var onOpenPreview: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                moduleSummaryHeader
                DiagnosticsSection(
                    module: module,
                    onOpenPreview: onOpenPreview,
                    loadSyncComparison: loadSyncComparison,
                    onEdit: onEdit
                )
                PublishingSection(
                    module: module,
                    localOutput: $localOutput,
                    localOutputError: $localOutputError,
                    isPreparingLocalAdoption: $isPreparingLocalAdoption,
                    onWriteLocalOutput: writeLocalOutput,
                    onSyncMissingDeletion: syncMissingLocalDeletion,
                    onPrepareLocalAdoption: prepareLocalOutputAdoption,
                    onRevealInFinder: revealLocalFileInFinder
                )
                SourceAndStorageSection(module: module)
                SynchronizationSection(module: module, loadSyncComparison: loadSyncComparison)
                ArgumentsSection(module: module, argumentInfo: $argumentInfo)
                AdvancedSection(module: module)
            }
            .frame(maxWidth: 960, alignment: .topLeading)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Design.Palette.canvas)
        .accessibilityIdentifier("module-detail.root")
        .alert("保存模块模板", isPresented: $showsTemplateName) {
            TextField("模板名称", text: $templateName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                Task {
                    do { try await model.saveModuleTemplate(moduleID: module.id, name: templateName) }
                    catch { model.presentedError = error.localizedDescription }
                }
            }
        } message: {
            Text("保存格式、分类、输出和常用转换选项，不复制来源地址或凭据。")
        }
        .sheet(isPresented: $showsLint) {
            ModuleLintView(moduleID: module.id).environment(model)
        }
        .sheet(isPresented: $showsVersionHistory) {
            ModuleVersionHistoryView(moduleID: module.id).environment(model)
        }
        .sheet(item: $syncComparison) { comparison in
            ModuleSyncComparisonView(comparison: comparison).environment(model)
        }
        .sheet(item: $localOutputAdoption, onDismiss: {
            Task { await refreshLocalOutput() }
        }) { review in
            LocalOutputAdoptionView(review: review).environment(model)
        }
        .task(id: "\(module.id.uuidString)-\(module.contentHash ?? "")") {
            argumentInfo = await model.moduleArgumentInfo(for: module)
        }
        .task(id: localOutputRefreshKey) {
            guard !model.isWorking else { return }
            await refreshLocalOutput()
        }
        .onChange(of: module.id) { _, _ in localOutputError = nil }
        .onChange(of: localPublishedPath) { _, _ in localOutputError = nil }
    }

    private var moduleSummaryHeader: some View {
        ModuleDetailSummaryHeader(
            module: module,
            localOutput: currentLocalOutput,
            onEdit: onEdit,
            onOpenPreview: onOpenPreview,
            onShowLint: { showsLint = true },
            onShowVersionHistory: { showsVersionHistory = true },
            onShowTemplateSave: {
                templateName = module.name
                showsTemplateName = true
            },
            onCompareSync: canCompareSync ? { loadSyncComparison() } : nil
        )
    }

    private var canCompareSync: Bool {
        module.hasLocalStorageTarget && module.hasGitHubStorageTarget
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

    private var localOutputRefreshKey: String {
        "\(module.id)|\(localPublishedPath)|\(model.moduleRevision)|\(model.isWorking)|\(scenePhase)"
    }

    private func refreshLocalOutput() async {
        guard PublishCoordinator.shouldPublishStandalone(module, destination: .local) else { localOutput = nil; return }
        let snapshot = await model.localModuleOutputSnapshot(for: module)
        guard !Task.isCancelled, snapshot.path == localPublishedPath else { return }
        localOutput = snapshot
    }

    private func loadSyncComparison() {
        Task {
            do { syncComparison = try await model.moduleSyncComparison(moduleID: module.id) }
            catch { model.presentedError = error.localizedDescription }
        }
    }

    private func revealLocalFileInFinder() {
        guard !localPublishedPath.isEmpty else { return }
        let fileURL = URL(filePath: localPublishedPath)
        let folderURL = fileURL.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else if FileManager.default.fileExists(atPath: folderURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([folderURL])
        }
    }

    private func writeLocalOutput() {
        Task {
            do {
                try await model.writeLocalModuleOutput(moduleID: module.id)
                localOutputError = nil
            } catch {
                localOutputError = error.localizedDescription
            }
            await refreshLocalOutput()
        }
    }

    private func syncMissingLocalDeletion() {
        Task {
            if module.hasGitHubStorageTarget {
                await model.removeLocalStorageTarget(moduleID: module.id)
                await refreshLocalOutput()
            } else {
                await model.deleteModule(id: module.id, mode: .removeFromList)
            }
        }
    }

    private func prepareLocalOutputAdoption() {
        Task {
            isPreparingLocalAdoption = true
            localOutputError = nil
            defer { isPreparingLocalAdoption = false }
            do {
                localOutputAdoption = try await model.prepareLocalOutputAdoption(moduleID: module.id)
            } catch {
                localOutputError = error.localizedDescription
            }
        }
    }
}
