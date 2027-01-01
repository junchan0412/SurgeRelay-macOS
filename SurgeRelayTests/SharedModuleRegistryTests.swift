import Foundation
import XCTest
@testable import SurgeRelay

final class SharedModuleRegistryTests: XCTestCase {
    func testMetadataExcludesLocalArgumentsAndRuntimeState() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let module = RelayModule(
            name: "Shared",
            sourceURL: "https://example.com/module.sgmodule",
            sourceFormat: .surge,
            outputFileName: "Shared.sgmodule",
            storageLocation: .gitHub,
            argumentOverrides: ["private": "device-only"],
            customIconURL: "https://example.com/icon.png",
            state: .failed,
            lastError: "device-local error"
        )
        let metadata = try XCTUnwrap(SharedModuleMetadata(module: module, rootDirectoryPath: root.path))
        let encoded = String(decoding: try JSONEncoder().encode(metadata), as: UTF8.self)
        XCTAssertFalse(encoded.contains("argumentOverrides"))
        XCTAssertFalse(encoded.contains("device-only"))
        XCTAssertFalse(encoded.contains("lastError"))
        XCTAssertFalse(encoded.contains("device-local error"))
        XCTAssertTrue(encoded.contains(module.id.uuidString))
    }

    func testMergerUsesLogicalClockAndReportsConcurrentMetadataConflict() throws {
        let deviceA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let deviceB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let moduleID = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        var first = RelayModule(
            id: moduleID, name: "Module A", sourceURL: "https://example.com/a",
            sourceFormat: .surge, outputFormat: .surge, outputFileName: "A.sgmodule",
            category: "A", storageLocation: .local, localStorageRelativePath: "A.sgmodule"
        )
        first.createdAt = time
        var second = first
        second.name = "Module B"
        second.category = "B"
        let firstMetadata = try XCTUnwrap(SharedModuleMetadata(module: first, rootDirectoryPath: "/tmp/Modules"))
        let secondMetadata = try XCTUnwrap(SharedModuleMetadata(module: second, rootDirectoryPath: "/tmp/Modules"))
        let merged = SharedModuleRegistryMerger.merge([
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceA, logicalClock: 7, records: [
                SharedModuleRegistryRecord(module: firstMetadata, revision: .init(logicalClock: 7, deviceID: deviceA, updatedAt: time))
            ]),
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceB, logicalClock: 7, records: [
                SharedModuleRegistryRecord(module: secondMetadata, revision: .init(logicalClock: 7, deviceID: deviceB, updatedAt: time))
            ])
        ])
        XCTAssertEqual(merged.records.first?.module.name, "Module B")
        XCTAssertEqual(merged.records.first?.revision.deviceID, deviceB)
        XCTAssertEqual(merged.conflicts.first?.moduleID, moduleID)
        XCTAssertEqual(merged.conflicts.first?.winningDeviceID, deviceB)
        XCTAssertEqual(merged.conflicts.first?.differingFields, ["名称", "标签"])
        XCTAssertEqual(merged.deviceCount, 2)
    }

    func testTombstoneWinsByRevisionAndConcurrentDeletionIsReported() throws {
        let deviceA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let deviceB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let module = RelayModule(
            id: UUID(), name: "Removed", sourceURL: "https://example.com/removed.sgmodule",
            outputFormat: .surge, outputFileName: "Removed.sgmodule", storageLocation: .gitHub
        )
        let metadata = try XCTUnwrap(SharedModuleMetadata(module: module, rootDirectoryPath: "/tmp/SharedModules"))
        let later = SharedModuleRegistryMerger.merge([
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceA, logicalClock: 4, records: [
                .init(module: metadata, revision: .init(logicalClock: 4, deviceID: deviceA, updatedAt: .now))
            ]),
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceB, logicalClock: 5, tombstones: [
                .init(moduleID: module.id, revision: .init(logicalClock: 5, deviceID: deviceB, updatedAt: .now, observedLogicalClock: 4))
            ])
        ])
        XCTAssertTrue(later.records.isEmpty)
        XCTAssertEqual(later.deletedModuleIDs, [module.id])
        XCTAssertTrue(later.conflicts.isEmpty)

        let concurrent = SharedModuleRegistryMerger.merge([
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceA, logicalClock: 5, records: [
                .init(module: metadata, revision: .init(logicalClock: 5, deviceID: deviceA, updatedAt: .now))
            ]),
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceB, logicalClock: 5, tombstones: [
                .init(moduleID: module.id, revision: .init(logicalClock: 5, deviceID: deviceB, updatedAt: .now))
            ])
        ])
        XCTAssertTrue(concurrent.records.isEmpty)
        XCTAssertEqual(concurrent.deletedModuleIDs, [module.id])
        XCTAssertEqual(concurrent.conflicts.first?.winningDeviceID, deviceB)
        XCTAssertEqual(concurrent.conflicts.first?.losingDeviceIDs, [deviceA])
    }

    func testPublisherOnlyWritesMetadataChangesAndCreatesTombstones() throws {
        let device = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let module = RelayModule(
            name: "One", sourceURL: "https://example.com/one.sgmodule",
            outputFormat: .surge, outputFileName: "One.sgmodule", storageLocation: .gitHub,
            argumentOverrides: ["local": "only"]
        )
        let root = "/tmp/SharedModules"
        let first = try XCTUnwrap(SharedModuleRegistryPublisher.nextSnapshot(
            deviceID: device, rootDirectoryPath: root, localModules: [module],
            ownSnapshot: nil, observedSnapshots: [], changedModuleIDs: [], deletedModuleIDs: [],
            seedUnknownLocalModules: true, now: Date(timeIntervalSince1970: 100)
        ))
        XCTAssertEqual(first.records.count, 1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(first), as: UTF8.self).contains("argumentOverrides"))
        XCTAssertNil(SharedModuleRegistryPublisher.nextSnapshot(
            deviceID: device, rootDirectoryPath: root, localModules: [module],
            ownSnapshot: first, observedSnapshots: [first], changedModuleIDs: [],
            deletedModuleIDs: [], seedUnknownLocalModules: true
        ))

        let deletion = try XCTUnwrap(SharedModuleRegistryPublisher.nextSnapshot(
            deviceID: device, rootDirectoryPath: root, localModules: [],
            ownSnapshot: first, observedSnapshots: [first], changedModuleIDs: [],
            deletedModuleIDs: [module.id], seedUnknownLocalModules: true,
            now: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertTrue(deletion.records.isEmpty)
        XCTAssertEqual(deletion.tombstones.map(\.moduleID), [module.id])
        XCTAssertGreaterThan(deletion.tombstones[0].revision.logicalClock, first.records[0].revision.logicalClock)
    }

    func testStoreReadsAndWritesOnlyItsDeviceSnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let deviceA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let deviceB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let module = RelayModule(
            name: "Shared", sourceURL: "https://example.com/shared.sgmodule",
            outputFormat: .surge, outputFileName: "Shared.sgmodule", storageLocation: .gitHub
        )
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: deviceA)
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: deviceB)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        let resultB = try storeB.synchronize(localModules: [], seedUnknownLocalModules: true)
        XCTAssertEqual(resultB.merge.deviceCount, 2)
        XCTAssertEqual(resultB.merge.records.map(\.module.id), [module.id])
        XCTAssertTrue(resultB.wroteLocalSnapshot)
        let loaded = try storeA.loadDeviceSnapshots()
        XCTAssertEqual(Set(loaded.snapshots.map(\.deviceID)), [deviceA, deviceB])
        XCTAssertFalse(loaded.isIncomplete)
    }

    func testIncompleteCloudPlaceholderPreventsWritingPartialRegistry() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let device = UUID()
        let store = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: device)
        try FileManager.default.createDirectory(at: store.registryDirectoryURL, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: store.registryDirectoryURL.appending(path: ".another-device.json.icloud"))
        let result = try store.synchronize(localModules: [], seedUnknownLocalModules: true)
        XCTAssertTrue(result.isIncomplete)
        XCTAssertFalse(result.wroteLocalSnapshot)
        XCTAssertEqual(result.merge.deviceCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.localSnapshotURL.path))
    }

    func testLocalSourceReferenceRequiresAContainedPath() {
        let module = RelayModule(
            name: "Local source",
            sourceURL: URL(filePath: "/outside/source.sgmodule").absoluteString,
            sourceFormat: .surge,
            outputFormat: .surge,
            outputFileName: "Source.sgmodule",
            storageLocation: .local,
            localStorageRelativePath: "Source.sgmodule"
        )
        XCTAssertNil(SharedModuleMetadata(module: module, rootDirectoryPath: "/tmp/Modules"))
    }

    func testAlternatingDeviceEditsDoNotRepublishAnUnchangedOldLocalCopy() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let original = RelayModule(name: "Original", sourceURL: "https://example.com/original.sgmodule",
            sourceFormat: .surge, outputFileName: "Original.sgmodule", storageLocation: .gitHub)
        _ = try storeA.synchronize(localModules: [original], seedUnknownLocalModules: true)
        let joined = try storeB.synchronize(localModules: [], seedUnknownLocalModules: true)
        XCTAssertEqual(joined.merge.records.map { $0.module.name }, ["Original"])
        var edited = original
        edited.name = "Changed on B"
        _ = try storeB.synchronize(localModules: [edited], changedModuleIDs: [edited.id])
        let oldCopy = try storeA.synchronize(localModules: [original], seedUnknownLocalModules: true)
        XCTAssertFalse(oldCopy.wroteLocalSnapshot)
        XCTAssertEqual(oldCopy.merge.records.map { $0.module.name }, ["Changed on B"])
        XCTAssertTrue(oldCopy.merge.conflicts.isEmpty)
        var newest = edited
        newest.name = "Changed on A"
        let latest = try storeA.synchronize(localModules: [newest], changedModuleIDs: [newest.id])
        XCTAssertEqual(latest.merge.records.map { $0.module.name }, ["Changed on A"])
        XCTAssertTrue(latest.merge.conflicts.isEmpty)
        let staleB = try storeB.synchronize(localModules: [edited], seedUnknownLocalModules: true)
        XCTAssertFalse(staleB.wroteLocalSnapshot)
        XCTAssertEqual(staleB.merge.records.map { $0.module.name }, ["Changed on A"])
    }

    func testDeletedModuleDoesNotReappearWhenAnotherDeviceRetainsOldCopy() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let module = RelayModule(name: "Deleted", sourceURL: "https://example.com/deleted.sgmodule",
            sourceFormat: .surge, outputFileName: "Deleted.sgmodule", storageLocation: .gitHub)
        _ = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        _ = try storeB.synchronize(localModules: [], seedUnknownLocalModules: true)
        _ = try storeB.synchronize(localModules: [], deletedModuleIDs: [module.id])
        let retained = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        XCTAssertFalse(retained.wroteLocalSnapshot)
        XCTAssertTrue(retained.merge.records.isEmpty)
        XCTAssertEqual(retained.merge.deletedModuleIDs, [module.id])
    }

    func testRegistryDirectorySymlinkCannotEscapeModuleRoot() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appending(path: "Modules")
        let outside = base.appending(path: "Outside")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appending(path: ".surge-relay"), withDestinationURL: outside)
        let store = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        XCTAssertThrowsError(try store.synchronize(localModules: [], seedUnknownLocalModules: true))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path), [])
    }

    func testMetadataMergePreservesDeviceArgumentsAndRuntimeState() throws {
        let original = RelayModule(name: "Old", sourceURL: "https://example.com/module.sgmodule",
            sourceFormat: .surge, outputFileName: "Module.sgmodule", storageLocation: .gitHub,
            argumentOverrides: ["private": "local"], contentHash: "cached", state: .failed, lastError: "local error")
        var changed = original
        changed.name = "New"
        changed.argumentOverrides = ["other-device": "do-not-copy"]
        let metadata = try XCTUnwrap(SharedModuleMetadata(module: changed, rootDirectoryPath: "/tmp/Modules"))
        let merged = try XCTUnwrap(metadata.module(rootDirectoryPath: "/tmp/Modules", preservingLocalStateFrom: original))
        XCTAssertEqual(merged.name, "New")
        XCTAssertEqual(merged.argumentOverrides, original.argumentOverrides)
        XCTAssertEqual(merged.contentHash, original.contentHash)
        XCTAssertEqual(merged.state, original.state)
        XCTAssertEqual(merged.lastError, original.lastError)
    }

    @MainActor
    func testEmptyDeviceAutomaticallyRegistersSharedModuleWithoutWritingOutput() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appending(path: "Modules")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let workspaceID = UUID()
        let deviceA = UUID()
        let deviceB = UUID()
        let contextA = WorkspaceContext(id: workspaceID, name: "Shared", configurationDirectory: root.appending(path: "A/Config"),
            cacheDirectory: root.appending(path: "A/Cache"), allowsLegacyFallback: false)
        let contextB = WorkspaceContext(id: workspaceID, name: "Shared", configurationDirectory: root.appending(path: "B/Config"),
            cacheDirectory: root.appending(path: "B/Cache"), allowsLegacyFallback: false)
        let modelA = AppModel(context: contextA, persistsOnInit: false)
        let modelB = AppModel(context: contextB, persistsOnInit: false)
        defer { modelA.persistenceFeedbackTask?.cancel(); modelB.persistenceFeedbackTask?.cancel() }
        for model in [modelA, modelB] {
            model.settings.localModuleDirectory = directory.path
            model.settings.syncModuleRegistryAcrossDevices = true
            model.settings.publishToLocal = false
            model.settings.publishToGitHub = false
            model.settings.watchesLocalModuleChanges = false
        }
        let module = RelayModule(name: "Shared", sourceURL: "https://example.com/shared.sgmodule",
            sourceFormat: .surge, outputFileName: "Shared.sgmodule", storageLocation: .local,
            localStorageRelativePath: "Shared.sgmodule", argumentOverrides: ["private": "A-only"])
        modelA.modules = [module]
        await modelA.synchronizeSharedModuleRegistry(deviceID: deviceA)
        XCTAssertNil(modelA.sharedModuleRegistryStatus.lastError)
        await modelB.synchronizeSharedModuleRegistry(deviceID: deviceB)
        XCTAssertNil(modelB.sharedModuleRegistryStatus.lastError)
        let restored = try XCTUnwrap(modelB.modules.first)
        XCTAssertEqual(restored.id, module.id)
        XCTAssertEqual(restored.sourceURL, module.sourceURL)
        XCTAssertTrue(restored.argumentOverrides.isEmpty)
        XCTAssertEqual(modelB.sharedModuleRegistryStatus.deviceCount, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: module.publishedRelativePath).path))
        try await modelB.flushPersistence()
        let reopened = AppModel(context: contextB, persistsOnInit: false)
        defer { reopened.persistenceFeedbackTask?.cancel() }
        XCTAssertEqual(reopened.modules.map(\.id), [module.id])
        XCTAssertEqual(reopened.sharedModuleRegistryBaseline.count, 1)
    }

    func testDifferentWorkspacesDoNotReadEachOthersRegistry() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let module = RelayModule(name: "Private workspace", sourceURL: "https://example.com/shared.sgmodule",
            sourceFormat: .surge, outputFileName: "Shared.sgmodule", storageLocation: .gitHub)
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID(), workspaceID: UUID())
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID(), workspaceID: UUID())
        _ = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        XCTAssertTrue(try storeB.loadDeviceSnapshots().snapshots.isEmpty)
    }

    func testOfflineEditsRetainConflictEvenWhenReadingLaterRemoteChange() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let deviceA = UUID()
        let deviceB = UUID()
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: deviceA)
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: deviceB)
        let module = RelayModule(name: "Original", sourceURL: "https://example.com/module.sgmodule",
            sourceFormat: .surge, outputFileName: "Module.sgmodule", storageLocation: .gitHub)
        let first = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        _ = try storeB.synchronize(localModules: [], seedUnknownLocalModules: true)
        var editedB = module
        editedB.name = "Offline B"
        _ = try storeB.synchronize(localModules: [editedB], changedModuleIDs: [module.id],
            baselineRevisions: first.merge.observedRevisions)
        var editedA = module
        editedA.name = "Offline A"
        let both = try storeA.synchronize(localModules: [editedA], changedModuleIDs: [module.id],
            baselineRevisions: first.merge.observedRevisions)
        XCTAssertEqual(both.merge.records.first?.module.name, "Offline A")
        XCTAssertEqual(both.merge.conflicts.count, 1)
        XCTAssertEqual(both.merge.conflicts.first?.losingDeviceIDs, [deviceB])
        XCTAssertEqual(try storeA.loadDeviceSnapshots().snapshots.count, 2)
    }

    @MainActor
    func testSharedRegistryRestoresInstalledOutputIntoCacheWithoutChangingPhysicalFile() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appending(path: "Modules")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let context = WorkspaceContext(id: UUID(), name: "Shared", configurationDirectory: root.appending(path: "Config"),
            cacheDirectory: root.appending(path: "Cache"), allowsLegacyFallback: false)
        let module = RelayModule(name: "Installed", sourceURL: "https://example.com/installed.sgmodule",
            sourceFormat: .surge, outputFileName: "Installed.sgmodule", storageLocation: .local,
            localStorageRelativePath: "Installed.sgmodule")
        let original = ManagedPublishedFile.dataWrapping(Data("#!name=Installed\n[Rule]\nFINAL,DIRECT".utf8),
            relativePath: module.publishedRelativePath)
        try original.write(to: directory.appending(path: module.publishedRelativePath))
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: directory, deviceID: UUID(), workspaceID: context.id)
        _ = try storeA.synchronize(localModules: [module], seedUnknownLocalModules: true)
        let modelB = AppModel(context: context, persistsOnInit: false)
        defer { modelB.persistenceFeedbackTask?.cancel() }
        modelB.settings.localModuleDirectory = directory.path
        modelB.settings.syncModuleRegistryAcrossDevices = true
        modelB.settings.setLocalStorage(ClientLocalStorage(isEnabled: true, directory: directory.path), for: .surge)
        modelB.settings.publishToLocal = false
        modelB.settings.publishToGitHub = false
        await modelB.synchronizeSharedModuleRegistry(deviceID: UUID())
        XCTAssertNil(modelB.sharedModuleRegistryStatus.lastError)
        XCTAssertEqual(modelB.modules.map(\.id), [module.id])
        XCTAssertEqual(modelB.modules.first?.state, .current)
        let cached = try await modelB.fileStore.readComponent(id: module.id)
        XCTAssertTrue(cached.contains("FINAL,DIRECT"))
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: module.publishedRelativePath)), original)
        let registry = try storeA.loadDeviceSnapshots()
        XCTAssertEqual(SharedModuleRegistryMerger.merge(registry.snapshots).records.count, 1)
    }

    func testTwoDevicesImportingSameFileMergeIntoOneModuleIdentity() throws {
        let first = RelayModule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            name: "One", sourceURL: "https://example.com/source.sgmodule", sourceFormat: .surge,
            outputFileName: "Source.sgmodule", storageLocation: .local, localStorageRelativePath: "Source.sgmodule")
        var second = first
        second.id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let deviceA = UUID()
        let deviceB = UUID()
        let merged = SharedModuleRegistryMerger.merge([
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceA, logicalClock: 1, records: [
                .init(module: try XCTUnwrap(SharedModuleMetadata(module: first, rootDirectoryPath: "/tmp/Modules")),
                    revision: .init(logicalClock: 1, deviceID: deviceA, updatedAt: .now))
            ]),
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceB, logicalClock: 1, records: [
                .init(module: try XCTUnwrap(SharedModuleMetadata(module: second, rootDirectoryPath: "/tmp/Modules")),
                    revision: .init(logicalClock: 1, deviceID: deviceB, updatedAt: .now))
            ])
        ])
        XCTAssertEqual(merged.records.count, 1)
        XCTAssertEqual(merged.records.first?.module.id, first.id)
        XCTAssertEqual(merged.aliases[second.id], first.id)
        XCTAssertTrue(merged.conflicts.isEmpty)
    }

    func testTombstoneForOneImportedIDRemovesDuplicateIdentityAcrossDevices() throws {
        let moduleA = RelayModule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!,
            name: "One", sourceURL: "https://example.com/source.sgmodule", sourceFormat: .surge,
            outputFileName: "Source.sgmodule", storageLocation: .local, localStorageRelativePath: "Source.sgmodule")
        var moduleB = moduleA
        moduleB.id = UUID(uuidString: "00000000-0000-0000-0000-000000000061")!
        let deviceA = UUID()
        let deviceB = UUID()
        let metadataA = try XCTUnwrap(SharedModuleMetadata(module: moduleA, rootDirectoryPath: "/tmp/Modules"))
        let metadataB = try XCTUnwrap(SharedModuleMetadata(module: moduleB, rootDirectoryPath: "/tmp/Modules"))
        let merged = SharedModuleRegistryMerger.merge([
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceA, logicalClock: 2, tombstones: [
                .init(moduleID: moduleA.id, revision: .init(logicalClock: 2, deviceID: deviceA, updatedAt: .now),
                    identity: metadataA.identity)
            ]),
            SharedModuleRegistryDeviceSnapshot(deviceID: deviceB, logicalClock: 1, records: [
                .init(module: metadataB, revision: .init(logicalClock: 1, deviceID: deviceB, updatedAt: .now))
            ])
        ])
        XCTAssertTrue(merged.records.isEmpty)
        XCTAssertEqual(merged.deletedModuleIDs, [moduleA.id])
        XCTAssertEqual(merged.aliases[moduleB.id], moduleA.id)
    }

    func testSeedingDuplicateLocalCopyDoesNotOverrideSharedMetadataOrDeletion() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let storeA = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let storeB = SharedModuleRegistryStore(rootDirectoryURL: root, deviceID: UUID())
        let shared = RelayModule(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!,
            name: "Shared", sourceURL: "https://example.com/source.sgmodule", sourceFormat: .surge,
            outputFileName: "Source.sgmodule", storageLocation: .local, localStorageRelativePath: "Source.sgmodule")
        var local = shared
        local.id = UUID(uuidString: "00000000-0000-0000-0000-000000000061")!
        local.name = "Stale local name"
        _ = try storeB.synchronize(localModules: [local], seedUnknownLocalModules: true)
        _ = try storeA.synchronize(localModules: [shared], changedModuleIDs: [shared.id], seedUnknownLocalModules: true)
        let duplicate = try storeB.synchronize(localModules: [local], seedUnknownLocalModules: true)
        XCTAssertFalse(duplicate.wroteLocalSnapshot)
        XCTAssertEqual(duplicate.merge.records.map(\.module.name), ["Shared"])
        XCTAssertEqual(duplicate.merge.aliases[local.id], shared.id)

        _ = try storeA.synchronize(localModules: [], deletedModuleIDs: [shared.id])
        let stale = try storeB.synchronize(localModules: [local], seedUnknownLocalModules: true)
        XCTAssertFalse(stale.wroteLocalSnapshot)
        XCTAssertTrue(stale.merge.records.isEmpty)
        XCTAssertEqual(stale.merge.deletedModuleIDs, [shared.id])
    }
}
