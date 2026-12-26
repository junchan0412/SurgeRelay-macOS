import Foundation

struct ModuleDraftUpdatePlan: Equatable, Sendable {
    var module: RelayModule
    var hasChanges: Bool
    var sourceChanged: Bool
    var customIconChanged: Bool
    var adoptedLocalPublishedPath: String?
}

struct ModuleDraftRelationshipPresentation: Equatable, Sendable {
    var storageTitle: String
    var initialSource: ModuleInitialSource
    var hint: String
    var isWarning: Bool
}

enum ModuleDraftRelationshipPlanner {
    static func presentation(
        draft: ModuleDraft,
        existingModule: RelayModule?,
        publishToLocal: Bool,
        publishToGitHub: Bool
    ) -> ModuleDraftRelationshipPresentation {
        let initialSource = initialSource(draft: draft, existingModule: existingModule)
        let storageTitle = storageTargetsTitle(draft.storageTargets)
        let isWarning = (
            (draft.storageTargets.contains(.local) && !publishToLocal) ||
            (draft.storageTargets.contains(.gitHub) && !publishToGitHub)
        )
        return ModuleDraftRelationshipPresentation(
            storageTitle: storageTitle,
            initialSource: initialSource,
            hint: hint(
                draft: draft,
                initialSource: initialSource,
                isWarning: isWarning
            ),
            isWarning: isWarning
        )
    }

    private static func initialSource(
        draft: ModuleDraft,
        existingModule: RelayModule?
    ) -> ModuleInitialSource {
        let source = draft.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return .pending }
        guard let url = URL(string: source),
              url.isFileURL || ["http", "https"].contains(url.scheme?.lowercased()) else {
            return .invalid
        }
        guard let existingModule,
              ModuleSourceIdentity.matches(existingModule.sourceURL, source) else {
            return .pending
        }
        return existingModule.initialSource
    }

    private static func hint(
        draft: ModuleDraft,
        initialSource: ModuleInitialSource,
        isWarning: Bool
    ) -> String {
        if draft.storageTargets.contains(.local) && draft.storageTargets.contains(.gitHub) {
            if isWarning { return "该模块同时发布到本地和 GitHub；请开启对应的全局发布开关。" }
            return "双目标模块：转换结果会同时写入本地模块根目录并发布到 GitHub。两端内容不一致时，更新会暂停并要求选择覆盖方向。"
        }
        if isWarning {
            return "该模块的部分发布目标尚未开启；开启对应的本地或 GitHub 发布后才会生成独立文件。"
        }
        return switch (draft.storageLocation, initialSource) {
        case (_, .pending):
            "保存并更新后会解析转换内容中的 #SUBSCRIBED originalURL；没有该记录时，远程地址归类为远程来源，本地文件归类为自写模块。"
        case (.local, .selfAuthored):
            "自写模块：未检测到 #SUBSCRIBED originalURL，文件由本地根目录管理。"
        case (.local, .remote):
            "远程来源：从更新地址更新，转换结果保存在本地模块根目录。"
        case (.local, .subscribed):
            "订阅模块：从 originalURL 更新，转换结果保存在本地模块根目录。"
        case (.gitHub, .selfAuthored):
            "自写模块：未检测到 #SUBSCRIBED originalURL，独立输出发布到 GitHub。"
        case (.gitHub, .remote):
            "远程来源：从更新地址更新，转换结果发布到 GitHub 模块目录。"
        case (.gitHub, .subscribed):
            "订阅模块：从 originalURL 更新，转换结果发布到 GitHub 模块目录。"
        case (_, .invalid):
            "来源地址格式无效；请填写 HTTP、HTTPS 或本地配置文件地址。"
        }
    }

    private static func storageTargetsTitle(_ targets: Set<ModuleStorageLocation>) -> String {
        switch (targets.contains(.local), targets.contains(.gitHub)) {
        case (true, true): "本地 + GitHub"
        case (true, false): "本地模块"
        case (false, true): "GitHub 模块"
        default: "未设置存放位置"
        }
    }
}

enum ModuleDraftPlanner {
    static func makeModule(
        from draft: ModuleDraft,
        modules: [RelayModule],
        localModuleDirectory: String
    ) throws -> RelayModule {
        if let message = draft.validationMessage { throw RelayError.invalidOutput(message) }
        let normalizedDraft = try normalizedDraftValues(
            draft,
            modules: modules,
            localModuleDirectory: localModuleDirectory
        )
        guard !hasRegisteredSource(normalizedDraft.source, modules: modules.filter { $0.outputFormat == draft.outputFormat },
                       localModuleDirectory: localModuleDirectory) else {
            throw RelayError.duplicateSourceURL
        }
        var module = RelayModule(
            name: normalizedDraft.name,
            sourceURL: normalizedDraft.source,
            sourceFormat: draft.sourceFormat,
            outputFormat: draft.outputFormat,
            outputFileName: normalizedDraft.outputFileName,
            category: normalizedDraft.category,
            moduleDescription: normalizedDraft.moduleDescription,
            outputFolder: normalizedDraft.outputFolder,
            storageLocation: draft.storageLocation,
            storageTargets: draft.storageTargets,
            localStorageRelativePath: normalizedDraft.localStorageRelativePath,
            preservesOutputFileName: draft.storageTargets.contains(.local),
            scriptHubOptions: draft.scriptHubOptions,
            iconURL: normalizedDraft.customIconURL,
            customIconURL: normalizedDraft.customIconURL,
            detectedSourceFormat: normalizedDraft.detectedSourceFormat
        )
        module.refreshIntervalMinutes = draft.refreshIntervalMinutes
        if module.scriptHubSubscription == nil {
            module.scriptHubSubscription = ModuleMetadataParser.scriptHubSubscription(
                from: normalizedDraft.source
            )
        }
        return module
    }

