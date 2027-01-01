import Foundation

@MainActor
extension AppModel {
    func keepCachedModuleAndPauseAutomaticUpdates(moduleID: UUID) async throws {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking else { throw PreviewContentSaveError.busy }
        guard let index = modules.firstIndex(where: { $0.id == moduleID }) else { throw RelayError.moduleMissing }
        let original = modules[index]
        guard await fileStore.hasComponent(id: moduleID) else {
            throw RelayError.invalidOutput("该模块没有可保留的缓存，请先检查或替换来源地址。")
        }
        guard let currentIndex = modules.firstIndex(where: { $0.id == moduleID }),
              modules[currentIndex] == original, !isWorking, workspaceIsActive, !isWorkspaceTransitioning else {
            throw PreviewContentSaveError.changed
        }
        registerLocalChange()
        modules[currentIndex].refreshIntervalMinutes = 0
        try persistModules()
        try await flushPersistence()
        restartScheduler()
        statusMessage = "已保留现有缓存并暂停此模块自动更新；仍可手动更新或替换来源地址"
    }

    func setChecksSourceHealthAutomatically(_ enabled: Bool) {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking else { return }
        settings.checksSourceHealthAutomatically = enabled
        saveSettings()
        restartSourceHealthScheduler()
    }

    func restartSourceHealthScheduler() {
        sourceHealthSchedulerTask?.cancel()
        sourceHealthSchedulerTask = nil
        guard settings.checksSourceHealthAutomatically, workspaceIsActive, !isWorkspaceTransitioning,
              !AppRuntimeOptions.isUIQAMode else { return }
        sourceHealthSchedulerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, workspaceIsActive, !isWorkspaceTransitioning else { return }
                if !isWorking { await checkSourceHealth() }
                do { try await Task.sleep(for: .seconds(6 * 60 * 60)) } catch { return }
            }
        }
    }

    func checkSourceHealth(moduleIDs: Set<UUID>? = nil) async {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking, !isCheckingSourceHealth else { return }
        isCheckingSourceHealth = true
        defer { isCheckingSourceHealth = false }
        let generation = localChangeGeneration
        let previous = Dictionary(uniqueKeysWithValues: sourceHealthSnapshots.map { ($0.moduleID, $0) })
        let selected = modules.filter { moduleIDs?.contains($0.id) ?? true }
        var results: [SourceHealthSnapshot] = []
        for module in selected {
            guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning,
                  localChangeGeneration == generation else { return }
            let hasCache = await fileStore.hasComponent(id: module.id)
            do {
                results.append(try await sourceHealthService.check(module, hasCache: hasCache, previous: previous[module.id]))
            } catch { return }
        }
        guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning,
              localChangeGeneration == generation else { return }
        let checkedIDs = Set(selected.map(\.id))
        let currentIDs = Set(modules.map(\.id))
        sourceHealthSnapshots = (sourceHealthSnapshots.filter {
            !checkedIDs.contains($0.moduleID) && currentIDs.contains($0.moduleID)
        } + results).sorted { $0.moduleName.localizedStandardCompare($1.moduleName) == .orderedAscending }
        enqueueConfiguration(sourceHealthSnapshots, fileName: "source-health.json")
        statusMessage = "来源健康检查完成：\(results.filter(\.isReachable).count)/\(results.count) 可访问；未转换或发布模块"
    }
}
