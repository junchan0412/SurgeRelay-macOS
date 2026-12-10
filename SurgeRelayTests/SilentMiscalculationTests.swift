import XCTest
@testable import SurgeRelay

/// 锁死五个会静默产生错误输出的角落。每个用例对应一种真实可发生的
/// 输入路径（受支持用法，非理论构造），任何一条失败都意味着发布内容
/// 或更新时机被悄悄算错。
final class SilentMiscalculationTests: XCTestCase {

    // MARK: 1. 参数值含转义引号时，发布输出必须可无损往返
    // 触发路径：带 `#!arguments` 的模块（如 iRingo 系列），用户在详情页
    // 设置含双引号的参数值后发布。materialize 写入 `\"`，读取端 split
    // 必须把转义引号当内容而非结束引号。

    func testArgumentValueWithEscapedQuotesAndCommasRoundTripsThroughPublish() throws {
        let original = "#!name=Demo\n#!arguments=Token:\"abc,def\",Flag:false\n[Rule]\nFINAL,DIRECT\n"
        let overrides = ["Token": "value with \"quotes\" and, comma"]
        let published = ModuleArgumentProcessor.configurableContent(original, overrides: overrides)
        // 发布出去的内容必须仍带参数声明（#SUBSCRIBED 同理保留），且值可被读回。
        XCTAssertTrue(published.contains("#!arguments"), "发布输出丢失了参数声明")
        XCTAssertTrue(published.contains("Flag:false"), "未覆盖的参数必须原样保留")
        let reparsed = ModuleArgumentProcessor.info(in: published)
        let token = try XCTUnwrap(reparsed.definitions.first { $0.key == "Token" })
        XCTAssertEqual(token.defaultValue, "value with \"quotes\" and, comma")
    }

    // MARK: 2. materialize 替换正文占位符时不得吞掉 #SUBSCRIBED 标记
    // 触发路径：订阅模块更新后缓存重写。若 #SUBSCRIBED 行被参数清理
    // 误删，模块会从"订阅"退化为"远程"，丢失 originalURL 更新能力。

    func testMaterializeKeepsSubscribedMarkerAndStripsArgumentDeclarations() throws {
        let content = "#!name=Demo\n#SUBSCRIBED http://script.hub/file/_start_/https://upstream/x.conf/_end_/Demo.sgmodule\n#!arguments=City:\"beijing\"\n[General]\nurl = %City%/list\n"
        let materialized = ModuleArgumentProcessor.materialize(content, overrides: ["City": "shanghai"])
        XCTAssertTrue(materialized.contains("#SUBSCRIBED http://script.hub/file/_start_/https://upstream/x.conf/_end_/Demo.sgmodule"),
            "materialize 丢掉了 #SUBSCRIBED，模块会静默退化为远程来源")
        XCTAssertFalse(materialized.contains("#!arguments"), "替换完成后应移除参数声明")
        XCTAssertTrue(materialized.contains("url = shanghai/list"))
        XCTAssertFalse(materialized.contains("%City%"), "占位符必须全部替换")
    }

    // MARK: 3. 共享上游的 Retry-After 限流必须只对匹配的来源生效
    // 触发路径：同一脚本站点的两个不同脚本路径，A 路径被限流。
    // serverDeadline 若按 host 匹配会把 B 模块一起拖住数小时。

    func testServerCooldownAppliesOnlyToTheExactRateLimitedSource() throws {
        var limited = RelayModule(name: "A", sourceURL: "https://hub.example/scripts/a.js", outputFormat: .surge, outputFileName: "A")
        var sibling = RelayModule(name: "B", sourceURL: "https://hub.example/scripts/b.js", outputFormat: .surge, outputFileName: "B")
        let retryAt = Date(timeIntervalSince1970: 4_000_000_000)
        limited.serverRetryAfter = retryAt
        limited.serverRetrySourceURL = "https://hub.example/scripts/a.js"
        limited.nextRetryAt = retryAt

        let now = retryAt.addingTimeInterval(-600)
        XCTAssertTrue(ModuleRefreshPlanner.shouldRefresh(sibling, among: [limited, sibling], trigger: .launch,
            globalIntervalMinutes: 60, hasCache: true, now: now),
            "不同路径的同站模块被限流误伤")
        XCTAssertFalse(ModuleRefreshPlanner.shouldRefresh(limited, among: [limited, sibling], trigger: .launch,
            globalIntervalMinutes: 60, hasCache: true, now: now),
            "被限流模块在冷却期内仍应等待")
        XCTAssertNil(ModuleRefreshPlanner.serverDeadline(for: sibling, among: [limited, sibling]),
            "sibling 不应继承 A 的冷却截止时间")
    }

    // MARK: 4. Retry-After 数字格式按秒解析，日期格式必须固定 GMT
    // 触发路径：上游返回 `Retry-After: 120`（数字）与
    // `Retry-After: Wed, 09 Dec 2026 12:00:00 GMT`（IMF-fixdate）。
    // 数字被误按日期解析会返回 nil → 限流被静默忽略 → 连续请求被封。

    func testRetryAfterParsesDeltaSecondsAndGMTDateButRejectsGarbage() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(SourceRetryAfterError.deadline("120", now: now), now.addingTimeInterval(120))
        // Wed, 09 Dec 2026 12:00:00 GMT = epoch 1796817600
        XCTAssertEqual(SourceRetryAfterError.deadline("Wed, 09 Dec 2026 12:00:00 GMT", now: now)?.timeIntervalSince1970 ?? 0,
                       1_796_817_600, accuracy: 0.001)
        XCTAssertNil(SourceRetryAfterError.deadline("soon", now: now), "非 HTTP 日期文本必须返回 nil，而不是静默放行")
        XCTAssertNil(SourceRetryAfterError.deadline("", now: now))
    }

    // MARK: 5. 发布标记校验必须同时核对相对路径，防止串号覆盖
    // 触发路径：模块 A 的受管文件被移动/复制到模块 B 的路径。
    // isManaged 只看标记不看路径时会放行，随后 B 的输出覆盖 A 的
    // 残留文件，或清理阶段误删他人文件。

    func testManagedMarkerRejectsPathMismatch() throws {
        let data = ManagedPublishedFile.dataWrapping(Data("content".utf8), relativePath: "Modules/A.sgmodule")
        XCTAssertTrue(ManagedPublishedFile.isManaged(data, relativePath: "Modules/A.sgmodule"))
        XCTAssertFalse(ManagedPublishedFile.isManaged(data, relativePath: "Modules/B.sgmodule"),
            "路径不一致的标记必须拒绝，否则清理阶段会覆盖/误删其他模块的文件")
    }
}
