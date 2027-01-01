import Foundation

enum SharedModuleSourceReference: Codable, Equatable, Sendable {
    case remote(String)
    case local(String)
}

struct SharedModuleMetadata: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var source: SharedModuleSourceReference
    var sourceFormat: ModuleSourceFormat
    var outputFormat: ModuleOutputFormat
    var outputFileName: String
    var category: String
    var moduleDescription: String
    var outputFolder: String
    var storageTargets: Set<ModuleStorageLocation>
    var localStorageRelativePath: String?
    var preservesOutputFileName: Bool
    var scriptHubOptions: ScriptHubOptions
    var iconURL: String?
    var customIconURL: String?
    var scriptHubSubscription: ScriptHubSubscriptionInfo?
    var detectedSourceFormat: ModuleSourceFormat?
    var createdAt: Date
    var refreshIntervalMinutes: Int?

    var identity: String {
        let sourceIdentity: String
        switch source {
        case .remote(let value): sourceIdentity = ModuleSourceIdentity.canonicalValue(for: value)
        case .local(let value): sourceIdentity = LocalSourcePathResolver.pathIdentity(value)
        }
        return outputFormat.rawValue + ":" + sourceIdentity + ":"
            + LocalSourcePathResolver.pathIdentity(outputFolder + "/" + outputFileName)
    }

    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !storageTargets.isEmpty,
              ModuleOutputFolder.normalized(outputFolder) == outputFolder,
              !outputFileName.isEmpty, !outputFileName.contains("/"), !outputFileName.contains("\\"),
              !outputFileName.contains(where: { $0.isNewline }),
              outputFileName != ".", outputFileName != ".." else { return false }
        if storageTargets.contains(.local) {
            guard let path = localStorageRelativePath,
                  Self.validRelativePath(path),
                  path == ModuleOutputFolder.relativePath(fileName: outputFileName, folder: outputFolder,
                    preservesExistingFileName: preservesOutputFileName, outputFormat: outputFormat) else { return false }
        }
        switch source {
        case .remote(let value):
            guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased()),
                  url.host?.isEmpty == false else { return false }
        case .local(let path):
            guard storageTargets.contains(.local), Self.validRelativePath(path) else { return false }
        }
        return true
    }

    private static func validRelativePath(_ path: String) -> Bool {
        !path.hasPrefix("/") && !path.contains("\\") && !path.contains("\0")
            && !path.contains(where: { $0.isNewline })
            && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".surge-relay")
            }
    }

    init?(module: RelayModule, rootDirectoryPath: String) {
        let localPath = module.hasLocalStorageTarget
            ? module.localStorageRelativePath ?? LocalSourcePathResolver.storageRelativePath(
                for: module,
                rootDirectoryPath: rootDirectoryPath
            ) ?? module.publishedRelativePath : nil
        let source: SharedModuleSourceReference
        if let sourceURL = URL(string: module.sourceURL), sourceURL.isFileURL {
            guard module.hasLocalStorageTarget, localPath != nil else { return nil }
            guard let relativeSource = LocalSourcePathResolver.relativePath(
                forSourceURL: sourceURL.absoluteString,
                rootDirectoryPath: rootDirectoryPath
            ) else {
                return nil
            }
            source = .local(relativeSource)
        } else {
            source = .remote(module.sourceURL)
        }
        id = module.id
        name = module.name
        self.source = source
        sourceFormat = module.sourceFormat
        outputFormat = module.outputFormat
        outputFileName = module.outputFileName
        category = module.category
        moduleDescription = module.moduleDescription
        outputFolder = module.outputFolder
        storageTargets = module.storageTargets
        localStorageRelativePath = localPath
        preservesOutputFileName = module.preservesOutputFileName
        scriptHubOptions = module.scriptHubOptions
        iconURL = module.iconURL
        customIconURL = module.customIconURL
        scriptHubSubscription = module.scriptHubSubscription
        detectedSourceFormat = module.detectedSourceFormat
        createdAt = module.createdAt
        refreshIntervalMinutes = module.refreshIntervalMinutes
        guard isValid else { return nil }
    }

    func module(
        rootDirectoryPath: String,
        preservingLocalStateFrom existing: RelayModule? = nil
    ) -> RelayModule? {
        guard isValid else { return nil }
        let sourceURL: String
        switch source {
        case .remote(let value):
            sourceURL = value
        case .local(let relativePath):
            guard let url = LocalSourcePathResolver.fileURL(
                relativePath: relativePath,
                rootDirectoryPath: rootDirectoryPath
            ) else {
                return nil
            }
            sourceURL = url.absoluteString
        }
        var module = existing ?? RelayModule(
            id: id,
            name: name,
            sourceURL: sourceURL,
            sourceFormat: sourceFormat,
            outputFormat: outputFormat,
            outputFileName: outputFileName,
            category: category,
            moduleDescription: moduleDescription,
            outputFolder: outputFolder,
            storageTargets: storageTargets,
            localStorageRelativePath: localStorageRelativePath,
            preservesOutputFileName: preservesOutputFileName,
            scriptHubOptions: scriptHubOptions,
            argumentOverrides: existing?.argumentOverrides ?? [:],
            iconURL: iconURL,
            customIconURL: customIconURL,
            scriptHubSubscription: scriptHubSubscription,
            detectedSourceFormat: detectedSourceFormat,
            createdAt: createdAt,
            refreshIntervalMinutes: refreshIntervalMinutes
        )
        module.name = name
        module.sourceURL = sourceURL
        module.sourceFormat = sourceFormat
        module.outputFormat = outputFormat
        module.outputFileName = outputFileName
        module.category = category
        module.moduleDescription = moduleDescription
        module.outputFolder = outputFolder
        module.storageTargets = storageTargets
        module.localStorageRelativePath = localStorageRelativePath
        module.preservesOutputFileName = preservesOutputFileName
        module.scriptHubOptions = scriptHubOptions
        module.iconURL = iconURL
        module.customIconURL = customIconURL
        module.scriptHubSubscription = scriptHubSubscription
        module.detectedSourceFormat = detectedSourceFormat
        module.refreshIntervalMinutes = refreshIntervalMinutes
        return module
    }
}

