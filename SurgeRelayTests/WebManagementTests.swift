import XCTest
@testable import SurgeRelay

final class WebManagementTests: XCTestCase {
    @MainActor
    func testPreviewIfMatchOnlyAcceptsExactStrongContentVersion() throws {
        let content = "#!name=测试\n[Rule]\nDOMAIN,example.com,DIRECT"
        let etag = WebManagementAPI.previewETag(for: content)
        XCTAssertEqual(try WebManagementAPI.previewContentHash(fromIfMatch: etag), Data(content.utf8).sha256String)
        XCTAssertNil(try WebManagementAPI.previewContentHash(fromIfMatch: nil))
        for invalid in ["W/" + etag, "*", "\"not-a-sha256\"", etag + ", " + etag, String(etag.dropFirst().dropLast())] {
            XCTAssertThrowsError(try WebManagementAPI.previewContentHash(fromIfMatch: invalid)) { error in
                guard let apiError = error as? WebAPIError else {
                    return XCTFail("Expected WebAPIError.invalidIfMatch, got \(error)")
                }
                XCTAssertEqual(apiError.code, "INVALID_IF_MATCH")
                XCTAssertEqual(apiError.field, "If-Match")
                XCTAssertNotNil(apiError.hint)
            }
        }
        XCTAssertNotEqual(WebManagementAPI.previewETag(for: content), WebManagementAPI.previewETag(for: content + "\n"))
    }

    func testFailFastDecodeBodyExposesStructuredFieldErrors() throws {
        struct SampleBody: Decodable {
            let name: String
            let count: Int
        }
        let emptyReq = WebHTTPRequest(method: "POST", path: "/api/modules", query: [:], headers: [:], body: Data(), isLoopback: true)
        XCTAssertThrowsError(try emptyReq.decodeBody(SampleBody.self)) { error in
            XCTAssertEqual((error as? WebAPIError)?.code, "EMPTY_BODY")
        }

        let missingFieldReq = WebHTTPRequest(method: "POST", path: "/api/modules", query: [:], headers: [:], body: Data("{\"name\":\"demo\"}".utf8), isLoopback: true)
        XCTAssertThrowsError(try missingFieldReq.decodeBody(SampleBody.self)) { error in
            let apiError = error as? WebAPIError
            XCTAssertEqual(apiError?.code, "MISSING_FIELD")
            XCTAssertEqual(apiError?.field, "count")
            XCTAssertNotNil(apiError?.hint)
        }

        let typeMismatchReq = WebHTTPRequest(method: "POST", path: "/api/modules", query: [:], headers: [:], body: Data("{\"name\":\"demo\",\"count\":\"wrong\"}".utf8), isLoopback: true)
        XCTAssertThrowsError(try typeMismatchReq.decodeBody(SampleBody.self)) { error in
            let apiError = error as? WebAPIError
            XCTAssertEqual(apiError?.code, "TYPE_MISMATCH")
            XCTAssertEqual(apiError?.field, "count")
        }
    }

    func testWebIconContentTypeDetectionOnlyAcceptsRecognizedImages() {
        XCTAssertEqual(WebManagementAssets.imageContentType(Data([0x89, 0x50, 0x4E, 0x47, 0x0D])), "image/png")
        XCTAssertEqual(WebManagementAssets.imageContentType(Data([0xFF, 0xD8, 0xFF, 0xE0])), "image/jpeg")
        XCTAssertEqual(WebManagementAssets.imageContentType(Data("GIF89a".utf8)), "image/gif")
        XCTAssertEqual(
            WebManagementAssets.imageContentType(Data([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
            "image/webp"
        )
        XCTAssertEqual(WebManagementAssets.imageContentType(Data("<?xml version=\"1.0\"?><svg></svg>".utf8)), "image/svg+xml")
        XCTAssertNil(WebManagementAssets.imageContentType(Data([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45])))
        XCTAssertNil(WebManagementAssets.imageContentType(Data("not an image".utf8)))
    }

    func testWebContentSecurityPolicyMatchesCustomIconValidation() {
        let policy = WebManagementAssets.webContentSecurityPolicy

        XCTAssertTrue(policy.contains("img-src"))
        XCTAssertTrue(policy.contains("http:"))
        XCTAssertTrue(policy.contains("https:"))
        XCTAssertTrue(policy.contains("data:"))
    }

    func testWebServerRuntimeStateHasUserFacingAndDiagnosticValues() {
        XCTAssertEqual(WebServerRuntimeState.running.title, "运行中")
        XCTAssertEqual(WebServerRuntimeState.running.diagnosticValue, "running")
        XCTAssertEqual(WebServerRuntimeState.running.systemImage, "checkmark.circle.fill")

        let failed = WebServerRuntimeState.failed("端口已被占用")
        XCTAssertEqual(failed.title, "启动失败")
        XCTAssertEqual(failed.diagnosticValue, "failed: 端口已被占用")
        XCTAssertEqual(failed.failureMessage, "端口已被占用")
    }

    func testWebManagementDisplayURLOmitsAccessToken() throws {
        let accessURL = try XCTUnwrap(WebManagementURLFactory.url(
            host: "relay.local",
            port: 8787,
            accessToken: "secret-token",
            includingToken: true
        ))
        let displayURL = try XCTUnwrap(WebManagementURLFactory.url(
            host: "relay.local",
            port: 8787,
            accessToken: "secret-token",
            includingToken: false
        ))

        XCTAssertEqual(accessURL.absoluteString, "http://relay.local:8787/?token=secret-token")
        XCTAssertEqual(displayURL.absoluteString, "http://relay.local:8787/")
        XCTAssertFalse(displayURL.absoluteString.contains("secret-token"))
    }

    @MainActor
    func testWebSourceNamePayloadUsesSharedLookup() async throws {
        let payload = try await WebManagementAPI.sourceNamePayload(
            for: "https://8.8.8.8/remote.conf"
        ) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://8.8.8.8/remote.conf")
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Surge Relay")
            return Data("#!name=Remote From Web\n[Script]\n".utf8)
        }

        XCTAssertEqual(payload.name, "Remote From Web")
    }

    @MainActor
    func testWebSourceNamePayloadRejectsPrivateURLBeforeFetching() async throws {
        do {
            _ = try await WebManagementAPI.sourceNamePayload(
                for: "http://127.0.0.1/private.sgmodule"
            ) { _ in
                XCTFail("Private URL should be rejected before fetching.")
                return Data()
            }
            XCTFail("Expected private URL to be rejected")
        } catch let error as BoundedRemoteFetchError {
            guard case .blockedPrivateAddress = error else {
                return XCTFail("Expected private-address error, got \(error)")
            }
        }
    }

    func testAppSettingsDecodesWebManagementDefaults() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(settings.webServerEnabled)
        XCTAssertEqual(settings.webServerPort, 8787)
        XCTAssertFalse(settings.webServerAllowRemoteAccess)
    }
}
