import Foundation

struct ModuleSearchContentIndexState: Equatable, Sendable {
    private(set) var contentIndex: [UUID: String] = [:]
    private(set) var contentIndexCacheKeys: [UUID: String] = [:]

    // Small previews can serve successive queries. Larger ones retain only
    // their result for the active query, including misses.
    static let byteLimit = 256 * 1024
    private(set) var cachedBytes = 0
    private(set) var resultQuery: String?
    private(set) var matchingIDs = Set<UUID>()

    init(contentIndex: [UUID: String] = [:], contentIndexCacheKeys: [UUID: String] = [:]) {
        self.contentIndex = contentIndex
        self.contentIndexCacheKeys = contentIndexCacheKeys
        cachedBytes = contentIndex.values.reduce(0) { $0 + $1.utf8.count }
    }

    mutating func record(_ result: ModuleContentResult, id: UUID, key: String, query: String) {
        contentIndexCacheKeys[id] = key
        switch result {
        case .text(let text):
            contentIndex[id] = text
            cachedBytes += text.utf8.count
        case .match(let matched):
            resultQuery = query
            if matched { matchingIDs.insert(id) }
        }
    }

    static let empty = ModuleSearchContentIndexState()
}

enum ModuleContentResult: Sendable {
    case text(String)
    case match(Bool)

    static func evaluate(_ content: String, query: String, remainingBytes: Int) -> Self {
        // Bound temporary case-folding buffers at line boundaries. A query
        // containing a newline still needs to match across those boundaries.
        if content.utf8.count > 64 * 1024, !query.utf8.contains(10) {
            var rest = content[...]
            while rest.utf8.count > 64 * 1024 {
                let start = rest.utf8.index(rest.startIndex, offsetBy: 64 * 1024)
                guard let lf = rest.utf8[start...].firstIndex(of: 10) else { break }
                let end = rest.utf8.index(after: lf)
                if rest[..<end].lowercased().contains(query) { return .match(true) }
                rest = rest[end...]
            }
            return .match(rest.lowercased().contains(query))
        }
        let text = content.lowercased()
        if text.utf8.count <= min(8192, remainingBytes) { return .text(text) }
        return .match(text.contains(query))
    }
}

struct ModuleSearchMetadataIndexState: Equatable, Sendable {
    var metadataIndex: [UUID: String] = [:]
    var metadataIndexCacheKeys: [UUID: String] = [:]

    static let empty = ModuleSearchMetadataIndexState()
}

struct ModuleSearchContentLoadPlan: Sendable {
    var retainedState: ModuleSearchContentIndexState
    var modulesToLoad: [RelayModule]

    var isIdle: Bool {
        retainedState == .empty && modulesToLoad.isEmpty
    }
}

struct ModuleSearchFilterPlan: Equatable, Sendable {
    var matches: [RelayModule]
    var metadataState: ModuleSearchMetadataIndexState
}

