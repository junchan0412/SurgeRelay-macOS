import AppKit
import Foundation
import Observation

enum AppRuntimeOptions {
    static var isUIQAMode: Bool {
        let processInfo = ProcessInfo.processInfo
        return processInfo.environment["SURGE_RELAY_UI_QA"] == "1" ||
            processInfo.arguments.contains("--surge-relay-ui-qa") ||
            (Bundle.main.object(forInfoDictionaryKey: "SurgeRelayUIQA") as? Bool == true)
    }

    static var uiQADirectory: URL {
        let configured = ProcessInfo.processInfo.environment["SURGE_RELAY_UI_QA_ROOT"]
            ?? (Bundle.main.object(forInfoDictionaryKey: "SurgeRelayUIQARoot") as? String)
        if let configured, configured.hasPrefix("/") {
            return URL(filePath: configured, directoryHint: .isDirectory).standardizedFileURL
        }
        return FileManager.default.temporaryDirectory.appending(path: "SurgeRelayUIQA", directoryHint: .isDirectory)
    }
}

@MainActor
@Observable
final class AppModel {
    static let publishingActivityID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let overviewSelectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let activitySelectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    static let conversionToolsSelectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!

    let workspaceID: UUID
    var workspaceName: String
    let cacheDirectoryURL: URL
    let isLegacyWorkspace: Bool
    let runtimeID = UUID()
    var workspaceIsActive = true
    var isWorkspaceTransitioning = false
    @ObservationIgnored var configurationRelocationCommit: (@Sendable (URL) throws -> Void)?
    @ObservationIgnored var configurationRelocationValidation: (@MainActor (URL) throws -> Void)?
    @ObservationIgnored var configurationRelocationFinished: (@MainActor (URL) -> Void)?
    @ObservationIgnored var startupRecoveryFailed = false
    @ObservationIgnored var startupRecoveryPending = false
    @ObservationIgnored var startupTask: Task<Void, Never>?
    @ObservationIgnored var stageProgressTask: Task<Void, Never>?
    @ObservationIgnored var activeStageProgress: [UUID: WorkStageProgress] = [:]

    var modules: [RelayModule] {
        didSet {
            moduleRevision &+= 1
            cachedModuleSummary = nil
        }
    }
    private(set) var moduleRevision: UInt64 = 0
    var settings: AppSettings
    var upstreamState: ScriptHubUpstreamState
    var selectedModuleID: UUID?
    var batchResult = ModuleRunSummary()
    var preflight: PublishCheck?
    @ObservationIgnored var leaveEditor: (@MainActor (@escaping @MainActor () -> Void) -> Void)?

    func requestSelection(_ id: UUID?) {
        guard selectedModuleID != id else { return }
        afterLeavingEditor { [weak self] in self?.selectedModuleID = id }
    }

    func afterLeavingEditor(_ action: @escaping @MainActor () -> Void) {
        if let leaveEditor { leaveEditor(action) } else { action() }
    }

    var isWorking = false
    var statusMessage = "准备就绪"
    var workActivity: WorkActivity = .idle
    var presentedError: String?
    var githubToken: String
    var githubTokenStorageStatus: CredentialStorageStatus
    var credentialProbe: LocalCredentialProbeSnapshot
    /// Set to true to ask the main window to present the in-app settings sheet
    /// (used by the menu bar, the ⌘, command, and the toolbar gear button).
    var presentsSettings = false
    var settingsPage: SettingsPage = .general
    var presentsUpdateChecker = false
    var synchronizationCompletedCount = 0
    var synchronizationTotalCount = 0
    var synchronizingModuleIDs: Set<UUID> = []
    var synchronizingModuleID: UUID? { modules.first { synchronizingModuleIDs.contains($0.id) }?.id }
    var sharedModuleRegistryStatus = SharedModuleRegistryStatus.disabled
    var sharedModuleRegistryConflicts: [SharedModuleRegistryConflict] = []
    var isSynchronizingSharedModuleRegistry = false
    var isCheckingSourceHealth = false
    var sourceHealthSnapshots: [SourceHealthSnapshot] = []
    @ObservationIgnored let sourceHealthService = SourceHealthService()
    @ObservationIgnored var sourceHealthSchedulerTask: Task<Void, Never>?
    var updateHistory: [UpdateHistoryEntry]
    var moduleTemplates: [ModuleTemplate]
    var conversionToolDraft = ConversionToolDraft()
    var nativeToolResult: ConversionToolResult?
    var nativeToolError: String?
    var localModuleOutputFolders: [String] = [ModuleOutputFolder.root]
    var localModuleOutputFoldersByClient: [ModuleOutputFormat: [String]] = [:]
    var githubModuleOutputFolders: [String] = [ModuleOutputFolder.root]
    var selectedPublishAttempt: SelectedPublishAttempt?
    var pendingSelectedPublishLintReview: SelectedPublishLintReview?
    var pendingPublishPreview: PublishPreview?
    var automaticPublishScheduledAt: Date?
    var automaticPublishRunsAt: Date?
    var workCancellationRequested = false

