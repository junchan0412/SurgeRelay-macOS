import Foundation

/// 触发本地来源同步的原因，只用于状态文案与日志语义。
enum LocalSourceSyncReason: Equatable, Sendable {
    /// App 启动后的补扫：覆盖 App 未运行期间发生的改动。
    case launch
    /// FSEvents 报告本地目录发生改动。
    case fileSystemEvent
    /// 用户手动要求立即检查本地来源。
    case manual
}

@MainActor
extension AppModel {
    /// 按当前模块与设置重建本地来源监听。监听集合没有变化时保持现有事件流。
    func refreshLocalSourceWatching() {
        guard workspaceIsActive, !isWorkspaceTransitioning, !startupRecoveryPending, !startupRecoveryFailed, !AppRuntimeOptions.isUIQAMode else { return }
        guard settings.watchesLocalModuleChanges || settings.syncsLocalModuleDeletions else {
            stopLocalSourceWatching()
            return
        }
        let roots = ModuleOutputFormat.allCases.filter { settings.localStorage(for: $0).isEnabled }.map { settings.localModuleDirectory(for: $0) }
        let paths = LocalSourceSyncPlanner.watchedDirectories(modules: modules, localModuleDirectories: roots)
        guard !paths.isEmpty else {
            stopLocalSourceWatching()
            return
        }
        guard !localSourceWatcher.watches(paths) else { return }
        localSourceWatcherTask?.cancel()
        guard let events = localSourceWatcher.start(paths: paths) else { return }
        localSourceWatcherTask = Task { [weak self] in
            for await paths in events {
                guard let self, !Task.isCancelled else { return }
                self.scheduleLocalSourceSync(changedPaths: Set(paths))
            }
        }
    }

    func stopLocalSourceWatching() {
        localSourceWatcherTask?.cancel()
        localSourceWatcherTask = nil
        localSourceSyncTask?.cancel()
        localSourceSyncTask = nil
        localSourceSyncPendingDelay = nil
        localSourceSyncPendingPaths.removeAll()
        localSourceWatcher.stop()
    }

    func setWatchesLocalModuleChanges(_ enabled: Bool) {
        guard settings.watchesLocalModuleChanges != enabled else { return }
        settings.watchesLocalModuleChanges = enabled
        saveSettings()
        if enabled {
            refreshLocalSourceWatching()
            statusMessage = "已开启本地模块改动自动同步"
            Task { await syncChangedLocalSources(reason: .manual) }
        } else {
            refreshLocalSourceWatching()
            statusMessage = "已关闭本地模块改动自动同步"
        }
    }

    func setSyncsLocalModuleDeletions(_ enabled: Bool) {
        guard settings.syncsLocalModuleDeletions != enabled else { return }
        settings.syncsLocalModuleDeletions = enabled
        saveSettings()
        refreshLocalSourceWatching()
        if enabled {
            statusMessage = "已开启本地文件删除自动同步"
            Task { await syncChangedLocalSources(reason: .manual) }
        } else {
            statusMessage = "已关闭本地文件删除自动同步（外部删除后仅标记缺失，不会自动恢复）"
        }
    }