enum ModuleSearchIndex {
    static func normalizedQuery(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func contentIndexToken(for modules: [RelayModule], query: String) -> String {
        let query = normalizedQuery(query)
        guard !query.isEmpty else { return "idle" }
        return "active|\(query)|" + modules
            .map { "\($0.id.uuidString):\(contentCacheKey(for: $0))" }
            .joined(separator: "|")
    }

    static func contentCacheKey(for module: RelayModule) -> String {
        var hash = Hasher()
        hash.combine(module.argumentOverrides)
        hash.combine(module.name)
        hash.combine(module.category)
        hash.combine(module.moduleDescription)
        hash.combine(module.customIconURL)
        hash.combine(module.sourceURL)
        hash.combine(module.sourceFormat)
        hash.combine(module.outputFormat)
        hash.combine(module.lastConvertedOutputFormat)
        hash.combine(module.outputFileName)
        hash.combine(module.scriptHubSubscription)
        hash.combine(module.scriptHubOptions)
        return "\(module.contentHash ?? "")|\(hash.finalize())"
    }

    /// Fields that influence metadata-only search text. Used to reuse expensive
    /// joined strings across repeated sidebar filtering during updates.
    static func metadataCacheKey(for module: RelayModule) -> String {
        var hash = Hasher()
        hash.combine(module.name)
        hash.combine(module.sourceURL)
        hash.combine(module.outputFileName)
        hash.combine(module.publishedRelativePath)
        hash.combine(module.sourceFormat)
        hash.combine(module.outputFormat)
        hash.combine(module.detectedSourceFormat)
        hash.combine(module.category)
        hash.combine(module.moduleDescription)
        hash.combine(module.outputFolder)
        hash.combine(module.storageTargets)
        hash.combine(module.localStorageRelativePath)
        hash.combine(module.state)
        hash.combine(module.iconURL)
        hash.combine(module.customIconURL)
        hash.combine(module.localOutputError)
        hash.combine(module.lastError)
        hash.combine(module.scriptHubSubscription)
        hash.combine(module.argumentOverrides)
        hash.combine(module.scriptHubOptions)
        return String(hash.finalize())
    }

    static func cachedContent(
        for module: RelayModule,
        contentIndex: [UUID: String],
        contentIndexCacheKeys: [UUID: String]
    ) -> String? {
        guard contentIndexCacheKeys[module.id] == contentCacheKey(for: module) else {
            return nil
        }
        return contentIndex[module.id]
    }

    static func cachedMetadata(
        for module: RelayModule,
        metadataIndex: [UUID: String],
        metadataIndexCacheKeys: [UUID: String]
    ) -> String? {
        guard metadataIndexCacheKeys[module.id] == metadataCacheKey(for: module) else {
            return nil
        }
        return metadataIndex[module.id]
    }

    static func metadataText(for module: RelayModule) -> String {
        text(for: module, cachedContent: nil)
    }

    static func text(for module: RelayModule, cachedContent: String? = nil) -> String {
        var parts = [
            module.name,
            module.sourceURL,
            module.outputFileName,
            module.publishedRelativePath,
            module.sourceFormatDisplayTitle,
            module.outputFormat.title,
            module.category,
            module.moduleDescription,
            module.outputFolder,
            ModuleOutputFolder.displayTitle(for: module.outputFolder),
            module.displayStorageLocationTitle,
            module.standaloneStorageDetail,
            module.initialSource.title,
            module.relationshipSummary,
            module.state.title,
        ]
        if let iconURL = module.iconURL { parts.append(iconURL) }
        if let customIconURL = module.customIconURL { parts.append(customIconURL) }
        if let error = module.localOutputError { parts.append(error) }
        if let lastError = module.lastError { parts.append(lastError) }
        if let subscription = module.scriptHubSubscription {
            parts.append(subscription.subscriptionURL)
            parts.append(subscription.originalURL)
            parts.append(subscription.displaySummary)
            if let outputName = subscription.outputName { parts.append(outputName) }
            if let sourceType = subscription.sourceType { parts.append(sourceType) }
            if let target = subscription.target { parts.append(target) }
            if let category = subscription.category { parts.append(category) }
        }
        parts.append(contentsOf: module.argumentOverrides.flatMap { [$0.key, $0.value] })
        if let data = try? JSONEncoder().encode(module.scriptHubOptions),
           let text = String(data: data, encoding: .utf8) {
            parts.append(text)
        }
        if let cachedContent {
            parts.append(cachedContent)
        }
        return parts.joined(separator: "\n").lowercased()
    }

    static func shouldLoadContent(for module: RelayModule, query: String, cachedContent: String?) -> Bool {
        let query = normalizedQuery(query)
        guard !query.isEmpty else { return false }
        guard cachedContent == nil else { return false }
        return !metadataText(for: module).contains(query)
    }

    /// Filter modules while reusing per-module metadata search strings across
    /// rapid list refreshes (bulk update, enable toggles, progress ticks).
    static func filterPlan(
        modules: [RelayModule],
        query: String,
        contentState: ModuleSearchContentIndexState,
        metadataState: ModuleSearchMetadataIndexState
    ) -> ModuleSearchFilterPlan {
        let query = normalizedQuery(query)
        guard !query.isEmpty else {
            return ModuleSearchFilterPlan(matches: modules, metadataState: .empty)
        }

        var nextMetadata = ModuleSearchMetadataIndexState()
        var matches: [RelayModule] = []
        matches.reserveCapacity(modules.count)

        for module in modules {
            let metadataKey = metadataCacheKey(for: module)
            let metadataText: String
            if metadataState.metadataIndexCacheKeys[module.id] == metadataKey,
               let cached = metadataState.metadataIndex[module.id] {
                metadataText = cached
            } else {
                metadataText = Self.metadataText(for: module)
            }
            nextMetadata.metadataIndex[module.id] = metadataText
            nextMetadata.metadataIndexCacheKeys[module.id] = metadataKey

            if metadataText.contains(query) {
                matches.append(module)
                continue
            }
            guard contentState.contentIndexCacheKeys[module.id] == contentCacheKey(for: module) else { continue }
            if contentState.contentIndex[module.id]?.contains(query) == true ||
                (contentState.resultQuery == query && contentState.matchingIDs.contains(module.id)) {
                matches.append(module)
            }
        }

        return ModuleSearchFilterPlan(matches: matches, metadataState: nextMetadata)
    }

    static func contentLoadPlan(
        modules: [RelayModule],
        query: String,
        state: ModuleSearchContentIndexState
    ) -> ModuleSearchContentLoadPlan {
        let query = normalizedQuery(query)
        guard !query.isEmpty else {
            return ModuleSearchContentLoadPlan(retainedState: .empty, modulesToLoad: [])
        }
        var retainedState = ModuleSearchContentIndexState()
        var modulesToLoad: [RelayModule] = []
        for module in modules {
            let cacheKey = contentCacheKey(for: module)
            if state.contentIndexCacheKeys[module.id] == cacheKey {
                if let text = state.contentIndex[module.id] {
                    retainedState.record(.text(text), id: module.id, key: cacheKey, query: query)
                    continue
                }
                if state.resultQuery == query {
                    retainedState.record(.match(state.matchingIDs.contains(module.id)), id: module.id, key: cacheKey, query: query)
                    continue
                }
            }
            if shouldLoadContent(for: module, query: query, cachedContent: nil) {
                modulesToLoad.append(module)
            }
        }
        return ModuleSearchContentLoadPlan(
            retainedState: retainedState,
            modulesToLoad: modulesToLoad
        )
    }
}