    static func updatePlan(
        id: UUID,
        from draft: ModuleDraft,
        modules: [RelayModule],
        localModuleDirectory: String
    ) throws -> ModuleDraftUpdatePlan? {
        if let message = draft.validationMessage { throw RelayError.invalidOutput(message) }
        guard let current = modules.first(where: { $0.id == id }) else { return nil }
        let normalizedDraft = try normalizedDraftValues(
            draft,
            modules: modules,
            localModuleDirectory: localModuleDirectory,
            excluding: id
        )
        guard !hasRegisteredSource(normalizedDraft.source, modules: modules.filter { $0.id != id && $0.outputFormat == draft.outputFormat },
                       localModuleDirectory: localModuleDirectory) else {
            throw RelayError.duplicateSourceURL
        }

        let hasChanges = current.refreshIntervalMinutes != draft.refreshIntervalMinutes ||
            current.name != normalizedDraft.name ||
            current.sourceURL != normalizedDraft.source ||
            current.sourceFormat != draft.sourceFormat ||
            current.outputFormat != draft.outputFormat ||
            current.outputFileName != normalizedDraft.outputFileName ||
            current.category != normalizedDraft.category ||
            current.moduleDescription != normalizedDraft.moduleDescription ||
            current.outputFolder != normalizedDraft.outputFolder ||
            current.storageTargets != draft.storageTargets ||
            current.localStorageRelativePath != normalizedDraft.localStorageRelativePath ||
            current.preservesOutputFileName != draft.storageTargets.contains(.local) ||
            current.scriptHubOptions != draft.scriptHubOptions ||
            current.customIconURL != normalizedDraft.customIconURL

        guard hasChanges else {
            return ModuleDraftUpdatePlan(
                module: current,
                hasChanges: false,
                sourceChanged: false,
                customIconChanged: false,
                adoptedLocalPublishedPath: nil
            )
        }

        let sourceChanged = current.sourceURL != normalizedDraft.source ||
            current.sourceFormat != draft.sourceFormat ||
            current.outputFormat != draft.outputFormat ||
            current.scriptHubOptions != draft.scriptHubOptions
        let customIconChanged = current.customIconURL != normalizedDraft.customIconURL
        var module = current
        if current.outputFormat != draft.outputFormat {
            module.lastConvertedOutputFormat = current.lastConvertedOutputFormat ?? current.outputFormat
        }
        module.name = normalizedDraft.name
        module.refreshIntervalMinutes = draft.refreshIntervalMinutes
        module.sourceURL = normalizedDraft.source
        module.sourceFormat = draft.sourceFormat
        module.outputFormat = draft.outputFormat
        module.outputFileName = normalizedDraft.outputFileName
        if module.category != normalizedDraft.category {
            module.scriptHubSubscription?.category = normalizedDraft.category.isEmpty ? nil : normalizedDraft.category
        }
        module.category = normalizedDraft.category
        module.moduleDescription = normalizedDraft.moduleDescription
        module.outputFolder = normalizedDraft.outputFolder
        module.storageTargets = draft.storageTargets
        module.localStorageRelativePath = normalizedDraft.localStorageRelativePath
        module.preservesOutputFileName = draft.storageTargets.contains(.local)

        module.scriptHubOptions = draft.scriptHubOptions
        module.customIconURL = normalizedDraft.customIconURL
        if current.publishedRelativePath != module.publishedRelativePath || current.storageTargets != module.storageTargets {
            module.localOutputError = nil
        }
        if current.publishedRelativePath != module.publishedRelativePath ||
            current.outputFormat != module.outputFormat ||
            !module.hasLocalStorageTarget ||
            (!current.hasLocalStorageTarget && module.hasLocalStorageTarget) {
            module.observedLocalFilePath = nil
        }
        module.detectedSourceFormat = normalizedDraft.detectedSourceFormat
        if sourceChanged {
            clearSourceRevisionState(&module)
            module.lastRefreshAttemptAt = nil
            ModuleRefreshPlanner.clearFailureState(&module)
        }
        if module.scriptHubSubscription == nil {
            module.scriptHubSubscription = ModuleMetadataParser.scriptHubSubscription(
                from: normalizedDraft.source
            )
        }
        if sourceChanged, ModuleSourceIdentity.matches(current.updateSourceURL, module.updateSourceURL) {
            module.serverRetryAfter = current.serverRetryAfter
            module.serverRetrySourceURL = current.serverRetrySourceURL
        }
        if sourceChanged || customIconChanged {
            module.iconURL = normalizedDraft.customIconURL
        }
        let adoptedLocalPublishedPath: String? = if current.sourceURL != normalizedDraft.source,
                                                   let currentSourcePath = LocalSourcePathResolver.storageRelativePath(
                                                    for: current, rootDirectoryPath: localModuleDirectory),
                                                   let newSourceURL = URL(string: normalizedDraft.source),
                                                   ["http", "https"].contains(newSourceURL.scheme?.lowercased()),
                                                   module.hasLocalStorageTarget,
                                                   module.localStorageRelativePath != nil,
                                                   let currentSourceURL = LocalSourcePathResolver.fileURL(relativePath: currentSourcePath,
                                                    rootDirectoryPath: localModuleDirectory),
                                                   currentSourceURL == LocalSourcePathResolver.fileURL(relativePath: module.publishedRelativePath,
                                                    rootDirectoryPath: localModuleDirectory) {
            module.publishedRelativePath
        } else {
            nil
        }
        return ModuleDraftUpdatePlan(
            module: module,
            hasChanges: true,
            sourceChanged: sourceChanged,
            customIconChanged: customIconChanged,
            adoptedLocalPublishedPath: adoptedLocalPublishedPath
        )
    }