struct SharedModuleRegistryRevision: Codable, Hashable, Sendable {
    var logicalClock: UInt64
    var deviceID: UUID
    var updatedAt: Date
    var observedLogicalClock: UInt64 = 0
    var observedDeviceClocks: [String: UInt64]? = nil

    func isNewer(than other: Self) -> Bool {
        if logicalClock != other.logicalClock { return logicalClock > other.logicalClock }
        return deviceID.uuidString > other.deviceID.uuidString
    }

    func isConcurrent(with other: Self) -> Bool {
        guard deviceID != other.deviceID else { return false }
        let otherObserved = other.observedDeviceClocks.map { $0[deviceID.uuidString] ?? 0 } ?? other.observedLogicalClock
        let observed = observedDeviceClocks.map { $0[other.deviceID.uuidString] ?? 0 } ?? observedLogicalClock
        return logicalClock > otherObserved && other.logicalClock > observed
    }

    var deviceClocks: [String: UInt64] {
        var clocks = observedDeviceClocks ?? [:]
        clocks[deviceID.uuidString] = max(clocks[deviceID.uuidString] ?? 0, logicalClock)
        return clocks
    }
}

struct SharedModuleRegistryRecord: Codable, Equatable, Sendable {
    var module: SharedModuleMetadata
    var revision: SharedModuleRegistryRevision
}

struct SharedModuleRegistryTombstone: Codable, Equatable, Sendable {
    var moduleID: UUID
    var revision: SharedModuleRegistryRevision
    var identity: String?

    init(moduleID: UUID, revision: SharedModuleRegistryRevision, identity: String? = nil) {
        self.moduleID = moduleID
        self.revision = revision
        self.identity = identity
    }
}

struct SharedModuleRegistryDeviceSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion = Self.currentSchemaVersion
    var deviceID: UUID
    var logicalClock: UInt64
    var records: [SharedModuleRegistryRecord]
    var tombstones: [SharedModuleRegistryTombstone]

    init(
        deviceID: UUID,
        logicalClock: UInt64 = 0,
        records: [SharedModuleRegistryRecord] = [],
        tombstones: [SharedModuleRegistryTombstone] = []
    ) {
        self.deviceID = deviceID
        self.logicalClock = logicalClock
        self.records = records
        self.tombstones = tombstones
    }
}

