import Foundation
import XCTest
@testable import SurgeRelay

final class CredentialTokenCoordinatorTests: XCTestCase {
    private enum CredentialTestError: Error {
        case unavailable
    }

    func testCredentialTokenCoordinatorUsesStoredGitHubTokenAndClearsLegacy() {
        var savedTokens: [String] = []

        let result = CredentialTokenCoordinator.loadGitHubToken(
            migratingLegacyToken: " ghp_legacy ",
            loadStoredToken: { "ghp_stored" },
            saveStoredToken: { savedTokens.append($0) }
        )

        XCTAssertEqual(result.token, "ghp_stored")
        XCTAssertEqual(result.storageStatus, .encrypted)
        XCTAssertTrue(result.shouldClearLegacyToken)
        XCTAssertEqual(result.statusMessage, "GitHub Token 已改由本地加密存储管理")
        XCTAssertTrue(savedTokens.isEmpty)
    }

    func testCredentialTokenCoordinatorMigratesLegacyGitHubToken() {
        var savedToken: String?

        let result = CredentialTokenCoordinator.loadGitHubToken(
            migratingLegacyToken: " ghp_legacy\n",
            loadStoredToken: { "" },
            saveStoredToken: { savedToken = $0 }
        )

        XCTAssertEqual(result.token, "ghp_legacy")
        XCTAssertEqual(result.storageStatus, .encrypted)
        XCTAssertTrue(result.shouldClearLegacyToken)
        XCTAssertEqual(result.statusMessage, "GitHub Token 已从同步配置迁移到本地加密存储")
        XCTAssertEqual(savedToken, "ghp_legacy")
    }

    func testCredentialTokenCoordinatorReportsEmptyGitHubTokenConfiguration() {
        let result = CredentialTokenCoordinator.loadGitHubToken(
            migratingLegacyToken: " \n",
            loadStoredToken: { "" },
            saveStoredToken: { _ in XCTFail("Empty legacy token should not be saved") }
        )

        XCTAssertEqual(result.token, "")
        XCTAssertEqual(result.storageStatus, .notConfigured)
        XCTAssertTrue(result.shouldClearLegacyToken)
        XCTAssertNil(result.statusMessage)
    }

    func testCredentialTokenCoordinatorFallsBackToLegacyGitHubTokenWhenLocalStorageFails() {
        let result = CredentialTokenCoordinator.loadGitHubToken(
            migratingLegacyToken: " ghp_legacy ",
            loadStoredToken: { throw CredentialTestError.unavailable },
            saveStoredToken: { _ in XCTFail("Save should not run when loading throws") }
        )

        XCTAssertEqual(result.token, "ghp_legacy")
        XCTAssertEqual(result.storageStatus, .legacyConfigurationFallback)
        XCTAssertFalse(result.shouldClearLegacyToken)
        XCTAssertEqual(result.statusMessage, "无法访问本地加密存储，暂时沿用旧同步配置中的 GitHub Token")
    }

    func testCredentialTokenCoordinatorMarksGitHubTokenUnavailableWithoutLegacyFallback() {
        let result = CredentialTokenCoordinator.loadGitHubToken(
            migratingLegacyToken: "",
            loadStoredToken: { throw CredentialTestError.unavailable },
            saveStoredToken: { _ in XCTFail("Save should not run without a legacy token") }
        )

        XCTAssertEqual(result.token, "")
        XCTAssertEqual(result.storageStatus, .unavailable)
        XCTAssertFalse(result.shouldClearLegacyToken)
        XCTAssertNil(result.statusMessage)
    }

}
