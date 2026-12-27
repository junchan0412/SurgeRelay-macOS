import AppKit
import XCTest
@testable import SurgeRelay

final class ModuleMetadataParserTests: XCTestCase {
    func testCachedIconDecodesAtDisplaySize() throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 512,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let small = try XCTUnwrap(ModuleIconView.thumbnail(data, pixels: 56))
        XCTAssertEqual(small.width, 56)
        XCTAssertEqual(small.height, 28)
        XCTAssertNil(ModuleIconView.thumbnail(Data(), pixels: 56))
    }

    func testLargeModulesKeepLateSubscriptionsAndArgumentOverrides() throws {
        let rules = String(repeating: "DOMAIN,example.org,DIRECT\n", count: 4000)
        let tail = rules + "###\n"
        let input = "#!name=Demo\n\n[Rule]\n" + rules + "#sUbScRiBeD old\n" + tail
        let module = RelayModule(name: "Demo", sourceURL: "https://example.org/Demo.sgmodule", outputFileName: "Demo")
        let sub = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(for: module))
        let output = ModuleMetadataParser.applyingScriptHubSubscription(sub, to: input)
        XCTAssertEqual(output, "#!name=Demo\n\n[Rule]\n" + rules + "#SUBSCRIBED " + sub.subscriptionURL + "\n" + tail)
        XCTAssertEqual(ModuleMetadataParser.scriptHubSubscription(in: output)?.originalURL, module.sourceURL)
        XCTAssertEqual(SurgeModuleSanitizer.sanitize(output), output)
        let edited = ModuleArgumentProcessor.configurableContent(rules + "#!arguments=x:A\n" + tail, overrides: ["x": "B"])
        XCTAssertEqual(edited, rules + "#!arguments=x:\"B\"\n" + tail)
        XCTAssertEqual(SurgeModuleSanitizer.sanitize(rules + "[Body Rewrite]\nhttp-response-jq ^x ''\n"), rules + "\n[Body Rewrite]\n")
    }

    func testLargeHeaderRewritePreservesBodyAndLateMarkers() throws {
        let rules = String(repeating: "DOMAIN,例子.invalid,DIRECT\n", count: 6000)
        let input = "#!name=old\r\n#!desc=原始\r\n\r\n[Rule]\r\n" + rules
        let result = ModuleMetadataParser.applyingModuleMetadata(name: "新", category: "工具", to: input)
        XCTAssertEqual(result, "#!name=新\n#!desc=原始\n#!category=工具\n\n[Rule]\n" + rules)
        let late = rules + "#!name=old\n#!arguments=mode:PROXY\n" + rules
        XCTAssertEqual(ModuleMetadataParser.applyingModuleMetadata(name: "新", category: "", to: late),
                       rules + "#!name=新\n#!arguments=mode:PROXY\n" + rules)
        XCTAssertEqual(ModuleArgumentProcessor.materialize(late + "FINAL,%mode%", overrides: [:]),
                       rules + "#!name=old\n" + rules + "FINAL,PROXY\n")
        XCTAssertEqual(ModuleMetadataParser.applyingModuleMetadata(name: "新", category: "", to: rules), "#!name=新\n" + rules)
    }

    func testLineProcessingKeepsWhitespaceAndFirstScriptInsertion() {
        let source = "\r\n#!arguments=x:A\r\n\r\n  \r\n[Rule]\r\n \r\n\r\nFINAL,%x%\r\n  \r\n"
        XCTAssertEqual(ModuleArgumentProcessor.materialize(source, overrides: [:]), "[Rule]\n \nFINAL,A\n")
        XCTAssertEqual(ModuleArgumentProcessor.materialize(source, overrides: [:], preservingWhitespace: true),
                       "\n\n  \n[Rule]\n \n\nFINAL,A\n  \n")
        let map = "[Map Local]\rx url script-response-body https://example.org/demo.js\r"
        let script = "demo_2 = type=http-response, pattern=x, requires-body=1, script-path=https://example.org/demo.js"
        let cleaned = SurgeModuleSanitizer.sanitize("[Script]\rDemo = first\r" + map + "[Script]\rlast = second\r")
        XCTAssertEqual(cleaned, "[Script]\nDemo = first\n\n" + script + "\n\n[Map Local]\n\n[Script]\nlast = second\n")
        XCTAssertEqual(SurgeModuleSanitizer.sanitize(cleaned), cleaned)
    }

    func testUnclassifiedAutomaticSourceKeepsAutomaticSubscriptionType() throws {
        var module = RelayModule(name: "Automatic", sourceURL: "https://example.org/source", outputFormat: .quantumultX, outputFileName: "Automatic")
        XCTAssertEqual(module.sourceFormatDisplayTitle, "自动识别")
        XCTAssertEqual(module.initialSource, .remote(.automatic))
        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(for: module))
        XCTAssertEqual(subscription.sourceType, "all-module")
        XCTAssertEqual(subscription.sourceFormat, .automatic)
        module.scriptHubSubscription = subscription
        XCTAssertEqual(module.initialSource, .subscribed(.automatic))
        XCTAssertNil(ModuleNamingPlanner.detectedFormat(for: .automatic, source: module.sourceURL))
    }

    func testStashQuotedAndPinnedLiteralHeadersAndLoonTagsRoundTrip() throws {
        let name = "Managed\t\"Name\""
        let category = "#工具"
        let icon = "https://example.org/icons/demo.png"
        let stash = ModuleMetadataParser.applyingModuleMetadata(name: name, category: category, iconURL: icon,
            to: "http:\n  mitm:\n    - example.org\n", outputFormat: .stash)
        XCTAssertEqual(ModuleMetadataParser.displayName(in: stash), name)
        XCTAssertEqual(ModuleMetadataParser.category(in: stash), category)
        XCTAssertEqual(ModuleMetadataParser.iconURL(in: stash)?.absoluteString, icon)
        let literal = "name: |-\n  Pinned name\n\ncategory: |-\n  #工具\n\nicon: |-\n  https://example.org/icons/demo.png\n\nhttp:\n  script:\n    - name: Nested name\n"
        XCTAssertEqual(ModuleMetadataParser.displayName(in: literal), "Pinned name")
        XCTAssertEqual(ModuleMetadataParser.category(in: literal), category)
        XCTAssertEqual(ModuleMetadataParser.iconURL(in: literal)?.absoluteString, icon)
        let loon = ModuleMetadataParser.applyingModuleMetadata(name: "Loon", category: category, iconURL: icon,
            to: "#!category=Old category\n#!tag=Old tag\n[Rewrite]\n^https://example.org - reject\n", outputFormat: .loon)
        XCTAssertEqual(ModuleMetadataParser.category(in: loon), category)
        XCTAssertEqual(ModuleMetadataParser.displayName(in: loon), "Loon")
        XCTAssertEqual(ModuleMetadataParser.iconURL(in: loon)?.absoluteString, icon)
        let body = "http:\n  script:\n    - name: Nested name\n" + String(repeating: "      #!icon=https://example.org/body.png\n", count: 10_000)
        XCTAssertNil(ModuleMetadataParser.displayName(in: body))
        XCTAssertNil(ModuleMetadataParser.iconURL(in: body))
    }

    func testClientMetadataKeepsStashBlockScalarsAndLoonTags() throws {
        let body = "http:\n  script:\n    - name: Demo\nscript-providers:\n  Demo:\n    script: |\n      [Script]\n\n\n      console.log('unchanged');\n"
        let stash = ModuleMetadataParser.applyingModuleMetadata(name: "Managed \"Name\"", category: "Ads", desc: "Line one\nLine two",
            to: "name: |-\n  Old name\n\ndesc: |-\n  Old description\n\n" + body, outputFormat: .stash)
        XCTAssertTrue(stash.contains("name: \"Managed \\\"Name\\\"\""))
        XCTAssertTrue(stash.contains("desc: \"Line one\\nLine two\""))
        XCTAssertTrue(stash.hasSuffix(body))
        XCTAssertFalse(stash.contains("#!name="))
        XCTAssertFalse(stash.contains("Old description"))
        let loon = ModuleMetadataParser.applyingModuleMetadata(name: "Managed", category: "New tag",
            to: "#!name=Old\n#!tag=Old tag\n[Rewrite]\n^https://example.org - reject\n", outputFormat: .loon)
        XCTAssertTrue(loon.contains("#!tag=New tag"))
        XCTAssertFalse(loon.contains("#!category="))
        XCTAssertFalse(loon.contains("#!tag=Old tag"))
        for format in ModuleOutputFormat.allCases {
            let module = RelayModule(name: "Output", sourceURL: "https://example.org/Demo.conf", sourceFormat: .quantumultX,
                outputFormat: format, outputFileName: "Output")
            let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(for: module))
            XCTAssertEqual(subscription.target, format.scriptHubTarget)
            XCTAssertTrue(subscription.subscriptionURL.contains("/_end_/Output.\(format.fileExtension)?"))
        }
    }

    func testReadsSubscribedMetadataWithoutRegexFormattingAssumptions() throws {
        let content = """
          # subscribed = http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module
        [General]
        """

        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(in: content))
        XCTAssertEqual(subscription.originalURL, "https://example.com/demo.conf")
        XCTAssertEqual(subscription.sourceFormat, .quantumultX)
        XCTAssertNil(ModuleMetadataParser.scriptHubSubscription(in: "#!name=Self Authored\n[General]"))
    }

    func testFindsIconWithoutScrapingCatalog() throws {
        let content = """
        #!name=Demo
        #!icon = 'https://raw.githubusercontent.com/example/icons/main/demo.png'
        [General]
        """

        XCTAssertEqual(
            try XCTUnwrap(ModuleMetadataParser.iconURL(in: content)).absoluteString,
            "https://raw.githubusercontent.com/example/icons/main/demo.png"
        )
        XCTAssertNil(ModuleMetadataParser.iconURL(in: "#!name=No Icon\n[General]"))
        XCTAssertTrue(ModuleMetadataParser.applyingDisplayName("GUI Name", to: content).hasPrefix("#!name=GUI Name\n"))
    }

    func testAppliesCategory() {
        let content = """
        #!name=Demo
        #!category=Old
        [General]
        """
        let result = ModuleMetadataParser.applyingCategory("Ads", to: content)
        XCTAssertTrue(result.contains("#!category=Ads"))
        XCTAssertFalse(result.contains("#!category=Old"))
        XCTAssertEqual(ModuleMetadataParser.applyingCategory("", to: content), content)
    }

    func testReadsCategory() {
        XCTAssertEqual(ModuleMetadataParser.category(in: "#!category = 'Ads'\n[General]"), "Ads")
        XCTAssertNil(ModuleMetadataParser.category(in: "#!name=Demo\n[General]"))
    }

    func testAppliesCustomIconWhenApplyingSurgeMetadata() {
        let content = """
        #!name=Demo
        #!icon=https://example.com/source.png
        [General]
        loglevel = notify
        """
        let result = ModuleMetadataParser.applyingModuleMetadata(
            name: "Managed",
            category: "Ads",
            iconURL: "https://example.com/custom.png",
            to: content
        )

        XCTAssertTrue(result.contains("#!name=Managed"))
        XCTAssertTrue(result.contains("#!category=Ads"))
        XCTAssertTrue(result.contains("#!icon=https://example.com/custom.png"))
        XCTAssertFalse(result.contains("https://example.com/source.png"))
    }

    func testPreservesSourceIconWithoutCustomIcon() {
        let content = """
        #!name=Demo
        #!icon=https://example.com/source.png
        [General]
        loglevel = notify
        """
        let result = ModuleMetadataParser.applyingModuleMetadata(name: "Managed", category: "Ads", to: content)

        XCTAssertTrue(result.contains("#!name=Managed"))
        XCTAssertTrue(result.contains("#!category=Ads"))
        XCTAssertTrue(result.contains("#!icon=https://example.com/source.png"))
    }

    func testSubscriptionSourceFormatRepairsConflictingQxTypeForSgmodule() throws {
        let content = """
        #SUBSCRIBED http://script.hub/file/_start_/https://example.com/modules/demo.sgmodule/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module
        """
        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(in: content))
        XCTAssertEqual(subscription.sourceType, "qx-rewrite")
        XCTAssertEqual(subscription.sourceFormat, .surge)
        XCTAssertEqual(subscription.originalURL, "https://example.com/modules/demo.sgmodule")
    }

    func testReadsHTMLEntitiesInSubscribedURL() throws {
        let content = """
        #!name=叮当猫合集
        #!category=#8会员模块
        #SUBSCRIBED http://script.hub/file/_start_/https://raw.githubusercontent.com/chxm1023/Rewrite/main/Reheji.js/_end_/%E5%8F%AE%E5%BD%93%E7%8C%AB%E5%90%88%E9%9B%86.sgmodule?type=qx-rewrite&amp;target=surge-module&amp;del
        """

        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(in: content))
        XCTAssertEqual(subscription.sourceType, "qx-rewrite")
        XCTAssertEqual(subscription.target, "surge-module")
        XCTAssertFalse(subscription.subscriptionURL.contains("&amp;"))
        XCTAssertTrue(subscription.subscriptionURL.contains("&target=surge-module"))
        XCTAssertTrue(subscription.options.removeCommentedRewrites)
    }

    func testRecoversSubscriptionInitialAddressFromRegisteredScriptHubURL() throws {
        let source = """
        https://script.hub/file/_start_/https://raw.githubusercontent.com/example/repo/main/QuantumultX/demo.conf/_end_/Demo.sgmodule?type=qx-rewrite&target=surge-module&category=%23%E5%B7%A5%E5%85%B7&del=false&jqEnabled=true
        """
        let subscription = try XCTUnwrap(ModuleMetadataParser.scriptHubSubscription(from: source))
        XCTAssertEqual(
            subscription.originalURL,
            "https://raw.githubusercontent.com/example/repo/main/QuantumultX/demo.conf"
        )
        XCTAssertEqual(subscription.sourceFormat, .quantumultX)
        XCTAssertEqual(subscription.category, "#工具")
        XCTAssertTrue(subscription.options.enableJQ)
        XCTAssertNil(ModuleMetadataParser.scriptHubSubscription(from: "https://example.com/demo.sgmodule"))
    }

    func testApplyingScriptHubSubscriptionInsertsMarkerAfterName() {
        let content = "#!name=Demo\n[General]\n"
        let subscription = ScriptHubSubscriptionInfo(
            subscriptionURL: "http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=surge-module&target=surge-module",
            originalURL: "https://example.com/demo.conf",
            outputName: "Demo.sgmodule",
            sourceType: "surge-module",
            target: "surge-module",
            category: nil,
            options: ScriptHubOptions()
        )
        let result = ModuleMetadataParser.applyingScriptHubSubscription(subscription, to: content)
        XCTAssertTrue(result.hasPrefix("#!name=Demo\n"))
        XCTAssertTrue(result.contains("#SUBSCRIBED http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule"))
        let nameRange = result.range(of: "#!name=Demo")!
        let subRange = result.range(of: "#SUBSCRIBED")!
        XCTAssertTrue(nameRange.upperBound < subRange.lowerBound)
    }

    func testApplyingScriptHubSubscriptionInsertsAfterFullHeaderBlock() {
        let content = "#!name=Demo\n#!desc=说明\n#!icon=https://example.com/icon.png\n#!category=Test\n[General]\n"
        let subscription = ScriptHubSubscriptionInfo(
            subscriptionURL: "http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=surge-module&target=surge-module",
            originalURL: "https://example.com/demo.conf",
            outputName: "Demo.sgmodule",
            sourceType: "surge-module",
            target: "surge-module",
            category: nil,
            options: ScriptHubOptions()
        )
        let result = ModuleMetadataParser.applyingScriptHubSubscription(subscription, to: content)
        let lines = result.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "#!name=Demo")
        XCTAssertEqual(lines[1], "#!desc=说明")
        XCTAssertEqual(lines[2], "#!icon=https://example.com/icon.png")
        XCTAssertEqual(lines[3], "#!category=Test")
        XCTAssertTrue(lines[4].hasPrefix("#SUBSCRIBED"))
        XCTAssertEqual(lines[5], "[General]")
    }

    func testSurgeRelayBlockInsertsBelowModuleHeader() {
        let content = "#!name=Demo\n#!desc=说明\n#!category=Test\n[General]\n"
        let subscription = ScriptHubSubscriptionInfo(
            subscriptionURL: "http://script.hub/file/_start_/https://example.com/demo.conf/_end_/Demo.sgmodule?type=surge-module&target=surge-module",
            originalURL: "https://example.com/demo.conf",
            outputName: "Demo.sgmodule",
            sourceType: "surge-module",
            target: "surge-module",
            category: nil,
            options: ScriptHubOptions()
        )
        let subscribed = ModuleMetadataParser.applyingScriptHubSubscription(subscription, to: content)
        let wrapped = ManagedPublishedFile.dataWrapping(Data(subscribed.utf8), relativePath: "Test/Demo.sgmodule")
        let lines = String(data: wrapped, encoding: .utf8)!.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "#!name=Demo")
        XCTAssertEqual(lines[1], "#!desc=说明")
        XCTAssertEqual(lines[2], "#!category=Test")
        XCTAssertEqual(lines[3], "# Surge Relay managed output")
        XCTAssertEqual(lines[4], "# surge-relay-relative-path: Test/Demo.sgmodule")
        XCTAssertTrue(lines[5].hasPrefix("#SUBSCRIBED"))
        XCTAssertEqual(lines[6], "[General]")
    }

    func testApplyingScriptHubSubscriptionReplacesExistingMarker() {
        let content = "#!name=Demo\n#SUBSCRIBED http://script.hub/file/_start_/https://old.com/old.conf/_end_/Demo.sgmodule\n[General]\n"
        let subscription = ScriptHubSubscriptionInfo(
            subscriptionURL: "http://script.hub/file/_start_/https://new.com/new.conf/_end_/Demo.sgmodule?type=surge-module&target=surge-module",
            originalURL: "https://new.com/new.conf",
            outputName: "Demo.sgmodule",
            sourceType: "surge-module",
            target: "surge-module",
            category: nil,
            options: ScriptHubOptions()
        )
        let result = ModuleMetadataParser.applyingScriptHubSubscription(subscription, to: content)
        XCTAssertTrue(result.contains("#SUBSCRIBED http://script.hub/file/_start_/https://new.com/new.conf/_end_/Demo.sgmodule"))
        XCTAssertFalse(result.contains("https://old.com/old.conf"))
    }

    func testApplyingScriptHubSubscriptionPreservesContentWhenNil() {
        let content = "#!name=Demo\n[General]\n"
        XCTAssertEqual(ModuleMetadataParser.applyingScriptHubSubscription(nil, to: content), content)
    }
}
