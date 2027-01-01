import Foundation

@MainActor
extension AppModel {
    func setSyncModuleRegistryAcrossDevices(_ enabled: Bool) {
        guard workspaceIsActive, !isWorkspaceTransitioning, !isWorking else { return }
        guard settings.syncModuleRegistryAcrossDevices != enabled else { return }
        settings.syncModuleRegistryAcrossDevices = enabled
        saveSettings()
        sharedModuleRegistrySyncTask?.cancel()
        guard enabled else {
            sharedModuleRegistrySyncTask = nil
            sharedModuleRegistryWatcherTask?.cancel()
            sharedModuleRegistryWatcher.stop()
            sharedModuleRegistryStatus = .disabled
            statusMessage = "已关闭跨设备模块清单同步；已同步清单仍保留在 iCloud"
            return
        }
        statusMessage = "正在检查 iCloud 中的跨设备模块清单…"
        refreshSharedModuleRegistryWatching()
        scheduleSharedModuleRegistrySync()
    }

    func scheduleSharedModuleRegistrySync() {
        guard settings.syncModuleRegistryAcrossDevices, workspaceIsActive,
              !isWorkspaceTransitioning, !AppRuntimeOptions.isUIQAMode else { return }
        sharedModuleRegistrySyncTask?.cancel()
        sharedModuleRegistrySyncTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            while isWorking && !Task.isCancelled && workspaceIsActive && !isWorkspaceTransitioning {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            await synchronizeSharedModuleRegistry()
        }
    }

    func refreshSharedModuleRegistryWatching() {
        guard settings.syncModuleRegistryAcrossDevices, workspaceIsActive,
              !isWorkspaceTransitioning, !AppRuntimeOptions.isUIQAMode,
              let root = LocalSourcePathResolver.canonicalDirectoryURL(for: settings.localModuleDirectory) else {
            stopSharedModuleRegistryWatching()
            return
        }
        guard !sharedModuleRegistryWatcher.watches([root.path]) else { return }
        sharedModuleRegistryWatcherTask?.cancel()
        guard let events = sharedModuleRegistryWatcher.start(paths: [root.path]) else { return }
        sharedModuleRegistryWatcherTask = Task { [weak self] in
            for await _ in events {
                guard let self, !Task.isCancelled else { return }
                scheduleSharedModuleRegistrySync()
            }
        }
    }

    func stopSharedModuleRegistryWatching() {
        sharedModuleRegistryWatcherTask?.cancel()
        sharedModuleRegistryWatcherTask = nil
        sharedModuleRegistryWatcher.stop()
        sharedModuleRegistrySyncTask?.cancel()
        sharedModuleRegistrySyncTask = nil
    }

    func synchronizeSharedModuleRegistry(deviceID suppliedDeviceID: UUID? = nil) async {
        guard settings.syncModuleRegistryAcrossDevices,
              workspaceIsActive,
              !isWorkspaceTransitioning,
              !isWorking, !isSynchronizingSharedModuleRegistry else {
            return
        }
        isSynchronizingSharedModuleRegistry = true
        defer { isSynchronizingSharedModuleRegistry = false }
        let rootPath = settings.localModuleDirectory
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rootPath.isEmpty,
              let root = LocalSourcePathResolver.canonicalDirectoryURL(for: rootPath) else {
            sharedModuleRegistryStatus = SharedModuleRegistryStatus(
                isEnabled: true,
                directoryPath: rootPath,
                deviceID: nil,
                deviceCount: 0,
                mergedModuleCount: 0,
                conflictCount: 0,
                isIncomplete: false,
                lastError: "请先设置可用的 Surge iCloud 模块目录。"
            )
            return
        }
        guard !AppRuntimeOptions.isUIQAMode || suppliedDeviceID != nil else { return }
        let deviceID = suppliedDeviceID ?? SharedModuleRegistryStore.persistentDeviceID()
        let modulesSnapshot = modules
        let generation = localChangeGeneration
        let workspace = workspaceID
        let metadata = Dictionary(uniqueKeysWithValues: modulesSnapshot.compactMap { module in
            SharedModuleMetadata(module: module, rootDirectoryPath: root.path).map { (module.id, $0) }
        })
        let changedIDs = Set(metadata.keys.filter { id in
            sharedModuleRegistryBaseline[id].map { $0 != metadata[id] } ?? false
        })
        let deletedIDs = Set(sharedModuleRegistryBaseline.keys).subtracting(Set(modulesSnapshot.map(\.id)))
        let baselineRevisions = sharedModuleRegistryRevisions
        let store = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: deviceID, workspaceID: workspaceID)
        let result: SharedModuleRegistrySyncResult
        do {
            let worker = Task.detached(priority: .utility) {
                try store.synchronize(localModules: modulesSnapshot, changedModuleIDs: changedIDs,
                    deletedModuleIDs: deletedIDs, seedUnknownLocalModules: true, baselineRevisions: baselineRevisions)
            }
            result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        } catch {
            guard !Task.isCancelled, generation == localChangeGeneration,
                  workspaceIsActive, !isWorkspaceTransitioning,
                  settings.syncModuleRegistryAcrossDevices, settings.localModuleDirectory == rootPath else { return }
            sharedModuleRegistryStatus = SharedModuleRegistryStatus(
                isEnabled: true,
                directoryPath: root.path,
                deviceID: deviceID,
                deviceCount: 0,
                mergedModuleCount: 0,
                conflictCount: 0,
                isIncomplete: false,
                lastError: error.localizedDescription
            )
            return
        }
        guard !Task.isCancelled, workspaceID == workspace, generation == localChangeGeneration,
              workspaceIsActive, !isWorkspaceTransitioning,
              settings.syncModuleRegistryAcrossDevices,
              settings.localModuleDirectory == rootPath else { return }
        sharedModuleRegistryStatus = SharedModuleRegistryStatus(
            isEnabled: true,
            directoryPath: root.path,
            deviceID: deviceID,
            deviceCount: result.merge.deviceCount,
            mergedModuleCount: result.merge.records.count,
            conflictCount: result.merge.conflicts.count,
            isIncomplete: result.isIncomplete,
            lastError: result.isIncomplete ? "部分设备清单仍在 iCloud 下载；本次未应用合并或写入，待文件完整后自动重试。" : nil
        )
        guard !result.isIncomplete else { return }
        sharedModuleRegistryConflicts = result.merge.conflicts

