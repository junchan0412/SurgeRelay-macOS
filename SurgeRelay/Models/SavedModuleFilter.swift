import Foundation

struct SavedModuleFilter: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var category: String?
    var format: ModuleOutputFormat?
    var storage: ModuleStorageLocation?
    var state: ModuleUpdateState?
    var preset = ModuleFilter.all
    var query = ""

    var summary: String {
        [category, format?.title, storage?.title, state?.title].compactMap { $0 }.joined(separator: " · ")
    }

    func matches(_ module: RelayModule) -> Bool {
        (category.map { module.category == $0 } ?? true) &&
        (format.map { module.outputFormat == $0 } ?? true) &&
        (storage.map { module.storageTargets.contains($0) } ?? true) &&
        (state.map { module.state == $0 } ?? true)
    }
}

struct ModuleShortcuts: Codable, Equatable, Sendable {
    var search = "k"
    var add = "n"
    var refresh = "r"
    var workspace = "j"
    static let keys = Array("bdijknrtu").map(String.init)
    var valid: Bool {
        let assigned = Set([search, add, refresh, workspace])
        return assigned.count == 4 && assigned.isSubset(of: Self.keys)
    }
}

struct ModuleBatchEdit: Codable, Sendable {
    var category: String?
    var format: ModuleOutputFormat?
    var targets: Set<ModuleStorageLocation>?
    var interval: Int?

    func draft(for module: RelayModule) throws -> ModuleDraft {
        var draft = ModuleDraft(module: module)
        if let category { draft.category = category }
        if let format, format != module.outputFormat {
            guard URL(string: module.sourceURL)?.isFileURL != true else {
                throw RelayError.invalidOutput("\(module.name) 使用本地源文件，请单独编辑输出客户端。")
            }
            draft.outputFormat = format
            draft.outputFileName = (module.outputFileName as NSString).deletingPathExtension
        }
        if let targets { draft.storageTargets = targets }
        if let interval {
            guard (-1...10080).contains(interval) else { throw RelayError.invalidOutput("刷新间隔无效。") }
            draft.refreshIntervalMinutes = interval == -1 ? nil : interval
        }
        if let error = draft.validationMessage { throw RelayError.invalidOutput(error) }
        return draft
    }
}

extension ModuleDraft {
    static func copySettings(of module: RelayModule) -> Self {
        var draft = ModuleDraft(module: module)
        draft.name = ""
        draft.sourceURL = ""
        draft.outputFileName = ""
        draft.iconURL = ""
        draft.moduleDescription = ""
        draft.sourceFormat = .automatic
        return draft
    }

    func duplicate(in modules: [RelayModule]) -> RelayModule? {
        let source = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        let path = LocalSourcePathResolver.pathIdentity(publishedRelativePath())
        return modules.first { ModuleSourceIdentity.matches($0.updateSourceURL, source) || ModuleSourceIdentity.matches($0.sourceURL, source) }
            ?? modules.first { LocalSourcePathResolver.pathIdentity($0.publishedRelativePath) == path }
    }
}

extension Notification.Name {
    static let relayFocusSearch = Self("relay.focusSearch")
    static let relayAddModule = Self("relay.addModule")
}

struct ModuleRunSummary {
    var total = 0
    var completed = 0
    var failed: [UUID] = []
    mutating func record(_ outcome: ModuleUpdateOutcome) {
        completed += 1
        if outcome.failures > 0 { failed.append(outcome.moduleID) }
    }
}

struct PublishCheck: Identifiable {
    let id = UUID()
    let selected: Set<UUID>?
}

extension PublishCheck {
    func problem(_ item: RelayModule, settings: AppSettings) -> String? {
        if let reason = ModuleDraft(module: item).validationMessage { return reason }
        if selected != nil && item.hasLocalStorageTarget && (!settings.isLocalPublishingEnabled(for: item.outputFormat) || settings.localModuleDirectory(for: item.outputFormat).isEmpty) { return "请开启本地发布并设置客户端目录" }
        if item.hasGitHubStorageTarget && (!settings.publishToGitHub || !settings.github.isConfigured) { return "请检查 GitHub 发布设置" }
        if item.contentHash == nil { return "暂无缓存，请先更新模块" }
        return nil
    }

