import Foundation

enum LocalModuleFolderScanner {
    static func folders(
        in rootDirectoryPath: String,
        excluding excludedDirectories: [URL] = [],
        including candidateFolders: [String] = []
    ) throws -> [String] {
        let trimmedPath = rootDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else { return [] }

        guard let root = LocalSourcePathResolver.canonicalDirectoryURL(for: trimmedPath) else { return [] }
        let excludedPaths = excludedDirectories.map {
            $0.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
        }
        guard !isExcluded(root, paths: excludedPaths) else { return [] }
        let resourceKeys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
              ) else {
            return []
        }

        var values = Set<String>()
        for case let url as URL in enumerator {
            guard !isExcluded(url, paths: excludedPaths) else {
                enumerator.skipDescendants()
                continue
            }
            guard let resourceValues = try? url.resourceValues(forKeys: resourceKeys),
                  resourceValues.isDirectory == true,
                  resourceValues.isPackage != true,
                  resourceValues.isSymbolicLink != true else {
                enumerator.skipDescendants()
                continue
            }
            guard let relativePath = LocalSourcePathResolver.relativePath(
                forSourceURL: url.absoluteString,
                rootDirectoryPath: root.path
            ) else { continue }
            let folder = ModuleOutputFolder.normalized(relativePath)
            if !folder.isEmpty { values.insert(folder) }
        }
        for candidate in candidateFolders {
            let folder = ModuleOutputFolder.normalized(candidate)
            if !folder.isEmpty,
               isUsableFolder(folder, root: root, excludedPaths: excludedPaths) {
                values.insert(folder)
            }
        }
        return values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func isUsableFolder(
        _ folder: String,
        in rootDirectoryPath: String,
        excluding excludedDirectories: [URL] = []
    ) -> Bool {
        guard let root = LocalSourcePathResolver.canonicalDirectoryURL(for: rootDirectoryPath) else { return false }
        let excludedPaths = excludedDirectories.map {
            $0.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
        }
        return isUsableFolder(folder, root: root, excludedPaths: excludedPaths)
    }

    private static func isUsableFolder(_ folder: String, root: URL, excludedPaths: [String]) -> Bool {
        let components = ModuleOutputFolder.components(folder)
        let destination = root.appending(path: components.joined(separator: "/"), directoryHint: .isDirectory)
        guard !isExcluded(destination, paths: excludedPaths),
              components.allSatisfy({ !$0.hasPrefix(".") }) else { return false }
        var directory = root
        for index in 0...components.count {
            if index > 0 { directory.append(path: components[index - 1], directoryHint: .isDirectory) }
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
                guard attributes[.type] as? FileAttributeType == .typeDirectory,
                      (try directory.resourceValues(forKeys: [.isPackageKey])).isPackage != true else { return false }
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return true
            } catch {
                return false
            }
        }
        return true
    }

    private static func isExcluded(_ url: URL, paths: [String]) -> Bool {
        let path = url.standardizedFileURL.path
        return paths.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }
}

struct LocalModuleMetadataSnapshot: Equatable, Sendable {
    var localStorageRelativePath: String
    var scriptHubSubscription: ScriptHubSubscriptionInfo?
}

enum LocalModuleMetadataReader {
    static func snapshot(
        for module: RelayModule,
        rootDirectoryPath: String
    ) -> LocalModuleMetadataSnapshot? {
        guard module.hasLocalStorageTarget,
              let relativePath = module.localStorageRelativePath,
              let fileURL = fileURL(relativePath: relativePath, rootDirectoryPath: rootDirectoryPath),
              let data = try? SourceRevisionService.readLocalSource(fileURL),
              let content = String(data: data, encoding: .utf8) else {
            return nil
        }
        guard let realRelativePath = LocalSourcePathResolver.relativePath(
            forSourceURL: fileURL.absoluteString,
            rootDirectoryPath: rootDirectoryPath
        ) else { return nil }
        return LocalModuleMetadataSnapshot(
            localStorageRelativePath: realRelativePath,
            scriptHubSubscription: ModuleMetadataParser.scriptHubSubscription(in: content)
        )
    }