    /// 合并一段时间内的多次文件事件，只在安静下来之后同步一次。
    ///
    /// iCloud 落地和编辑器保存会产生连续事件，
    /// 直接逐事件同步会重复转换同一批模块。
    func scheduleLocalSourceSync(after delay: Duration = .milliseconds(350), changedPaths: Set<String> = []) {
        guard workspaceIsActive, !isWorkspaceTransitioning else { return }
        localSourceSyncPendingDelay = delay
        localSourceSyncPendingPaths.formUnion(changedPaths)
        guard localSourceSyncTask == nil else { return }
        localSourceSyncTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled || self.localSourceSyncTask?.isCancelled == true {
                    self.localSourceSyncTask = nil
                }
            }
            while let delay = self.localSourceSyncPendingDelay {
                self.localSourceSyncPendingDelay = nil
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled else { return }
                if self.localSourceSyncPendingDelay != nil { continue }
                let paths = self.localSourceSyncPendingPaths
                self.localSourceSyncPendingPaths.removeAll()
                await self.syncChangedLocalSources(reason: .fileSystemEvent, changedPaths: paths)
            }
        }
    }

    /// 同步磁盘上已被外部删除的本地模块文件：开启自动同步时移除仅本地模块或取消双目标的本地存放；关闭时仅标记缺失且不再自动恢复。
    @discardableResult
    func reconcileExternalLocalDeletions(
        reason: LocalSourceSyncReason,
        changedPaths: Set<String>? = nil,
        moduleIDs: Set<UUID>? = nil
    ) async -> Set<UUID> {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking else { return [] }
        let snapshotModules = modules
        let snapshotSettings = settings
        let snapshotGeneration = localChangeGeneration
        let deletions = await Task.detached(priority: .utility) {
            LocalSourceSyncPlanner.externalDeletions(
                modules: snapshotModules,
                settings: snapshotSettings,
                changedPaths: changedPaths,
                moduleIDs: moduleIDs
            )
        }.value
        guard !deletions.isEmpty,
              !Task.isCancelled,
              workspaceIsActive,
              !isWorkspaceTransitioning,
              !isWorking,
              localChangeGeneration == snapshotGeneration else {
            return []
        }

        if !settings.syncsLocalModuleDeletions {
            var affected = Set<UUID>()
            var metadataChanged = false
            for deletion in deletions {
                guard let index = modules.firstIndex(where: { $0.id == deletion.moduleID }) else { continue }
                affected.insert(deletion.moduleID)
                if deletion.isSelfAuthoredSource {
                    let message = "本地来源文件已缺失：\(deletion.deletedPath)"
                    if modules[index].lastError != message || modules[index].state != .failed {
                        modules[index].state = .failed
                        modules[index].lastError = message
                        metadataChanged = true
                    }
                } else {
                    let message = "本地模块文件已被外部删除（未自动恢复）：\(deletion.deletedPath)"
                    if modules[index].localOutputError != message {
                        modules[index].localOutputError = message
                        metadataChanged = true
                    }
                }
            }
            if metadataChanged {
                do { try persistModules(); try await flushPersistence() }
                catch { presentedError = "保存本地文件缺失状态失败：\(error.localizedDescription)" }
            }
            if !affected.isEmpty, reason != .fileSystemEvent || statusMessage == "准备就绪" {
                statusMessage = "\(affected.count) 个本地模块文件已被外部删除，未自动恢复"
            }
            return affected
        }

        beginWork(.savingPreview)
        workActivity.title = "同步本地文件删除"
        defer { endWork(.savingPreview) }
        registerLocalChange()

        var handled = Set<UUID>()
        var removedCount = 0
        var unlinkedCount = 0
        var firstModuleName: String?
        var historyEntries: [UpdateHistoryEntry] = []
        var settingsChanged = false

        for deletion in deletions {
            guard let index = modules.firstIndex(where: { $0.id == deletion.moduleID }) else { continue }
            let module = modules[index]
            guard module.outputFormat == deletion.outputFormat,
                  LocalSourcePathResolver.pathIdentity(module.publishedRelativePath)
                    == LocalSourcePathResolver.pathIdentity(deletion.relativePath) else {
                continue
            }
            let relativeIdentity = LocalSourcePathResolver.pathIdentity(deletion.relativePath)
            var storage = settings.localStorage(for: deletion.outputFormat)
            let updatedPaths = storage.publishedFilePaths.filter {
                LocalSourcePathResolver.pathIdentity($0) != relativeIdentity
            }
            if updatedPaths != storage.publishedFilePaths {
                storage.publishedFilePaths = updatedPaths
                settings.setLocalStorage(storage, for: deletion.outputFormat)
                settingsChanged = true
            }

            switch deletion.action {
            case .removeModule:
                if deletion.isSelfAuthoredSource,
                   module.hasLocalStorageTarget,
                   storage.isEnabled,
                   !storage.directory.isEmpty,
                   let outputURL = LocalSourcePathResolver.fileURL(
                    relativePath: deletion.relativePath,
                    rootDirectoryPath: storage.directory
                   ),
                   LocalSourcePathResolver.pathIdentity(LocalSourceSyncPlanner.canonicalDirectoryPath(outputURL.standardizedFileURL.path))
                    != LocalSourcePathResolver.pathIdentity(LocalSourceSyncPlanner.canonicalDirectoryPath(deletion.deletedPath)),
                   LocalSourceSyncPlanner.diskItemExists(at: outputURL) {
                    let protected = Set(localProtectedSourcePaths(targetDirectory: storage.directory, outputFormat: deletion.outputFormat)
                        .map(LocalSourcePathResolver.pathIdentity))
                    if !protected.contains(relativeIdentity) {
                        try? await fileStore.removePublishedFile(relativePath: deletion.relativePath, rootDirectoryPath: storage.directory)
                    }
                }
                modules.remove(at: index)
                modulePreviewDrafts.removeValue(forKey: deletion.moduleID)
                try? await fileStore.removeComponent(id: deletion.moduleID)
                try? await fileStore.removeAssets(id: deletion.moduleID)
                try? await iconStore.removeIcon(for: deletion.moduleID)
                if selectedModuleID == deletion.moduleID {
                    selectedModuleID = modules.first?.id ?? Self.overviewSelectionID
                }
                removedCount += 1
                firstModuleName = firstModuleName ?? module.name
                historyEntries.append(UpdateHistoryEntry(
                    moduleID: module.id,
                    moduleName: module.name,
                    outcome: .updated,
                    duration: 0,
                    message: "检测到本地模块文件已从磁盘删除，已同步移除模块（\(deletion.deletedPath)）"
                ))
            case .removeLocalTarget:
                modules[index].storageTargets.remove(.local)
                modules[index].localStorageRelativePath = nil
                modules[index].observedLocalFilePath = nil
                modules[index].localOutputError = nil
                modules[index].pendingLocalOutputRetirements = []
                modules[index].syncConflict = nil
                unlinkedCount += 1
                firstModuleName = firstModuleName ?? module.name
                historyEntries.append(UpdateHistoryEntry(
                    moduleID: module.id,
                    moduleName: module.name,
                    outcome: .updated,
                    duration: 0,
                    message: "检测到本地模块文件已从磁盘删除，已同步取消本地存放并保留 GitHub 目标（\(deletion.deletedPath)）"
                ))
            }
            handled.insert(deletion.moduleID)
        }

        guard !handled.isEmpty else { return [] }
        invalidateModuleSummaryCache()
        if settingsChanged { saveSettings() }
        recordHistory(historyEntries)
        do {
            try persistModules()
            try await flushPersistence()
        } catch {
            presentedError = "保存本地删除同步结果失败：\(error.localizedDescription)"
        }
        refreshLocalSourceWatching()
        restartScheduler()
        statusMessage = LocalSourceSyncPlanner.deletionSyncStatus(
            removedCount: removedCount,
            unlinkedCount: unlinkedCount,
            firstModuleName: firstModuleName
        )
        return handled
    }

    /// 同步本地来源与输出文件的磁盘改动，保留转换缓存和本地编辑。
    func syncChangedLocalSources(reason: LocalSourceSyncReason, changedPaths: Set<String>? = nil) async {
        guard workspaceIsActive,
              !isWorkspaceTransitioning,
              reason == .manual || !AppRuntimeOptions.isUIQAMode,
              settings.watchesLocalModuleChanges || settings.syncsLocalModuleDeletions else {
            return
        }
        guard !isWorking else { return retryLocalSourceSync(reason: reason, changedPaths: changedPaths) }
        let deletionChanges = await reconcileExternalLocalDeletions(reason: reason, changedPaths: changedPaths)
        guard settings.watchesLocalModuleChanges else {
            if reason == .manual, deletionChanges.isEmpty {
                statusMessage = LocalSourceSyncPlanner.detectedStatus(changedCount: 0, firstModuleName: nil)
            }
            return
        }
        guard !isWorking else { return retryLocalSourceSync(reason: reason, changedPaths: changedPaths) }
        let outputChanges = await syncChangedLocalOutputs(reason: reason, changedPaths: changedPaths)
        let sourceFiles = LocalSourceSyncPlanner.sourceFiles(in: modules, includesManualOnly: reason == .manual).filter { source in
            changedPaths.map { $0.isEmpty || LocalSourceSyncPlanner.includesFile(source.url, changedPaths: $0) } ?? true
        }
        guard !sourceFiles.isEmpty else { return }
        // 正在执行其他任务时不抢占，稍后重试；否则会被 updateAdmission 直接拒绝。
        guard !isWorking else { return retryLocalSourceSync(reason: reason, changedPaths: changedPaths) }
        let hashes = await Task.detached(priority: .utility) {
            LocalSourceSyncPlanner.contentHashes(for: sourceFiles)
        }.value
        var changed = LocalSourceSyncPlanner.changedModuleIDs(
            sourceFiles: sourceFiles,
            currentHashes: hashes
        )
        var missingCount = 0
        var missingStateChanged = false
        for source in sourceFiles {
            guard let index = modules.firstIndex(where: { $0.id == source.moduleID }) else { continue }
            if !FileManager.default.fileExists(atPath: source.url.path) {
                missingCount += 1
                let message = "本地来源文件已缺失：\(source.url.path)"
                if modules[index].lastError != message {
                    modules[index].state = .failed
                    modules[index].lastError = message
                    missingStateChanged = true
                }
            } else if hashes[source.moduleID] != nil,
                      modules[index].lastError?.hasPrefix("本地来源文件已缺失：") == true {
                changed.insert(source.moduleID)
            }
        }
        if missingStateChanged {
            do { try persistModules(); try await flushPersistence() }
            catch { presentedError = "保存本地来源状态失败：\(error.localizedDescription)" }
        }
        guard !changed.isEmpty else {
            if missingCount > 0 {
                statusMessage = "\(missingCount) 个本地来源文件已缺失，缓存已保留"
            } else if reason == .manual, outputChanges.isEmpty, deletionChanges.isEmpty {
                statusMessage = LocalSourceSyncPlanner.detectedStatus(
                    changedCount: 0,
                    firstModuleName: nil
                )
            }
            return
        }
        // 哈希扫描期间可能有其他任务开始执行，这里再确认一次。
        guard !isWorking else { return retryLocalSourceSync(reason: reason, changedPaths: changedPaths) }
        statusMessage = LocalSourceSyncPlanner.detectedStatus(
            changedCount: changed.count,
            firstModuleName: changed.count == 1
                ? modules.first(where: { changed.contains($0.id) })?.name
                : nil
        )
        // 本地文件改动不需要顺带检查上游 Script-Hub 引擎；引擎缺失时
        // updateAll 仍会自行补齐。
        await updateAll(only: changed, refreshesScriptHubEngine: false)
    }

    func syncChangedLocalOutputs(reason: LocalSourceSyncReason, changedPaths: Set<String>? = nil) async -> Set<UUID> {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking else { return [] }
        let candidates = modules.filter {
            $0.hasLocalStorageTarget && $0.hasRemoteUpdateSource && settings.localStorage(for: $0.outputFormat).isEnabled
                && (reason == .manual || $0.refreshIntervalMinutes != 0)
                && ($0.lastConvertedOutputFormat == nil || $0.lastConvertedOutputFormat == $0.outputFormat)
        }
        guard !candidates.isEmpty else { return [] }
        beginWork(.savingPreview)
        defer { endWork(.savingPreview) }
        var changed = Set<UUID>()
        var metadataChanged = false
        let generation = localChangeGeneration
        for original in candidates {
            guard shouldContinueCurrentWork(generation: generation) else { break }
            let root = settings.localModuleDirectory(for: original.outputFormat)
            guard let url = LocalSourcePathResolver.fileURL(relativePath: original.publishedRelativePath, rootDirectoryPath: root) else { continue }
            if let changedPaths, !changedPaths.isEmpty, !LocalSourceSyncPlanner.includesFile(url, changedPaths: changedPaths) { continue }
            do {
                guard FileManager.default.fileExists(atPath: url.path) else {
                    if let index = modules.firstIndex(where: { $0.id == original.id }),
                       modules[index].localOutputError?.hasPrefix("本地模块文件已被外部删除") == true {
                        continue
                    }
                    throw RelayError.invalidOutput("本地模块文件已缺失：\(url.path)")
                }
                let observedPath = LocalSourceSyncPlanner.canonicalDirectoryPath(url.standardizedFileURL.path)
                var componentReadFailed = false
                let currentContent = try? await fileStore.readComponent(id: original.id)
                if currentContent == nil { componentReadFailed = true }
                if changedPaths?.isEmpty != false, currentContent != nil,
                   let cacheDate = try? await fileStore.componentModificationDate(id: original.id),
                   let fileDate = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   fileDate <= cacheDate {
                    if let index = modules.firstIndex(where: { $0.id == original.id }),
                       modules[index].observedLocalFilePath != observedPath {
                        modules[index].observedLocalFilePath = observedPath
                        metadataChanged = true
                    }
                    continue
                }
                let data = try await Task.detached(priority: .utility) { try SourceRevisionService.readLocalSource(url) }.value
                guard let content = String(data: data, encoding: .utf8) else { throw RelayError.invalidOutput("本地模块不是有效的 UTF-8 文本。") }
                var unchanged = currentContent == content
                if !unchanged, currentContent != nil {
                    let files = try await publishedFiles(plan: PublishPlan(standaloneModules: [original]), includeAssets: false, destination: .gitHub)
                    if let expected = files.first,
                       data == expected.data || data == ManagedPublishedFile.dataWrapping(expected.data, relativePath: original.publishedRelativePath) {
                        unchanged = true
                    }
                }
                if unchanged {
                    if let index = modules.firstIndex(where: { $0.id == original.id }) {
                        if modules[index].localOutputError?.hasPrefix("本地模块文件已缺失：") == true ||
                           modules[index].localOutputError?.hasPrefix("本地模块文件已被外部删除") == true {
                            modules[index].localOutputError = nil
                            metadataChanged = true
                        }
                        if modules[index].observedLocalFilePath != observedPath {
                            modules[index].observedLocalFilePath = observedPath
                            metadataChanged = true
                        }
                    }
                    continue
                }
                try await scriptHubClient.validate(content, outputFormat: original.outputFormat)
                var module = original
                module.name = ModuleMetadataParser.displayName(in: content) ?? module.name
                module.category = ModuleMetadataParser.category(in: content) ?? ""
                module.moduleDescription = ModuleMetadataParser.moduleDescription(in: content)
                module.customIconURL = ModuleMetadataParser.iconURL(in: content, relativeTo: module.updateSourceURL)?.absoluteString
                let converted = try? await fileStore.readConvertedComponent(id: module.id)
                if converted == nil { componentReadFailed = true }
                let plan = ModulePreviewEditPlanner.savePlan(module: module, namedContent: content,
                    currentContent: currentContent, convertedContent: converted, automaticallyPublish: false)
                module = plan.module
                let defaults = ModuleArgumentProcessor.info(in: converted ?? content).definitions.reduce(into: [String: String]()) { $0[$1.key] = $1.defaultValue }
                module.argumentOverrides = ModuleArgumentProcessor.info(in: content).definitions.reduce(into: [:]) { values, definition in
                    if defaults[definition.key] != definition.defaultValue { values[definition.key] = definition.defaultValue }
                }
                let assets = try await fileStore.generatedAssetFiles(for: [module.id]).map { GeneratedAsset(relativePath: $0.name, data: $0.data) }
                if componentReadFailed { module.localOutputError = "本地缓存读取失败（已按源文件重新同步，参数默认值可能变化）" }
                let icon = await processingWorker.iconURL(in: content, relativeTo: module.updateSourceURL)
                let metadata = ModuleMetadataRefreshPlanner.plan(module: module, cachedContent: content,
                    convertedContent: converted, authoritativeSubscription: ModuleMetadataParser.scriptHubSubscription(in: content),
                    hasOverride: currentContent != nil, detectedIconURL: icon)
                module = metadata.module
                module.contentHash = await processingWorker.contentFingerprint(of: content, assets: assets)
                guard shouldContinueCurrentWork(generation: generation), modules.contains(original) else { continue }
                if currentContent == nil {
                    try await fileStore.commitConversion(ConversionResult(content: content, requestURL: url, outputFormat: module.outputFormat), id: module.id)
                } else {
                    _ = try await fileStore.recordCurrentVersion(id: module.id, reason: .beforeEdit, outputFormat: module.outputFormat)
                    try await fileStore.writeComponentOverride(content, id: module.id)
                }
                module.lastUpdatedAt = .now
                module.lastConvertedOutputFormat = module.outputFormat
                module.observedLocalFilePath = observedPath
                module.state = .current
                module.lastError = nil
                module.localOutputError = nil
                replace(module)
                changed.insert(module.id)
                metadataChanged = true
                recordHistory([UpdateHistoryEntry(moduleID: module.id, moduleName: module.name, outcome: .updated,
                    duration: 0, message: "已同步本地文件编辑", contentChanged: true)])
            } catch {
                guard shouldContinueCurrentWork(generation: generation), let index = modules.firstIndex(where: { $0.id == original.id }) else { continue }
                if modules[index].localOutputError != error.localizedDescription {
                    modules[index].localOutputError = error.localizedDescription
                    metadataChanged = true
                }
            }
        }
        if metadataChanged {
            do { try persistModules(); try await flushPersistence() }
            catch { presentedError = "保存本地文件同步结果失败：\(error.localizedDescription)" }
        }
        if !changed.isEmpty {
            statusMessage = "已同步 \(changed.count) 个本地模块文件的编辑"
        }
        return changed
    }

    private func retryLocalSourceSync(reason: LocalSourceSyncReason, changedPaths: Set<String>?) {
        guard reason != .manual else {
            statusMessage = updateAdmission.message
            return
        }
        scheduleLocalSourceSync(after: .seconds(5), changedPaths: changedPaths ?? [])
    }
}
