import Foundation

/// 一个可以直接从磁盘刷新的本地 `file://` 模块来源。
struct LocalModuleSourceFile: Identifiable, Equatable, Sendable {
    var moduleID: UUID
    var url: URL
    /// 上一次同步时记录的来源内容哈希；为 nil 表示尚未记录过。
    var recordedContentHash: String?

    var id: UUID { moduleID }
}

/// 磁盘上的本地模块文件被外部删除后的同步动作。
enum ExternalLocalDeletionAction: Equatable, Sendable {
    /// 仅本地存放的模块：直接从管理列表移除并清理缓存。
    case removeModule
    /// 本地 + GitHub 双目标模块：取消本地存放并保留 GitHub 目标。
    case removeLocalTarget
}

/// 检测到某个已受管或已存在的本地模块文件在磁盘上消失。
struct ExternalLocalModuleDeletion: Equatable, Sendable {
    var moduleID: UUID
    var moduleName: String
    var outputFormat: ModuleOutputFormat
    var relativePath: String
    var deletedPath: String
    var isSelfAuthoredSource: Bool
    var action: ExternalLocalDeletionAction
}

/// 本地来源文件在磁盘上发生改动后的自动同步决策。
///
/// 这些规则和 `SourceRevisionService.check(_:)` 使用同一个判据（来源内容的
/// sha256），因此监听到的改动集合与随后 `updateAll(only:)` 的实际转换结果一致。
enum LocalSourceSyncPlanner {
    /// 单次扫描允许读取的来源文件大小上限，与来源检查保持一致。
    static let maximumSourceFileBytes = 20 * 1024 * 1024