    private static func fileURL(relativePath: String, rootDirectoryPath: String) -> URL? {
        let trimmedRoot = rootDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRoot.isEmpty,
              let candidate = LocalSourcePathResolver.fileURL(
                relativePath: relativePath,
                rootDirectoryPath: trimmedRoot
              ),
              LocalModuleScanner.supportedFileExtensions.contains(candidate.pathExtension.lowercased()) else {
            return nil
        }
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate }

        let directory = candidate.deletingLastPathComponent()
        guard let siblings = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let expectedIdentity = fileNameIdentity(candidate.lastPathComponent)
        let matches = siblings.filter { url in
            url.pathExtension.lowercased() == candidate.pathExtension.lowercased()
                && fileNameIdentity(url.lastPathComponent) == expectedIdentity
                && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        guard matches.count == 1 else { return nil }
        return LocalSourcePathResolver.relativePath(
            forSourceURL: matches[0].absoluteString,
            rootDirectoryPath: trimmedRoot
        ) != nil ? matches[0].standardizedFileURL.resolvingSymlinksInPath() : nil
    }

    private static func fileNameIdentity(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()
    }
}

struct LocalModuleScanCandidate: Identifiable, Hashable, Sendable {
    var relativePath: String
    var localStorageRelativePath: String
    var sourceURL: String
    var sourceFormat: ModuleSourceFormat
    var name: String
    var outputFileName: String
    var category: String
    var outputFolder: String
    var scriptHubOptions: ScriptHubOptions
    var scriptHubSubscription: ScriptHubSubscriptionInfo?
    var sourceContentHash: String?
    var rootDirectoryPath: String? = nil
    var outputFormat: ModuleOutputFormat = .surge
    var wasManagedPublishedOutput: Bool = false
    var managedPublishedRelativePath: String? = nil

    var id: String { outputFormat == .surge ? relativePath : outputFormat.rawValue + ":" + relativePath }

    var initialSource: ModuleInitialSource {
        ModuleInitialSource.resolved(
            subscription: scriptHubSubscription,
            sourceURL: sourceURL,
            sourceFormat: sourceFormat
        )
    }

    var relationshipSummary: String {
        "\(ModuleStorageLocation.local.title) · \(initialSource.title) · \(outputFormat.title)"
    }
}

struct LocalModuleScanSkippedFile: Identifiable, Hashable, Sendable {
    var relativePath: String
    var reason: String

    var id: String { "\(relativePath)-\(reason)" }
}

struct LocalModuleScanReport: Sendable {
    var candidates: [LocalModuleScanCandidate]
    var skippedFiles: [LocalModuleScanSkippedFile]
}

struct LocalModuleImportSourceSnapshot: Sendable {
    var candidate: LocalModuleScanCandidate
    var fileURL: URL
    var data: Data
    var content: String
}

enum LocalModuleScanner {
    static let supportedFileExtensions: Set<String> = ["sgmodule", "module", "plugin", "lpx", "conf", "stoverride"]

    private static func outputFormat(for fileURL: URL, subscription: ScriptHubSubscriptionInfo?) -> ModuleOutputFormat? {
        switch fileURL.pathExtension.lowercased() {
        case "sgmodule", "module":
            return subscription?.target == "shadowrocket-module" ? .shadowrocket : .surge
        case "plugin", "lpx": return .loon
        case "conf": return .quantumultX
        case "stoverride": return subscription == nil ? nil : .stash
        default: return nil
        }
    }

    static func accepts(_ fileURL: URL, outputFormat: ModuleOutputFormat) -> Bool {
        let suffix = fileURL.pathExtension.lowercased()
        if outputFormat.usesSurgeSyntax { return ["sgmodule", "module"].contains(suffix) }
        switch outputFormat {
        case .loon: return ["plugin", "lpx"].contains(suffix)
        case .quantumultX: return suffix == "conf"
        case .stash: return suffix == "stoverride"
        default: return false
        }
    }