struct SharedModuleRegistryConflict: Identifiable, Equatable, Sendable {
    var moduleID: UUID
    var moduleName: String
    var winningDeviceID: UUID
    var losingDeviceIDs: [UUID]
    var differingFields: [String]

    var id: UUID { moduleID }
}

struct SharedModuleRegistryMergeResult: Equatable, Sendable {
    var records: [SharedModuleRegistryRecord]
    var deletedModuleIDs: Set<UUID>
    var conflicts: [SharedModuleRegistryConflict]
    var deviceCount: Int
    var maximumLogicalClock: UInt64
    var observedRevisions: [UUID: [String: UInt64]] = [:]
    var aliases: [UUID: UUID] = [:]
}

struct SharedModuleRegistrySyncResult: Equatable, Sendable {
    var merge: SharedModuleRegistryMergeResult
    var isIncomplete: Bool
    var wroteLocalSnapshot: Bool
}

enum SharedModuleRegistryMerger {
    private enum Candidate {
        case record(SharedModuleRegistryRecord)
        case tombstone(SharedModuleRegistryTombstone)

        var revision: SharedModuleRegistryRevision {
            switch self {
            case .record(let value): value.revision
            case .tombstone(let value): value.revision
            }
        }

        var moduleID: UUID {
            switch self {
            case .record(let value): value.module.id
            case .tombstone(let value): value.moduleID
            }
        }
    }

    static func merge(_ snapshots: [SharedModuleRegistryDeviceSnapshot]) -> SharedModuleRegistryMergeResult {
        let entries = snapshots.flatMap { snapshot in
            snapshot.records.map { ($0.module.id, $0.module.identity) }
                + snapshot.tombstones.compactMap { tombstone in
                    tombstone.identity.map { (tombstone.moduleID, $0) }
                }
        }
        let groupedIdentities = Dictionary(grouping: entries, by: \.1)
        var parents: [UUID: UUID] = [:]
        func representative(_ id: UUID) -> UUID {
            var current = id
            while let parent = parents[current], parent != current {
                let grandparent = parents[parent] ?? parent
                parents[current] = grandparent
                current = grandparent
            }
            return current
        }
        for values in groupedIdentities.values {
            guard let first = values.first?.0 else { continue }
            for (id, _) in values {
                let firstRoot = representative(first)
                let otherRoot = representative(id)
                guard firstRoot != otherRoot else { continue }
                if firstRoot.uuidString < otherRoot.uuidString {
                    parents[otherRoot] = firstRoot
                } else {
                    parents[firstRoot] = otherRoot
                }
            }
        }
        let aliases = Dictionary(uniqueKeysWithValues: Set(entries.map(\.0)).map { ($0, representative($0)) })
        var candidates: [UUID: [Candidate]] = [:]
        for snapshot in snapshots {
            for record in snapshot.records {
                var canonical = record
                canonical.module.id = aliases[record.module.id] ?? record.module.id
                candidates[canonical.module.id, default: []].append(.record(canonical))
            }
            for tombstone in snapshot.tombstones {
                var canonical = tombstone
                canonical.moduleID = aliases[tombstone.moduleID] ?? tombstone.moduleID
                candidates[canonical.moduleID, default: []].append(.tombstone(canonical))
            }
        }

        var records: [SharedModuleRegistryRecord] = []
        var deleted = Set<UUID>()
        var conflicts: [SharedModuleRegistryConflict] = []
        var observedRevisions: [UUID: [String: UInt64]] = [:]

        for (moduleID, values) in candidates {
            observedRevisions[moduleID] = values.reduce(into: [:]) { clocks, candidate in
                for (device, clock) in candidate.revision.deviceClocks {
                    clocks[device] = max(clocks[device] ?? 0, clock)
                }
            }
            guard let winner = values.sorted(by: { $0.revision.isNewer(than: $1.revision) }).first else { continue }
            let distinctRecords = values.compactMap { candidate -> SharedModuleRegistryRecord? in
                if case .record(let record) = candidate { return record }
                return nil
            }
            let winnerRecord: SharedModuleRegistryRecord?
            if case .record(let record) = winner {
                winnerRecord = record
                records.append(record)
            } else {
                winnerRecord = nil
                deleted.insert(moduleID)
            }

            let concurrentValues = values.filter { $0.revision.isConcurrent(with: winner.revision) }
            let hasMetadataConflict = concurrentValues.contains {
                if case .record(let record) = $0 { return record.module != winnerRecord?.module }
                return false
            }
            let hasDeletionConflict = concurrentValues.contains {
                if case .tombstone = $0 { return winnerRecord != nil }
                return winnerRecord == nil
            }
            guard hasMetadataConflict || hasDeletionConflict,
                  let fallbackRecord = distinctRecords.first else { continue }
            let winnerName = winnerRecord?.module.name ?? fallbackRecord.module.name
            let losingDeviceIDs = Set(concurrentValues.compactMap { candidate -> UUID? in
                guard candidate.revision.deviceID != winner.revision.deviceID else { return nil }
                switch candidate {
                case .record(let record) where winnerRecord == nil || record.module != winnerRecord?.module:
                    return record.revision.deviceID
                case .tombstone:
                    return candidate.revision.deviceID
                default:
                    return nil
                }
            }).sorted { $0.uuidString < $1.uuidString }
            conflicts.append(SharedModuleRegistryConflict(
                moduleID: moduleID,
                moduleName: winnerName,
                winningDeviceID: winner.revision.deviceID,
                losingDeviceIDs: losingDeviceIDs,
                differingFields: differingFields(in: distinctRecords.map(\.module))
            ))
        }

        return SharedModuleRegistryMergeResult(
            records: records.sorted { $0.module.name.localizedStandardCompare($1.module.name) == .orderedAscending },
            deletedModuleIDs: deleted,
            conflicts: conflicts.sorted { $0.moduleName.localizedStandardCompare($1.moduleName) == .orderedAscending },
            deviceCount: Set(snapshots.map(\.deviceID)).count,
            maximumLogicalClock: candidates.values.flatMap { $0.map(\.revision.logicalClock) }.max()
                ?? snapshots.map(\.logicalClock).max() ?? 0,
            observedRevisions: observedRevisions,
            aliases: aliases
        )
    }

