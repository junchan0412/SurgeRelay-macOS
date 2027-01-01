import Foundation
import XCTest
@testable import SurgeRelay

final class SourceHealthTests: XCTestCase {
    func testHealthCheckUsesHeadAndRecordsStatusWithoutMutatingModule() async throws {
        let module = RelayModule(name: "Healthy", sourceURL: "https://example.com/healthy.sgmodule?private=value",
            sourceFormat: .surge, outputFileName: "Healthy.sgmodule", state: .failed, lastError: "old error")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubMockURLProtocol.self]
        GitHubMockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "HEAD")
            return (200, Data())
        }
        defer { GitHubMockURLProtocol.handler = nil }
        let snapshot = try await SourceHealthService(configuration: configuration).check(module, hasCache: true)
        XCTAssertTrue(snapshot.isReachable)
        XCTAssertEqual(snapshot.statusCode, 200)
        XCTAssertTrue(snapshot.hasCache)
        XCTAssertFalse(snapshot.sourceURL.contains("private"))
        XCTAssertEqual(module.state, .failed)
        XCTAssertEqual(module.lastError, "old error")
    }

    func testUnsupportedHeadFallsBackToBoundedRangeRequest() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubMockURLProtocol.self]
        GitHubMockURLProtocol.handler = { request in
            if request.httpMethod == "HEAD" { return (405, Data()) }
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Range"), "bytes=0-0")
            return (206, Data("#".utf8))
        }
        defer { GitHubMockURLProtocol.handler = nil }
        let module = RelayModule(name: "Range", sourceURL: "https://example.com/range", outputFileName: "Range")
        let snapshot = try await SourceHealthService(configuration: configuration).check(module, hasCache: false)
        XCTAssertTrue(snapshot.isReachable)
        XCTAssertEqual(snapshot.statusCode, 206)
        XCTAssertFalse(snapshot.hasCache)
    }

    func testHealthCheckDistinguishes404410AndStatusChanges() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubMockURLProtocol.self]
        let service = SourceHealthService(configuration: configuration)
        let module = RelayModule(name: "Missing", sourceURL: "https://example.com/missing", outputFileName: "Missing")
        GitHubMockURLProtocol.handler = { _ in (404, Data()) }
        defer { GitHubMockURLProtocol.handler = nil }
        let first = try await service.check(module, hasCache: true)
        XCTAssertFalse(first.isReachable)
        XCTAssertTrue(first.message.contains("未找到"))
        GitHubMockURLProtocol.handler = { _ in (410, Data()) }
        let second = try await service.check(module, hasCache: true, previous: first)
        XCTAssertEqual(second.previousStatusCode, 404)
        XCTAssertEqual(second.statusCode, 410)
        XCTAssertTrue(second.message.contains("已移除"))
    }

    func testLocalHealthCheckNeverChangesSourceBytes() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appending(path: "Local.sgmodule")
        let content = Data("#!name=Local\n[Rule]\nFINAL,DIRECT".utf8)
        try content.write(to: source)
        let module = RelayModule(name: "Local", sourceURL: source.absoluteString, outputFileName: "Local")
        let snapshot = try await SourceHealthService().check(module, hasCache: false)
        XCTAssertTrue(snapshot.isReachable)
        XCTAssertNil(snapshot.statusCode)
        XCTAssertEqual(try Data(contentsOf: source), content)
    }

    func testHealthCheckHonorsPreviousRetryAfterWithoutNetworkRequest() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubMockURLProtocol.self]
        GitHubMockURLProtocol.handler = { _ in XCTFail("Retry-After must suppress the request"); return (500, Data()) }
        defer { GitHubMockURLProtocol.handler = nil }
        let module = RelayModule(name: "Limited", sourceURL: "https://example.com/limited", outputFileName: "Limited")
        let now = Date()
        let previous = SourceHealthSnapshot(moduleID: module.id, moduleName: module.name,
            sourceURL: module.sourceURL, checkedAt: now, statusCode: 429, isReachable: false,
            hasCache: false, message: "Limited", retryAt: now.addingTimeInterval(600))
        let snapshot = try await SourceHealthService(configuration: configuration).check(module,
            hasCache: true, previous: previous, now: now)
        XCTAssertEqual(snapshot.statusCode, 429)
        XCTAssertTrue(snapshot.message.contains("未发送新请求"))
    }

    @MainActor
    func testKeepingCachePausesOnlySelectedModuleAndNeverPublishes() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = WorkspaceContext(id: UUID(), name: "Keep cache", configurationDirectory: directory.appending(path: "Config"),
            cacheDirectory: directory.appending(path: "Cache"), allowsLegacyFallback: false)
        let model = AppModel(context: context, persistsOnInit: false)
        defer { model.persistenceFeedbackTask?.cancel(); model.schedulerTask?.cancel() }
        let first = RelayModule(name: "First", sourceURL: "https://example.com/first.sgmodule",
            sourceFormat: .surge, outputFileName: "First.sgmodule", contentHash: "cached", state: .failed,
            lastError: "原始链接返回 404")
        let second = RelayModule(name: "Second", sourceURL: "https://example.com/second.sgmodule", outputFileName: "Second")
        model.modules = [first, second]
        let content = "#!name=First\n[Rule]\nFINAL,DIRECT"
        try await model.fileStore.writeComponent(content, id: first.id)
        try await model.keepCachedModuleAndPauseAutomaticUpdates(moduleID: first.id)
        XCTAssertEqual(model.modules[0].refreshIntervalMinutes, 0)
        XCTAssertEqual(model.modules[1], second)
        let retained = try await model.fileStore.readComponent(id: first.id)
        XCTAssertEqual(retained, content)
        XCTAssertNil(model.pendingPublishPreview)
        XCTAssertNil(model.automaticPublishScheduledAt)
    }
}
