import Foundation

struct LocalOutputRetirement: Codable, Hashable, Sendable {
    var rootDirectory: String
    var relativePath: String
    var contentHash: String?
}

struct RelayModule: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var sourceURL: String
    var sourceFormat: ModuleSourceFormat
    var outputFormat: ModuleOutputFormat
    var lastConvertedOutputFormat: ModuleOutputFormat?
    var outputFileName: String
    var category: String
    /// User-facing module description written to the `#!desc=` header. Empty
    /// preserves whatever the source already declares (override semantics, like
    /// `customIconURL`).
    var moduleDescription: String
    var outputFolder: String
    /// A module may be materialized in more than one destination.
    var storageTargets: Set<ModuleStorageLocation>
    /// Compatibility accessor for older callers and persisted data.
    /// When both targets are present this returns the preferred local target.
    var storageLocation: ModuleStorageLocation {
        get {
            if storageTargets.count == 1 { return storageTargets.first! }
            return storageTargets.contains(.local) ? .local : .gitHub
        }
        set { storageTargets = [newValue] }
    }
    var localStorageRelativePath: String?
    var preservesOutputFileName: Bool
    var scriptHubOptions: ScriptHubOptions
    var argumentOverrides: [String: String]
    var iconURL: String?
    var customIconURL: String?
    var scriptHubSubscription: ScriptHubSubscriptionInfo?
    var detectedSourceFormat: ModuleSourceFormat?
    var createdAt: Date
    var lastUpdatedAt: Date?
    var contentHash: String?
    var sourceETag: String?
    var sourceLastModified: String?
    var sourceContentHash: String?
    var sourceCheckedAt: Date?
    var conversionEngineRevision: String?
    var refreshIntervalMinutes: Int?
    var lastRefreshAttemptAt: Date?
    var consecutiveFailureCount: Int
    var nextRetryAt: Date?
    var serverRetryAfter: Date?
    var serverRetrySourceURL: String?
    var overrideBaseHash: String?
    var hasOverrideConflict: Bool
    var syncBaseHash: String?
    var syncBaseScope: String?
    var syncConflict: ModuleSyncConflictMetadata?
    var state: ModuleUpdateState
    var lastError: String?
    var localOutputError: String?
    var pendingLocalOutputRetirements: [LocalOutputRetirement] = []
    var observedLocalFilePath: String? = nil

    init(
        id: UUID = UUID(),
        name: String,
        sourceURL: String,
        sourceFormat: ModuleSourceFormat = .automatic,
        outputFormat: ModuleOutputFormat = .surge,
        lastConvertedOutputFormat: ModuleOutputFormat? = nil,
        outputFileName: String,
        category: String = "",
        moduleDescription: String = "",
        outputFolder: String = ModuleOutputFolder.root,
        storageLocation: ModuleStorageLocation? = nil,
        storageTargets: Set<ModuleStorageLocation>? = nil,
        localStorageRelativePath: String? = nil,
        preservesOutputFileName: Bool? = nil,
        scriptHubOptions: ScriptHubOptions = ScriptHubOptions(),
        argumentOverrides: [String: String] = [:],
        iconURL: String? = nil,
        customIconURL: String? = nil,
        scriptHubSubscription: ScriptHubSubscriptionInfo? = nil,
        detectedSourceFormat: ModuleSourceFormat? = nil,
        createdAt: Date = .now,
        lastUpdatedAt: Date? = nil,
        contentHash: String? = nil,
        sourceETag: String? = nil,
        sourceLastModified: String? = nil,
        sourceContentHash: String? = nil,
        sourceCheckedAt: Date? = nil,
        conversionEngineRevision: String? = nil,
        refreshIntervalMinutes: Int? = nil,
        lastRefreshAttemptAt: Date? = nil,
        consecutiveFailureCount: Int = 0,
        nextRetryAt: Date? = nil,
        serverRetryAfter: Date? = nil,
        serverRetrySourceURL: String? = nil,
        overrideBaseHash: String? = nil,
        hasOverrideConflict: Bool = false,
        syncBaseHash: String? = nil,
        syncBaseScope: String? = nil,
        syncConflict: ModuleSyncConflictMetadata? = nil,
        state: ModuleUpdateState = .never,
        lastError: String? = nil,
        localOutputError: String? = nil
    ) {
        let normalizedLocalStorageRelativePath = Self.normalizedOptionalRelativePath(localStorageRelativePath)
        let inferredStorageLocation = normalizedLocalStorageRelativePath != nil
            ? ModuleStorageLocation.local
            : storageLocation ?? (URL(string: sourceURL)?.isFileURL == true ? .local : .gitHub)
        let shouldPreserveOutputFileName = preservesOutputFileName
            ?? (inferredStorageLocation == .local || URL(string: sourceURL)?.isFileURL == true)
        self.id = id
        self.name = name
        self.sourceURL = sourceURL
        self.sourceFormat = sourceFormat
        self.outputFormat = outputFormat
        self.lastConvertedOutputFormat = lastConvertedOutputFormat
        self.outputFileName = Self.normalizedOutputFileName(
            outputFileName,
            preservesExistingFileName: shouldPreserveOutputFileName,
            outputFormat: outputFormat
        )
        self.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        self.moduleDescription = moduleDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.outputFolder = ModuleOutputFolder.normalized(outputFolder)
        self.storageTargets = storageTargets?.isEmpty == false ? storageTargets! : [inferredStorageLocation]
        self.localStorageRelativePath = normalizedLocalStorageRelativePath
        self.preservesOutputFileName = shouldPreserveOutputFileName
        self.scriptHubOptions = scriptHubOptions
        self.argumentOverrides = argumentOverrides
        self.iconURL = iconURL
        self.customIconURL = customIconURL
        self.scriptHubSubscription = scriptHubSubscription
        self.detectedSourceFormat = detectedSourceFormat
        self.createdAt = createdAt
        self.lastUpdatedAt = lastUpdatedAt
        self.contentHash = contentHash
        self.sourceETag = sourceETag
        self.sourceLastModified = sourceLastModified
        self.sourceContentHash = sourceContentHash
        self.sourceCheckedAt = sourceCheckedAt
        self.conversionEngineRevision = conversionEngineRevision
        self.refreshIntervalMinutes = refreshIntervalMinutes.map { min(max($0, 0), 10_080) }
        self.lastRefreshAttemptAt = lastRefreshAttemptAt
        self.consecutiveFailureCount = min(max(0, consecutiveFailureCount), 30)
        self.nextRetryAt = nextRetryAt
        self.serverRetryAfter = serverRetryAfter
        self.serverRetrySourceURL = serverRetrySourceURL
        self.overrideBaseHash = overrideBaseHash
        self.hasOverrideConflict = hasOverrideConflict
        self.syncBaseHash = syncBaseHash
        self.syncBaseScope = syncBaseScope
        self.syncConflict = syncConflict
        self.state = state
        self.lastError = lastError
        self.localOutputError = localOutputError
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, sourceURL, sourceFormat, outputFormat, outputFileName, category, outputFolder
        case lastConvertedOutputFormat
        case moduleDescription
        case storageLocation, storageTargets, localStorageRelativePath, preservesOutputFileName
        case scriptHubOptions, argumentOverrides, iconURL, customIconURL, scriptHubSubscription, detectedSourceFormat
        case createdAt, lastUpdatedAt, contentHash, sourceETag, sourceLastModified, sourceContentHash, sourceCheckedAt
        case refreshIntervalMinutes, lastRefreshAttemptAt, consecutiveFailureCount, nextRetryAt, serverRetryAfter, serverRetrySourceURL
        case conversionEngineRevision, overrideBaseHash, hasOverrideConflict, syncBaseHash, syncBaseScope, syncConflict, state, lastError, localOutputError
        case pendingLocalOutputRetirements, observedLocalFilePath
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(sourceURL, forKey: .sourceURL)
        try container.encode(sourceFormat, forKey: .sourceFormat)
        try container.encode(outputFormat, forKey: .outputFormat)
        try container.encodeIfPresent(lastConvertedOutputFormat, forKey: .lastConvertedOutputFormat)
        try container.encode(outputFileName, forKey: .outputFileName)
        try container.encode(category, forKey: .category)
        try container.encode(moduleDescription, forKey: .moduleDescription)
        try container.encode(outputFolder, forKey: .outputFolder)
        try container.encode(storageLocation, forKey: .storageLocation)
        try container.encode(storageTargets, forKey: .storageTargets)
        try container.encodeIfPresent(localStorageRelativePath, forKey: .localStorageRelativePath)
        try container.encode(preservesOutputFileName, forKey: .preservesOutputFileName)
        try container.encode(scriptHubOptions, forKey: .scriptHubOptions)
        try container.encode(argumentOverrides, forKey: .argumentOverrides)
        try container.encodeIfPresent(iconURL, forKey: .iconURL)
        try container.encodeIfPresent(customIconURL, forKey: .customIconURL)
        try container.encodeIfPresent(scriptHubSubscription, forKey: .scriptHubSubscription)
        try container.encodeIfPresent(detectedSourceFormat, forKey: .detectedSourceFormat)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastUpdatedAt, forKey: .lastUpdatedAt)
        try container.encodeIfPresent(contentHash, forKey: .contentHash)
        try container.encodeIfPresent(sourceETag, forKey: .sourceETag)
        try container.encodeIfPresent(sourceLastModified, forKey: .sourceLastModified)
        try container.encodeIfPresent(sourceContentHash, forKey: .sourceContentHash)
        try container.encodeIfPresent(sourceCheckedAt, forKey: .sourceCheckedAt)
        try container.encodeIfPresent(conversionEngineRevision, forKey: .conversionEngineRevision)
        try container.encodeIfPresent(serverRetrySourceURL, forKey: .serverRetrySourceURL)
        try container.encodeIfPresent(serverRetryAfter, forKey: .serverRetryAfter)
        try container.encodeIfPresent(nextRetryAt, forKey: .nextRetryAt)
        try container.encode(consecutiveFailureCount, forKey: .consecutiveFailureCount)
        try container.encodeIfPresent(lastRefreshAttemptAt, forKey: .lastRefreshAttemptAt)
        try container.encodeIfPresent(refreshIntervalMinutes, forKey: .refreshIntervalMinutes)
        try container.encodeIfPresent(overrideBaseHash, forKey: .overrideBaseHash)
        try container.encode(hasOverrideConflict, forKey: .hasOverrideConflict)
        try container.encodeIfPresent(syncBaseHash, forKey: .syncBaseHash)
        try container.encodeIfPresent(syncBaseScope, forKey: .syncBaseScope)
        try container.encodeIfPresent(syncConflict, forKey: .syncConflict)
        try container.encode(state, forKey: .state)
        try container.encodeIfPresent(localOutputError, forKey: .localOutputError)
        try container.encodeIfPresent(lastError, forKey: .lastError)
        try container.encode(pendingLocalOutputRetirements, forKey: .pendingLocalOutputRetirements)
        try container.encodeIfPresent(observedLocalFilePath, forKey: .observedLocalFilePath)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        sourceURL = try container.decode(String.self, forKey: .sourceURL)
        sourceFormat = try container.decodeIfPresent(ModuleSourceFormat.self, forKey: .sourceFormat) ?? .automatic
        let decodedOutputFormat = try container.decodeIfPresent(ModuleOutputFormat.self, forKey: .outputFormat)
        outputFormat = decodedOutputFormat ?? .surge
        lastConvertedOutputFormat = try container.decodeIfPresent(ModuleOutputFormat.self, forKey: .lastConvertedOutputFormat)
            ?? (decodedOutputFormat == nil ? .surge : nil)
        localStorageRelativePath = Self.normalizedOptionalRelativePath(
            try container.decodeIfPresent(String.self, forKey: .localStorageRelativePath)
        )
        let decodedStorageLocation = try container.decodeIfPresent(ModuleStorageLocation.self, forKey: .storageLocation)
        let decodedStorageTargets = try container.decodeIfPresent(Set<ModuleStorageLocation>.self, forKey: .storageTargets)
        storageTargets = decodedStorageTargets?.isEmpty == false
            ? decodedStorageTargets!
            : [localStorageRelativePath != nil
            ? .local
            : decodedStorageLocation ?? (URL(string: sourceURL)?.isFileURL == true ? .local : .gitHub)]
        preservesOutputFileName = try container.decodeIfPresent(Bool.self, forKey: .preservesOutputFileName)
            ?? (storageTargets.contains(.local) || URL(string: sourceURL)?.isFileURL == true)
        let decodedOutputFileName = try container.decodeIfPresent(String.self, forKey: .outputFileName)
            ?? FilenameSanitizer.suggestedName(from: sourceURL)
        outputFileName = Self.normalizedOutputFileName(
            decodedOutputFileName,
            preservesExistingFileName: preservesOutputFileName,
            outputFormat: outputFormat
        )
        category = try container.decodeIfPresent(String.self, forKey: .category)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        moduleDescription = try container.decodeIfPresent(String.self, forKey: .moduleDescription)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        outputFolder = ModuleOutputFolder.normalized(
            try container.decodeIfPresent(String.self, forKey: .outputFolder) ?? ModuleOutputFolder.root
        )
        scriptHubOptions = try container.decodeIfPresent(ScriptHubOptions.self, forKey: .scriptHubOptions) ?? ScriptHubOptions()
        argumentOverrides = try container.decodeIfPresent([String: String].self, forKey: .argumentOverrides) ?? [:]
        iconURL = try container.decodeIfPresent(String.self, forKey: .iconURL)
        customIconURL = try container.decodeIfPresent(String.self, forKey: .customIconURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if customIconURL?.isEmpty == true { customIconURL = nil }
        scriptHubSubscription = try container.decodeIfPresent(ScriptHubSubscriptionInfo.self, forKey: .scriptHubSubscription)
        detectedSourceFormat = try container.decodeIfPresent(ModuleSourceFormat.self, forKey: .detectedSourceFormat)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        lastUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastUpdatedAt)
        contentHash = try container.decodeIfPresent(String.self, forKey: .contentHash)
        sourceETag = try container.decodeIfPresent(String.self, forKey: .sourceETag)
        sourceLastModified = try container.decodeIfPresent(String.self, forKey: .sourceLastModified)
        sourceContentHash = try container.decodeIfPresent(String.self, forKey: .sourceContentHash)
        sourceCheckedAt = try container.decodeIfPresent(Date.self, forKey: .sourceCheckedAt)
        conversionEngineRevision = try container.decodeIfPresent(String.self, forKey: .conversionEngineRevision)
        serverRetrySourceURL = try container.decodeIfPresent(String.self, forKey: .serverRetrySourceURL)
        serverRetryAfter = try container.decodeIfPresent(Date.self, forKey: .serverRetryAfter)
        nextRetryAt = try container.decodeIfPresent(Date.self, forKey: .nextRetryAt)
        consecutiveFailureCount = min(max(0, try container.decodeIfPresent(Int.self, forKey: .consecutiveFailureCount) ?? 0), 30)
        lastRefreshAttemptAt = try container.decodeIfPresent(Date.self, forKey: .lastRefreshAttemptAt)
        refreshIntervalMinutes = (try container.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes)).map { min(max($0, 0), 10_080) }
        overrideBaseHash = try container.decodeIfPresent(String.self, forKey: .overrideBaseHash)
        hasOverrideConflict = try container.decodeIfPresent(Bool.self, forKey: .hasOverrideConflict) ?? false
        syncBaseHash = try container.decodeIfPresent(String.self, forKey: .syncBaseHash)
        syncBaseScope = try container.decodeIfPresent(String.self, forKey: .syncBaseScope)
        syncConflict = try container.decodeIfPresent(ModuleSyncConflictMetadata.self, forKey: .syncConflict)
        state = try container.decodeIfPresent(ModuleUpdateState.self, forKey: .state) ?? .never
        localOutputError = try container.decodeIfPresent(String.self, forKey: .localOutputError)
        pendingLocalOutputRetirements = try container.decodeIfPresent([LocalOutputRetirement].self, forKey: .pendingLocalOutputRetirements) ?? []
        observedLocalFilePath = try container.decodeIfPresent(String.self, forKey: .observedLocalFilePath)
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
    }

    var sourceFormatDisplayTitle: String {
        guard sourceFormat == .automatic else { return sourceFormat.title }
        let resolved = detectedSourceFormat ?? URL(string: updateSourceURL).flatMap(ModuleSourceFormat.inferredFormat(for:))
        guard let resolved else { return sourceFormat.title }
        return "自动识别（\(resolved.shortTitle)）"
    }

    var initialSource: ModuleInitialSource {
        ModuleInitialSource.resolved(
            subscription: scriptHubSubscription
                ?? ModuleMetadataParser.scriptHubSubscription(from: sourceURL),
            sourceURL: sourceURL,
            detectedSourceFormat: detectedSourceFormat,
            sourceFormat: sourceFormat
        )
    }

    var relationshipSummary: String {
        "\(displayStorageLocationTitle) · \(initialSource.title)"
    }

    var hasLocalStorageTarget: Bool { storageTargets.contains(.local) }
    var hasGitHubStorageTarget: Bool { storageTargets.contains(.gitHub) }

    var storageTargetsTitle: String {
        switch (hasLocalStorageTarget, hasGitHubStorageTarget) {
        case (true, true): "本地 + GitHub"
        case (true, false): "本地模块"
        case (false, true): "GitHub 模块"
        default: "未设置存放位置"
        }
    }

    var displayStorageLocationTitle: String {
        storageTargetsTitle
    }

    var displayStorageLocationSystemImage: String {
        hasLocalStorageTarget && hasGitHubStorageTarget ? "arrow.triangle.2.circlepath" : storageLocation.systemImage
    }

    var standaloneStorageDetail: String {
        if hasLocalStorageTarget && hasGitHubStorageTarget { return "同时储存在本地模块根目录和 GitHub 模块目录" }
        return storageLocation.detail
    }

    var standaloneStorageSystemImage: String {
        displayStorageLocationSystemImage
    }

    var initialSourceURL: String? {
        if let value = scriptHubSubscription?.originalURL.trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty {
            return value
        }
        return ModuleMetadataParser.scriptHubSubscription(from: sourceURL)?.originalURL
    }

    var updateSourceURL: String {
        initialSourceURL ?? sourceURL
    }

    var hasValidUpdateSource: Bool {
        guard let url = URL(string: updateSourceURL) else { return false }
        if url.isFileURL { return true }
        return ["http", "https"].contains(url.scheme?.lowercased()) && url.host?.isEmpty == false
    }

    var hasRemoteUpdateSource: Bool {
        guard let scheme = URL(string: updateSourceURL)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }

    var hasSyncConflict: Bool { syncConflict != nil }

    mutating func reconcileScriptHubSubscriptionMetadata(_ subscription: ScriptHubSubscriptionInfo) -> Bool {
        var changed = false
        let sourceWasFile = URL(string: sourceURL)?.isFileURL == true
        let sourceWasScriptHub = sourceURL.hasPrefix("http://script.hub/") || sourceURL.hasPrefix("https://script.hub/")
        let subscription = Self.repairedSubscription(subscription)

        if scriptHubSubscription != subscription {
            scriptHubSubscription = subscription
            changed = true
        }
        if sourceWasFile || sourceWasScriptHub {
            if sourceURL != subscription.originalURL {
                sourceURL = subscription.originalURL
                if sourceWasFile {
                    storageTargets.insert(.local)
                    preservesOutputFileName = true
                }
                sourceETag = nil
                sourceLastModified = nil
                sourceContentHash = nil
                sourceCheckedAt = nil
                conversionEngineRevision = nil
                changed = true
            }
        }
        // Prefer subscription format for imported/automatic modules, then repair any
        // explicit format that conflicts with a definitive source-URL extension.
        let originalURL = URL(string: subscription.originalURL)
        let preferredSourceFormat = subscription.sourceFormat
            ?? originalURL.flatMap { ModuleSourceFormat.inferredFormat(for: $0) }
        let hasConflictingExplicitFormat = originalURL.flatMap {
            ModuleSourceFormat.repairedFormat(current: sourceFormat, sourceURL: $0)
        } != nil
        if let preferredSourceFormat,
           sourceWasFile || sourceFormat == .automatic || sourceFormat == .surge || hasConflictingExplicitFormat,
           sourceFormat != preferredSourceFormat {
            sourceFormat = preferredSourceFormat
            changed = true
        }
        if sourceWasFile || scriptHubOptions == ScriptHubOptions() {
            if scriptHubOptions != subscription.options {
                scriptHubOptions = subscription.options
                changed = true
            }
        }
        if category.isEmpty, let subscriptionCategory = subscription.category, !subscriptionCategory.isEmpty {
            category = subscriptionCategory
            changed = true
        }
        return changed
    }

    private static func repairedSubscription(_ subscription: ScriptHubSubscriptionInfo) -> ScriptHubSubscriptionInfo {
        var subscription = subscription
        guard let originalURL = URL(string: subscription.originalURL),
              let definitive = ModuleSourceFormat.definitiveFormat(for: originalURL) else {
            return subscription
        }
        let expectedType: String
        switch definitive {
        case .surge: expectedType = "surge-module"
        case .loon: expectedType = "loon-plugin"
        case .quantumultX: expectedType = "qx-rewrite"
        case .automatic: return subscription
        }
        if subscription.sourceType?.lowercased() != expectedType {
            subscription.sourceType = expectedType
        }
        if let repairedURL = repairedSubscriptionURL(subscription.subscriptionURL, expectedType: expectedType) {
            subscription.subscriptionURL = repairedURL
        }
        return subscription
    }

    private static func repairedSubscriptionURL(_ value: String, expectedType: String) -> String? {
        guard let typeRange = value.range(of: #"[?&]type=[^&#]*"#, options: .regularExpression) else {
            return nil
        }
        let current = String(value[typeRange])
        let separator = current.prefix(1)
        let replacement = "\(separator)type=\(expectedType)"
        guard current != replacement else { return nil }
        return value.replacingCharacters(in: typeRange, with: replacement)
    }

    /// Repair a mis-recorded sourceFormat when the update source URL has a definitive extension.
    mutating func repairSourceFormatFromUpdateSource() -> Bool {
        guard let url = URL(string: updateSourceURL),
              let repaired = ModuleSourceFormat.repairedFormat(current: sourceFormat, sourceURL: url) else {
            return false
        }
        sourceFormat = repaired
        // Clear stale automatic detection once the explicit format has been corrected.
        if detectedSourceFormat != nil {
            detectedSourceFormat = nil
        }
        return true
    }

    var publishedRelativePath: String {

        ModuleOutputFolder.relativePath(
            fileName: outputFileName,
            folder: outputFolder,
            preservesExistingFileName: preservesOutputFileName,
            outputFormat: outputFormat
        )
    }

    private static func normalizedOutputFileName(_ value: String, preservesExistingFileName: Bool, outputFormat: ModuleOutputFormat) -> String {
        FilenameSanitizer.outputFileName(from: value, format: outputFormat, preservesExistingFileName: preservesExistingFileName)
    }

    private static func normalizedOptionalRelativePath(_ value: String?) -> String? {
        guard let value else { return nil }
        let normalized = ModuleOutputFolder.normalized(value)
        return normalized.isEmpty ? nil : normalized
    }
}
