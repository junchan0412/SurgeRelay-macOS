import Foundation

struct ScriptHubSubscriptionInfo: Codable, Hashable, Sendable {
    var subscriptionURL: String
    var originalURL: String
    var outputName: String?
    var sourceType: String?
    var target: String?
    var category: String?
    var options: ScriptHubOptions

    var sourceFormat: ModuleSourceFormat? {
        // Prefer definitive URL extension signals over a conflicting Script-Hub type query.
        // Some historical conversions store type=qx-rewrite even when originalURL is a .sgmodule.
        if let original = URL(string: originalURL),
           let definitive = ModuleSourceFormat.definitiveFormat(for: original) {
            return definitive
        }
        switch sourceType?.lowercased() {
        case "all-module": return .automatic
        case "qx-rewrite": return .quantumultX
        case "loon-plugin": return .loon
        case "surge-module": return .surge
        default:
            if let original = URL(string: originalURL) {
                return ModuleSourceFormat.inferredFormat(for: original)
            }
            return nil
        }
    }

    var displaySummary: String {
        let type = sourceFormat?.shortTitle ?? sourceType ?? "未知格式"
        let targetText = target.map { " -> \($0)" } ?? ""
        return "Script-Hub \(type)\(targetText)"
    }
}

enum ModuleMetadataParser {
    // 头部字段的正则均为固定字面量，缓存编译结果避免每次刷新/发布重复编译。
    private static let nameExpression = try? NSRegularExpression(pattern: #"(?im)^\s*#!name\s*=.*$"#)
    private static let categoryExpression = try? NSRegularExpression(pattern: #"(?im)^\s*#!category\s*=.*$"#)
    private static let descExpression = try? NSRegularExpression(pattern: #"(?im)^\s*#!desc\s*=.*$"#)
    private static let iconExpression = try? NSRegularExpression(pattern: #"(?im)^\s*#!icon\s*=.*$"#)
    private static let subscribedExpression = try? NSRegularExpression(pattern: #"(?im)^\s*#SUBSCRIBED\b.*$"#)

    static func scriptHubSubscription(in content: String) -> ScriptHubSubscriptionInfo? {
        guard let value = ModuleMetadataLineReader.subscribedValue(in: content) else { return nil }
        return parseScriptHubSubscriptionURL(value)
    }

    /// Recovers a subscription record from a registered Script-Hub converter
    /// address itself, so modules can update from their embedded original URL
    /// even when the converted content omits the `#SUBSCRIBED` marker.
    static func scriptHubSubscription(from sourceURL: String) -> ScriptHubSubscriptionInfo? {
        let value = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.contains("/_start_/") else { return nil }
        return parseScriptHubSubscriptionURL(value)
    }

    /// Builds a Script-Hub subscription record from the module's registered
    /// update source, output name, format, category, and conversion options.
    static func scriptHubSubscription(for module: RelayModule) -> ScriptHubSubscriptionInfo? {
        guard module.hasRemoteUpdateSource,
              let sourceURL = URL(string: module.updateSourceURL) else {
            return nil
        }
        let source = sourceURL.absoluteString.components(separatedBy: "#").first ?? sourceURL.absoluteString
        let fileName = URL(fileURLWithPath: module.outputFileName).deletingPathExtension().lastPathComponent
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "module"
        let type = module.sourceFormat == .automatic && ModuleSourceFormat.definitiveFormat(for: sourceURL) == nil
            ? "all-module" : module.sourceFormat.scriptHubType(for: sourceURL)
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "target", value: module.outputFormat.scriptHubTarget)
        ] + module.scriptHubOptions.queryItems()
        guard let query = components.percentEncodedQuery,
              let subscriptionURL = URL(string: "http://script.hub/file/_start_/\(source)/_end_/\(fileName).\(module.outputFormat.fileExtension)?\(query)") else {
            return nil
        }
        let baseName = URL(fileURLWithPath: module.outputFileName).deletingPathExtension().lastPathComponent
        return ScriptHubSubscriptionInfo(
            subscriptionURL: subscriptionURL.absoluteString,
            originalURL: sourceURL.absoluteString,
            outputName: baseName.isEmpty ? module.outputFileName : baseName,
            sourceType: type,
            target: module.outputFormat.scriptHubTarget,
            category: module.category.isEmpty ? nil : module.category,
            options: module.scriptHubOptions
        )
    }

    static func iconURL(in content: String, relativeTo source: String? = nil) -> URL? {
        guard let rawValue = ModuleMetadataLineReader.headerValue(named: "icon", in: content) else {
            return nil
        }
        let value = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let baseURL = source.flatMap(URL.init(string:))
        guard let url = URL(string: value, relativeTo: baseURL)?.absoluteURL,
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    /// The module's own display name from its metadata header (`#!name=…`),
    /// used by Surge `.sgmodule` and Loon plugins. Returns nil when absent
    /// (e.g. most Quantumult X rewrite `.conf` files have no name field).
    static func displayName(in content: String) -> String? {
        guard let rawValue = ModuleMetadataLineReader.headerValue(named: "name", in: content) else {
            return nil
        }
        let value = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func category(in content: String) -> String? {
        guard let rawValue = ModuleMetadataLineReader.headerValue(named: "category", in: content) else {
            return nil
        }
        let value = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func moduleDescription(in content: String) -> String {
        ModuleMetadataLineReader.headerValue(named: "desc", in: content)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func applyingDisplayName(_ name: String, to content: String) -> String {
        let normalized = ModuleLines.normalized(content)
        let line = "#!name=\(name.trimmingCharacters(in: .whitespacesAndNewlines))"
        guard let expression = nameExpression else {
            return line + "\n" + normalized
        }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if expression.firstMatch(in: normalized, range: range) != nil {
            return expression.stringByReplacingMatches(
                in: normalized,
                range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: line)
            )
        }
        return line + "\n" + normalized
    }

    static func applyingCategory(_ category: String, to content: String) -> String {
        let value = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            return ModuleLines.normalized(content)
        }
        let normalized = ModuleLines.normalized(content)
        let line = "#!category=\(value)"
        guard let expression = categoryExpression else {
            return line + "\n" + normalized
        }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if expression.firstMatch(in: normalized, range: range) != nil {
            return expression.stringByReplacingMatches(
                in: normalized,
                range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: line)
            )
        }
        return insertingHeaderLine(line, into: normalized)
    }

    static func applyingDescription(_ desc: String, to content: String) -> String {
        let value = desc.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = ModuleLines.normalized(content)
        guard !value.isEmpty else { return normalized }
        let line = "#!desc=\(value)"
        guard let expression = descExpression else {
            return insertingHeaderLine(line, into: normalized)
        }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if expression.firstMatch(in: normalized, range: range) != nil {
            return expression.stringByReplacingMatches(
                in: normalized,
                range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: line)
            )
        }
        return insertingHeaderLine(line, into: normalized)
    }

    static func applyingIcon(_ iconURL: String?, to content: String) -> String {
        let normalized = ModuleLines.normalized(content)
        guard let iconURL = iconURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !iconURL.isEmpty else {
            return normalized
        }
        let line = "#!icon=\(iconURL)"
        guard let expression = iconExpression else {
            return line + "\n" + normalized
        }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if expression.firstMatch(in: normalized, range: range) != nil {
            return expression.stringByReplacingMatches(
                in: normalized,
                range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: line)
            )
        }
        return insertingHeaderLine(line, into: normalized)
    }

    static func applyingModuleMetadata(
        name: String,
        category: String,
        desc: String = "",
        iconURL: String? = nil,
        to content: String,
        outputFormat: ModuleOutputFormat = .surge
    ) -> String {
        if outputFormat == .stash {
            var values = [("name", name.trimmingCharacters(in: .whitespacesAndNewlines))]
            for (key, value) in [("category", category), ("desc", desc), ("icon", iconURL ?? "")] {
                let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { values.append((key, value)) }
            }
            var lines = content.components(separatedBy: "\n")
            for (key, value) in values {
                let quoted = String(data: try! JSONEncoder().encode(value), encoding: .utf8)!
                let replacement = "\(key): \(quoted)"
                if let index = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
                    var end = index + 1
                    while end < lines.count, lines[end].isEmpty || lines[end].hasPrefix(" ") || lines[end].hasPrefix("\t") {
                        end += 1
                    }
                    lines.replaceSubrange(index..<end, with: [replacement])
                } else {
                    lines.insert(replacement, at: 0)
                }
            }
            return lines.joined(separator: "\n")
        }
        if outputFormat == .loon {
            var result = applyingIcon(iconURL, to: applyingDescription(desc, to: applyingDisplayName(name, to: content)))
            let value = category.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                let tag = "#!tag=\(value)"
                let lines = result.components(separatedBy: "\n")
                if lines.contains(where: { $0.hasPrefix("#!tag=") }) {
                    result = lines.map { $0.hasPrefix("#!tag=") ? tag : $0 }.joined(separator: "\n")
                } else {
                    result = insertingHeaderLine(tag, into: result)
                }
            }
            return result
        }
        return rewritingHeaders(in: content) { text in
            applyingIcon(iconURL, to: applyingDescription(desc, to: applyingCategory(category, to: applyingDisplayName(name, to: text))))
        }
    }

