import Foundation
import XCTest
@testable import SurgeRelay

final class ModuleDraftPlannerTests: XCTestCase {
    func testCommonCategoriesIgnoreBlanksAndOrderByUsageThenLabel() {
        XCTAssertEqual(ModuleDraft.commonCategories(from: ["", " \n\t"]), [])
        XCTAssertEqual(ModuleDraft.commonCategories(from: [
            "#10 工具", " #8 广告模块 ", "\n", "#2 工具", "#8 广告模块", "#8 广告模块\n"
        ]), ["#8 广告模块", "#2 工具", "#10 工具"])
    }

    func testSourceCanHaveIndependentClientOutputsAndStillRejectsSameClientDuplicate() throws {
        var draft = ModuleDraft()
        draft.name = "Example"
        draft.sourceURL = "https://example.com/source.plugin"
        var modules: [RelayModule] = []
        for format in ModuleOutputFormat.allCases {
            draft.outputFormat = format
            let created = try ModuleDraftPlanner.makeModule(from: draft, modules: modules, localModuleDirectory: "/tmp/Clients")
            XCTAssertEqual(created.outputFormat, format)
            XCTAssertEqual((created.outputFileName as NSString).pathExtension, format.fileExtension)
            XCTAssertFalse(modules.contains { $0.publishedRelativePath == created.publishedRelativePath })
            modules.append(created)
        }
        XCTAssertEqual(modules.count, 6)
        draft.outputFormat = .loon
        XCTAssertThrowsError(try ModuleDraftPlanner.makeModule(from: draft, modules: modules, localModuleDirectory: "/tmp/Clients")) {
            guard let error = $0 as? RelayError, case .duplicateSourceURL = error else { return XCTFail("Expected duplicate source for the same client") }
        }
    }

