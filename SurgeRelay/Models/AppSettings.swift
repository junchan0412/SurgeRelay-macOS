import Foundation

enum RefreshPolicy {
    static func isDue(lastUpdatedAt: Date?, intervalMinutes: Int, now: Date = .now) -> Bool {
        guard intervalMinutes > 0 else { return false }
        guard let lastUpdatedAt else { return true }
        return now.timeIntervalSince(lastUpdatedAt) >= Double(intervalMinutes * 60)
    }
}

struct GitHubSettings: Codable, Equatable, Sendable {
    var owner = "EEliberto"
    var repository = "Surge-Relay"
    var branch = "main"
    var directory = "modules"
    var publicBaseURL = ""
    var repositoryIsPrivate: Bool?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        owner = try container.decodeIfPresent(String.self, forKey: .owner) ?? "EEliberto"
        repository = try container.decodeIfPresent(String.self, forKey: .repository) ?? "Surge-Relay"
        branch = try container.decodeIfPresent(String.self, forKey: .branch) ?? "main"
        directory = try container.decodeIfPresent(String.self, forKey: .directory) ?? "modules"
        publicBaseURL = try container.decodeIfPresent(String.self, forKey: .publicBaseURL) ?? ""
        repositoryIsPrivate = try container.decodeIfPresent(Bool.self, forKey: .repositoryIsPrivate)
    }

    var isConfigured: Bool {
        validationMessage == nil
    }

    var validationMessage: String? {
        GitHubRepositoryValidator.validationMessage(owner: owner, repository: repository, branch: branch)
    }

    func rawURL(for fileName: String) -> URL? {
        guard isConfigured else { return nil }
        let components = [owner, repository, branch, directory, fileName]
            .filter { !$0.isEmpty }
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
        return URL(string: "https://raw.githubusercontent.com/\(components.joined(separator: "/"))")
    }

    func publicURL(for fileName: String) -> URL? {
        guard let repositoryIsPrivate else { return nil }
        guard repositoryIsPrivate else { return rawURL(for: fileName) }
        let base = publicBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { return nil }
        let path = fileName.split(separator: "/").map { component in
            String(component).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(component)
        }.joined(separator: "/")
        return URL(string: "\(base)/\(path)")
    }
}

enum GitHubRepositoryValidator {
    static func validationMessage(owner: String, repository: String, branch: String) -> String? {
        let owner = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        let repository = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let branch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidOwner(owner) else {
            return "GitHub owner 只能包含字母、数字和连字符，且不能以连字符开头或结尾。"
        }
        guard isValidRepository(repository) else {
            return "GitHub 仓库名只能包含字母、数字、点、下划线和连字符。"
        }
        guard isValidBranch(branch) else {
            return "GitHub branch 不能包含空白、控制字符、连续斜杠、..、@{、反斜杠，且不能以斜杠开头或结尾。"
        }
        return nil
    }

    static func validatedRepositoryPath(owner: String, repository: String) throws -> String {
        guard validationMessage(owner: owner, repository: repository, branch: "main") == nil else {
            throw RelayError.githubNotConfigured
        }
        return "\(encodedPathComponent(owner.trimmingCharacters(in: .whitespacesAndNewlines)))/\(encodedPathComponent(repository.trimmingCharacters(in: .whitespacesAndNewlines)))"
    }

    private static func isValidOwner(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?$"#, options: .regularExpression) != nil
    }

    private static func isValidRepository(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9._-]{1,100}$"#, options: .regularExpression) != nil
    }

    private static func isValidBranch(_ value: String) -> Bool {
        guard !value.isEmpty,
              value.count <= 255,
              !value.hasPrefix("/"),
              !value.hasSuffix("/"),
              !value.contains("//"),
              !value.contains(".."),
              !value.contains("@{"),
              !value.contains("\\"),
              !value.hasSuffix(".lock") else {
            return false
        }
        for scalar in value.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar.value < 0x20 || scalar.value == 0x7f {
                return false
            }
        }
        return value.split(separator: "/").allSatisfy { component in
            !component.isEmpty && !component.hasPrefix(".") && !component.hasSuffix(".lock")
        }
    }

    private static func encodedPathComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

