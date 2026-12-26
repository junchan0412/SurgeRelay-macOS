import Foundation

struct WebStatePayload: Encodable, Sendable {
    let moduleEditor: WebModuleEditorPayload
    let modules: [WebModulePayload]
    var activity: WebActivityPayload
    var runtimeID: String? = nil
    var revision: UInt64? = nil
    var workspace: WebWorkspacePayload? = nil
    var favoriteCategories: [String] = []
}

struct WebWorkspacePayload: Encodable, Sendable {
    let localDirectory: String
    let githubRepository: String
    let githubBranch: String
    let historyCount: Int
    let recentHistory: [UpdateHistoryEntry]
    var id: String? = nil
    var name: String? = nil
    var isLegacyDefault = false
    var localDirectoriesByClient: [String: String] = [:]
}

struct WebModuleProjectionCache {
    let revision: UInt64
    let settings: AppSettings
    let modules: [WebModulePayload]
}

struct WebModuleEditorPayload: Encodable, Sendable {
    let defaultStorageLocation: String
    let localOutputFolders: [String]
    let githubOutputFolders: [String]
    let publishToLocal: Bool
    let publishToGitHub: Bool
    var localOutputFoldersByClient: [String: [String]] = [:]
    var localPublishingByClient: [String: Bool] = [:]
}

struct WebModulePayload: Encodable, Sendable {
    let id: String
    let name: String
    let sourceURL: String
    let initialSourceURL: String?
    let updateSourceURL: String
    let isUpdateable: Bool
    let sourceFormat: String
    let sourceFormatTitle: String
    let outputFormat: String
    let outputFormatTitle: String
    let initialSourceTitle: String
    let initialSourceIcon: String
    let outputFileName: String
    let publishedRelativePath: String
    let category: String
    let outputFolder: String
    let storageLocation: String
    let storageTargets: [String]
    let storageLocationTitle: String
    let storageLocationDetail: String
    let storageLocationIcon: String
    let relationshipSummary: String
    let localStorageRelativePath: String?
    let state: String
    let stateTitle: String
    let createdAt: Date
    let lastUpdatedAt: Date?
    let sourceCheckedAt: Date?
    let contentHash: String?
    let sourceETag: String?
    let sourceLastModified: String?
    let sourceContentHash: String?
    var refreshIntervalMinutes: Int? = nil
    var nextRetryAt: Date? = nil
    var serverRetryAfter: Date? = nil
    var consecutiveFailureCount: Int = 0
    let conversionEngineRevision: String?
    let lastError: String?
    let localOutputError: String?
    let iconURL: String?
    let customIconURL: String?
    let publishedURL: String?
    let advancedSummary: String?
    let hasOverrideConflict: Bool
    let hasSyncConflict: Bool
    let syncConflictLocalUpdatedAt: Date?
    let syncConflictGitHubUpdatedAt: Date?
    let scriptHubOptions: ScriptHubOptions
    let policy: String
    let includeKeywords: String
    let excludeKeywords: String
    let mitmAdd: String
    let mitmRemove: String
    let noResolve: Bool
    let enableJQ: Bool
}

struct WebActivityPayload: Encodable, Sendable {
    var runtimeID: String? = nil
    var revision: UInt64? = nil
    var workspaceID: String? = nil
    let isWorking: Bool
    let kind: String
    let title: String?
    let status: String
    let progress: Double?
    let completedCount: Int?
    let totalCount: Int?
    let currentModuleID: String?
    let startedAt: Date?
    let blocksUpdates: Bool
    let canCancel: Bool
    let cancellationRequested: Bool
    let canStartUpdate: Bool
    let updateBlockedReason: String?
    let updateableModuleCount: Int
    let automaticPublishScheduledAt: Date?
    let automaticPublishRunsAt: Date?
    let latestGitHubPublish: GitHubPublishSnapshot?
    let error: String?
    var activeStages: [WorkStageProgress]? = nil
    var pendingModuleSaves: [WebPendingModuleSavePayload] = []
}

struct WebPendingModuleSavePayload: Encodable, Sendable {
    let id: String
    let moduleID: String?
    let name: String
    let errorMessage: String?
    let isActive: Bool
}

struct ActionPayload: Encodable {
    let ok: Bool
    let message: String
    var content: String? = nil
}

struct WebSourceNameRequest: Decodable {
    let url: String
}

struct WebSourceNamePayload: Encodable {
    let name: String
}