    private static func differingFields(in values: [SharedModuleMetadata]) -> [String] {
        guard let first = values.first else { return [] }
        var fields: [String] = []
        if values.contains(where: { $0.name != first.name }) { fields.append("名称") }
        if values.contains(where: { $0.source != first.source }) { fields.append("来源") }
        if values.contains(where: { $0.outputFormat != first.outputFormat }) { fields.append("客户端") }
        if values.contains(where: { $0.outputFileName != first.outputFileName || $0.outputFolder != first.outputFolder }) {
            fields.append("输出路径")
        }
        if values.contains(where: { $0.category != first.category }) { fields.append("标签") }
        if values.contains(where: { $0.moduleDescription != first.moduleDescription }) { fields.append("描述") }
        if values.contains(where: { $0.storageTargets != first.storageTargets }) { fields.append("存放位置") }
        if values.contains(where: { $0.scriptHubOptions != first.scriptHubOptions }) { fields.append("转换选项") }
        if values.contains(where: { $0.refreshIntervalMinutes != first.refreshIntervalMinutes }) { fields.append("刷新间隔") }
        return fields
    }
}

enum SharedModuleRegistryPublisher {
    static func nextSnapshot(
        deviceID: UUID,
        rootDirectoryPath: String,
        localModules: [RelayModule],
        ownSnapshot: SharedModuleRegistryDeviceSnapshot?,
        observedSnapshots: [SharedModuleRegistryDeviceSnapshot],
        changedModuleIDs: Set<UUID>,
        deletedModuleIDs: Set<UUID>,
        seedUnknownLocalModules: Bool,
        baselineRevisions: [UUID: [String: UInt64]]? = nil,
        now: Date = .now
    ) -> SharedModuleRegistryDeviceSnapshot? {
        let merged = SharedModuleRegistryMerger.merge(observedSnapshots)
        let knownIDs = Set(merged.records.map { $0.module.id }).union(merged.deletedModuleIDs)
        var records = Dictionary(uniqueKeysWithValues: (ownSnapshot?.records ?? []).map { ($0.module.id, $0) })
        var tombstones = Dictionary(uniqueKeysWithValues: (ownSnapshot?.tombstones ?? []).map { ($0.moduleID, $0) })
        let current = Dictionary(uniqueKeysWithValues: localModules.compactMap { module in
            SharedModuleMetadata(module: module, rootDirectoryPath: rootDirectoryPath).map { (module.id, $0) }
        })
        var clock = [
            observedSnapshots.map(\.logicalClock).max() ?? 0,
            ownSnapshot?.logicalClock ?? 0,
            observedSnapshots.flatMap { snapshot in
                snapshot.records.map(\.revision.logicalClock) + snapshot.tombstones.map(\.revision.logicalClock)
            }.max() ?? 0
        ].max() ?? 0
        var didChange = false
        let observedClock = clock

        func nextRevision(moduleID: UUID) -> SharedModuleRegistryRevision {
            let canonicalID = merged.aliases[moduleID] ?? moduleID
            clock += 1
            return SharedModuleRegistryRevision(logicalClock: clock, deviceID: deviceID,
                updatedAt: now, observedLogicalClock: observedClock,
                observedDeviceClocks: baselineRevisions?[moduleID] ?? baselineRevisions?[canonicalID]
                    ?? (baselineRevisions == nil ? merged.observedRevisions[canonicalID] ?? [:] : [:]))
        }

        func isKnown(_ moduleID: UUID) -> Bool {
            knownIDs.contains(merged.aliases[moduleID] ?? moduleID)
        }

        func markDeleted(_ moduleID: UUID) {
            let canonicalID = merged.aliases[moduleID] ?? moduleID
            let identity = records.removeValue(forKey: moduleID)?.module.identity
                ?? merged.records.first(where: { $0.module.id == canonicalID })?.module.identity
                ?? tombstones[moduleID]?.identity
            tombstones[moduleID] = SharedModuleRegistryTombstone(moduleID: moduleID,
                revision: nextRevision(moduleID: moduleID), identity: identity)
            didChange = true
        }

        for moduleID in changedModuleIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let metadata = current[moduleID] {
                guard records[moduleID]?.module != metadata
                    || merged.records.first(where: { $0.module.id == moduleID })?.module != metadata else { continue }
                records[moduleID] = SharedModuleRegistryRecord(module: metadata, revision: nextRevision(moduleID: moduleID))
                tombstones.removeValue(forKey: moduleID)
                didChange = true
            } else if records[moduleID] != nil || isKnown(moduleID) {
                markDeleted(moduleID)
            }
        }

