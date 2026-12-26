import Foundation

struct ModulePreviewDraft: Codable, Equatable, Sendable {
    var text: String
    var savedText: String

    func hasBaseChanged(comparedTo content: String) -> Bool {
        !savedText.utf16.elementsEqual(content.utf16)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text.utf16.elementsEqual(rhs.text.utf16) && lhs.savedText.utf16.elementsEqual(rhs.savedText.utf16)
    }
}

struct PendingModuleSave: Identifiable, Codable, Sendable {
    var id = UUID()
    var moduleID: UUID?
    var draft: ModuleDraft
    var refreshSource = false
    var errorMessage: String?
}

struct ModuleDraft: Codable, Equatable, Sendable {
    var name = ""
    var sourceURL = ""
    var sourceFormat: ModuleSourceFormat = .automatic
    var outputFormat: ModuleOutputFormat = .surge
    var outputFileName = ""
    var category = ""
    var moduleDescription = ""
    var outputFolder = ModuleOutputFolder.root
    var storageTargets: Set<ModuleStorageLocation> = [.gitHub]
    var storageLocation: ModuleStorageLocation {
        get { storageTargets.count == 1 ? storageTargets.first! : (storageTargets.contains(.local) ? .local : .gitHub) }
        set { storageTargets = [newValue] }
    }
    var refreshIntervalMinutes: Int?
    var scriptHubOptions = ScriptHubOptions()
    var iconURL = ""

    init(defaultStorageLocation: ModuleStorageLocation = .gitHub) {
        storageTargets = [defaultStorageLocation]
    }

    static func commonCategories(from categories: [String]) -> [String] {
        var counts: [String: Int] = [:]
        for raw in categories {
            let category = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !category.isEmpty { counts[category, default: 0] += 1 }
        }
        return counts.sorted { left, right in
            if left.value != right.value { return left.value > right.value }
            let order = left.key.localizedStandardCompare(right.key)
            return order == .orderedSame ? left.key < right.key : order == .orderedAscending
        }.map(\.key)
    }

    init(module: RelayModule) {
        name = module.name
        sourceURL = module.sourceURL
        sourceFormat = module.sourceFormat
        outputFormat = module.outputFormat
        outputFileName = module.outputFileName
        category = module.category
        moduleDescription = module.moduleDescription
        outputFolder = module.outputFolder
        storageTargets = module.storageTargets
        refreshIntervalMinutes = module.refreshIntervalMinutes
        scriptHubOptions = module.scriptHubOptions
        iconURL = module.customIconURL ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case name, sourceURL, sourceFormat, outputFormat, outputFileName, category, moduleDescription
        case outputFolder, storageTargets, refreshIntervalMinutes, scriptHubOptions, iconURL
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        sourceURL = try container.decode(String.self, forKey: .sourceURL)
        sourceFormat = try container.decode(ModuleSourceFormat.self, forKey: .sourceFormat)
        outputFormat = try container.decodeIfPresent(ModuleOutputFormat.self, forKey: .outputFormat) ?? .surge
        outputFileName = try container.decode(String.self, forKey: .outputFileName)
        category = try container.decode(String.self, forKey: .category)
        moduleDescription = try container.decode(String.self, forKey: .moduleDescription)
        outputFolder = try container.decode(String.self, forKey: .outputFolder)
        storageTargets = try container.decode(Set<ModuleStorageLocation>.self, forKey: .storageTargets)
        refreshIntervalMinutes = try container.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes)
        scriptHubOptions = try container.decode(ScriptHubOptions.self, forKey: .scriptHubOptions)
        iconURL = try container.decode(String.self, forKey: .iconURL)
    }

    var normalizedCustomIconURL: String? {
        let trimmed = iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var customIconPreviewURL: URL? {
        normalizedCustomIconURL.flatMap(Self.remoteURL)
    }

    private static func remoteURL(_ value: String) -> URL? {
        guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased()),
              url.host?.isEmpty == false else { return nil }
        return url
    }

    var validationIssue: (field: String, message: String)? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return ("name", "请输入模块名称。") }
        let source = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.remoteURL(source) == nil && URL(string: source)?.isFileURL != true {
            return ("sourceURL", "请输入包含主机名的 HTTP、HTTPS 地址，或选择本地文件。")
        }
        if storageTargets.isEmpty { return ("storageTargets", "请至少选择一个存放位置。") }
        if let refreshIntervalMinutes, !(0...10_080).contains(refreshIntervalMinutes) {
            return ("refreshIntervalMinutes", "刷新间隔必须为 0–10080 分钟，0 表示仅手动刷新。")
        }
        if normalizedCustomIconURL != nil && customIconPreviewURL == nil {
            return ("iconURL", "图标 URL 仅支持 HTTP 或 HTTPS 地址。")
        }
        return nil
    }

    var validationMessage: String? { validationIssue?.message }

    func normalizedOutputFileName(for source: String? = nil) -> String {
        let sourceValue = source ?? sourceURL
        let explicitOutput = outputFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preferred: String
        if !explicitOutput.isEmpty {
            preferred = explicitOutput
        } else if !displayName.isEmpty {
            preferred = displayName
        } else {
            preferred = FilenameSanitizer.suggestedName(from: sourceValue)
        }
        return FilenameSanitizer.outputFileName(from: preferred, format: outputFormat,
            preservesExistingFileName: URL(string: sourceValue)?.isFileURL == true || storageTargets.contains(.local))
    }

    func publishedRelativePath(for source: String? = nil) -> String {
        let sourceValue = source ?? sourceURL
        return ModuleOutputFolder.relativePath(
            fileName: normalizedOutputFileName(for: sourceValue),
            folder: outputFolder,
            preservesExistingFileName: URL(string: sourceValue)?.isFileURL == true || storageTargets.contains(.local),
            outputFormat: outputFormat
        )
    }
}
