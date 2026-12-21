import XCTest
@testable import SurgeRelay

final class ModuleRefreshPlannerTests: XCTestCase {
    func testPerModuleIntervalsAndManualRefreshHaveSeparateDueRules() {
        let now = Date(timeIntervalSince1970: 20_000)
        let fast = RelayModule(name: "Fast", sourceURL: "https://example.com/fast", outputFileName: "Fast",
                               lastUpdatedAt: now.addingTimeInterval(-600), refreshIntervalMinutes: 5,
                               lastRefreshAttemptAt: now.addingTimeInterval(-600))
        var slow = fast
        slow.id = UUID()
        slow.refreshIntervalMinutes = nil
        let modules = [fast, slow]
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(fast, among: modules, trigger: .scheduled, globalIntervalMinutes: 60, now: now))
        XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(slow, among: modules, trigger: .scheduled, globalIntervalMinutes: 60, now: now))
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(slow, among: modules, trigger: .manual, globalIntervalMinutes: 60, now: now))
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(fast, among: modules, trigger: .scheduled, globalIntervalMinutes: 0, now: now))
        slow.refreshIntervalMinutes = 0
        XCTAssertNil(ModuleRefreshPlanner.nextDueDate(for: slow, among: modules, globalIntervalMinutes: 60, now: now))
    }

    func testFailureBackoffIsBoundedAndManualRefreshStillRespectsServerDeadline() throws {
        let now = Date(timeIntervalSince1970: 20_000)
        var module = RelayModule(name: "Retry", sourceURL: "https://example.com/source", outputFileName: "Retry")
        ModuleRefreshPlanner.recordFailure(&module, now: now)
        XCTAssertEqual(module.consecutiveFailureCount, 1)
        XCTAssertEqual(module.nextRetryAt, now.addingTimeInterval(60))
        XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(module, among: [module], trigger: .scheduled, globalIntervalMinutes: 60, now: now))
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(module, among: [module], trigger: .manual, globalIntervalMinutes: 60, now: now))
        for _ in 0..<12 { ModuleRefreshPlanner.recordFailure(&module, now: now) }
        XCTAssertEqual(module.nextRetryAt, now.addingTimeInterval(3_600))
        let response = SourceRetryAfterError(statusCode: 429, sourceURL: module.updateSourceURL, responseURL: nil, retryAt: now.addingTimeInterval(7_200))
        ModuleRefreshPlanner.recordFailure(&module, error: response, now: now)
        XCTAssertEqual(module.nextRetryAt, response.retryAt)
        XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(module, among: [module], trigger: .manual, globalIntervalMinutes: 60, now: now))
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(module, among: [module], trigger: .manual, globalIntervalMinutes: 60, now: response.retryAt))
        let encoded = try JSONEncoder().encode(module)
        let restored = try JSONDecoder().decode(RelayModule.self, from: encoded)
        XCTAssertEqual(restored.nextRetryAt, response.retryAt)
        XCTAssertEqual(restored.consecutiveFailureCount, module.consecutiveFailureCount)
        ModuleRefreshPlanner.clearFailureState(&module)
        XCTAssertEqual(module.consecutiveFailureCount, 0)
        XCTAssertNil(module.serverRetryAfter)
        XCTAssertNil(module.nextRetryAt)
    }

    func testServerCooldownMatchesOnlyActualSourceAndNotOtherURLsOnHost() {
        let deadline = Date(timeIntervalSince1970: 50_000)
        let limited = RelayModule(name: "Limited", sourceURL: "https://example.com/a", outputFileName: "A",
                                  serverRetryAfter: deadline, serverRetrySourceURL: "https://example.com/a")
        let same = RelayModule(name: "Same", sourceURL: "https://EXAMPLE.com:443/a#fragment", outputFileName: "Same")
        let unrelated = RelayModule(name: "Unrelated", sourceURL: "https://example.com/b", outputFileName: "B")
        XCTAssertEqual(ModuleRefreshPlanner.serverDeadline(for: same, among: [limited, same, unrelated]), deadline)
        XCTAssertNil(ModuleRefreshPlanner.serverDeadline(for: unrelated, among: [limited, same, unrelated]))
    }


    func testLaunchUpdateRequiresMissingCacheOrDueRefresh() async {
        let now = Date(timeIntervalSince1970: 10_000)
        let recent = RelayModule(
            name: "Recent",
            sourceURL: "https://example.com/recent.sgmodule",
            outputFileName: "Recent",
            lastUpdatedAt: now.addingTimeInterval(-30)
        )
        let old = RelayModule(
            name: "Old",
            sourceURL: "https://example.com/old.sgmodule",
            outputFileName: "Old",
            lastUpdatedAt: now.addingTimeInterval(-4_000)
        )
        let neverUpdated = RelayModule(
            name: "Never",
            sourceURL: "https://example.com/never.sgmodule",
            outputFileName: "Never",
            lastUpdatedAt: nil
        )
        let ignoredWithoutCache = RelayModule(
            name: "Ignored",
            sourceURL: "file:///Users/example/Surge/Ignored.sgmodule",
            outputFileName: "Ignored.sgmodule",
            lastUpdatedAt: nil
        )

        let newLocalShouldUpdate = await ModuleRefreshPlanner.shouldUpdateOnLaunch(
            modules: [ignoredWithoutCache], refreshIntervalMinutes: 60, now: now, componentExists: { _ in true })
        XCTAssertTrue(newLocalShouldUpdate)
        let recentCachedShouldUpdate = await ModuleRefreshPlanner.shouldUpdateOnLaunch(
            modules: [recent],
            refreshIntervalMinutes: 60,
            now: now,
            componentExists: { _ in true }
        )
        let missingCacheShouldUpdate = await ModuleRefreshPlanner.shouldUpdateOnLaunch(
            modules: [recent],
            refreshIntervalMinutes: 60,
            now: now,
            componentExists: { _ in false }
        )
        let neverUpdatedShouldUpdate = await ModuleRefreshPlanner.shouldUpdateOnLaunch(
            modules: [neverUpdated],
            refreshIntervalMinutes: 60,
            now: now,
            componentExists: { _ in true }
        )
        let oldModuleShouldUpdate = await ModuleRefreshPlanner.shouldUpdateOnLaunch(
            modules: [recent, old],
            refreshIntervalMinutes: 60,
            now: now,
            componentExists: { _ in true }
        )

        XCTAssertFalse(recentCachedShouldUpdate)
        XCTAssertTrue(missingCacheShouldUpdate)
        XCTAssertTrue(neverUpdatedShouldUpdate)
        XCTAssertTrue(oldModuleShouldUpdate)
    }

    func testLaunchDeferralPreventsImmediateScheduledRefreshForOverdueModules() {
        let launch = Date(timeIntervalSince1970: 50_000)
        let overdue = RelayModule(
            name: "Overdue",
            sourceURL: "https://example.com/overdue.sgmodule",
            outputFileName: "Overdue",
            lastUpdatedAt: launch.addingTimeInterval(-7_200),
            lastRefreshAttemptAt: launch.addingTimeInterval(-7_200)
        )
        let recent = RelayModule(
            name: "Recent",
            sourceURL: "https://example.com/recent.sgmodule",
            outputFileName: "Recent",
            lastUpdatedAt: launch.addingTimeInterval(-1_200),
            lastRefreshAttemptAt: launch.addingTimeInterval(-1_200)
        )
        let fastOverdue = RelayModule(
            name: "Fast",
            sourceURL: "https://example.com/fast.sgmodule",
            outputFileName: "Fast",
            lastUpdatedAt: launch.addingTimeInterval(-7_200),
            refreshIntervalMinutes: 15,
            lastRefreshAttemptAt: launch.addingTimeInterval(-7_200)
        )
        var failedBeforeLaunch = RelayModule(
            name: "FailedBeforeLaunch",
            sourceURL: "https://example.com/failed.sgmodule",
            outputFileName: "FailedBeforeLaunch",
            lastRefreshAttemptAt: launch.addingTimeInterval(-30)
        )
        ModuleRefreshPlanner.recordFailure(&failedBeforeLaunch, now: launch.addingTimeInterval(-30))
        let modules = [overdue, recent, fastOverdue, failedBeforeLaunch]

        // At launch, none of the pre-launch overdue or failed modules should fire via scheduled refresh.
        XCTAssertEqual(
            ModuleRefreshPlanner.nextDueDate(for: overdue, among: modules, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch),
            launch.addingTimeInterval(3_600)
        )
        XCTAssertEqual(
            ModuleRefreshPlanner.nextDueDate(for: recent, among: modules, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch),
            launch.addingTimeInterval(2_400)
        )
        XCTAssertEqual(
            ModuleRefreshPlanner.nextDueDate(for: fastOverdue, among: modules, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch),
            launch.addingTimeInterval(900)
        )
        XCTAssertEqual(
            ModuleRefreshPlanner.nextDueDate(for: failedBeforeLaunch, among: modules, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch),
            launch.addingTimeInterval(3_600)
        )
        for module in modules {
            XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(module, among: modules, trigger: .scheduled, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch))
            XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(module, among: modules, trigger: .manual, globalIntervalMinutes: 60, now: launch, launchDeferredAt: launch))
        }

        // At launch + 15m, only the 15-minute module is due; the 60-minute overdue module stays deferred.
        let at15m = launch.addingTimeInterval(900)
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(fastOverdue, among: modules, trigger: .scheduled, globalIntervalMinutes: 60, now: at15m, launchDeferredAt: launch))
        XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(overdue, among: modules, trigger: .scheduled, globalIntervalMinutes: 60, now: at15m, launchDeferredAt: launch))

        // A failure occurring after launch retries on its normal backoff without deferral.
        var failedAfterLaunch = overdue
        failedAfterLaunch.lastRefreshAttemptAt = launch.addingTimeInterval(300)
        ModuleRefreshPlanner.recordFailure(&failedAfterLaunch, now: launch.addingTimeInterval(300))
        XCTAssertEqual(
            ModuleRefreshPlanner.nextDueDate(for: failedAfterLaunch, among: [failedAfterLaunch], globalIntervalMinutes: 60, now: launch.addingTimeInterval(300), launchDeferredAt: launch),
            launch.addingTimeInterval(360)
        )
    }
}