struct ClientLocalStorage: Codable, Equatable, Sendable {
    var isEnabled = false
    var directory = ""
    var publishedRootDirectory: String?
    var publishedFilePaths: [String] = []

    private enum CodingKeys: String, CodingKey { case isEnabled, directory, publishedRootDirectory, publishedFilePaths }
}

extension ClientLocalStorage {
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        directory = try values.decodeIfPresent(String.self, forKey: .directory) ?? ""
        publishedRootDirectory = try values.decodeIfPresent(String.self, forKey: .publishedRootDirectory)
        publishedFilePaths = try values.decodeIfPresent([String].self, forKey: .publishedFilePaths) ?? []
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var favoriteCategories: [String] = []
    var moduleShortcuts = ModuleShortcuts()
    var savedModuleFilters: [SavedModuleFilter] = []
    // Kept only to find and remove files created by early development builds.
    var outputDirectory: String = AppSettings.defaultOutputDirectory
    var scriptHubModuleURL = AppSettings.defaultScriptHubModuleURL
    var legacyCombinedModuleFileName = "Surge-Relay.sgmodule"
    // Retained so existing settings decode cleanly during migration.
    var scriptHubBaseURL = "http://script.hub"
    var managedEngineFileName = "Script-Hub-Relay.sgmodule"
    var automaticallyUpdateScriptHub = true
    var refreshIntervalMinutes = 60
    var automaticallyUpdateOnLaunch = false
    var automaticallyPublish = true
    /// 监听本地模块来源文件，磁盘内容变化后自动重新转换并发布。
    var watchesLocalModuleChanges = true
    /// 本地模块文件在磁盘上被直接删除后自动同步移除（双目标模块仅取消本地存放）。
    var syncsLocalModuleDeletions = true
    var launchAtLogin = false
    var github = GitHubSettings()
    var githubToken = ""
    var storageMode: StorageMode = .local
    var publishToLocal = true
    var publishToGitHub = false
    var localModuleDirectory: String = AppSettings.defaultLocalModuleRootDirectory
    var localPublishedRootDirectory: String?
    var localPublishedFilePaths: [String] = []
    var localStorageByClient: [String: ClientLocalStorage] = [:]
    var githubPublishedRepositoryKey: String?
    var githubPublishedFilePaths: [String] = []
    var customModuleOutputFolders: [String] = []
    var webServerEnabled = false
    var webServerPort = 8787
    var webServerAllowRemoteAccess = false
    var appearancePreference: AppearancePreference = .system

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favoriteCategories = try container.decodeIfPresent([String].self, forKey: .favoriteCategories) ?? []
        moduleShortcuts = try container.decodeIfPresent(ModuleShortcuts.self, forKey: .moduleShortcuts) ?? ModuleShortcuts()
        savedModuleFilters = try container.decodeIfPresent([SavedModuleFilter].self, forKey: .savedModuleFilters) ?? []
        outputDirectory = try container.decodeIfPresent(String.self, forKey: .outputDirectory) ?? Self.defaultOutputDirectory
        scriptHubModuleURL = Self.normalizedScriptHubModuleURL(
            try container.decodeIfPresent(String.self, forKey: .scriptHubModuleURL)
        )
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        legacyCombinedModuleFileName = try container.decodeIfPresent(String.self, forKey: .legacyCombinedModuleFileName)
            ?? legacy.decodeIfPresent(String.self, forKey: .combinedModuleFileName) ?? "Surge-Relay.sgmodule"
        scriptHubBaseURL = try container.decodeIfPresent(String.self, forKey: .scriptHubBaseURL) ?? "http://script.hub"
        managedEngineFileName = try container.decodeIfPresent(String.self, forKey: .managedEngineFileName) ?? "Script-Hub-Relay.sgmodule"
        automaticallyUpdateScriptHub = try container.decodeIfPresent(Bool.self, forKey: .automaticallyUpdateScriptHub) ?? true
        refreshIntervalMinutes = try container.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes) ?? 60
        automaticallyUpdateOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .automaticallyUpdateOnLaunch) ?? false
        automaticallyPublish = try container.decodeIfPresent(Bool.self, forKey: .automaticallyPublish) ?? true
        watchesLocalModuleChanges = try container.decodeIfPresent(Bool.self, forKey: .watchesLocalModuleChanges) ?? true
        syncsLocalModuleDeletions = try container.decodeIfPresent(Bool.self, forKey: .syncsLocalModuleDeletions) ?? true
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        github = try container.decodeIfPresent(GitHubSettings.self, forKey: .github) ?? GitHubSettings()
        githubToken = try container.decodeIfPresent(String.self, forKey: .githubToken) ?? ""
        storageMode = try container.decodeIfPresent(StorageMode.self, forKey: .storageMode) ?? .local
        publishToLocal = try container.decodeIfPresent(Bool.self, forKey: .publishToLocal) ?? (storageMode == .local)
        publishToGitHub = try container.decodeIfPresent(Bool.self, forKey: .publishToGitHub) ?? (storageMode == .gitHub)
        localModuleDirectory = try container.decodeIfPresent(String.self, forKey: .localModuleDirectory) ?? Self.defaultLocalModuleRootDirectory
        localPublishedRootDirectory = try container.decodeIfPresent(String.self, forKey: .localPublishedRootDirectory)
        localPublishedFilePaths = try container.decodeIfPresent([String].self, forKey: .localPublishedFilePaths) ?? []
        localStorageByClient = try container.decodeIfPresent([String: ClientLocalStorage].self, forKey: .localStorageByClient) ?? [:]
        githubPublishedRepositoryKey = try container.decodeIfPresent(String.self, forKey: .githubPublishedRepositoryKey)
        githubPublishedFilePaths = try container.decodeIfPresent([String].self, forKey: .githubPublishedFilePaths) ?? []
        customModuleOutputFolders = try container.decodeIfPresent([String].self, forKey: .customModuleOutputFolders) ?? []
        webServerEnabled = try container.decodeIfPresent(Bool.self, forKey: .webServerEnabled) ?? false
        webServerPort = try container.decodeIfPresent(Int.self, forKey: .webServerPort) ?? 8787
        webServerAllowRemoteAccess = try container.decodeIfPresent(Bool.self, forKey: .webServerAllowRemoteAccess) ?? false
        appearancePreference = try container.decodeIfPresent(AppearancePreference.self, forKey: .appearancePreference) ?? .system
    }

    private enum LegacyKeys: String, CodingKey { case combinedModuleFileName }

    func localStorage(for format: ModuleOutputFormat) -> ClientLocalStorage {
        if format == .surge {
            return ClientLocalStorage(isEnabled: localStorageByClient[format.rawValue]?.isEnabled ?? true,
                directory: localModuleDirectory, publishedRootDirectory: localPublishedRootDirectory,
                publishedFilePaths: localPublishedFilePaths)
        }
        return localStorageByClient[format.rawValue] ?? ClientLocalStorage()
    }

    mutating func setLocalStorage(_ storage: ClientLocalStorage, for format: ModuleOutputFormat) {
        if format == .surge {
            localModuleDirectory = storage.directory
            localPublishedRootDirectory = storage.publishedRootDirectory
            localPublishedFilePaths = storage.publishedFilePaths
            localStorageByClient[format.rawValue] = ClientLocalStorage(isEnabled: storage.isEnabled)
        } else {
            localStorageByClient[format.rawValue] = storage
        }
    }

    func localModuleDirectory(for format: ModuleOutputFormat) -> String {
        localStorage(for: format).directory
    }

    func isLocalPublishingEnabled(for format: ModuleOutputFormat) -> Bool {
        publishToLocal && localStorage(for: format).isEnabled
    }

    mutating func separateLegacyLocalPublishedFiles(modules: [RelayModule]) {
        guard localStorageByClient.isEmpty, !localPublishedFilePaths.isEmpty else { return }
        var pathsByClient: [ModuleOutputFormat: [String]] = [:]
        for path in localPublishedFilePaths {
            let identity = LocalSourcePathResolver.pathIdentity(path)
            let parts = path.split(separator: "/")
            let assetID = parts.count > 2 && parts[0] == "assets" ? UUID(uuidString: String(parts[1])) : nil
            let owner = modules.first {
                LocalSourcePathResolver.pathIdentity($0.publishedRelativePath) == identity || $0.id == assetID
            }
            pathsByClient[owner?.outputFormat ?? .surge, default: []].append(path)
        }
        let previousRoot = localPublishedRootDirectory
        localPublishedFilePaths = pathsByClient[.surge] ?? []
        for (format, paths) in pathsByClient where format != .surge {
            localStorageByClient[format.rawValue] = ClientLocalStorage(isEnabled: false,
                publishedRootDirectory: previousRoot, publishedFilePaths: paths)
        }
        localStorageByClient[ModuleOutputFormat.surge.rawValue] = ClientLocalStorage(isEnabled: true)
    }

    static var defaultOutputDirectory: String {
        defaultConfigurationDirectory
    }

    static var defaultConfigurationDirectory: String {
        if AppRuntimeOptions.isUIQAMode { return AppRuntimeOptions.uiQADirectory.appending(path: "Configuration").path }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/iCloud~com~nssurge~inc/Documents/Surge Relay", directoryHint: .isDirectory)
            .path
    }

    static var defaultLocalModuleRootDirectory: String {
        if AppRuntimeOptions.isUIQAMode { return AppRuntimeOptions.uiQADirectory.appending(path: "Modules").path }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/iCloud~com~nssurge~inc", directoryHint: .isDirectory)
            .path
    }

    static let defaultScriptHubModuleURL = "https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/6b4fb62240629d2fc66b08bc271f8c1f83a5dcd1/modules/script-hub.surge.sgmodule"

    static func normalizedScriptHubModuleURL(_ value: String?) -> String {
        guard let value else { return defaultScriptHubModuleURL }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultScriptHubModuleURL }
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "raw.githubusercontent.com" else {
            return trimmed
        }
        let components = url.path.split(separator: "/").map(String.init)
        guard components.count >= 4 else { return trimmed }
        let owner = components[0].lowercased()
        let repository = components[1].lowercased()
        let revision = components[2].lowercased()
        let modulePath = components.dropFirst(3).joined(separator: "/")
        let floatingRevisions = ["main", "master", "head"]
        guard owner == "script-hub-org",
              repository == "script-hub",
              modulePath == "modules/script-hub.surge.sgmodule",
              floatingRevisions.contains(revision) else {
            return trimmed
        }
        return defaultScriptHubModuleURL
    }

}

enum StorageMode: String, Codable, Sendable {
    case local
    case gitHub
}

/// 用户可选的界面外观：跟随系统、强制浅色、强制深色。
enum AppearancePreference: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

struct ScriptHubUpstreamState: Codable, Equatable, Sendable {
    var revision: String?
    var sourceDescription: String?
    var upstreamRevision: String?
    var scriptHashes: [String: String] = [:]
    var lastCheckedAt: Date?
    var lastUpdatedAt: Date?
    var lastError: String?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        revision = try container.decodeIfPresent(String.self, forKey: .revision)
        sourceDescription = try container.decodeIfPresent(String.self, forKey: .sourceDescription)
        upstreamRevision = try container.decodeIfPresent(String.self, forKey: .upstreamRevision)
        scriptHashes = try container.decodeIfPresent([String: String].self, forKey: .scriptHashes) ?? [:]
        lastCheckedAt = try container.decodeIfPresent(Date.self, forKey: .lastCheckedAt)
        lastUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastUpdatedAt)
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
    }
}
