import Foundation

/// Iterate LF-delimited text as slices, including the final empty line. Scanning
/// UTF-8 avoids allocating an array (and a String per rule) for large modules.
struct ModuleLines: Sequence, IteratorProtocol {
    private var remaining: Substring?

    init(_ text: String) { remaining = text[...] }

    mutating func next() -> Substring? {
        guard let rest = remaining else { return nil }
        guard let lf = rest.utf8.firstIndex(of: 10) else {
            remaining = nil
            return rest
        }
        remaining = rest[rest.utf8.index(after: lf)...]
        return rest[..<lf]
    }

    static func normalized(_ text: String) -> String {
        text.utf8.contains(13) ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
    }

    static func isBlank(_ line: Substring) -> Bool {
        line.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
    }
}

enum SurgeModuleSanitizer {
    private enum Section { case other, bodyRewrite, mapLocal, firstScript }

    static func sanitize(_ content: String) -> String {
        var normalized = ModuleLines.normalized(content)
        if normalized.utf8.contains(13) { normalized = normalized.replacingOccurrences(of: "\r", with: "\n") }
        if normalized.utf8.count > 64 * 1024, isCanonical(normalized) { return normalized }
        var output = ""
        output.reserveCapacity(normalized.utf8.count + 1)
        var lastContentEnd = output.startIndex
        var previousWasBlank = true
        var section = Section.other
        var scriptNames = Set<String>()
        var generatedScripts: [String] = []
        var scriptInsertion: String.Index?
        var scriptNeedsGap = false

        for raw in ModuleLines(normalized) {
            let first = raw.unicodeScalars.first { !CharacterSet.whitespaces.contains($0) }
            if first == "[" {
                let header = raw.trimmingCharacters(in: .whitespaces)
                if header.hasSuffix("]"), header.count > 2 {
                    if section == .firstScript { scriptInsertion = output.endIndex }
                    if !previousWasBlank { output.append("\n") }
                    output += header + "\n"
                    lastContentEnd = output.endIndex
                    previousWasBlank = false
                    let name = String(header.dropFirst().dropLast())
                    if name.caseInsensitiveCompare("Body Rewrite") == .orderedSame { section = .bodyRewrite }
                    else if name.caseInsensitiveCompare("Map Local") == .orderedSame { section = .mapLocal }
                    else if scriptInsertion == nil, name.caseInsensitiveCompare("Script") == .orderedSame { section = .firstScript }
                    else { section = .other }
                    continue
                }
            }
            switch section {
            case .bodyRewrite:
                if isEmptyBodyRewrite(raw.trimmingCharacters(in: .whitespaces)) { continue }
            case .mapLocal:
                if let script = convertedLoonScript(from: raw.trimmingCharacters(in: .whitespaces), existing: scriptNames) {
                    generatedScripts.append(script)
                    scriptNames.insert(script.prefix { $0 != " " }.lowercased())
                    continue
                }
            case .firstScript:
                if let equal = raw.firstIndex(of: "=") {
                    scriptNames.insert(raw[..<equal].trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                }
                scriptNeedsGap = !ModuleLines.isBlank(raw)
            case .other: break
            }
            output.append(contentsOf: raw)
            output.append("\n")
            previousWasBlank = ModuleLines.isBlank(raw)
            if !previousWasBlank { lastContentEnd = output.endIndex }
        }
        if !generatedScripts.isEmpty {
            let scripts = generatedScripts.joined(separator: "\n") + "\n"
            let gap = scriptNeedsGap ? "\n" : ""
            if let scriptInsertion {
                // The original section separator already supplies a blank line
                // after the generated scripts unless the script ended blank.
                let suffix = output[scriptInsertion...].hasPrefix("\n") ? "" : "\n"
                output.removeSubrange(lastContentEnd...)
                output.insert(contentsOf: gap + scripts + suffix, at: scriptInsertion)
            } else if section == .firstScript {
                output += gap + scripts
            } else {
                if !previousWasBlank { output.append("\n") }
                output += "[Script]\n" + scripts
            }
        } else {
            output.removeSubrange(lastContentEnd...)
        }
        return output.isEmpty ? "\n" : output
    }

    /// Reuse already-clean large files. Map Local and Body Rewrite always go
    /// through the converter, as do files with noncanonical section spacing.
    private static func isCanonical(_ text: String) -> Bool {
        guard text.utf8.last == 10 else { return false }
        var previousWasBlank = true
        for line in ModuleLines(text) {
            if line.startIndex == text.endIndex { return !previousWasBlank }
            if line.utf8.contains(91) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count > 2 {
                    guard previousWasBlank, trimmed.utf8.elementsEqual(line.utf8),
                          trimmed.caseInsensitiveCompare("[Map Local]") != .orderedSame,
                          trimmed.caseInsensitiveCompare("[Body Rewrite]") != .orderedSame else { return false }
                }
            }
            previousWasBlank = ModuleLines.isBlank(line)
        }
        return false
    }

    private static func isEmptyBodyRewrite(_ line: String) -> Bool {
        guard line.range(
            of: #"^http-(?:request|response)(?:-jq)?\s+\S+"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil else { return false }
        let parts = line.split(
            maxSplits: 2,
            omittingEmptySubsequences: true,
            whereSeparator: \.isWhitespace
        )
        guard parts.count == 3 else { return true }
        let value = String(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard parts[0].lowercased().hasSuffix("-jq") else { return value.isEmpty }
        let unquoted = value.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        return unquoted.isEmpty
    }

    private static let loonScriptExpression = try? NSRegularExpression(
        pattern: #"^(.+?)\s+url\s+script-(request|response)-(body|header)\s+(https?://\S+)(?:\s+.*)?$"#,
        options: .caseInsensitive
    )

    private static func convertedLoonScript(from line: String, existing: Set<String>) -> String? {
        guard let expression = loonScriptExpression,
              let match = expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let patternRange = Range(match.range(at: 1), in: line),
              let directionRange = Range(match.range(at: 2), in: line),
              let bodyRange = Range(match.range(at: 3), in: line),
              let urlRange = Range(match.range(at: 4), in: line) else { return nil }

        let urlString = String(line[urlRange])
        let baseName = URL(string: urlString)?.deletingPathExtension().lastPathComponent ?? ""
        let identifier = uniqueScriptName(from: baseName, existing: existing)
        let direction = String(line[directionRange]).lowercased()
        let requiresBody = String(line[bodyRange]).caseInsensitiveCompare("body") == .orderedSame ? "1" : "0"
        return "\(identifier) = type=http-\(direction), pattern=\(line[patternRange]), requires-body=\(requiresBody), script-path=\(urlString)"
    }

    private static func uniqueScriptName(from raw: String, existing: Set<String>) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || "_-".unicodeScalars.contains(scalar)
                ? Character(String(scalar))
                : "_"
        }
        let trimmed = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
        let base = trimmed.isEmpty ? "converted_script" : trimmed
        guard existing.contains(base.lowercased()) else { return base }
        var suffix = 2
        while existing.contains("\(base)_\(suffix)".lowercased()) { suffix += 1 }
        return "\(base)_\(suffix)"
    }
}