    /// The header expressions can match anywhere, including after a section.
    /// Only detach the large suffix when it cannot contain a marker or CRLF.
    private static func rewritingHeaders(in content: String, transform: (String) -> String) -> String {
        let text = ModuleLines.normalized(content)
        guard text.utf8.count > 64 * 1024 else { return transform(text) }
        let end: String.Index
        // Ignore ordinary comments and URL fragments. Keep every possible
        // hash-bang and subscription, including case-insensitive Unicode forms.
        var prefix = text.utf8[...]
        while let hash = prefix.lastIndex(of: 35) {
            let after = text.utf8.index(after: hash)
            if after != text.endIndex {
                let byte = text.utf8[after]
                if byte == 33 || byte == 83 || byte == 115 || byte >= 128 { break }
            }
            prefix = prefix[..<hash]
        }
        if let marker = prefix.lastIndex(of: 35) {
            guard let lf = text.utf8[marker...].firstIndex(of: 10) else { return transform(text) }
            end = text.utf8.index(after: lf)
        } else {
            end = text.startIndex
        }
        guard text.utf8[end...].count > 32 * 1024 else { return transform(text) }
        var result = transform(String(text[..<end]))
        if result.utf8.elementsEqual(text[..<end].utf8) { return text }
        result.reserveCapacity(result.utf8.count + text.utf8[end...].count)
        result.append(contentsOf: text[end...])
        return result
    }