struct WebModuleValidationPayload: Encodable {
    let name: String
    let sourceFormat: String
    let outputFormat: String
    let storageTargets: [String]
    let outputFileName: String
    let publishedRelativePath: String
    let localStorageRelativePath: String?

    init(module: RelayModule) {
        name = module.name
        sourceFormat = module.sourceFormat.rawValue
        outputFormat = module.outputFormat.rawValue
        storageTargets = module.storageTargets.map(\.rawValue).sorted()
        outputFileName = module.outputFileName
        publishedRelativePath = module.publishedRelativePath
        localStorageRelativePath = module.localStorageRelativePath
    }
}

struct WebArgumentMutation: Decodable {
    let key: String
    let value: String
}

struct WebArgumentPayload: Encodable {
    let key: String
    let defaultValue: String
    let value: String
}

struct WebArgumentsPayload: Encodable {
    let arguments: [WebArgumentPayload]
    let help: String?
}

struct WebModuleMutation: Decodable {
    let name: String
    let sourceURL: String
    let sourceFormat: String?
    let outputFormat: String?
    let storageLocation: String?
    let storageTargets: [String]?
    let category: String?
    let iconURL: String?
    let outputFolder: String?
    let outputFileName: String?
    let policy: String?
    let includeKeywords: String?
    let excludeKeywords: String?
    let mitmAdd: String?
    let mitmRemove: String?
    let noResolve: Bool?
    let enableJQ: Bool?
    let scriptHubOptions: ScriptHubOptions?
    let refreshIntervalMinutes: Int?
    let changesRefreshInterval: Bool

    private enum CodingKeys: String, CodingKey {
        case name, sourceURL, sourceFormat, outputFormat, storageLocation, storageTargets, category, iconURL, outputFolder, outputFileName, policy, includeKeywords, excludeKeywords, mitmAdd, mitmRemove, noResolve, enableJQ, scriptHubOptions, refreshIntervalMinutes
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        sourceURL = try values.decode(String.self, forKey: .sourceURL)
        sourceFormat = try values.decodeIfPresent(String.self, forKey: .sourceFormat)
        outputFormat = try values.decodeIfPresent(String.self, forKey: .outputFormat)
        storageLocation = try values.decodeIfPresent(String.self, forKey: .storageLocation)
        storageTargets = try values.decodeIfPresent([String].self, forKey: .storageTargets)
        category = try values.decodeIfPresent(String.self, forKey: .category)
        iconURL = try values.decodeIfPresent(String.self, forKey: .iconURL)
        outputFolder = try values.decodeIfPresent(String.self, forKey: .outputFolder)
        outputFileName = try values.decodeIfPresent(String.self, forKey: .outputFileName)
        policy = try values.decodeIfPresent(String.self, forKey: .policy)
        includeKeywords = try values.decodeIfPresent(String.self, forKey: .includeKeywords)
        excludeKeywords = try values.decodeIfPresent(String.self, forKey: .excludeKeywords)
        mitmAdd = try values.decodeIfPresent(String.self, forKey: .mitmAdd)
        mitmRemove = try values.decodeIfPresent(String.self, forKey: .mitmRemove)
        noResolve = try values.decodeIfPresent(Bool.self, forKey: .noResolve)
        enableJQ = try values.decodeIfPresent(Bool.self, forKey: .enableJQ)
        scriptHubOptions = try values.decodeIfPresent(ScriptHubOptions.self, forKey: .scriptHubOptions)
        refreshIntervalMinutes = try values.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes)
        changesRefreshInterval = values.contains(.refreshIntervalMinutes)
    }

    func draft(
        existing: RelayModule? = nil,
        defaultStorageLocation: ModuleStorageLocation = .gitHub
    ) throws -> ModuleDraft {
        var draft = existing.map(ModuleDraft.init(module:))
            ?? ModuleDraft(defaultStorageLocation: defaultStorageLocation)
        draft.name = name
        draft.sourceURL = sourceURL
        if let sourceFormat {
            guard let format = ModuleSourceFormat(rawValue: sourceFormat) else {
                throw WebAPIError.invalidFormat
            }
            draft.sourceFormat = format
        }
        if let outputFormat {
            guard let format = ModuleOutputFormat(rawValue: outputFormat) else {
                throw WebAPIError.invalidOutputFormat
            }
            draft.outputFormat = format
        }
        if let storageLocation {
            guard let location = ModuleStorageLocation(rawValue: storageLocation) else {
                throw WebAPIError.invalidStorageLocation
            }
            if storageTargets != nil || existing?.storageTargets.count != 2 || existing?.storageLocation != location {
                draft.storageLocation = location
            }
        }
        if let storageTargets {
            let targets = Set(storageTargets.compactMap(ModuleStorageLocation.init(rawValue:)))
            guard !targets.isEmpty, targets.count == storageTargets.count else {
                throw WebAPIError.invalidStorageTargets
            }
            draft.storageTargets = targets
        }
        if changesRefreshInterval {
            if let refreshIntervalMinutes, !(0...10080).contains(refreshIntervalMinutes) {
                throw WebAPIError.invalidFieldValue(field: "refreshIntervalMinutes", expected: "0...10080 (分钟)")
            }
            draft.refreshIntervalMinutes = refreshIntervalMinutes
        }
        if let category { draft.category = category }
        if let iconURL { draft.iconURL = iconURL }
        if let outputFolder { draft.outputFolder = outputFolder }
        if let outputFileName { draft.outputFileName = outputFileName }
        if let scriptHubOptions { draft.scriptHubOptions = scriptHubOptions }
        if let policy { draft.scriptHubOptions.policy = policy }
        if let includeKeywords { draft.scriptHubOptions.includeKeywords = includeKeywords }
        if let excludeKeywords { draft.scriptHubOptions.excludeKeywords = excludeKeywords }
        if let mitmAdd { draft.scriptHubOptions.mitmAdd = mitmAdd }
        if let mitmRemove { draft.scriptHubOptions.mitmRemove = mitmRemove }
        if let noResolve { draft.scriptHubOptions.noResolve = noResolve }
        if let enableJQ { draft.scriptHubOptions.enableJQ = enableJQ }
        return draft
    }
}