        for moduleID in deletedModuleIDs.sorted(by: { $0.uuidString < $1.uuidString }) where isKnown(moduleID) {
            markDeleted(moduleID)
        }

        if seedUnknownLocalModules {
            let liveIdentities = Set(merged.records.map(\.module.identity))
            for moduleID in current.keys.sorted(by: { $0.uuidString < $1.uuidString })
                where !isKnown(moduleID) && records[moduleID] == nil {
                guard let metadata = current[moduleID], !liveIdentities.contains(metadata.identity) else { continue }
                records[moduleID] = SharedModuleRegistryRecord(module: metadata, revision: nextRevision(moduleID: moduleID))
                tombstones.removeValue(forKey: moduleID)
                didChange = true
            }
        }
        guard didChange || ownSnapshot == nil else { return nil }
        return SharedModuleRegistryDeviceSnapshot(
            deviceID: deviceID,
            logicalClock: clock,
            records: records.values.sorted { $0.module.id.uuidString < $1.module.id.uuidString },
            tombstones: tombstones.values.sorted { $0.moduleID.uuidString < $1.moduleID.uuidString }
        )
    }
}

struct SharedModuleRegistryStore: Sendable {
    static let deviceIDDefaultsKey = "SurgeRelay.sharedModuleRegistry.deviceID.v1"
    static let maximumFileSize = 4 * 1024 * 1024

    var rootDirectoryURL: URL
    var deviceID: UUID
    var workspaceID: UUID = WorkspaceContext.legacyID

    var registryDirectoryURL: URL {
        rootDirectoryURL.standardizedFileURL.resolvingSymlinksInPath()
            .appending(path: ".surge-relay/shared-module-registry/\(workspaceID.uuidString.lowercased())", directoryHint: .isDirectory)
    }