    static func duplicates(_ rows: [RelayModule], settings: AppSettings, githubOnly: Bool) -> Set<UUID> {
        var owners = [String: UUID]()
        var conflicts = Set<UUID>()
        for item in rows {
            let path = LocalSourcePathResolver.pathIdentity(item.publishedRelativePath)
            var keys = item.hasGitHubStorageTarget ? ["github/" + path] : []
            if !githubOnly && item.hasLocalStorageTarget {
                let root = settings.localModuleDirectory(for: item.outputFormat)
                keys.append("local/" + (LocalSourcePathResolver.canonicalDirectoryURL(for: root)?.path ?? root) + "/" + path)
            }
            for key in keys {
                if let previous = owners[key] { conflicts.formUnion([item.id, previous]) }
                owners[key] = item.id
            }
        }
        return conflicts
    }
}

/// Only portable preferences are encoded. Secrets and managed file manifests never enter the archive.
struct WorkspacePreferences: Codable, Equatable, Sendable {
    var version = 1
    var appearance: AppearancePreference
    var interval: Int
    var onLaunch: Bool
    var shortcuts: ModuleShortcuts
    var tags: [String]
    var filters: [SavedModuleFilter]
    var templates: [ModuleTemplate]

    init(settings: AppSettings, templates: [ModuleTemplate]) {
        appearance = settings.appearancePreference
        interval = settings.refreshIntervalMinutes
        onLaunch = settings.automaticallyUpdateOnLaunch
        shortcuts = settings.moduleShortcuts
        tags = settings.favoriteCategories
        filters = settings.savedModuleFilters
        self.templates = templates
    }

    func validate() throws {
        guard version == 1, (0...10080).contains(interval), shortcuts.valid,
              Set(tags).count == tags.count, tags.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(filters.map(\.id)).count == filters.count, Set(templates.map(\.id)).count == templates.count else {
            throw RelayError.invalidOutput("备份版本或配置无效。")
        }
    }

    func differences(from old: Self) -> [String] {
        var changes: [String] = []
        func compare<T: Equatable>(_ label: String, _ value: T, _ previous: T?) {
            let action = previous == nil ? "新增" : value == previous ? "跳过" : "覆盖"
            changes.append(action + " · " + label)
        }
        compare("外观 · \(appearance.rawValue)", appearance, old.appearance)
        compare("刷新间隔 · \(interval) 分钟", interval, old.interval)
        compare("启动更新 · \(onLaunch ? "开启" : "关闭")", onLaunch, old.onLaunch)
        compare("键盘快捷键", shortcuts, old.shortcuts)
        for tag in tags { compare("标签 · " + tag, tag, old.tags.first { $0 == tag }) }
        for item in filters { compare("筛选 · " + item.name, item, old.filters.first { $0.id == item.id }) }
        for item in templates { compare("模板 · " + item.name, item, old.templates.first { $0.id == item.id }) }
        return changes
    }

    func merge(into settings: inout AppSettings, templates existing: inout [ModuleTemplate]) throws {
        try validate()
        settings.appearancePreference = appearance
        settings.refreshIntervalMinutes = interval
        settings.automaticallyUpdateOnLaunch = onLaunch
        settings.moduleShortcuts = shortcuts
        settings.favoriteCategories += tags.filter { !settings.favoriteCategories.contains($0) }
        for item in filters {
            if let i = settings.savedModuleFilters.firstIndex(where: { $0.id == item.id }) { settings.savedModuleFilters[i] = item }
            else { settings.savedModuleFilters.append(item) }
        }
        for item in templates {
            if let i = existing.firstIndex(where: { $0.id == item.id }) { existing[i] = item }
            else { existing.append(item) }
        }
    }
}
