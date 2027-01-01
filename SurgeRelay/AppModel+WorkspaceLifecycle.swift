import Foundation

@MainActor
extension AppModel {
    func prepareForWorkspaceSwitch(timeout: Duration = .seconds(10)) async throws {
        guard workspaceIsActive, !isWorkspaceTransitioning else { throw PreviewContentSaveError.busy }
        guard !workActivity.isActive || workActivity.canCancel else {
            throw RelayError.invalidOutput("当前任务已进入不可取消阶段，完成后才能切换工作区。")
        }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let pendingStartup = startupTask
        let pendingForeground = foregroundWorkTask
        let pendingPreparation = updatePreparationTask
        let pendingConversionTool = conversionToolTask
        let pendingUpdate = moduleUpdateTask
        let pendingAutomaticUpdate = automaticUpdateTask
        let pendingAutomaticPublish = automaticPublishTask
        let pendingScheduler = schedulerTask
        let pendingWatcher = localSourceWatcherTask
        let pendingLocalSync = localSourceSyncTask
        let pendingSharedSync = sharedModuleRegistrySyncTask
        let pendingSharedWatcher = sharedModuleRegistryWatcherTask
        let pendingHealth = sourceHealthSchedulerTask
        let pendingSaves = pendingModuleSaveTask
        isWorkspaceTransitioning = true
        if workActivity.isActive { _ = cancelCurrentWork() }
        isWorking = true
        workCancellationRequested = true
        schedulerTask?.cancel()
        automaticUpdateTask?.cancel()
        pendingModuleSaveTask?.cancel()
        cancelAutomaticPublishSchedule()
        automaticPublishTask?.cancel()
        startupTask?.cancel()
        stopLocalSourceWatching()
        stopSharedModuleRegistryWatching()
        sourceHealthSchedulerTask?.cancel()
        networkPathMonitor.onBecameReachable = nil
        publishReviewTickets.removeAll()
        pendingPublishPreview = nil
        pendingSelectedPublishLintReview = nil
        stageProgressTask?.cancel()
        activeStageProgress.removeAll()
        workActivity.activeStages = nil
        let completion = WorkspaceJoinCompletion()
        let observer = Task { @MainActor in
            await pendingStartup?.value
            await pendingForeground?.value
            await pendingPreparation?.value
            _ = try? await pendingConversionTool?.value
            _ = await pendingUpdate?.value
            await pendingAutomaticUpdate?.value
            await pendingAutomaticPublish?.value
            await pendingScheduler?.value
            await pendingWatcher?.value
            await pendingLocalSync?.value
            await pendingSharedSync?.value
            await pendingSharedWatcher?.value
            await pendingHealth?.value
            await pendingSaves?.value
            completion.finished = true
        }
        defer { observer.cancel() }
        while !completion.finished || workActivity.isActive {
            guard ContinuousClock.now < deadline else {
                throw RelayError.invalidOutput("旧任务尚未完成取消；当前工作区仍保留，请稍后重试。")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        beginWork(.switchingWorkspace)
        workCancellationRequested = true
        previewDraftPersistenceTask?.cancel()
        try persistModulesIfNeeded(force: true)
        enqueueConfiguration(settings, fileName: "settings.json")
        enqueueConfiguration(upstreamState, fileName: "script-hub-state.json")
        enqueueConfiguration(Array(updateHistory.prefix(200)), fileName: "update-history.json")
        if let selectedPublishAttempt { enqueueConfiguration(selectedPublishAttempt, fileName: "selected-publish.json") }
        enqueueConfiguration(pendingModuleSaves, fileName: "pending-module-saves.json")
        await flushPreviewDrafts()
        if let previewDraftPersistenceError { throw RelayError.invalidOutput(previewDraftPersistenceError) }
        try await flushPersistence()
        await fileStore.versionHistoryBarrier()
    }

    func finishWorkspaceRetirement() {
        workspaceIsActive = false
        pendingModuleSaveTask?.cancel()
        networkPathMonitor.cancel()
        persistenceFeedbackTask?.cancel()
        stageProgressTask?.cancel()
        activeStageProgress.removeAll()
        workActivity = .idle
        isWorking = true
        githubToken = ""
    }

    func resumeAfterWorkspaceSwitchFailure() {
        isWorkspaceTransitioning = false
        if workActivity.kind == .switchingWorkspace { endWork(.switchingWorkspace) }
        else if !workActivity.isActive { isWorking = false; workCancellationRequested = false }
        schedulePendingModuleSaves()
        guard hasStarted, !AppRuntimeOptions.isUIQAMode else { return }
        startNetworkRecoveryMonitor()
        restartScheduler()
        refreshLocalSourceWatching()
        refreshSharedModuleRegistryWatching()
        scheduleSharedModuleRegistrySync()
        restartSourceHealthScheduler()
    }
}

@MainActor
private final class WorkspaceJoinCompletion {
    var finished = false
}