    var persistenceError: String?
    var configurationStorageDirectory: URL
    @ObservationIgnored let configurationWriter: ConfigurationPersistenceWriter
    @ObservationIgnored var configurationWriteRevision: UInt64 = 0
    @ObservationIgnored var persistenceFeedbackTask: Task<Void, Never>?
    @ObservationIgnored var configurationMigrationTask: Task<Void, Never>?

    @ObservationIgnored private lazy var session = URLSession(configuration: .ephemeral)
    @ObservationIgnored private(set) lazy var scriptHubClient = ScriptHubClient(engineStore: engineStore, session: session)
    @ObservationIgnored private(set) lazy var conversionToolService = ConversionToolService(engineStore: engineStore, session: session)
    @ObservationIgnored var conversionToolTask: Task<ConversionToolResult, Error>?
    @ObservationIgnored private(set) lazy var sourceRevisionService = SourceRevisionService(session: session)
    @ObservationIgnored private(set) lazy var upstreamService = ScriptHubUpstreamService(session: session)
    @ObservationIgnored let engineStore: EngineStore
    @ObservationIgnored private let injectedGitHubClient: GitHubClient?
    @ObservationIgnored private(set) lazy var githubClient = injectedGitHubClient ?? GitHubClient(session: session)
    @ObservationIgnored let fileStore: ModuleFileStore
    @ObservationIgnored private(set) lazy var iconStore = ModuleIconStore(cacheDirectory: cacheDirectoryURL, session: session)
    @ObservationIgnored let processingWorker = ModuleProcessingWorker()
    @ObservationIgnored let networkPathMonitor = NetworkPathMonitor()
    @ObservationIgnored let localSourceWatcher = LocalSourceWatcher()
    @ObservationIgnored var sharedModuleRegistrySyncTask: Task<Void, Never>?
    @ObservationIgnored var sharedModuleRegistryBaseline: [UUID: SharedModuleMetadata] = [:]
    @ObservationIgnored var sharedModuleRegistryRevisions: [UUID: [String: UInt64]] = [:]
    @ObservationIgnored let sharedModuleRegistryWatcher = LocalSourceWatcher()
    @ObservationIgnored var sharedModuleRegistryWatcherTask: Task<Void, Never>?
    @ObservationIgnored var foregroundWorkTask: Task<Void, Never>?
    @ObservationIgnored var moduleUpdateTask: Task<[ModuleUpdateOutcome?], Never>?
    @ObservationIgnored var updatePreparationTask: Task<Void, Never>?
    @ObservationIgnored var foregroundWorkIdentifier = UUID()
    @ObservationIgnored var schedulerTask: Task<Void, Never>?
    @ObservationIgnored var scheduledRefreshBaseline: Date?
    @ObservationIgnored var automaticUpdateTask: Task<Void, Never>?
    @ObservationIgnored var pendingAutomaticUpdateModuleIDs = Set<UUID>()
    @ObservationIgnored var pendingModuleSaveTask: Task<Void, Never>?
    var pendingModuleSaves: [PendingModuleSave]
    var activePendingModuleSaveID: UUID?
    @ObservationIgnored var automaticPublishTask: Task<Void, Never>?
    @ObservationIgnored var localSourceWatcherTask: Task<Void, Never>?
    @ObservationIgnored var localSourceSyncTask: Task<Void, Never>?
    @ObservationIgnored var localSourceSyncPendingDelay: Duration?
    @ObservationIgnored var localSourceSyncPendingPaths = Set<String>()
    @ObservationIgnored var localChangeGeneration = 0
    @ObservationIgnored var hasStarted = false
    @ObservationIgnored var githubModuleOutputFoldersLastRefreshedAt: Date?
    @ObservationIgnored var githubModuleOutputFoldersConfiguration: GitHubSettings?
    @ObservationIgnored var localModuleOutputFoldersRootPath: String?
    @ObservationIgnored var localModuleOutputFoldersLastRefreshedAt: Date?
    @ObservationIgnored var localModuleOutputFoldersRootPaths: [ModuleOutputFormat: String] = [:]
    @ObservationIgnored var localModuleOutputFoldersLastRefreshes: [ModuleOutputFormat: Date] = [:]
    @ObservationIgnored static let automaticPublishDelaySeconds = 30
    @ObservationIgnored var cachedModuleSummary: ModuleCollectionSummary?
    @ObservationIgnored let publishReviewTickets = PublishReviewTickets()
    @ObservationIgnored var modulePreviewDrafts: [UUID: ModulePreviewDraft] = [:] {
        didSet { schedulePreviewDraftPersistence() }
    }
    var restoredPreviewDraftIDs: Set<UUID> = []
    var previewDraftPersistenceError: String?
    @ObservationIgnored let previewDraftWriter = PreviewDraftWriter()
    @ObservationIgnored var previewDraftPersistenceTask: Task<Void, Never>?
    @ObservationIgnored var previewDraftRevision: UInt64 = 0
    /// When true, module mutations during a bulk update skip intermediate disk writes
    /// and high-frequency status text churn that would force full-tree observation.
    @ObservationIgnored var defersModulePersistence = false