    func testClientChangeRequiresNewConversionAndPreservesSourceDeadline() throws {
        let deadline = Date.now.addingTimeInterval(600)
        let module = RelayModule(name: "Example", sourceURL: "https://example.com/source.plugin", outputFileName: "Example",
            contentHash: "cached", serverRetryAfter: deadline, serverRetrySourceURL: "https://example.com/source.plugin", state: .current)
        var draft = ModuleDraft(module: module)
        draft.outputFormat = .loon
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: "/tmp/Clients"))
        XCTAssertTrue(plan.sourceChanged)
        XCTAssertEqual(plan.module.outputFileName, "Example.plugin")
        XCTAssertEqual(plan.module.outputFormat, .loon)
        XCTAssertEqual(plan.module.lastConvertedOutputFormat, .surge)
        XCTAssertEqual(plan.module.state, .never)
        XCTAssertEqual(plan.module.serverRetryAfter, deadline)
    }

    func testOldModulesAndQueuedDraftsDefaultToSurgeAfterDecoding() throws {
        let module = RelayModule(name: "Legacy", sourceURL: "https://example.com/source.plugin", outputFileName: "Legacy")
        var moduleJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(module)) as? [String: Any])
        moduleJSON.removeValue(forKey: "outputFormat")
        moduleJSON.removeValue(forKey: "lastConvertedOutputFormat")
        let restored = try JSONDecoder().decode(RelayModule.self, from: JSONSerialization.data(withJSONObject: moduleJSON))
        XCTAssertEqual(restored.outputFormat, .surge)
        XCTAssertEqual(restored.lastConvertedOutputFormat, .surge)
        XCTAssertEqual(restored.outputFileName, "Legacy.sgmodule")
        let unconverted = RelayModule(name: "New Loon", sourceURL: "file:///tmp/New.plugin", outputFormat: .loon, outputFileName: "New")
        let reopened = try JSONDecoder().decode(RelayModule.self, from: JSONEncoder().encode(unconverted))
        XCTAssertEqual(reopened.outputFormat, .loon)
        XCTAssertNil(reopened.lastConvertedOutputFormat)
        let pending = PendingModuleSave(moduleID: module.id, draft: ModuleDraft(module: module))
        var pendingJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pending)) as? [String: Any])
        var draftJSON = try XCTUnwrap(pendingJSON["draft"] as? [String: Any])
        draftJSON.removeValue(forKey: "outputFormat")
        pendingJSON["draft"] = draftJSON
        let restoredPending = try JSONDecoder().decode(PendingModuleSave.self, from: JSONSerialization.data(withJSONObject: pendingJSON))
        XCTAssertEqual(restoredPending.draft.outputFormat, .surge)
        XCTAssertEqual(restoredPending.id, pending.id)
    }

    func testChangingOutputTargetClearsOnlyTheOldLocalOutputError() throws {
        let module = RelayModule(name: "Move", sourceURL: "https://example.com/source.sgmodule", outputFileName: "Move",
            storageLocation: .local, localOutputError: "Old target is occupied")
        var draft = ModuleDraft(module: module)
        draft.outputFolder = "New Folder"
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module],
            localModuleDirectory: "/tmp/SurgeRelay-TargetMigration"))
        XCTAssertNil(plan.module.localOutputError)
        XCTAssertEqual(plan.module.sourceURL, module.sourceURL)
        XCTAssertEqual(plan.module.publishedRelativePath, "New Folder/Move.sgmodule")
    }

    func testChangingConversionOptionsDoesNotBypassSameSourceRetryAfter() throws {
        let deadline = Date.now.addingTimeInterval(600)
        let module = RelayModule(name: "Policy", sourceURL: "https://example.com/policy.conf", outputFileName: "Policy",
                                 serverRetryAfter: deadline, serverRetrySourceURL: "https://example.com/policy.conf")
        var draft = ModuleDraft(module: module)
        draft.refreshIntervalMinutes = 5
        draft.scriptHubOptions.policy = "Proxy"
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: "/tmp"))
        XCTAssertEqual(plan.module.refreshIntervalMinutes, 5)
        XCTAssertEqual(plan.module.serverRetryAfter, deadline)
        draft.sourceURL = "https://other.example/new.conf"
        let replaced = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: "/tmp"))
        XCTAssertNil(replaced.module.serverRetryAfter)
    }

    func testAddPlanRecoversSubscriptionFromRegisteredScriptHubAddress() throws {
        var draft = ModuleDraft()
        draft.name = "Subscribed"
        draft.sourceURL = "https://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module"

        let created = try ModuleDraftPlanner.makeModule(
            from: draft,
            modules: [],
            localModuleDirectory: ""
        )

        XCTAssertEqual(created.initialSourceURL, "https://example.com/demo.conf")
        XCTAssertEqual(created.updateSourceURL, "https://example.com/demo.conf")
        XCTAssertEqual(created.initialSource, .subscribed(.quantumultX))
    }

    func testAddPlanClassifiesPlainRemoteAddressAsRemoteSource() throws {
        var draft = ModuleDraft()
        draft.name = "Remote"
        draft.sourceURL = "https://example.com/demo.conf"

        let created = try ModuleDraftPlanner.makeModule(
            from: draft,
            modules: [],
            localModuleDirectory: ""
        )

        XCTAssertNil(created.scriptHubSubscription)
        XCTAssertNil(created.initialSourceURL)
        XCTAssertEqual(created.updateSourceURL, draft.sourceURL)
        XCTAssertEqual(created.initialSource, .remote(.automatic))
    }

    func testModuleDraftRelationshipPlannerUsesSubscriptionMetadataAndWarnsForDisabledDestination() throws {
        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(in: """
        #SUBSCRIBED http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module
        """))
        let module = RelayModule(
            name: "Subscribed",
            sourceURL: "https://example.com/demo.conf",
            sourceFormat: .quantumultX,
            outputFileName: "Demo",
            storageLocation: .gitHub,
            scriptHubSubscription: subscription
        )
        let subscribed = ModuleDraftRelationshipPlanner.presentation(
            draft: ModuleDraft(module: module),
            existingModule: module,
            publishToLocal: true,
            publishToGitHub: true
        )
        XCTAssertEqual(subscribed.initialSource, .subscribed(.quantumultX))
        XCTAssertEqual(subscribed.storageTitle, "GitHub 模块")
        XCTAssertFalse(subscribed.isWarning)
        XCTAssertTrue(subscribed.hint.contains("originalURL"))

        var localDraft = ModuleDraft()
        localDraft.name = "Local"
        localDraft.sourceURL = "file:///Users/example/Local.sgmodule"
        localDraft.storageLocation = .local
        let disabledLocal = ModuleDraftRelationshipPlanner.presentation(
            draft: localDraft,
            existingModule: nil,
            publishToLocal: false,
            publishToGitHub: true
        )
        XCTAssertEqual(disabledLocal.initialSource, .pending)
        XCTAssertTrue(disabledLocal.isWarning)
        XCTAssertTrue(disabledLocal.hint.contains("发布目标尚未开启"))
    }

    func testModuleDraftRelationshipPlannerKeepsUnresolvedDraftsPending() {
        let empty = ModuleDraftRelationshipPlanner.presentation(
            draft: ModuleDraft(defaultStorageLocation: .local),
            existingModule: nil,
            publishToLocal: true,
            publishToGitHub: false
        )
        XCTAssertEqual(empty.initialSource, .pending)
        XCTAssertTrue(empty.hint.contains("保存并更新"))

        var invalidDraft = ModuleDraft()
        invalidDraft.sourceURL = "not a url"
        let invalid = ModuleDraftRelationshipPlanner.presentation(
            draft: invalidDraft,
            existingModule: nil,
            publishToLocal: true,
            publishToGitHub: true
        )
        XCTAssertEqual(invalid.initialSource, .invalid)
        XCTAssertTrue(invalid.hint.contains("格式无效"))
    }

    func testLocalFileSourceIsAcceptedForSurgeModules() {
        var draft = ModuleDraft()
        draft.name = "Local"
        draft.sourceURL = URL(filePath: "/tmp/Local Demo.sgmodule").absoluteString
        draft.sourceFormat = .automatic

        XCTAssertNil(draft.validationMessage)
        XCTAssertTrue(ModuleSourceIdentity.matches(
            draft.sourceURL,
            URL(filePath: "/tmp/./Local Demo.sgmodule").standardizedFileURL.absoluteString
        ))
    }

    func testModuleDraftValidatesCustomIconURL() {
        var draft = ModuleDraft()
        draft.name = "Icon"
        draft.sourceURL = "https://example.com/icon.sgmodule"
        draft.sourceFormat = .surge
        draft.iconURL = "https://example.com/icon.png"
        XCTAssertNil(draft.validationMessage)
        XCTAssertEqual(draft.normalizedCustomIconURL, "https://example.com/icon.png")

        draft.iconURL = "http://example.com/icon.png"
        XCTAssertNil(draft.validationMessage)
        XCTAssertEqual(draft.normalizedCustomIconURL, "http://example.com/icon.png")

        draft.iconURL = "data:image/png;base64,abc"
        XCTAssertEqual(draft.validationMessage, "图标 URL 仅支持 HTTP 或 HTTPS 地址。")

        draft.iconURL = "https://"
        XCTAssertEqual(draft.validationMessage, "图标 URL 仅支持 HTTP 或 HTTPS 地址。")

        draft.sourceURL = URL(filePath: "/tmp/Icon.sgmodule").absoluteString
        XCTAssertEqual(draft.validationMessage, "图标 URL 仅支持 HTTP 或 HTTPS 地址。")
    }

    func testModuleDraftPublishedPathPrefersExplicitOutputFileName() {
        var draft = ModuleDraft()
        draft.name = "Renamed Display"
        draft.sourceURL = "https://example.com/source.sgmodule"
        draft.outputFileName = "Stable Name.sgmodule"
        draft.outputFolder = "Ads"

        XCTAssertEqual(draft.normalizedOutputFileName(), "Stable-Name.sgmodule")
        XCTAssertEqual(draft.publishedRelativePath(), "Ads/Stable-Name.sgmodule")

        draft.outputFileName = ""
        XCTAssertEqual(draft.normalizedOutputFileName(), "Renamed-Display.sgmodule")
        XCTAssertEqual(draft.publishedRelativePath(), "Ads/Renamed-Display.sgmodule")
    }

    func testModuleDraftPublishedPathPreservesLocalFileNameSpacing() {
        var draft = ModuleDraft()
        draft.name = "Renamed Display"
        draft.sourceURL = URL(filePath: "/tmp/Local Source.sgmodule").absoluteString
        draft.outputFileName = "Stable Name.sgmodule"
        draft.outputFolder = "Local Modules"

        XCTAssertEqual(draft.normalizedOutputFileName(), "Stable Name.sgmodule")
        XCTAssertEqual(draft.publishedRelativePath(), "Local Modules/Stable Name.sgmodule")
    }

    func testModuleDraftPlannerBuildsLocalAddPlanWithoutLosingOriginalPath() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let source = root.appending(path: "Ads/My Module.sgmodule").absoluteString
        var draft = ModuleDraft()
        draft.name = "  My Local Module  "
        draft.sourceURL = source
        draft.sourceFormat = .automatic
        draft.outputFileName = "Converted Copy.sgmodule"
        draft.outputFolder = " Converted "
        draft.category = " #工具 "
        draft.storageLocation = .local
        draft.iconURL = " https://example.com/icon.png "

        let created = try ModuleDraftPlanner.makeModule(
            from: draft,
            modules: [],
            localModuleDirectory: root.path
        )

        XCTAssertEqual(created.name, "My Local Module")
        XCTAssertEqual(created.sourceURL, source)
        XCTAssertEqual(created.category, "#工具")
        XCTAssertEqual(created.outputFolder, "Converted")
        XCTAssertEqual(created.outputFileName, "Converted Copy.sgmodule")
        XCTAssertEqual(created.localStorageRelativePath, "Ads/My Module.sgmodule")
        XCTAssertTrue(created.preservesOutputFileName)
        XCTAssertEqual(created.storageLocation, .local)
        XCTAssertEqual(created.detectedSourceFormat, .surge)
        XCTAssertEqual(created.customIconURL, "https://example.com/icon.png")
        XCTAssertEqual(created.iconURL, "https://example.com/icon.png")
    }

    func testModuleDraftPlannerRejectsDuplicateEffectiveSource() throws {
        let existing = RelayModule(
            name: "Existing",
            sourceURL: "HTTPS://Example.com:443/modules/demo.sgmodule#fragment",
            outputFileName: "Existing"
        )
        var draft = ModuleDraft()
        draft.name = "Duplicate"
        draft.sourceURL = "https://example.com/modules/demo.sgmodule"

        XCTAssertThrowsError(try ModuleDraftPlanner.makeModule(
            from: draft,
            modules: [existing],
            localModuleDirectory: ""
        )) { error in
            XCTAssertEqual(error.localizedDescription, RelayError.duplicateSourceURL.localizedDescription)
        }
    }

    func testModuleDraftPlannerRejectsRegisteredLocalFileAfterSubscriptionRecovery() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let modulesDirectory = root.appending(path: "Modules")
        let alias = root.appending(path: "Alias")
        try FileManager.default.createDirectory(at: modulesDirectory.appending(path: "Tools"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: modulesDirectory)
        let source = modulesDirectory.appending(path: "Tools/Demo.sgmodule")
        try Data("#!name=Demo\n[General]\n".utf8).write(to: source)
        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(from:
            "https://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module"))
        let registeredModules = [
            RelayModule(name: "Local source", sourceURL: source.absoluteString,
                outputFileName: "Converted.sgmodule", storageLocation: .gitHub,
                scriptHubSubscription: subscription),
            RelayModule(name: "Imported subscription", sourceURL: subscription.originalURL,
                outputFileName: "Demo.sgmodule", outputFolder: "Tools", storageLocation: .local,
                localStorageRelativePath: "Tools/Demo.sgmodule", scriptHubSubscription: subscription)
        ]
        let edited = RelayModule(name: "Edited", sourceURL: "https://example.com/another.sgmodule",
            outputFileName: "Another.sgmodule")
        var draft = ModuleDraft(module: edited)
        draft.sourceURL = alias.appending(path: "Tools/Demo.sgmodule").absoluteString

        for registered in registeredModules {
            XCTAssertThrowsError(try ModuleDraftPlanner.makeModule(from: draft, modules: [registered], localModuleDirectory: modulesDirectory.path)) {
                XCTAssertEqual($0.localizedDescription, RelayError.duplicateSourceURL.localizedDescription)
            }
            XCTAssertThrowsError(try ModuleDraftPlanner.updatePlan(id: edited.id, from: draft,
                modules: [registered, edited],
                localModuleDirectory: modulesDirectory.path)) {
                XCTAssertEqual($0.localizedDescription, RelayError.duplicateSourceURL.localizedDescription)
            }
        }
    }

    func testModuleDraftPlannerRejectsWrappedDuplicateEffectiveSource() throws {
        let existing = RelayModule(name: "Existing", sourceURL: "https://example.com/demo.conf",
            outputFileName: "Existing.sgmodule")
        let edited = RelayModule(name: "Edited", sourceURL: "https://example.com/another.sgmodule",
            outputFileName: "Another.sgmodule")
        var draft = ModuleDraft(module: edited)
        draft.sourceURL = "https://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module"

        XCTAssertThrowsError(try ModuleDraftPlanner.makeModule(from: draft, modules: [existing], localModuleDirectory: "")) {
            XCTAssertEqual($0.localizedDescription, RelayError.duplicateSourceURL.localizedDescription)
        }
        XCTAssertThrowsError(try ModuleDraftPlanner.updatePlan(id: edited.id, from: draft,
            modules: [existing, edited], localModuleDirectory: "")) {
            XCTAssertEqual($0.localizedDescription, RelayError.duplicateSourceURL.localizedDescription)
        }
    }

    func testModuleDraftPlannerReturnsNoChangeUpdatePlan() throws {
        let module = RelayModule(
            name: "Stable",
            sourceURL: "https://example.com/stable.sgmodule",
            sourceFormat: .surge,
            outputFileName: "Stable",
            category: "#工具",
            outputFolder: "Tools",
            customIconURL: "https://example.com/icon.png"
        )
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(
            id: module.id,
            from: ModuleDraft(module: module),
            modules: [module],
            localModuleDirectory: ""
        ))

        XCTAssertFalse(plan.hasChanges)
        XCTAssertFalse(plan.sourceChanged)
        XCTAssertFalse(plan.customIconChanged)
        XCTAssertNil(plan.adoptedLocalPublishedPath)
        XCTAssertEqual(plan.module, module)
    }

    func testModuleDraftPlannerAdoptsLocalOutputWhenSelfAuthoredSourceBecomesRemote() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let source = root.appending(path: "Tools/My Module.sgmodule")
        let module = RelayModule(
            name: "My Module",
            sourceURL: source.absoluteString,
            sourceFormat: .surge,
            outputFileName: "My Module.sgmodule",
            outputFolder: "Tools",
            storageLocation: .local,
            localStorageRelativePath: "Tools/My Module.sgmodule"
        )
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/my-module.sgmodule"

        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(
            id: module.id,
            from: draft,
            modules: [module],
            localModuleDirectory: root.path
        ))

        XCTAssertTrue(plan.sourceChanged)
        XCTAssertEqual(plan.module.storageLocation, .local)
        XCTAssertEqual(plan.module.localStorageRelativePath, "Tools/My Module.sgmodule")
        XCTAssertEqual(plan.adoptedLocalPublishedPath, "Tools/My Module.sgmodule")
    }

    func testSelfAuthoredSourceBecomingLoonAdoptsOutputWithoutStandalonePublishing() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let path = "Sgmodule(#3广告模块)/百度网盘去广告.beta.sgmodule"
        let module = RelayModule(name: "百度网盘去广告", sourceURL: root.appending(path: path).absoluteString,
            sourceFormat: .surge, outputFileName: "百度网盘去广告.beta.sgmodule", outputFolder: "Sgmodule(#3广告模块)",
            storageLocation: .local, localStorageRelativePath: path)
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/Baidu.plugin"
        draft.sourceFormat = .loon
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: root.path))
        XCTAssertEqual(plan.adoptedLocalPublishedPath, path)
        XCTAssertTrue(PublishCoordinator.shouldPublishStandalone(plan.module, destination: .local))
    }

    func testModuleDraftPlannerDoesNotAdoptUnrelatedSourceChanges() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let module = RelayModule(
            name: "Remote",
            sourceURL: "https://example.com/old.sgmodule",
            sourceFormat: .surge,
            outputFileName: "Remote.sgmodule",
            storageLocation: .local,
            localStorageRelativePath: "Remote.sgmodule"
        )
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/new.sgmodule"

        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(
            id: module.id,
            from: draft,
            modules: [module],
            localModuleDirectory: root.path
        ))

        XCTAssertNil(plan.adoptedLocalPublishedPath)
    }

    func testSourceChangeDoesNotAdoptRenamedOrMovedOutput() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "Tools/Personal.sgmodule")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("personal source".utf8).write(to: source)
        let module = RelayModule(name: "Personal", sourceURL: source.absoluteString, sourceFormat: .surge,
            outputFileName: "Personal.sgmodule", outputFolder: "Tools", storageLocation: .local,
            localStorageRelativePath: "Tools/Personal.sgmodule")
        for (fileName, folder) in [("Renamed.sgmodule", "Tools"), ("Personal.sgmodule", "Different")] {
            var draft = ModuleDraft(module: module)
            draft.sourceURL = "https://example.com/remote.sgmodule"
            draft.outputFileName = fileName
            draft.outputFolder = folder
            let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: root.path))
            XCTAssertNil(plan.adoptedLocalPublishedPath)
        }
        XCTAssertEqual(try Data(contentsOf: source), Data("personal source".utf8))
    }

    func testSourceChangeDoesNotAdoptSameNamedFileInNewRoot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let oldRoot = root.appending(path: "OldRoot")
        let newRoot = root.appending(path: "NewRoot")
        let source = oldRoot.appending(path: "Tools/Personal.sgmodule")
        let unrelated = newRoot.appending(path: "Tools/Personal.sgmodule")
        for url in [source, unrelated] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(url == source ? "old source".utf8 : "unrelated new root file".utf8).write(to: url)
        }
        let module = RelayModule(name: "Personal", sourceURL: source.absoluteString, sourceFormat: .surge,
            outputFileName: "Personal.sgmodule", outputFolder: "Tools", storageLocation: .local,
            localStorageRelativePath: "Tools/Personal.sgmodule")
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/remote.sgmodule"
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: newRoot.path))
        XCTAssertNil(plan.adoptedLocalPublishedPath)
        XCTAssertEqual(try Data(contentsOf: unrelated), Data("unrelated new root file".utf8))
    }

    func testSourceChangeCanAdoptOriginalFileThroughRootAlias() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let output = root.appending(path: "Modules")
        let alias = root.appending(path: "Alias")
        let source = output.appending(path: "Tools/Personal.sgmodule")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("personal".utf8).write(to: source)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: output)
        let module = RelayModule(name: "Personal", sourceURL: source.absoluteString, sourceFormat: .surge,
            outputFileName: "Personal.sgmodule", outputFolder: "Tools", storageLocation: .local,
            localStorageRelativePath: "Tools/Personal.sgmodule")
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/remote.sgmodule"
        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(id: module.id, from: draft, modules: [module], localModuleDirectory: alias.path))
        XCTAssertEqual(plan.adoptedLocalPublishedPath, "Tools/Personal.sgmodule")
    }

    func testModuleDraftPlannerClearsSourceStateWhenSourceChanges() throws {
        let module = RelayModule(
            name: "Wrapped",
            sourceURL: "https://example.com/old.conf",
            sourceFormat: .quantumultX,
            outputFileName: "Wrapped",
            iconURL: "https://example.com/detected.png",
            customIconURL: "https://example.com/custom.png",
            scriptHubSubscription: ScriptHubSubscriptionInfo(
                subscriptionURL: "http://script.hub/file/_start_/https://example.com/old.conf/_end_/Wrapped.sgmodule",
                originalURL: "https://example.com/old.conf",
                outputName: "Wrapped.sgmodule",
                sourceType: "qx-rewrite",
                target: "surge-module",
                category: nil,
                options: ScriptHubOptions()
            ),
            lastUpdatedAt: Date(timeIntervalSince1970: 1_000),
            contentHash: "converted-hash",
            sourceETag: "etag",
            sourceLastModified: "date",
            sourceContentHash: "source-hash",
            sourceCheckedAt: Date(timeIntervalSince1970: 1_100),
            conversionEngineRevision: "revision",
            state: .current,
            lastError: "old error"
        )
        var draft = ModuleDraft(module: module)
        draft.sourceURL = "https://example.com/new.conf"
        draft.iconURL = ""

        let plan = try XCTUnwrap(ModuleDraftPlanner.updatePlan(
            id: module.id,
            from: draft,
            modules: [module],
            localModuleDirectory: ""
        ))

        XCTAssertTrue(plan.hasChanges)
        XCTAssertTrue(plan.sourceChanged)
        XCTAssertTrue(plan.customIconChanged)
        XCTAssertEqual(plan.module.sourceURL, "https://example.com/new.conf")
        XCTAssertNil(plan.module.iconURL)
        XCTAssertNil(plan.module.customIconURL)
        XCTAssertEqual(plan.module.state, .never)
        XCTAssertNil(plan.module.lastError)
        XCTAssertNil(plan.module.sourceETag)
        XCTAssertNil(plan.module.sourceLastModified)
        XCTAssertNil(plan.module.sourceContentHash)
        XCTAssertNil(plan.module.sourceCheckedAt)
        XCTAssertNil(plan.module.conversionEngineRevision)
        XCTAssertNil(plan.module.scriptHubSubscription)
        XCTAssertEqual(plan.module.lastUpdatedAt, module.lastUpdatedAt)
        XCTAssertEqual(plan.module.contentHash, module.contentHash)
    }
}