enum WebAPIError: LocalizedError {
    case invalidModule
    case moduleNotFound
    case methodNotAllowed(allowed: [String] = [])
    case unknownEndpoint(String)
    case workspaceHeaderRequired
    case workspaceMismatch
    case emptyBody
    case invalidJSON(String)
    case missingField(String)
    case typeMismatch(field: String, expected: String)
    case invalidUUID(field: String, value: String)
    case invalidField(field: String, message: String)
    case invalidIfMatch
    case invalidFieldValue(field: String, expected: String)
    case invalidBody
    case invalidArgument(key: String? = nil, available: [String] = [])
    case invalidFormat
    case invalidOutputFormat
    case invalidStorageLocation
    case invalidStorageTargets
    case invalidSourceURL

    var status: Int {
        switch self {
        case .moduleNotFound, .unknownEndpoint: 404
        case .methodNotAllowed: 405
        case .workspaceHeaderRequired, .workspaceMismatch: 412
        case .invalidField, .invalidFieldValue, .invalidFormat, .invalidOutputFormat,
             .invalidStorageLocation, .invalidStorageTargets, .invalidSourceURL: 422
        default: 400
        }
    }

    var code: String {
        switch self {
        case .invalidModule: "INVALID_MODULE"
        case .moduleNotFound: "MODULE_NOT_FOUND"
        case .methodNotAllowed: "METHOD_NOT_ALLOWED"
        case .unknownEndpoint: "UNKNOWN_ENDPOINT"
        case .workspaceHeaderRequired: "WORKSPACE_HEADER_REQUIRED"
        case .workspaceMismatch: "WORKSPACE_MISMATCH"
        case .emptyBody: "EMPTY_BODY"
        case .invalidJSON: "INVALID_JSON"
        case .missingField: "MISSING_FIELD"
        case .typeMismatch: "TYPE_MISMATCH"
        case .invalidUUID: "INVALID_UUID"
        case .invalidField: "INVALID_FIELD_VALUE"
        case .invalidIfMatch: "INVALID_IF_MATCH"
        case .invalidFieldValue: "INVALID_FIELD_VALUE"
        case .invalidBody: "INVALID_BODY"
        case .invalidArgument: "INVALID_ARGUMENT"
        case .invalidFormat: "INVALID_FORMAT"
        case .invalidOutputFormat: "INVALID_OUTPUT_FORMAT"
        case .invalidStorageLocation: "INVALID_STORAGE_LOCATION"
        case .invalidStorageTargets: "INVALID_STORAGE_TARGETS"
        case .invalidSourceURL: "INVALID_SOURCE_URL"
        }
    }

