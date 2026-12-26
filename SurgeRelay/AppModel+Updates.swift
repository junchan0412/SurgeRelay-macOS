import Foundation

@MainActor
extension AppModel {
    func updateAll(only moduleIDs: Set<UUID>? = nil, refreshesScriptHubEngine: Bool = true, trigger: ModuleRefreshTrigger = .manual) async {
        guard !Task.isCancelled else { return }
        let admission = updateAdmission
        guard admission.isAccepted else {
            statusMessage = admission.message
            return
        }
        if settings.syncsLocalModuleDeletions {
            _ = await reconcileExternalLocalDeletions(reason: .fileSystemEvent, moduleIDs: moduleIDs)
            guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning, updateAdmission.isAccepted else { return }
        }
        let candidates = ModuleRefreshPlanner.updateableModules(
            in: modules
        ).filter { module in moduleIDs.map { $0.contains(module.id) } ?? true }
        let selectionGeneration = localChangeGeneration
        let now = Date.now
        let cooldowns = modules.filter { $0.serverRetryAfter.map { $0 > now } ?? false }
        var updateModules: [RelayModule] = []
        for module in candidates {
            let hasCache = trigger == .launch ? await fileStore.hasComponent(id: module.id) : true
            if ModuleRefreshPlanner.shouldRefresh(module, among: cooldowns, trigger: trigger,
                                                  globalIntervalMinutes: settings.refreshIntervalMinutes, hasCache: hasCache, now: now,
                                                  launchDeferredAt: scheduledRefreshBaseline) {
                updateModules.append(module)
            }
        }
        guard selectionGeneration == localChangeGeneration, updateAdmission.isAccepted, !Task.isCancelled else { return }
        let deferredByServer = candidates.filter { ModuleRefreshPlanner.serverDeadline(for: $0, among: cooldowns).map { $0 > now } ?? false }
        if updateModules.isEmpty {
            if trigger == .manual {
                if let module = deferredByServer.first, let date = ModuleRefreshPlanner.serverDeadline(for: module, among: modules) {
                    statusMessage = "\(module.name) 的服务器要求在 \(date.formatted(date: .abbreviated, time: .standard)) 后重试；手动更新也遵守 Retry-After"
                } else { statusMessage = "所选模块没有可更新的来源" }
            }
            return
        }
        cancelAutomaticPublishSchedule()
        let generation = localChangeGeneration
        let originalModules = Dictionary(uniqueKeysWithValues: updateModules.map { ($0.id, $0) })
        var completedHistory: [UpdateHistoryEntry] = []
        beginWork(.updatingModules)
        synchronizationCompletedCount = 0
        synchronizationTotalCount = updateModules.count
        if updateModules.count > 1 { batchResult = ModuleRunSummary(total: updateModules.count) }
        synchronizingModuleIDs = []
        defersModulePersistence = true
        defer { endWork(.updatingModules) }
        await { @MainActor in
            let preparation = Task { @MainActor [self] in
                let needsConversion = updateModules.contains { module in
                    guard let url = URL(string: module.updateSourceURL) else { return false }
                    return !module.outputFormat.isNativeOutput(for: url, sourceFormat: module.sourceFormat)
                }
                let hasEngine = await engineStore.hasScript(named: "Rewrite-Parser.js")
                let missingEngine = needsConversion && !hasEngine
                if (refreshesScriptHubEngine && settings.automaticallyUpdateScriptHub && needsConversion) || missingEngine {
                    await refreshScriptHubInternal()
                }
                guard shouldContinueCurrentWork(generation: generation) else { return }
                if settings.github.repositoryIsPrivate == nil, settings.github.isConfigured,
                   githubTokenStorageStatus != .notChecked, !githubToken.isEmpty {
                    do {
                        settings.github.repositoryIsPrivate = try await githubClient.test(settings: settings.github, token: githubToken)
                        saveSettings()
                    } catch {
                        // 探测失败默认按公开仓库生成 Cloudflare 分发设置，
                        // 明确写入状态而非静默留下 nil。
                        settings.github.repositoryIsPrivate = false
                        statusMessage = "GitHub 仓库可见性探测失败（\(error.localizedDescription)），已按公开仓库处理"
                    }
                }
            }
            updatePreparationTask = preparation
            await withTaskCancellationHandler { await preparation.value } onCancel: { preparation.cancel() }
            updatePreparationTask = nil
            guard shouldContinueCurrentWork(generation: generation) else { return }
            let task = Task { @MainActor [self] in
                await ModuleUpdatePipeline.run(updateModules) { [self] module in
                    await updateSingleModule(module, generation: generation)
                } didComplete: { outcome in
                    if let outcome {
                        synchronizationCompletedCount += 1
                        if synchronizationTotalCount > 1 { batchResult.record(outcome) }
                        else if outcome.failures == 0 { batchResult.failed.removeAll { $0 == outcome.moduleID } }
                    }
                }
            }
            moduleUpdateTask = task
            let outcomes = await withTaskCancellationHandler {
                await task.value
            } onCancel: { task.cancel() }.compactMap { $0 }
            completedHistory = outcomes.flatMap(\.history).sorted { $0.date < $1.date }
            guard shouldContinueCurrentWork(generation: generation) else { return }
            let outputMetrics = StageMetricsRecorder()
            setWorkStage(.cache, moduleID: Self.publishingActivityID, moduleName: "输出整理")
            let outputStarted = ContinuousClock.now
            let outputSucceeded = await StageMetricsContext.$current.withValue(outputMetrics) {
                await finishModuleUpdateRun(
                ModuleUpdateRunResult(
                    moduleIDs: Set(outcomes.map(\.moduleID)),
                    failures: outcomes.reduce(0) { $0 + $1.failures },
                    contentChanged: outcomes.contains(where: \.contentChanged)
                ),
                generation: generation
            )
            }
            setWorkStage(nil, moduleID: Self.publishingActivityID, moduleName: "输出整理")
            let stages = outputMetrics.snapshot.filter { $0.stage != .publish }
            if !stages.isEmpty {
                completedHistory.append(UpdateHistoryEntry(moduleName: "输出整理", outcome: outputSucceeded ? .updated : .failed,
                                                           duration: StageMetricsRecorder.elapsed(since: outputStarted),
                                                           message: outputSucceeded ? "所选模块输出已分别处理；总耗时可能包含本地导出" : "输出整理未完成；总耗时可能包含本地导出",
                                                           stageMetrics: stages))
            }
        }()
        for index in modules.indices where modules[index].state == .updating {
            guard let original = originalModules[modules[index].id] else { continue }
            modules[index].state = ModuleUpdatePipeline.restoredState(for: original)
            modules[index].lastError = original.lastError
            modules[index].lastRefreshAttemptAt = original.lastRefreshAttemptAt
        }
        synchronizingModuleIDs = []
        moduleUpdateTask = nil
        updatePreparationTask = nil
        defersModulePersistence = false
        recordHistory(completedHistory)
        do {
            try persistModulesIfNeeded(force: true)
            try await flushPersistence()
        } catch { presentedError = "保存更新结果失败：\(error.localizedDescription)" }
        if trigger == .manual, !deferredByServer.isEmpty { statusMessage += "；\(deferredByServer.count) 个来源等待服务器 Retry-After 截止时间" }
        if trigger != .scheduled { restartScheduler() }

    }

    func update(moduleID: UUID) async {
        // 仅更新并写出指定模块，不重新发布其他模块。
        guard let module = modules.first(where: { $0.id == moduleID }) else { return }
        let admission = updateAdmission(for: module)
        guard admission.isAccepted else {
            statusMessage = admission.message
            return
        }
        await updateAll(only: [moduleID])
    }

}