    /// Inserts or refreshes a Script-Hub `#SUBSCRIBED` marker so the generated
    /// content records its original remote address and conversion options.
    static func applyingScriptHubSubscription(
        _ subscription: ScriptHubSubscriptionInfo?,
        to content: String
    ) -> String {
        guard let subscription else { return content }
        return rewritingHeaders(in: content) { replacingSubscription(subscription, in: $0) }
    }

    private static func replacingSubscription(_ subscription: ScriptHubSubscriptionInfo, in normalized: String) -> String {
        let line = "#SUBSCRIBED \(subscription.subscriptionURL)"
        guard let expression = subscribedExpression else {
            return insertingSubscriptionLine(line, into: normalized)
        }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if expression.firstMatch(in: normalized, range: range) != nil {
            return expression.stringByReplacingMatches(
                in: normalized,
                range: range,
                withTemplate: NSRegularExpression.escapedTemplate(for: line)
            )
        }
        return insertingSubscriptionLine(line, into: normalized)
    }

    private static func insertingSubscriptionLine(_ line: String, into content: String) -> String {
        insertingHeaderLine(line, into: content)
    }

    /// 将一行注释插入模块 `#!` 头部信息块之后，而不是紧跟 `#!name`，
    /// 保证 Surge Relay 追加信息位于模块自身信息下方。
    private static func insertingHeaderLine(_ line: String, into content: String) -> String {
        let normalized = ModuleLines.normalized(content)
        for candidate in ModuleLines(normalized) {
            let trimmed = candidate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\r", with: "")
            guard trimmed.hasPrefix("#!") else {
                var result = normalized
                result.insert(contentsOf: line + "\n", at: candidate.startIndex)
                return result
            }
        }
        return normalized + "\n" + line
    }

