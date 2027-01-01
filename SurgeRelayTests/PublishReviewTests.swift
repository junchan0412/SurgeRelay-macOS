import Foundation
import XCTest
@testable import SurgeRelay

@MainActor
final class PublishReviewTests: XCTestCase {
    func testLocalPreviewWritesOnlyAfterConfirmationAndRejectsReplay() async throws {
        let (model, module, root) = try await model()
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: module.publishedRelativePath).path))
        XCTAssertEqual(payload.previews.first?.changedFiles, [module.publishedRelativePath])
        let result = try await model.confirmPublishReview(token: payload.token)
        XCTAssertTrue(result.ok)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: module.publishedRelativePath).path))
        do {
            _ = try await model.confirmPublishReview(token: payload.token)
            XCTFail("Reviewed publish tickets must be consumed once")
        } catch { XCTAssertEqual(error as? PreviewContentSaveError, .changed) }
    }

    func testChangedCacheRejectsReviewedPublishWithoutWriting() async throws {
        let (model, module, root) = try await model()
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        try await model.fileStore.writeComponent("#!name=Changed\n[Rule]\nFINAL,REJECT", id: module.id)
        do {
            _ = try await model.confirmPublishReview(token: payload.token)
            XCTFail("Changed cache must require a new preview")
        } catch { XCTAssertEqual(error as? PreviewContentSaveError, .changed) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: module.publishedRelativePath).path))
    }

    func testFileCreatedAfterPreviewCannotBeOverwritten() async throws {
        let (model, module, root) = try await model()
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        let existing = Data("#!name=Manual\n[Rule]\nFINAL,DIRECT".utf8)
        try existing.write(to: root.appending(path: module.publishedRelativePath))
        do {
            _ = try await model.confirmPublishReview(token: payload.token)
            XCTFail("New local file must invalidate preview")
        } catch { XCTAssertEqual(error as? PreviewContentSaveError, .changed) }
        XCTAssertEqual(try Data(contentsOf: root.appending(path: module.publishedRelativePath)), existing)
    }

    func testSettingsChangeAndBusyStateRejectReviewConfirmation() async throws {
        let (model, module, root) = try await model()
        defer { try? FileManager.default.removeItem(at: root) }
        let busyTicket = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        model.beginWork(.savingPreview)
        do {
            _ = try await model.confirmPublishReview(token: busyTicket.token)
            XCTFail("Busy work must be rejected")
        } catch { XCTAssertEqual(error as? PreviewContentSaveError, .busy) }
        model.endWork(.savingPreview)
        let changedTicket = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        model.settings.publishToLocal = false
        do {
            _ = try await model.confirmPublishReview(token: changedTicket.token)
            XCTFail("Changed destination must be rejected")
        } catch { XCTAssertEqual(error as? PreviewContentSaveError, .changed) }
    }

    func testExpiredReviewTicketIsRejected() throws {
        let tickets = PublishReviewTickets()
        let ticket = PublishReviewTicket(createdAt: .distantPast, scope: "selected", moduleIDs: [], generation: 0,
            settings: AppSettings(), files: [:], previews: [], pathPlan: nil, gitHubHead: nil, localHashes: [:])
        try tickets.store(ticket)
        XCTAssertThrowsError(try tickets.consume(ticket.token))
    }

    func testNativeReviewSurvivesSettingsChangesAndKeepsFilesUntilUserReselection() async throws {
        let (model, module, root) = try await model()
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = try await model.preparePublishReview(PublishReviewScope(moduleIDs: [module.id]))
        let reviewed = try model.publishReviewTickets.consume(payload.token)
        model.settings.publishToLocal = false
        let succeeded = await model.runSelectedPublish(
            SelectedPublishAttempt(moduleIDs: [module.id], results: [
                PublishTargetResult(destination: .local, target: root.path)
            ]), destinations: [.local], reviewed: reviewed)
        XCTAssertFalse(succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: module.publishedRelativePath).path))
    }

    private func model() async throws -> (AppModel, RelayModule, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "PublishReview-\(UUID())")
        let config = root.appending(path: "Configuration")
        let cache = root.appending(path: "Cache")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let output = root.appending(path: "Modules")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let context = WorkspaceContext(id: UUID(), name: "Publish review",
            configurationDirectory: config, cacheDirectory: cache, allowsLegacyFallback: false)
        let model = AppModel(context: context, persistsOnInit: false)
        model.settings.publishToLocal = true
        model.settings.setLocalStorage(ClientLocalStorage(isEnabled: true, directory: output.path), for: .surge)
        let module = RelayModule(name: "Reviewed", sourceURL: "https://example.invalid/reviewed.sgmodule",
            sourceFormat: .surge, outputFormat: .surge, outputFileName: "Reviewed.sgmodule",
            storageLocation: .local, localStorageRelativePath: "Reviewed.sgmodule")
        model.modules = [module]
        try await model.fileStore.writeComponent("#!name=Reviewed\n[Rule]\nDOMAIN,reviewed.example,DIRECT", id: module.id)
        return (model, module, output)
    }
}