    var field: String? {
        switch self {
        case .workspaceHeaderRequired, .workspaceMismatch: "X-Relay-Workspace"
        case .missingField(let name): name
        case .typeMismatch(let name, _): name
        case .invalidUUID(let name, _): name
        case .invalidField(let name, _): name
        case .invalidIfMatch: "If-Match"
        case .invalidFieldValue(let name, _): name
        case .invalidArgument: "key"
        case .invalidFormat: "sourceFormat"
        case .invalidOutputFormat: "outputFormat"
        case .invalidStorageLocation: "storageLocation"
        case .invalidStorageTargets: "storageTargets"
        case .invalidSourceURL: "url"
        default: nil
        }
    }

    var expected: String? {
        switch self {
        case .methodNotAllowed(let allowed) where !allowed.isEmpty:
            allowed.joined(separator: ", ")
        case .typeMismatch(_, let expected):
            expected
        case .invalidUUID:
            "UUID (例如 550E8400-E29B-41D4-A716-446655440000)"
        case .invalidIfMatch:
            "\"<64位小写十六进制SHA-256>\""
        case .invalidFieldValue(_, let expected):
            expected
        case .invalidField:
            nil
        case .invalidFormat:
            ModuleSourceFormat.allCases.map(\.rawValue).joined(separator: " | ")
        case .invalidOutputFormat:
            ModuleOutputFormat.allCases.map(\.rawValue).joined(separator: " | ")
        case .invalidStorageLocation:
            ModuleStorageLocation.allCases.map(\.rawValue).joined(separator: " | ")
        case .invalidStorageTargets:
            "非空字符串数组，仅可使用 local 和 gitHub"
        case .invalidBody:
            "UTF-8 文本"
        case .invalidArgument:
            "该模块当前暴露的 Script-Hub 参数键"
        default:
            nil
        }
    }

    var hint: String? {
        switch self {
        case .unknownEndpoint:
            "请调用 GET /api/help 查看所有可用接口与请求规范。"
        case .workspaceHeaderRequired:
            "请先调用 GET /api/state 获取 workspaceID，并在写请求头中传入 X-Relay-Workspace: <workspaceID>。"
        case .workspaceMismatch:
            "当前工作区已切换，请重新调用 GET /api/state 获取最新的 workspaceID。"
        case .emptyBody:
            "请求体不能为空，请发送合法的 JSON 对象并设置 Content-Type: application/json。"
        case .invalidJSON:
            "请检查 JSON 语法（引号、逗号、括号）是否完整。"
        case .missingField(let name):
            "请在 JSON 请求体中补充必填字段 \"\(name)\"。"
        case .typeMismatch(let name, let expected):
            "请将字段 \"\(name)\" 改为 \(expected) 类型。"
        case .invalidUUID:
            "请先调用 GET /api/state 从 modules[].id 获取合法的 UUID。"
        case .invalidIfMatch:
            "请直接原样传入 GET /api/modules/:id/preview 响应头返回的 ETag 值。"
        case .invalidArgument(_, let available) where !available.isEmpty:
            "该模块可用参数键：\(available.joined(separator: ", "))。也可调用 GET /api/modules/:id/arguments 查看完整列表。"
        case .invalidArgument:
            "请先调用 GET /api/modules/:id/arguments 查看该模块支持的参数键。"
        case .invalidSourceURL:
            "请输入完整的 http:// 或 https:// 远程模块地址。"
        case .methodNotAllowed(let allowed) where !allowed.isEmpty:
            "该路径仅支持：\(allowed.joined(separator: ", "))。"
        case .invalidFieldValue(let field, _):
            "请检查字段 \"\(field)\" 是否为对应枚举或允许的值。"
        case .invalidField(let field, _):
            "请修正字段 \"\(field)\" 后重试。"
        case .invalidStorageTargets:
            "请至少选择一个存放位置，例如 storageTargets: [\"local\"]。"
        case .invalidFormat, .invalidOutputFormat, .invalidStorageLocation:
            "请根据 expected 字段中的允许值修正请求并重试。"
        default:
            nil
        }
    }

    var responseHeaders: [String: String] {
        if case let .methodNotAllowed(allowed) = self, !allowed.isEmpty {
            return ["Allow": allowed.joined(separator: ", ")]
        }
        return [:]
    }