final class PreviewDraftPersistenceTests: XCTestCase {
    func testLatestRevisionWinsAndSavedDraftRemovalCannotBeUndone() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "drafts.json")
        let id = UUID()
        let writer = PreviewDraftWriter()
        try await writer.save([id: ModulePreviewDraft(text: "draft", savedText: "base")], to: url, revision: 2)
        try await writer.save([:], to: url, revision: 3)
        try await writer.save([id: ModulePreviewDraft(text: "stale", savedText: "base")], to: url, revision: 1)
        let restored = try JSONDecoder().decode([UUID: ModulePreviewDraft].self, from: Data(contentsOf: url))
        XCTAssertTrue(restored.isEmpty)
    }

    func testLargeUnicodeDraftRoundTripsAndFailedWriteCanRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocked = root.appending(path: "blocked")
        try Data("file".utf8).write(to: blocked)
        let writer = PreviewDraftWriter()
        let id = UUID()
        let draft = ModulePreviewDraft(text: String(repeating: "规则😀\n", count: 500_000), savedText: "baseline")
        do {
            try await writer.save([id: draft], to: blocked.appending(path: "drafts.json"), revision: 1)
            XCTFail("Writing through a file must fail")
        } catch { }
        let url = root.appending(path: "drafts.json")
        try await writer.save([id: draft], to: url, revision: 1)
        let restored = try JSONDecoder().decode([UUID: ModulePreviewDraft].self, from: Data(contentsOf: url))
        XCTAssertEqual(restored[id], draft)
    }
}