    private static func isConfiguration(_ content: String, fileURL: URL) -> Bool {
        guard fileURL.pathExtension.lowercased() == "conf" else { return false }
        let configurationSections: Set<String> = [
            "[general]", "[proxy]", "[proxy group]", "[module]",
            "[dns]", "[server_local]", "[server_remote]", "[policy]"
        ]
        return content.components(separatedBy: .newlines).contains {
            configurationSections.contains($0.trimmingCharacters(in: .whitespaces).lowercased())
        }
    }

    private static func hasOriginalManagedOutput(
        at relativePath: String,
        rootDirectoryPath: String
    ) -> Bool {
        guard let originalURL = LocalSourcePathResolver.fileURL(relativePath: relativePath,
            rootDirectoryPath: rootDirectoryPath),
              (try? originalURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let data = try? SourceRevisionService.readLocalSource(originalURL) else { return false }
        return ManagedPublishedFile.isManaged(data, relativePath: relativePath)
    }

    static func snapshotForImport(
        _ candidate: LocalModuleScanCandidate,
        rootDirectoryPath: String,
        outputFormat expectedOutputFormat: ModuleOutputFormat? = nil
    ) throws -> LocalModuleImportSourceSnapshot {
        if let scannedRoot = candidate.rootDirectoryPath,
           LocalSourcePathResolver.canonicalDirectoryURL(for: scannedRoot) !=
            LocalSourcePathResolver.canonicalDirectoryURL(for: rootDirectoryPath) {
            throw RelayError.invalidOutput("本地模块根目录已改变，请重新扫描")
        }
        guard let fileURL = LocalSourcePathResolver.fileURL(
            relativePath: candidate.localStorageRelativePath,
            rootDirectoryPath: rootDirectoryPath
        ), supportedFileExtensions.contains(fileURL.pathExtension.lowercased()),
              (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let relativePath = LocalSourcePathResolver.relativePath(
                forSourceURL: fileURL.absoluteString,
                rootDirectoryPath: rootDirectoryPath
              ), LocalSourcePathResolver.pathIdentity(relativePath) ==
                LocalSourcePathResolver.pathIdentity(candidate.localStorageRelativePath) else {
            throw RelayError.invalidOutput("本地来源路径已改变，请重新扫描")
        }
        let data = try SourceRevisionService.readLocalSource(fileURL)
        let isManagedOutput = ManagedPublishedFile.hasManagementHeader(data)
        let managedRelativePath = ManagedPublishedFile.managedRelativePath(in: data)
        guard !isManagedOutput || (
            candidate.wasManagedPublishedOutput
                && candidate.managedPublishedRelativePath == managedRelativePath
                && managedRelativePath != nil
        ) else {
            throw RelayError.invalidOutput("这是 Surge Relay 发布文件，但管理路径不匹配，请重新扫描")
        }
        guard let content = String(data: data, encoding: .utf8) else {
            throw RelayError.invalidOutput("来源不是有效的 UTF-8 模块文本。")
        }
        guard !isConfiguration(content, fileURL: fileURL) else {
            throw RelayError.invalidOutput("这是完整客户端配置文件，请重新扫描")
        }
        if let expectedOutputFormat, !accepts(fileURL, outputFormat: expectedOutputFormat) {
            throw RelayError.invalidOutput("文件格式不属于 \(expectedOutputFormat.title) 模块，请重新扫描")
        }
        var refreshed = candidate
        let subscription = ModuleMetadataParser.scriptHubSubscription(in: content)
        guard let inferred = outputFormat(for: fileURL, subscription: subscription) else {
            throw RelayError.invalidOutput("Stash 文件缺少可识别的 Script-Hub 订阅来源，请重新扫描")
        }
        refreshed.relativePath = relativePath
        refreshed.localStorageRelativePath = relativePath
        refreshed.sourceURL = subscription?.originalURL ?? fileURL.absoluteString
        let outputFormat = expectedOutputFormat ?? inferred
        refreshed.sourceFormat = subscription?.sourceFormat ?? ModuleSourceFormat.definitiveFormat(for: fileURL)
            ?? (outputFormat == .quantumultX ? .quantumultX : .automatic)
        refreshed.outputFormat = outputFormat
        refreshed.scriptHubSubscription = subscription
        refreshed.scriptHubOptions = subscription?.options ?? ScriptHubOptions()
        refreshed.sourceContentHash = subscription == nil ? data.sha256String : nil
        refreshed.wasManagedPublishedOutput = isManagedOutput
        refreshed.managedPublishedRelativePath = managedRelativePath
        return LocalModuleImportSourceSnapshot(candidate: refreshed, fileURL: fileURL, data: data, content: content)
    }

    static func candidates(
        in rootDirectoryPath: String,
        existingModules: [RelayModule],
        publishedFilePaths: [String]
    ) throws -> [LocalModuleScanCandidate] {
        try report(
            in: rootDirectoryPath,
            existingModules: existingModules,
            publishedFilePaths: publishedFilePaths
        ).candidates
    }

    static func report(
        in rootDirectoryPath: String,
        existingModules: [RelayModule],
        publishedFilePaths: [String],
        outputFormat expectedOutputFormat: ModuleOutputFormat? = nil
    ) throws -> LocalModuleScanReport {
        let trimmedPath = rootDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            throw RelayError.invalidOutput("请先设置本地模块根目录。")
        }

        guard let root = LocalSourcePathResolver.canonicalDirectoryURL(for: trimmedPath) else {
            throw RelayError.invalidOutput("请先设置本地模块根目录。")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw RelayError.invalidOutput("本地模块根目录不存在。")
        }

        var existingSources = Set(existingModules.flatMap {
            let output = $0.outputFormat.rawValue
            return [$0.updateSourceURL, $0.sourceURL].map { output + ":" + ModuleSourceIdentity.canonicalValue(for: $0) }
        })
        var existingPaths = Set(existingModules.map { LocalSourcePathResolver.pathIdentity($0.publishedRelativePath) })
        existingPaths.formUnion(existingModules.compactMap { $0.localStorageRelativePath }.map(LocalSourcePathResolver.pathIdentity))
        existingPaths.formUnion(existingModules.compactMap {
            LocalSourcePathResolver.storageRelativePath(for: $0, rootDirectoryPath: root.path)
        }.map(LocalSourcePathResolver.pathIdentity))
        existingPaths.formUnion(publishedFilePaths.map(LocalSourcePathResolver.pathIdentity))

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return LocalModuleScanReport(candidates: [], skippedFiles: [])
        }

        var values: [LocalModuleScanCandidate] = []
        var skipped: [LocalModuleScanSkippedFile] = []
        var seenPaths = Set<String>()
        let fileURLs = enumerator.compactMap { $0 as? URL }.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
        for fileURL in fileURLs {
            let standardizedURL = fileURL.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
            guard supportedFileExtensions.contains(standardizedURL.pathExtension.lowercased()),
                  (try? standardizedURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            if let expectedOutputFormat, !accepts(standardizedURL, outputFormat: expectedOutputFormat) {
                continue
            }
            guard let relativePath = LocalSourcePathResolver.relativePath(
                forSourceURL: standardizedURL.absoluteString,
                rootDirectoryPath: root.path
            ) else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: standardizedURL.lastPathComponent,
                    reason: "无法解析相对路径"
                ))
                continue
            }
            let normalizedRelativePath = relativePath
            let relativeKey = LocalSourcePathResolver.pathIdentity(relativePath)
            if existingPaths.contains(relativeKey) {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "发布路径已纳入管理"
                ))
                continue
            }
            guard seenPaths.insert(relativeKey).inserted else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "扫描中发现重复路径"
                ))
                continue
            }

            let data: Data
            do {
                data = try Data(contentsOf: standardizedURL)
            } catch {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "无法读取文件：\(error.localizedDescription)"
                ))
                continue
            }
            guard !data.isEmpty else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "文件为空"
                ))
                continue
            }
            guard data.count <= 20 * 1024 * 1024 else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "文件超过 20 MB"
                ))
                continue
            }
            let isManagedOutput = ManagedPublishedFile.hasManagementHeader(data)
            let managedRelativePath = ManagedPublishedFile.managedRelativePath(in: data)
            guard !isManagedOutput || managedRelativePath != nil else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "Surge Relay 发布标记损坏"
                ))
                continue
            }
            if let managedRelativePath,
               LocalSourcePathResolver.pathIdentity(managedRelativePath) != relativeKey,
               hasOriginalManagedOutput(at: managedRelativePath, rootDirectoryPath: root.path) {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "这是已存在 Surge Relay 输出的重复副本"
                ))
                continue
            }
            guard let content = String(data: data, encoding: .utf8) else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "不是有效的 UTF-8 文本"
                ))
                continue
            }
            if isConfiguration(content, fileURL: standardizedURL) {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "这是完整客户端配置文件"
                ))
                continue
            }
            let subscription = ModuleMetadataParser.scriptHubSubscription(in: content)
            guard let inferred = outputFormat(for: standardizedURL, subscription: subscription) else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "Stash 文件缺少可识别的 Script-Hub 订阅来源"
                ))
                continue
            }
            let outputFormat = expectedOutputFormat ?? inferred
            let sourceURL = subscription?.originalURL ?? standardizedURL.absoluteString
            let sourceKey = outputFormat.rawValue + ":" + ModuleSourceIdentity.canonicalValue(for: sourceURL)
            guard existingSources.insert(sourceKey).inserted else {
                skipped.append(LocalModuleScanSkippedFile(
                    relativePath: normalizedRelativePath,
                    reason: "来源文件已纳入管理"
                ))
                continue
            }
            let components = normalizedRelativePath.split(separator: "/").map(String.init)
            let outputFileName = components.last ?? standardizedURL.lastPathComponent
            let outputFolder = components.dropLast().joined(separator: "/")
            let fallbackName = FilenameSanitizer.baseName(from: (outputFileName as NSString).deletingPathExtension)
                .replacingOccurrences(of: "-", with: " ")
            let sourceFormat = subscription?.sourceFormat ?? ModuleSourceFormat.definitiveFormat(for: standardizedURL)
                ?? (outputFormat == .quantumultX ? .quantumultX : .automatic)
            let sourceContentHash = subscription == nil ? data.sha256String : nil
            values.append(LocalModuleScanCandidate(
                relativePath: normalizedRelativePath,
                localStorageRelativePath: normalizedRelativePath,
                sourceURL: sourceURL,
                sourceFormat: sourceFormat,
                name: ModuleMetadataParser.displayName(in: content) ?? fallbackName,
                outputFileName: outputFileName,
                category: ModuleMetadataParser.category(in: content) ?? subscription?.category ?? "",
                outputFolder: ModuleOutputFolder.normalized(outputFolder),
                scriptHubOptions: subscription?.options ?? ScriptHubOptions(),
                scriptHubSubscription: subscription,
                sourceContentHash: sourceContentHash,
                rootDirectoryPath: root.path,
                outputFormat: outputFormat,
                wasManagedPublishedOutput: isManagedOutput,
                managedPublishedRelativePath: managedRelativePath
            ))
        }

        return LocalModuleScanReport(
            candidates: values.sorted { lhs, rhs in
                lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
            },
            skippedFiles: skipped.sorted { lhs, rhs in
                lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
            }
        )
    }
}