    private static func parseScriptHubSubscriptionURL(_ value: String) -> ScriptHubSubscriptionInfo? {
        let normalizedValue = decodeHTMLEntities(value)
        let startMarker = "/_start_/"
        let endMarker = "/_end_/"
        guard let start = normalizedValue.range(of: startMarker),
              let end = normalizedValue.range(of: endMarker, range: start.upperBound..<normalizedValue.endIndex) else {
            return nil
        }

        let originalPart = String(normalizedValue[start.upperBound..<end.lowerBound])
        let tail = String(normalizedValue[end.upperBound...])
        let pieces = tail.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let outputName = pieces.first.map(String.init)
            .map { $0.removingPercentEncoding ?? $0 }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let query = pieces.count > 1 ? String(pieces[1]) : ""
        let queryItems = decodedQueryItems(from: query)
        guard let originalURL = normalizedOriginalURL(originalPart) else { return nil }
        let sourceType = queryItems["type"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ScriptHubSubscriptionInfo(
            subscriptionURL: normalizedValue,
            originalURL: originalURL,
            outputName: outputName?.isEmpty == false ? outputName : nil,
            sourceType: sourceType?.isEmpty == false ? sourceType : nil,
            target: queryItems["target"]?.trimmingCharacters(in: .whitespacesAndNewlines),
            category: queryItems["category"]?.trimmingCharacters(in: .whitespacesAndNewlines),
            options: ScriptHubOptions(query: queryItems)
        )
    }

    private static func decodedQueryItems(from query: String) -> [String: String] {
        let normalizedQuery = decodeHTMLEntities(query)
        guard !normalizedQuery.isEmpty else { return [:] }
        var components = URLComponents()
        components.percentEncodedQuery = normalizedQuery
        if let items = components.queryItems {
            var values: [String: String] = [:]
            for item in items {
                guard let value = item.value else { continue }
                values[item.name] = value
            }
            return values
        }

        var values: [String: String] = [:]
        for pair in normalizedQuery.split(separator: "&") {
            let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2 else { continue }
            let name = String(pieces[0]).removingPercentEncoding ?? String(pieces[0])
            let value = String(pieces[1]).removingPercentEncoding ?? String(pieces[1])
            values[name] = value
        }
        return values
    }

    private static func decodeHTMLEntities(_ value: String) -> String {
        guard value.contains("&") else { return value }
        let namedEntities = [
            "amp": "&",
            "lt": "<",
            "gt": ">",
            "quot": "\"",
            "apos": "'",
            "#39": "'"
        ]
        var result = ""
        var index = value.startIndex
        while index < value.endIndex {
            guard value[index] == "&",
                  let semicolon = value[index...].firstIndex(of: ";") else {
                result.append(value[index])
                index = value.index(after: index)
                continue
            }
            let entityStart = value.index(after: index)
            let entity = String(value[entityStart..<semicolon])
            if let replacement = namedEntities[entity] {
                result.append(replacement)
                index = value.index(after: semicolon)
                continue
            }
            let scalar: UInt32?
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                scalar = UInt32(entity.dropFirst(2), radix: 16)
            } else if entity.hasPrefix("#") {
                scalar = UInt32(entity.dropFirst(), radix: 10)
            } else {
                scalar = nil
            }
            if let scalar, let unicodeScalar = UnicodeScalar(scalar) {
                result.unicodeScalars.append(unicodeScalar)
                index = value.index(after: semicolon)
            } else {
                result.append(contentsOf: value[index...semicolon])
                index = value.index(after: semicolon)
            }
        }
        return result
    }

    private static func normalizedOriginalURL(_ value: String) -> String? {
        let decoded = (value.removingPercentEncoding ?? value)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return nil }
        if let url = URL(string: decoded),
           ["http", "https"].contains(url.scheme?.lowercased()) {
            return url.absoluteString
        }
        let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? decoded
        if let url = URL(string: encoded),
           ["http", "https"].contains(url.scheme?.lowercased()) {
            return url.absoluteString
        }
        return decoded
    }
}

struct ModuleArgumentDefinition: Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    let defaultValue: String
}

struct ModuleArgumentInfo: Hashable, Sendable {
    var definitions: [ModuleArgumentDefinition] = []
    var helpText: String?
}