    var errorDescription: String? {
        switch self {
        case .invalidModule: "模块标识无效。"
        case .moduleNotFound: "找不到这个模块。"
        case .methodNotAllowed(let allowed):
            allowed.isEmpty ? "此处不支持该操作。" : "不支持该 HTTP 方法，仅支持 \(allowed.joined(separator: ", "))。"
        case .unknownEndpoint(let path): "接口不存在：\(path)。"
        case .workspaceHeaderRequired: "缺少工作区标识请求头 X-Relay-Workspace。"
        case .workspaceMismatch: "工作区标识 X-Relay-Workspace 与当前活跃工作区不匹配。"
        case .emptyBody: "请求体为空，缺少 JSON 参数。"
        case .invalidJSON(let detail): "JSON 格式无效：\(detail)"
        case .missingField(let name): "缺少必填字段：\(name)。"
        case .typeMismatch(let name, let expected): "字段 \"\(name)\" 类型错误，期望 \(expected)。"
        case .invalidUUID(let name, let value): "路径参数 \(name) 不是合法的 UUID：\"\(value)\"。"
        case .invalidField(_, let message): message
        case .invalidIfMatch: "If-Match 请求头格式无效。"
        case .invalidFieldValue(let name, let expected): "字段 \"\(name)\" 取值无效，允许值：\(expected)。"
        case .invalidBody: "请求内容不是有效的 UTF-8 文本。"
        case .invalidArgument(let key, _):
            if let key { "找不到模块参数 \"\(key)\"。" } else { "找不到这个模块参数。" }
        case .invalidFormat: "来源格式无效。"
        case .invalidOutputFormat: "输出客户端无效。"
        case .invalidStorageLocation: "模块存放位置无效。"
        case .invalidStorageTargets: "存放位置必须是非空的 local、gitHub 数组。"
        case .invalidSourceURL: "来源地址无效。"
        }
    }

    static func fromDecodingError(_ error: DecodingError) -> WebAPIError {
        func formatPath(_ path: [CodingKey]) -> String {
            let formatted = path.map { key in
                if let index = key.intValue { return "[\(index)]" }
                return key.stringValue
            }.joined(separator: ".")
            return formatted.isEmpty ? "body" : formatted
        }
        switch error {
        case let .keyNotFound(key, context):
            let fullPath = (context.codingPath + [key]).map(\.stringValue).joined(separator: ".")
            return .missingField(fullPath)
        case let .valueNotFound(_, context):
            return .missingField(formatPath(context.codingPath))
        case let .typeMismatch(type, context):
            if context.codingPath.contains(where: { $0.stringValue == "storageTargets" }) {
                return .invalidStorageTargets
            }
            let jsonType: String
            switch type {
            case is String.Type: jsonType = "字符串"
            case is Bool.Type: jsonType = "布尔值"
            case is Int.Type, is Int8.Type, is Int16.Type, is Int32.Type, is Int64.Type: jsonType = "整数"
            case is Double.Type, is Float.Type: jsonType = "数字"
            case is [String: Any].Type: jsonType = "JSON 对象"
            case is [Any].Type: jsonType = "JSON 数组"
            default: jsonType = "正确的 JSON 类型"
            }
            return .typeMismatch(field: formatPath(context.codingPath), expected: jsonType)
        case let .dataCorrupted(context):
            let field = formatPath(context.codingPath)
            if context.codingPath.contains(where: { $0.stringValue == "storageTargets" }) {
                return .invalidStorageTargets
            }
            let key = context.codingPath.last(where: { $0.intValue == nil })?.stringValue
            let values: [String]?
            switch key {
            case "sourceFormat": values = ModuleSourceFormat.allCases.map(\.rawValue)
            case "outputFormat": values = ModuleOutputFormat.allCases.map(\.rawValue)
            case "kind": values = ConversionToolKind.allCases.map(\.rawValue)
            case "ruleOutputStyle": values = RuleOutputStyle.allCases.map(\.rawValue)
            case "storageLocation": values = ModuleStorageLocation.allCases.map(\.rawValue)
            default: values = nil
            }
            if let values {
                return .invalidFieldValue(field: field, expected: values.joined(separator: " | "))
            }
            return .invalidJSON(context.debugDescription)
        @unknown default:
            return .invalidJSON(error.localizedDescription)
        }
    }
}

struct WebActivityEventPayload: Encodable, Sendable {
    let workspaceID: String
    let runtimeID: String
    let revision: UInt64
    let activity: WebActivityPayload
}

struct WebEventMessage: Sendable {
    let data: Data
    let revision: UInt64?
}

struct WebEventPayload: Sendable {
    let state: WebEventMessage
    let activity: WebEventMessage?
    let legacyState: WebEventMessage?
}