    private static func hasRegisteredSource(
        _ source: String,
        modules: [RelayModule],
        localModuleDirectory: String
    ) -> Bool {
        let sourceIdentities = Set([
            source,
            ModuleMetadataParser.scriptHubSubscription(from: source)?.originalURL
        ].compactMap { $0 }.map(ModuleSourceIdentity.canonicalValue))
        let sourcePath = LocalSourcePathResolver.relativePath(
            forSourceURL: source, rootDirectoryPath: localModuleDirectory
        ).map(LocalSourcePathResolver.pathIdentity)
        return modules.contains { module in
            if [module.sourceURL, module.updateSourceURL].contains(where: {
                sourceIdentities.contains(ModuleSourceIdentity.canonicalValue(for: $0))
            }) {
                return true
            }
            guard module.hasLocalStorageTarget, let sourcePath else { return false }
            return [module.publishedRelativePath, module.localStorageRelativePath].compactMap { $0 }.contains {
                guard let url = LocalSourcePathResolver.fileURL(relativePath: $0,
                        rootDirectoryPath: localModuleDirectory),
                      let path = LocalSourcePathResolver.relativePath(forSourceURL: url.absoluteString,
                        rootDirectoryPath: localModuleDirectory) else { return false }
                return LocalSourcePathResolver.pathIdentity(path) == sourcePath
            }
        }
    }

    private struct NormalizedDraftValues {
        var name: String
        var source: String
        var category: String
        var moduleDescription: String
        var outputFolder: String
        var outputFileName: String
        var customIconURL: String?
        var detectedSourceFormat: ModuleSourceFormat?
        var localStorageRelativePath: String?
    }

    private static func normalizedDraftValues(
        _ draft: ModuleDraft,
        modules: [RelayModule],
        localModuleDirectory: String,
        excluding excludedID: UUID? = nil
    ) throws -> NormalizedDraftValues {
        let source = draft.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let outputFolder = ModuleOutputFolder.normalized(draft.outputFolder)
        let outputFileName = ModuleNamingPlanner.uniqueOutputFileName(
            for: draft,
            source: source,
            modules: modules,
            excluding: excludedID
        )
        let localStorageRelativePath = try ModuleNamingPlanner.localStorageRelativePath(
            storageLocation: draft.storageLocation,
            source: source,
            outputFileName: outputFileName,
            outputFolder: outputFolder,
            localModuleDirectory: localModuleDirectory,
            outputFormat: draft.outputFormat
        )
        return NormalizedDraftValues(
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            source: source,
            category: draft.category.trimmingCharacters(in: .whitespacesAndNewlines),
            moduleDescription: draft.moduleDescription.trimmingCharacters(in: .whitespacesAndNewlines),
            outputFolder: outputFolder,
            outputFileName: outputFileName,
            customIconURL: draft.normalizedCustomIconURL,
            detectedSourceFormat: ModuleNamingPlanner.detectedFormat(for: draft.sourceFormat, source: source),
            localStorageRelativePath: localStorageRelativePath
        )
    }

    private static func clearSourceRevisionState(_ module: inout RelayModule) {
        module.state = .never
        module.lastError = nil
        module.sourceETag = nil
        module.sourceLastModified = nil
        module.sourceContentHash = nil
        module.sourceCheckedAt = nil
        module.conversionEngineRevision = nil
        module.scriptHubSubscription = nil
    }
}