    init(context: WorkspaceContext? = nil, githubClient: GitHubClient? = nil,
         fileStore: ModuleFileStore? = nil, persistsOnInit: Bool = true) {
        let contextValue = context ?? WorkspaceContext.legacyDefault
        workspaceID = contextValue.id
        workspaceName = contextValue.name
        cacheDirectoryURL = contextValue.cacheDirectory
        isLegacyWorkspace = contextValue.id == WorkspaceContext.legacyID
        configurationStorageDirectory = contextValue.configurationDirectory
        configurationWriter = ConfigurationPersistenceWriter(directory: contextValue.configurationDirectory)
        injectedGitHubClient = githubClient
        engineStore = EngineStore(cacheDirectory: contextValue.cacheDirectory)
        self.fileStore = fileStore ?? ModuleFileStore(cacheDirectory: contextValue.cacheDirectory, configurationDirectory: contextValue.configurationDirectory,
                                                    allowsLegacyFallback: contextValue.allowsLegacyFallback)
        var loadedSettings = PersistenceStore.loadSettings(in: contextValue.configurationDirectory, allowLegacyFallback: contextValue.allowsLegacyFallback)
        if AppRuntimeOptions.isUIQAMode, context == nil || (contextValue.id == WorkspaceContext.legacyID && contextValue.configurationDirectory == PersistenceStore.configurationDirectoryURL) {
            let uiQAModuleDirectory = AppRuntimeOptions.uiQADirectory.appending(path: "Modules", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: uiQAModuleDirectory, withIntermediateDirectories: true)
            loadedSettings.storageMode = .local
            loadedSettings.publishToLocal = true
            loadedSettings.publishToGitHub = false
            loadedSettings.localModuleDirectory = uiQAModuleDirectory.path
        }
        if loadedSettings.github.branch.isEmpty { loadedSettings.github.branch = "main" }
        if loadedSettings.github.directory.isEmpty { loadedSettings.github.directory = "modules" }
        loadedSettings.customModuleOutputFolders = ModuleOutputFolder.options(
            from: loadedSettings.customModuleOutputFolders
        ).filter { !$0.isEmpty }
        var loadedModules = autoreleasepool {
            ModuleNamingPlanner.normalizedModuleNaming(
                PersistenceStore.loadModules(in: contextValue.configurationDirectory, allowLegacyFallback: contextValue.allowsLegacyFallback),
                localModuleDirectory: loadedSettings.localModuleDirectory,
                localModuleDirectories: Dictionary(uniqueKeysWithValues: ModuleOutputFormat.allCases.map {
                    ($0, loadedSettings.localModuleDirectory(for: $0))
                })
            )
        }
        for index in loadedModules.indices where loadedModules[index].state == .updating {
            loadedModules[index].state = ModuleUpdatePipeline.restoredState(for: loadedModules[index])
        }
        loadedSettings.separateLegacyLocalPublishedFiles(modules: loadedModules)
        let legacyGitHubToken = loadedSettings.githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        modules = loadedModules
        settings = loadedSettings
        var loadedUpstreamState = PersistenceStore.loadUpstreamState(in: contextValue.configurationDirectory, allowLegacyFallback: contextValue.allowsLegacyFallback)
        let clearedStaleScriptHubError = Self.clearStaleScriptHubFloatingRevisionError(
            settings: loadedSettings,
            upstreamState: &loadedUpstreamState
        )
        upstreamState = loadedUpstreamState
        updateHistory = PersistenceStore.loadUpdateHistory(in: contextValue.configurationDirectory)
        moduleTemplates = PersistenceStore.loadModuleTemplates(in: contextValue.configurationDirectory)
        pendingModuleSaves = PersistenceStore.loadPendingModuleSaves(in: contextValue.configurationDirectory)
        selectedPublishAttempt = PersistenceStore.loadSelectedPublishAttempt(in: contextValue.configurationDirectory)
        let savedDrafts = PersistenceStore.loadPreviewDrafts(in: contextValue.configurationDirectory)
        let moduleIDs = savedDrafts.isEmpty ? Set<UUID>() : Set(loadedModules.map(\.id))
        let drafts = savedDrafts.filter { moduleIDs.contains($0.key) }
        modulePreviewDrafts = drafts
        restoredPreviewDraftIDs = Set(drafts.keys)
        githubToken = legacyGitHubToken
        githubTokenStorageStatus = legacyGitHubToken.isEmpty ? .notChecked : .legacyConfigurationFallback
        credentialProbe = .notChecked
        sourceHealthSnapshots = PersistenceStore.loadSourceHealth(in: contextValue.configurationDirectory)
        sharedModuleRegistryRevisions = PersistenceStore.loadSharedRegistryRevisions(in: contextValue.configurationDirectory)
        sharedModuleRegistryBaseline = PersistenceStore.loadSharedRegistryBaseline(in: contextValue.configurationDirectory)
            ?? Dictionary(uniqueKeysWithValues: loadedModules.compactMap { module in
            SharedModuleMetadata(module: module, rootDirectoryPath: loadedSettings.localModuleDirectory)
                .map { (module.id, $0) }
        })
        selectedModuleID = Self.overviewSelectionID
        if persistsOnInit, !AppRuntimeOptions.isUIQAMode {
            enqueueConfiguration(loadedSettings, fileName: "settings.json")
            enqueueConfiguration(loadedModules, fileName: "modules.json")
            if clearedStaleScriptHubError {
                enqueueConfiguration(loadedUpstreamState, fileName: "script-hub-state.json")
            }
        }
    }