enum ModuleArgumentProcessor {
    static func configurableContent(_ content: String, overrides: [String: String]) -> String {
        guard !overrides.isEmpty else { return content }
        func replacingArguments(in line: String) -> String {
            guard ModuleMetadataLineReader.hashBangName(in: line)?.lowercased() == "arguments",
                  let equal = line.firstIndex(of: "=") else { return line }
            let declaration = String(line[line.index(after: equal)...])
            let queryStyle = usesQueryStyle(declaration)
            let separator: Character = queryStyle ? "&" : ","
            let assignment: Character = queryStyle ? "=" : ":"
            let values = split(declaration, separator: separator).map { entry in
                guard let index = entry.firstIndex(of: assignment) else { return entry }
                let rawKey = String(entry[..<index])
                let key = (queryStyle ? rawKey.removingPercentEncoding ?? rawKey : rawKey)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let value = overrides[key] else { return entry }
                if queryStyle {
                    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
                    return rawKey + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
                }
                let escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                    .replacingOccurrences(of: "\r", with: "\\r")
                    .replacingOccurrences(of: "\n", with: "\\n")
                return rawKey + ":\"" + escaped + "\""
            }
            return String(line[...equal]) + values.joined(separator: String(separator))
        }
        var result = ""
        var start = content.startIndex
        for raw in ModuleLines(content) where raw.utf8.contains(35) {
            let replacement = replacingArguments(in: String(raw))
            guard !replacement.utf8.elementsEqual(raw.utf8) else { continue }
            if result.isEmpty { result.reserveCapacity(content.utf8.count) }
            result.append(contentsOf: content[start..<raw.startIndex])
            result += replacement
            start = raw.endIndex
        }
        guard start != content.startIndex else { return content }
        result.append(contentsOf: content[start...])
        return result
    }