        let currentByID = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, $0) })
        let currentByIdentity = Dictionary(grouping: modules.compactMap { module -> (String, RelayModule)? in
            SharedModuleMetadata(module: module, rootDirectoryPath: root.path).map { ($0.identity, module) }
        }, by: { $0.0 })
        var localAliases: [UUID: UUID] = [:]
        var mergedModules = result.merge.records.compactMap { record in
            let existing = currentByID[record.module.id] ?? currentByIdentity[record.module.identity]?.first?.1
            var module = record.module.module(rootDirectoryPath: root.path, preservingLocalStateFrom: existing)
            if let existing, existing.id != record.module.id {
                localAliases[existing.id] = record.module.id
                module?.id = record.module.id
                module?.contentHash = nil
                module?.lastConvertedOutputFormat = nil
                module?.state = .never
            }
            return module
        }
        for index in mergedModules.indices {
            let new = mergedModules[index]
            guard let old = currentByID[new.id] else { continue }
            let oldMetadata = SharedModuleMetadata(module: old, rootDirectoryPath: root.path)
            let newMetadata = result.merge.records.first(where: { $0.module.id == new.id })?.module
            if oldMetadata?.source != newMetadata?.source || old.outputFormat != new.outputFormat {
                mergedModules[index].state = .never
                mergedModules[index].lastError = nil
                mergedModules[index].contentHash = nil
                mergedModules[index].lastConvertedOutputFormat = nil
            }
        }
        let representedIDs = Set(result.merge.records.map { $0.module.id }).union(result.merge.deletedModuleIDs)
            .union(result.merge.aliases.keys).union(localAliases.keys)
        mergedModules.append(contentsOf: modules.filter { !representedIDs.contains($0.id) })
        let groupedPaths = Dictionary(grouping: mergedModules.filter(\.hasLocalStorageTarget)) { module in
            let directory = settings.localModuleDirectory(for: module.outputFormat)
            return LocalSourcePathResolver.pathIdentity(directory + "/" + module.publishedRelativePath)
        }
        let duplicateIDs = Set(groupedPaths.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
        for index in mergedModules.indices where duplicateIDs.contains(mergedModules[index].id) {
            mergedModules[index].localOutputError = "跨设备清单包含重复输出路径，请修改文件名或目录后再发布。"
        }
        for index in mergedModules.indices where currentByID[mergedModules[index].id] == nil {
            let module = mergedModules[index]
            let directory = settings.localModuleDirectory(for: module.outputFormat)
            guard module.hasLocalStorageTarget, !duplicateIDs.contains(module.id),
                  settings.localStorage(for: module.outputFormat).isEnabled,
                  !directory.isEmpty,
                  let fileURL = LocalSourcePathResolver.fileURL(relativePath: module.publishedRelativePath,
                    rootDirectoryPath: directory), FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            do {
                let data = try await Task.detached(priority: .utility) {
                    try SourceRevisionService.readLocalSource(fileURL)
                }.value
                guard !Task.isCancelled, workspaceIsActive, !isWorkspaceTransitioning,
                      localChangeGeneration == generation else { return }
                guard let content = String(data: data, encoding: .utf8),
                      !ManagedPublishedFile.hasManagementHeader(data)
                        || ManagedPublishedFile.isManaged(data, relativePath: module.publishedRelativePath) else { continue }
                try await scriptHubClient.validate(content, outputFormat: module.outputFormat)
                try await fileStore.commitConversion(ConversionResult(content: content, requestURL: fileURL,
                    outputFormat: module.outputFormat), id: module.id)
                let fingerprint = await processingWorker.contentFingerprint(of: content, assets: [])
                mergedModules[index] = LocalModuleImportPlanner.successfulImportModule(module,
                    convertedContent: content, contentHash: fingerprint)
                mergedModules[index].observedLocalFilePath = fileURL.path
            } catch {
                mergedModules[index].localOutputError = "跨设备模块已登记，但本地缓存恢复失败：\(error.localizedDescription)"
            }
        }
        guard !Task.isCancelled, localChangeGeneration == generation,
              workspaceIsActive, !isWorkspaceTransitioning, !isWorking,
              settings.syncModuleRegistryAcrossDevices, settings.localModuleDirectory == rootPath else { return }

        let oldIDs = Set(modules.map(\.id))
        let newIDs = Set(mergedModules.map(\.id))
        let nextBaseline = Dictionary(uniqueKeysWithValues: mergedModules.compactMap { module in
            SharedModuleMetadata(module: module, rootDirectoryPath: root.path).map { (module.id, $0) }
        })
        guard Dictionary(uniqueKeysWithValues: modules.map { ($0.id, $0) })
                != Dictionary(uniqueKeysWithValues: mergedModules.map { ($0.id, $0) }) else {
            do {
                try await flushPersistence()
                enqueueConfiguration(nextBaseline, fileName: "shared-registry-baseline.json")
                enqueueConfiguration(result.merge.observedRevisions, fileName: "shared-registry-revisions.json")
                try await flushPersistence()
                sharedModuleRegistryBaseline = nextBaseline
                sharedModuleRegistryRevisions = result.merge.observedRevisions
            } catch { sharedModuleRegistryStatus.lastError = error.localizedDescription; return }
            statusMessage = result.merge.conflicts.isEmpty
                ? "跨设备模块清单已同步：\(result.merge.records.count) 个模块、\(result.merge.deviceCount) 台设备"
                : "跨设备模块清单已同步，\(result.merge.conflicts.count) 个模块存在修改冲突"
            return
        }
        registerLocalChange()
        modules = mergedModules
        for (oldID, newID) in localAliases {
            if let draft = modulePreviewDrafts[oldID], modulePreviewDrafts[newID] == nil {
                modulePreviewDrafts[newID] = draft
            }
            if selectedModuleID == oldID { selectedModuleID = newID }
        }
        modulePreviewDrafts = modulePreviewDrafts.filter { newIDs.contains($0.key) }
        invalidateModuleSummaryCache()
        if let selectedModuleID, oldIDs.contains(selectedModuleID), !newIDs.contains(selectedModuleID) {
            self.selectedModuleID = AppModel.overviewSelectionID
        }
        do {
            enqueueConfiguration(modules, fileName: "modules.json")
            try await flushPersistence()
            enqueueConfiguration(nextBaseline, fileName: "shared-registry-baseline.json")
            enqueueConfiguration(result.merge.observedRevisions, fileName: "shared-registry-revisions.json")
            try await flushPersistence()
            sharedModuleRegistryBaseline = nextBaseline
            sharedModuleRegistryRevisions = result.merge.observedRevisions
        } catch {
            presentedError = "合并跨设备模块清单后保存失败：\(error.localizedDescription)"
            sharedModuleRegistryStatus.lastError = presentedError
            return
        }
        refreshLocalSourceWatching()
        if result.merge.conflicts.isEmpty {
            statusMessage = "跨设备模块清单已同步：\(result.merge.records.count) 个模块、\(result.merge.deviceCount) 台设备"
        } else {
            let conflictNames = result.merge.conflicts.map(\.moduleName).joined(separator: "、")
            statusMessage = "跨设备模块清单已合并；\(result.merge.conflicts.count) 个冲突保留较新设备版本：\(conflictNames)"
        }
    }
}