    static func includesFile(_ url: URL, changedPaths: Set<String>) -> Bool {
        let filePath = LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(url.standardizedFileURL.path))
        return changedPaths.contains { path in
            let eventPath = LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(path))
            return filePath == eventPath || filePath.hasPrefix(eventPath.hasSuffix("/") ? eventPath : eventPath + "/")
        }
    }

    /// 可以从本地文件刷新的模块来源。
    ///
    /// 只有“转换前来源”本身就是本地文件的模块才在此列：带 Script-Hub
    /// `#SUBSCRIBED` 的本地模块其更新来源是远程地址，本地输出编辑另按文件事件同步。
    static func sourceFiles(in modules: [RelayModule], includesManualOnly: Bool = false) -> [LocalModuleSourceFile] {
        modules.compactMap { module in
            guard includesManualOnly || module.refreshIntervalMinutes != 0 else { return nil }
            guard let url = URL(string: module.updateSourceURL), url.isFileURL else { return nil }
            return LocalModuleSourceFile(
                moduleID: module.id,
                url: url.standardizedFileURL,
                recordedContentHash: module.sourceContentHash
            )
        }
    }

    /// 需要递归监听的目录：本地模块根目录，加上根目录之外的来源文件所在目录。
    ///
    /// FSEvents 默认递归监听，因此父目录已经覆盖的路径会被剔除，避免重复回调。
    static func watchedDirectories(
        modules: [RelayModule],
        localModuleDirectory: String
    ) -> [String] {
        watchedDirectories(modules: modules, localModuleDirectories: [localModuleDirectory])
    }

    static func watchedDirectories(modules: [RelayModule], localModuleDirectories: [String]) -> [String] {
        var candidates: [String] = []
        for path in localModuleDirectories {
            let root = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !root.isEmpty { candidates.append(URL(filePath: root, directoryHint: .isDirectory).standardizedFileURL.path) }
        }
        for source in sourceFiles(in: modules, includesManualOnly: true) {
            candidates.append(source.url.deletingLastPathComponent().standardizedFileURL.path)
        }
        return minimalDirectorySet(candidates.map(canonicalDirectoryPath))
    }

    /// 目录或文件的规范路径。
    ///
    /// FSEvents 只监听字面路径：经过符号链接的路径（例如 `/tmp`）注册后收不到任何
    /// 事件。`URL.resolvingSymlinksInPath()` 在 macOS 上会把 `/private/tmp` 反向
    /// 折叠回 `/tmp`，所以这里直接用 `realpath`；叶节点已被删除时沿最近存在的祖先
    /// 目录解析符号链接，确保删除事件的路径匹配仍能命中。
    static func canonicalDirectoryPath(_ path: String) -> String {
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        var current = URL(filePath: path).standardizedFileURL
        var trailing: [String] = []
        while current.path != "/" {
            let component = current.lastPathComponent
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path else { break }
            trailing.append(component)
            current = parent
            if let resolved = realpath(current.path, nil) {
                defer { free(resolved) }
                var url = URL(filePath: String(cString: resolved), directoryHint: .isDirectory)
                for item in trailing.reversed() {
                    url.append(path: item)
                }
                return url.path
            }
        }
        return path
    }

    /// 去重并剔除被其他候选目录包含的路径。
    static func minimalDirectorySet(_ paths: [String]) -> [String] {
        let normalized = Set(paths.map { path -> String in
            path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }).filter { !$0.isEmpty }
        return normalized
            .filter { path in
                !normalized.contains { other in
                    other != path && path.hasPrefix(other == "/" ? "/" : other + "/")
                }
            }
            .sorted()
    }

    /// 读取来源文件的当前内容哈希。文件缺失、无法读取或体积超限时记为 nil。
    static func contentHashes(for sourceFiles: [LocalModuleSourceFile]) -> [UUID: String] {
        var hashes: [UUID: String] = [:]
        for source in sourceFiles {
            guard let data = try? Data(contentsOf: source.url),
                  !data.isEmpty,
                  data.count <= maximumSourceFileBytes else { continue }
            hashes[source.moduleID] = data.sha256String
        }
        return hashes
    }

    /// 磁盘内容与上次记录不一致、需要重新转换的模块。
    static func changedModuleIDs(
        sourceFiles: [LocalModuleSourceFile],
        currentHashes: [UUID: String]
    ) -> Set<UUID> {
        var changed: Set<UUID> = []
        for source in sourceFiles {
            guard let currentHash = currentHashes[source.moduleID] else { continue }
            if currentHash != source.recordedContentHash {
                changed.insert(source.moduleID)
            }
        }
        return changed
    }

    static func detectedStatus(changedCount: Int, firstModuleName: String?) -> String {
        guard changedCount > 0 else { return "本地模块文件没有变化" }
        if changedCount == 1, let firstModuleName {
            return "检测到 \(firstModuleName) 的本地文件已修改，正在同步…"
        }
        return "检测到 \(changedCount) 个本地模块文件已修改，正在同步…"
    }

    static func deletionSyncStatus(removedCount: Int, unlinkedCount: Int, firstModuleName: String?) -> String {
        if removedCount > 0, unlinkedCount > 0 {
            return "已同步处理磁盘删除：移除 \(removedCount) 个本地模块，\(unlinkedCount) 个双目标模块已取消本地存放"
        }
        if removedCount == 1, let firstModuleName {
            return "检测到 \(firstModuleName) 的本地文件已删除，已同步移除模块"
        }
        if removedCount > 0 {
            return "检测到 \(removedCount) 个本地模块文件已删除，已同步移除"
        }
        if unlinkedCount == 1, let firstModuleName {
            return "检测到 \(firstModuleName) 的本地文件已删除，已同步取消本地存放（保留 GitHub 目标）"
        }
        if unlinkedCount > 0 {
            return "检测到 \(unlinkedCount) 个双目标模块的本地文件已删除，已同步取消本地存放"
        }
        return "本地模块文件没有变化"
    }

    /// 确认根目录实际存在且可读，防止外置磁盘未挂载或 iCloud 容器暂不可用时误删模块。
    static func isReadableDirectory(_ path: String, fileManager: FileManager = .default) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: trimmed, isDirectory: &isDirectory), isDirectory.boolValue else {
            return false
        }
        return fileManager.isReadableFile(atPath: trimmed)
    }

    /// 检查磁盘上是否存在该路径的文件项（包含失效符号链接，避免把符号链接误判为已删除）。
    static func diskItemExists(at fileURL: URL, fileManager: FileManager = .default) -> Bool {
        if fileManager.fileExists(atPath: fileURL.path) { return true }
        return (try? fileManager.attributesOfItem(atPath: fileURL.path)) != nil
    }

    /// 检查是否存在 iCloud Drive “优化 Mac 储存空间”留下的 `.filename.icloud` 占位符。
    static func hasICloudEvictedPlaceholder(for fileURL: URL, fileManager: FileManager = .default) -> Bool {
        let fileName = fileURL.lastPathComponent
        guard !fileName.isEmpty else { return false }
        let placeholder = fileURL.deletingLastPathComponent().appending(path: ".\(fileName).icloud")
        return fileManager.fileExists(atPath: placeholder.path)
    }

    /// 判断模块的当前本地输出路径是否曾经确实存在于该根目录下，避免将新建或刚改目录的模块误判为“已被外部删除”。
    static func wasPreviouslyPresentLocally(
        module: RelayModule,
        rootDirectoryPath: String,
        publishedRootDirectory: String?,
        publishedFilePaths: [String]
    ) -> Bool {
        guard let fileURL = LocalSourcePathResolver.fileURL(
            relativePath: module.publishedRelativePath,
            rootDirectoryPath: rootDirectoryPath
        ) else {
            return false
        }
        let targetIdentity = LocalSourcePathResolver.pathIdentity(module.publishedRelativePath)
        if let publishedRootDirectory,
           let previousRoot = LocalSourcePathResolver.canonicalDirectoryURL(for: publishedRootDirectory),
           let targetRoot = LocalSourcePathResolver.canonicalDirectoryURL(for: rootDirectoryPath),
           previousRoot == targetRoot,
           publishedFilePaths.contains(where: { LocalSourcePathResolver.pathIdentity($0) == targetIdentity }) {
            return true
        }
        let canonicalTarget = LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(fileURL.standardizedFileURL.path))
        if let observed = module.observedLocalFilePath,
           LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(observed)) == canonicalTarget {
            return true
        }
        if let sourceURL = URL(string: module.updateSourceURL), sourceURL.isFileURL,
           module.sourceContentHash != nil,
           LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(sourceURL.standardizedFileURL.path)) == canonicalTarget {
            return true
        }
        // 兼容 3.7.0 之前已通过“本地模块扫描”导入、但尚未触发过重新导出的仅本地模块。
        if module.storageTargets == [.local],
           module.lastUpdatedAt != nil,
           module.sourceContentHash != nil,
           module.lastConvertedOutputFormat == module.outputFormat,
           module.pendingLocalOutputRetirements.isEmpty,
           let localRelative = module.localStorageRelativePath,
           LocalSourcePathResolver.pathIdentity(localRelative) == targetIdentity {
            return true
        }
        return false
    }

    /// 检测已在磁盘上被外部删除的本地模块；目录不可读或存在 iCloud 占位符时一律跳过防误删。
    static func externalDeletions(
        modules: [RelayModule],
        settings: AppSettings,
        changedPaths: Set<String>? = nil,
        moduleIDs: Set<UUID>? = nil,
        fileManager: FileManager = .default
    ) -> [ExternalLocalModuleDeletion] {
        var result: [ExternalLocalModuleDeletion] = []
        var readableDirectoryCache: [String: Bool] = [:]
        func directoryIsReadable(_ path: String) -> Bool {
            if let cached = readableDirectoryCache[path] { return cached }
            let readable = isReadableDirectory(path, fileManager: fileManager)
            readableDirectoryCache[path] = readable
            return readable
        }

        for module in modules {
            if let moduleIDs, !moduleIDs.contains(module.id) { continue }
            var handledByLocalTarget = false
            if module.hasLocalStorageTarget {
                let storage = settings.localStorage(for: module.outputFormat)
                let root = storage.directory.trimmingCharacters(in: .whitespacesAndNewlines)
                if storage.isEnabled,
                   directoryIsReadable(root),
                   let fileURL = LocalSourcePathResolver.fileURL(relativePath: module.publishedRelativePath, rootDirectoryPath: root) {
                    handledByLocalTarget = true
                    let matchesChangedPaths = changedPaths.map { $0.isEmpty || includesFile(fileURL, changedPaths: $0) } ?? true
                    if matchesChangedPaths,
                       wasPreviouslyPresentLocally(
                        module: module,
                        rootDirectoryPath: root,
                        publishedRootDirectory: storage.publishedRootDirectory,
                        publishedFilePaths: storage.publishedFilePaths
                       ),
                       !diskItemExists(at: fileURL, fileManager: fileManager),
                       !hasICloudEvictedPlaceholder(for: fileURL, fileManager: fileManager) {
                        let sourceURL = URL(string: module.updateSourceURL)
                        let isSelfAuthored = sourceURL?.isFileURL == true &&
                            LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(sourceURL!.standardizedFileURL.path))
                                == LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(fileURL.standardizedFileURL.path))
                        result.append(ExternalLocalModuleDeletion(
                            moduleID: module.id,
                            moduleName: module.name,
                            outputFormat: module.outputFormat,
                            relativePath: module.publishedRelativePath,
                            deletedPath: fileURL.path,
                            isSelfAuthoredSource: isSelfAuthored,
                            action: module.hasGitHubStorageTarget ? .removeLocalTarget : .removeModule
                        ))
                        continue
                    }
                }
            }

            // 根目录之外的自写本地 file:// 来源文件被直接删除时，仅本地模块同样同步移除。
            if module.storageTargets == [.local],
               let sourceURL = URL(string: module.updateSourceURL),
               sourceURL.isFileURL,
               module.sourceContentHash != nil {
                if handledByLocalTarget {
                    let root = settings.localModuleDirectory(for: module.outputFormat)
                    if let outputURL = LocalSourcePathResolver.fileURL(relativePath: module.publishedRelativePath, rootDirectoryPath: root),
                       LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(outputURL.standardizedFileURL.path))
                        == LocalSourcePathResolver.pathIdentity(canonicalDirectoryPath(sourceURL.standardizedFileURL.path)) {
                        continue
                    }
                }
                let parentPath = sourceURL.deletingLastPathComponent().standardizedFileURL.path
                let matchesChangedPaths = changedPaths.map { $0.isEmpty || includesFile(sourceURL, changedPaths: $0) } ?? true
                if directoryIsReadable(parentPath),
                   matchesChangedPaths,
                   !diskItemExists(at: sourceURL, fileManager: fileManager),
                   !hasICloudEvictedPlaceholder(for: sourceURL, fileManager: fileManager) {
                    result.append(ExternalLocalModuleDeletion(
                        moduleID: module.id,
                        moduleName: module.name,
                        outputFormat: module.outputFormat,
                        relativePath: module.publishedRelativePath,
                        deletedPath: sourceURL.path,
                        isSelfAuthoredSource: true,
                        action: .removeModule
                    ))
                }
            }
        }
        return result
    }
}