    static func info(in content: String) -> ModuleArgumentInfo {
        guard let value = metadataValue(named: "arguments", in: content) else {
            return ModuleArgumentInfo()
        }
        let definitions = parse(value).map { ModuleArgumentDefinition(key: $0.0, defaultValue: $0.1) }
        let help = metadataValue(named: "arguments-desc", in: content)
            .map { $0.replacingOccurrences(of: "\\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        return ModuleArgumentInfo(definitions: definitions, helpText: help?.isEmpty == false ? help : nil)
    }

    static func materialize(_ content: String, overrides: [String: String], preservingWhitespace: Bool = false) -> String {
        let info = info(in: content)
        var resolved = ModuleLines.normalized(content)
        for definition in info.definitions {
            let value = overrides[definition.key] ?? definition.defaultValue
            resolved = resolved.replacingOccurrences(of: "%\(definition.key)%", with: value)
            resolved = resolved.replacingOccurrences(of: "{{{\(definition.key)}}}", with: value)
        }

        var output = ""
        output.reserveCapacity(resolved.utf8.count + 1)
        var pendingBlank: Substring?
        var hasLine = false
        for line in ModuleLines(resolved) {
            if line.utf8.contains(35), isArgumentMetadata(String(line)) { continue }
            if preservingWhitespace {
                if hasLine { output.append("\n") }
                hasLine = true
            } else if ModuleLines.isBlank(line) {
                if !output.isEmpty, pendingBlank == nil { pendingBlank = line }
                continue
            } else if let blank = pendingBlank {
                output.append(contentsOf: blank)
                output.append("\n")
                pendingBlank = nil
            }
            output.append(contentsOf: line)
            if !preservingWhitespace { output.append("\n") }
        }
        return !preservingWhitespace && output.isEmpty ? "\n" : output
    }

    private static func parse(_ value: String) -> [(String, String)] {
        if usesQueryStyle(value) {
            return split(value, separator: "&").compactMap { pair in
                let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard pieces.count == 2 else { return nil }
                let key = String(pieces[0]).removingPercentEncoding ?? String(pieces[0])
                let value = String(pieces[1]).removingPercentEncoding ?? String(pieces[1])
                return normalizedPair(key, value)
            }
        }
        return split(value, separator: ",").compactMap { pair in
            let pieces = pair.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2 else { return nil }
            return normalizedPair(String(pieces[0]), String(pieces[1]))
        }
    }

    private static func usesQueryStyle(_ value: String) -> Bool {
        for character in value {
            if character == ":" { return false }
            if character == "=" { return true }
        }
        return false
    }

    private static func split(_ value: String, separator: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false
        for character in value {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                current.append(character)
                escaped = true
            } else if let active = quote {
                current.append(character)
                if character == active { quote = nil }
            } else if character == "\"" || character == "'" {
                current.append(character)
                quote = character
            } else if character == separator {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        result.append(current)
        return result
    }

    private static func normalizedPair(_ key: String, _ value: String) -> (String, String)? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        var value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 2,
           (value.hasPrefix("\"") && value.hasSuffix("\"") || value.hasPrefix("'") && value.hasSuffix("'")) {
            value.removeFirst()
            value.removeLast()
            var decoded = ""
            var escaped = false
            for character in value {
                if escaped {
                    switch character {
                    case "\\", "\"", "'": decoded.append(character)
                    case "n": decoded.append("\n")
                    case "r": decoded.append("\r")
                    default: decoded.append("\\"); decoded.append(character)
                    }
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else {
                    decoded.append(character)
                }
            }
            if escaped { decoded.append("\\") }
            value = decoded
        }
        return (key, value)
    }

    private static func metadataValue(named name: String, in content: String) -> String? {
        ModuleMetadataLineReader.hashBangValue(named: name, in: content)
    }

    private static func isArgumentMetadata(_ line: String) -> Bool {
        guard let name = ModuleMetadataLineReader.hashBangName(in: line)?.lowercased() else {
            return false
        }
        return name == "arguments" || name == "arguments-desc"
    }

}

private enum ModuleMetadataLineReader {
    static func headerValue(named name: String, in content: String) -> String? {
        var value: String?
        var literal: [String]?
        var remaining = content[...]
        while let raw = nextLine(&remaining) {
            let line = String(raw)
            if literal != nil {
                if line.hasPrefix("  ") {
                    literal?.append(String(line.dropFirst(2)))
                    continue
                }
                if line.isEmpty {
                    literal?.append("")
                    continue
                }
                value = literal?.joined(separator: "\n")
                break
            }
            if let parsed = parseHashBangLine(line) {
                let isTag = name == "category" && parsed.name.caseInsensitiveCompare("tag") == .orderedSame
                guard isTag || parsed.name.caseInsensitiveCompare(name) == .orderedSame else { continue }
                let raw = parsed.value
                if raw.count >= 2, (raw.hasPrefix("\"") && raw.hasSuffix("\"") || raw.hasPrefix("'") && raw.hasSuffix("'")) {
                    value = String(raw.dropFirst().dropLast())
                } else {
                    value = raw
                }
                if name != "category" || isTag { break }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") || trimmed.hasPrefix("//") { continue }
            if line.first?.isWhitespace == true { continue }
            guard let colon = line.firstIndex(of: ":") else { break }
            let key = String(line[..<colon])
            if ["http", "rules", "script-providers", "cron", "tiles"].contains(key) { break }
            guard key == name else { continue }
            let scalar = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if scalar == "|-" {
                literal = []
            } else {
                value = try? JSONDecoder().decode(String.self, from: Data(scalar.utf8))
                break
            }
        }
        return literal?.joined(separator: "\n") ?? value
    }

    private static func nextLine(_ remaining: inout Substring) -> Substring? {
        guard !remaining.isEmpty else { return nil }
        let end = remaining.firstIndex(where: { $0.isNewline }) ?? remaining.endIndex
        let line = remaining[..<end]
        remaining = remaining[end...].dropFirst()
        return line
    }

    // Stop at the end of the last possible marker line, even when a module
    // embeds argument declarations or subscription markers after a section.
    private static func markerPrefix(_ content: String) -> Substring {
        guard let hash = content.utf8.lastIndex(of: 35) else { return content.prefix(0) }
        let end = content[hash...].firstIndex(where: { $0.isNewline }) ?? content.endIndex
        return content[..<end]
    }

    static func hashBangValue(named name: String, in content: String) -> String? {
        var remaining = markerPrefix(content)
        while let line = nextLine(&remaining) {
            guard line.utf8.contains(35) else { continue }
            let parsed = parseHashBangLine(String(line))
            guard parsed?.name.caseInsensitiveCompare(name) == .orderedSame else { continue }
            return parsed?.value
        }
        return nil
    }

    static func hashBangName(in line: String) -> String? {
        parseHashBangLine(line)?.name
    }

    static func subscribedValue(in content: String) -> String? {
        var remaining = markerPrefix(content)
        while let line = nextLine(&remaining) {
            guard line.utf8.contains(35) else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("#") else { continue }
            let body = trimmed.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            let token = "SUBSCRIBED"
            guard body.count >= token.count,
                  body.prefix(token.count).caseInsensitiveCompare(token) == .orderedSame else {
                continue
            }
            var remainder = body.dropFirst(token.count)
            guard remainder.first.map({ $0.isWhitespace || $0 == "=" }) == true else { continue }
            while remainder.first.map({ $0.isWhitespace || $0 == "=" }) == true {
                remainder.removeFirst()
            }
            let value = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }

    private static func parseHashBangLine(_ line: String) -> (name: String, value: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#!") else { return nil }
        let body = trimmed.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let separator = body.firstIndex(of: "=") else { return nil }
        let name = body[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let value = body[body.index(after: separator)...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (name, value)
    }
}