    private static func clearStaleScriptHubFloatingRevisionError(
        settings: AppSettings,
        upstreamState: inout ScriptHubUpstreamState
    ) -> Bool {
        guard settings.scriptHubModuleURL == AppSettings.defaultScriptHubModuleURL,
              let lastError = upstreamState.lastError,
              lastError.contains("固定 tag 或 commit") else {
            return false
        }
        upstreamState.lastError = nil
        return true
    }

    func start(performLaunchRefresh: Bool = true) {
        guard !hasStarted, workspaceIsActive, !isWorkspaceTransitioning else { return }
        hasStarted = true
        guard !AppRuntimeOptions.isUIQAMode else {
            if let appearance = ProcessInfo.processInfo.environment["SURGE_RELAY_UI_QA_APPEARANCE"] {
                NSApp.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)
            }
            statusMessage = "UI QA 模式：自动任务已暂停"
            schedulePendingModuleSaves()
            return
        }
        applyAppearancePreference()
        let notices = PersistenceStore.recoveryNotices.drain()
        if !notices.isEmpty {
            statusMessage = notices.joined(separator: "；")
        }
        startupRecoveryPending = true
        beginWork(.restoringPreview)
        workActivity.title = "检查恢复记录"
        startupTask = Task { [weak self] in
            guard let self else { return }
            defer {
                startupTask = nil
                schedulePendingModuleSaves()
            }
            do {
                try await recoverPersistedVersionState()
                try await reconcileRecoveredLocalResources()
            } catch {
                endWork(.restoringPreview)
                hasStarted = false
                startupRecoveryFailed = true
                startupRecoveryPending = false
                presentedError = "启动恢复未完成，自动任务暂未启动：\(error.localizedDescription)"
                return
            }
            startupRecoveryFailed = false
            startupRecoveryPending = false
            endWork(.restoringPreview)
            guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning else { return }
            scheduledRefreshBaseline = (!performLaunchRefresh || !settings.automaticallyUpdateOnLaunch) ? .now : nil
            startNetworkRecoveryMonitor()
            guard !Task.isCancelled, workspaceIsActive else { return }
            await refreshModuleMetadataFromCache()
            guard !Task.isCancelled, workspaceIsActive else { return }
            await synchronizeSharedModuleRegistry()
            refreshSharedModuleRegistryWatching()
            restartSourceHealthScheduler()
            guard !Task.isCancelled, workspaceIsActive else { return }
            // 在启动期任何自动更新之前先处理磁盘上已被直接删除的本地模块，
            // 防止已删文件在启动更新或输出刷新中被自动写回恢复。
            _ = await reconcileExternalLocalDeletions(reason: .launch)
            guard !Task.isCancelled, workspaceIsActive else { return }
            refreshLocalSourceWatching()
            if !performLaunchRefresh {
                await syncChangedLocalSources(reason: .launch)
                guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning else { return }
                restartScheduler()
                return
            }
            let missingEngine = !(await engineStore.hasScript(named: "Rewrite-Parser.js"))
            if settings.automaticallyUpdateOnLaunch,
               await ModuleRefreshPlanner.shouldUpdateOnLaunch(
                   modules: modules,

                   refreshIntervalMinutes: settings.refreshIntervalMinutes,
                   componentExists: { [fileStore] id in
                       await fileStore.hasComponent(id: id)
                   }
               ) {
                await updateAll(trigger: .launch)
            } else if UpdateCoordinator.shouldRefreshScriptHub(
                missingEngine: missingEngine,
                settings: settings,
                upstreamState: upstreamState
            ) {
                await refreshScriptHub(showProgress: false)
            } else if settings.automaticallyUpdateOnLaunch, modules.contains(where: shouldUpdateModule) {
                statusMessage = "模块仍在刷新周期内，无需重新加载"
            }
            // App 未运行期间发生的本地文件改动不会产生 FSEvents 通知，
            // 启动后补扫一次，避免手工编辑的模块一直停留在旧内容。
            guard !Task.isCancelled, workspaceIsActive else { return }
            await syncChangedLocalSources(reason: .launch)
            guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning else { return }
            restartScheduler()
        }
    }

    func saveSettings() {
        settings.storageMode = settings.publishToGitHub ? .gitHub : .local
        if !settings.publishToGitHub || !settings.automaticallyPublish {
            cancelAutomaticPublishSchedule()
        }
        enqueueConfiguration(settings, fileName: "settings.json")
    }

    var modulePreviewProvider: ModulePreviewContentProvider {
        ModulePreviewContentProvider(
            hasComponent: { [fileStore] id in
                await fileStore.hasComponent(id: id)
            },
            readComponent: { [fileStore] id in
                try await fileStore.readComponent(id: id)
            },
            readConvertedComponent: { [fileStore] id in
                try await fileStore.readConvertedComponent(id: id)
            },
            writeComponent: { [fileStore] content, id in
                try await fileStore.writeComponent(content, id: id)
            },
            materialize: { [processingWorker] content, overrides in
                await processingWorker.configurableContent(content, overrides: overrides)
            },
            argumentInfo: { [processingWorker] content in
                await processingWorker.argumentInfo(in: content)
            },
            applyingModuleMetadata: { [processingWorker] name, category, desc, iconURL, content in
                await processingWorker.applyingModuleMetadata(
                    name: name,
                    category: category,
                    desc: desc,
                    iconURL: iconURL,
                    to: content, alreadySanitized: true
                )
            }
        )
    }

}