    var localSnapshotURL: URL {
        registryDirectoryURL.appending(path: "\(deviceID.uuidString.lowercased()).json")
    }

    private func validateRegistryDirectory() throws {
        let root = rootDirectoryURL.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
        var candidate = root
        for component in [".surge-relay", "shared-module-registry", workspaceID.uuidString.lowercased()] {
            candidate.append(path: component)
            if let attributes = try? FileManager.default.attributesOfItem(atPath: candidate.path),
               attributes[.type] as? FileAttributeType != .typeDirectory {
                throw RelayError.invalidOutput("跨设备清单目录包含符号链接或非目录，已停止同步。")
            }
        }
        let directory = registryDirectoryURL.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
        guard directory.path.hasPrefix(root.path + "/"), directory.path == registryDirectoryURL.standardizedFileURL.path else {
            throw RelayError.invalidOutput("跨设备清单目录包含符号链接或超出模块根目录，已停止同步。")
        }
    }

    static func persistentDeviceID(defaults: UserDefaults = .standard) -> UUID {
        if let raw = defaults.string(forKey: deviceIDDefaultsKey), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        defaults.set(id.uuidString.lowercased(), forKey: deviceIDDefaultsKey)
        return id
    }

    func loadDeviceSnapshots() throws -> (snapshots: [SharedModuleRegistryDeviceSnapshot], isIncomplete: Bool) {
        try validateRegistryDirectory()
        guard FileManager.default.fileExists(atPath: registryDirectoryURL.path) else {
            return ([], false)
        }
        let urls = try FileManager.default.contentsOfDirectory(
            at: registryDirectoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        )
        var snapshots: [SharedModuleRegistryDeviceSnapshot] = []
        var isIncomplete = false
        for url in urls {
            if url.lastPathComponent.hasSuffix(".json.icloud") {
                isIncomplete = true
                continue
            }
            guard url.pathExtension.lowercased() == "json" else { continue }
            guard url.deletingPathExtension().lastPathComponent == UUID(uuidString: url.deletingPathExtension().lastPathComponent)?.uuidString.lowercased(),
                  url.standardizedFileURL.resolvingSymlinksInPath().deletingLastPathComponent()
                    == registryDirectoryURL.standardizedFileURL.resolvingSymlinksInPath() else {
                throw RelayError.invalidOutput("跨设备目录存在未知清单或符号链接，已停止同步。")
            }
            if LocalSourceSyncPlanner.hasICloudEvictedPlaceholder(for: url) {
                isIncomplete = true
                continue
            }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey]), values.isRegularFile == true else {
                continue
            }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= Self.maximumFileSize else {
                throw RelayError.invalidOutput("跨设备模块清单为空或超过 4 MB，已停止读取：\(url.lastPathComponent)")
            }
            let data = try coordinatedRead(url)
            guard (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).isEmpty else {
                throw RelayError.invalidOutput("iCloud 清单存在未解决的文件版本冲突，已停止同步：\(url.lastPathComponent)")
            }
            guard data.count <= Self.maximumFileSize else {
                throw RelayError.invalidOutput("跨设备模块清单超过 4 MB，已停止读取：\(url.lastPathComponent)")
            }
            let snapshot = try JSONDecoder.sharedModuleRegistry.decode(SharedModuleRegistryDeviceSnapshot.self, from: data)
            guard snapshot.schemaVersion == SharedModuleRegistryDeviceSnapshot.currentSchemaVersion,
                  snapshot.deviceID.uuidString.lowercased() == url.deletingPathExtension().lastPathComponent,
                  snapshot.records.count <= 20_000,
                  snapshot.tombstones.count <= 20_000,
                  Set(snapshot.records.map { $0.module.id }).count == snapshot.records.count,
                  Set(snapshot.tombstones.map(\.moduleID)).count == snapshot.tombstones.count,
                  Set(snapshot.records.map { $0.module.id }).isDisjoint(with: snapshot.tombstones.map(\.moduleID)),
                  snapshot.records.allSatisfy({ $0.revision.deviceID == snapshot.deviceID }),
                  snapshot.tombstones.allSatisfy({ $0.revision.deviceID == snapshot.deviceID }),
                  snapshot.records.allSatisfy({ $0.revision.logicalClock <= snapshot.logicalClock
                    && $0.revision.observedLogicalClock < $0.revision.logicalClock
                    && $0.revision.logicalClock < UInt64.max - 40_001 }),
                  snapshot.tombstones.allSatisfy({ $0.revision.logicalClock <= snapshot.logicalClock
                    && $0.revision.observedLogicalClock < $0.revision.logicalClock
                    && $0.revision.logicalClock < UInt64.max - 40_001 }),
                  snapshot.logicalClock < UInt64.max - 40_001,
                  snapshot.records.allSatisfy({ $0.module.isValid }) else {
                throw RelayError.invalidOutput("跨设备模块清单格式或设备标识无效：\(url.lastPathComponent)")
            }
            snapshots.append(snapshot)
        }
        return (snapshots.sorted { $0.deviceID.uuidString < $1.deviceID.uuidString }, isIncomplete)
    }

    func saveLocalSnapshot(_ snapshot: SharedModuleRegistryDeviceSnapshot) throws {
        try validateRegistryDirectory()
        guard snapshot.deviceID == deviceID else {
            throw RelayError.invalidOutput("无法写入其他设备的跨设备模块清单。")
        }
        let data = try JSONEncoder.sharedModuleRegistry.encode(snapshot)
        guard data.count <= Self.maximumFileSize else {
            throw RelayError.invalidOutput("跨设备模块清单超过 4 MB，未写入。")
        }
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: rootDirectoryURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw RelayError.invalidOutput("模块根目录不可用，未创建或写入跨设备清单。")
        }
        try fileManager.createDirectory(at: registryDirectoryURL, withIntermediateDirectories: true)
        try validateRegistryDirectory()
        guard localSnapshotURL.standardizedFileURL.resolvingSymlinksInPath() == localSnapshotURL.standardizedFileURL else {
            throw RelayError.invalidOutput("本机清单文件是符号链接，未写入。")
        }
        try coordinatedWrite(data, to: localSnapshotURL)
    }

    func synchronize(
        localModules: [RelayModule],
        changedModuleIDs: Set<UUID> = [],
        deletedModuleIDs: Set<UUID> = [],
        seedUnknownLocalModules: Bool = false,
        baselineRevisions: [UUID: [String: UInt64]]? = nil
    ) throws -> SharedModuleRegistrySyncResult {
        let loaded = try loadDeviceSnapshots()
        let ownSnapshot = loaded.snapshots.first { $0.deviceID == deviceID }
        let next = SharedModuleRegistryPublisher.nextSnapshot(
            deviceID: deviceID,
            rootDirectoryPath: rootDirectoryURL.path,
            localModules: localModules,
            ownSnapshot: ownSnapshot,
            observedSnapshots: loaded.snapshots,
            changedModuleIDs: changedModuleIDs,
            deletedModuleIDs: deletedModuleIDs,
            seedUnknownLocalModules: seedUnknownLocalModules,
            baselineRevisions: baselineRevisions
        )
        var snapshots = loaded.snapshots
        var wroteLocalSnapshot = false
        if let next, !loaded.isIncomplete {
            try Task.checkCancellation()
            try saveLocalSnapshot(next)
            snapshots.removeAll { $0.deviceID == deviceID }
            snapshots.append(next)
            wroteLocalSnapshot = true
        }
        return SharedModuleRegistrySyncResult(
            merge: SharedModuleRegistryMerger.merge(snapshots),
            isIncomplete: loaded.isIncomplete,
            wroteLocalSnapshot: wroteLocalSnapshot
        )
    }

    private func coordinatedRead(_ url: URL) throws -> Data {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try Data(contentsOf: coordinatedURL) }
        }
        if let coordinationError { throw coordinationError }
        return try result?.get() ?? Data(contentsOf: url)
    }

    private func coordinatedWrite(_ data: Data, to url: URL) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var writeError: Error?
        let options: NSFileCoordinator.WritingOptions = FileManager.default.fileExists(atPath: url.path) ? [.forReplacing] : []
        coordinator.coordinate(writingItemAt: url, options: options, error: &coordinationError) { coordinatedURL in
            do { try data.write(to: coordinatedURL, options: .atomic) }
            catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}

private extension JSONDecoder {
    static var sharedModuleRegistry: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension JSONEncoder {
    static var sharedModuleRegistry: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
