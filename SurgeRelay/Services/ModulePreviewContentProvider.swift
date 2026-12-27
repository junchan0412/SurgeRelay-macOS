import Foundation

@MainActor
struct ModulePreviewContentProvider {
    typealias ComponentExists = (UUID) async -> Bool
    typealias ComponentReader = (UUID) async throws -> String
    typealias ComponentWriter = (String, UUID) async throws -> Void
    typealias Materializer = (String, [String: String]) async -> String
    typealias ArgumentInfoReader = (String) async -> ModuleArgumentInfo
    typealias MetadataApplier = (String, String, String, String?, String) async -> String

    let hasComponent: ComponentExists
    let readComponent: ComponentReader
    let readConvertedComponent: ComponentReader
    let writeComponent: ComponentWriter
    let materialize: Materializer
    let argumentInfo: ArgumentInfoReader
    let applyingModuleMetadata: MetadataApplier

    func previewContent(for module: RelayModule) async throws -> String {
        let content = try await componentContent(for: module)
        let materialized = await materialize(content, [:])
        let metadataContent: String
        if module.outputFormat.usesSurgeSyntax {
            metadataContent = await applyingModuleMetadata(module.name, module.category, module.moduleDescription,
                module.customIconURL, materialized)
        } else {
            metadataContent = ModuleMetadataParser.applyingModuleMetadata(name: module.name, category: module.category,
                desc: module.moduleDescription, iconURL: module.customIconURL, to: materialized, outputFormat: module.outputFormat)
        }
        let subscription = ModuleMetadataParser.scriptHubSubscription(for: module)
        return ModuleMetadataParser.applyingScriptHubSubscription(subscription, to: metadataContent)
    }

    func moduleArgumentInfo(for module: RelayModule) async -> ModuleArgumentInfo {
        guard let content = try? await convertedComponentContent(for: module) else {
            return ModuleArgumentInfo()
        }
        return await argumentInfo(content)
    }

    func convertedPreviewContent(for module: RelayModule) async throws -> String {
        let content = try await convertedComponentContent(for: module)
        return await materialize(content, [:])
    }

    func componentContent(for module: RelayModule) async throws -> String {
        if let cachedFormat = module.lastConvertedOutputFormat, cachedFormat != module.outputFormat {
            throw RelayError.invalidOutput("输出客户端已改变，请先更新模块生成 \(module.outputFormat.title) 输出。")
        }
        if await hasComponent(module.id) {
            do {
                if let content = try await usableContent(from: { try await readComponent(module.id) }, outputFormat: module.outputFormat) {
                    return content
                }
            } catch {
                // A stale or unreadable override should not prevent recovery from
                // the converted cache or the original local Surge file.
            }
            do {
                if let content = try await usableContent(from: { try await readConvertedComponent(module.id) }, outputFormat: module.outputFormat) {
                    return content
                }
            } catch {
                // Fall through to local-source recovery or the explicit error below.
            }
            if let recovered = try? await recoverLocalSourceContent(for: module) {
                return recovered
            }
            throw RelayError.invalidOutput("模块缓存为空，请先更新该模块后再打开文本编辑器。")
        }
        return try await recoverLocalSourceContent(for: module)
    }

    func convertedComponentContent(for module: RelayModule) async throws -> String {
        if let cachedFormat = module.lastConvertedOutputFormat, cachedFormat != module.outputFormat {
            throw RelayError.invalidOutput("输出客户端已改变，请先更新模块生成 \(module.outputFormat.title) 输出。")
        }
        do {
            if let content = try await usableContent(from: { try await readConvertedComponent(module.id) }, outputFormat: module.outputFormat) {
                return content
            }
        } catch {
            // Fall through to local-source recovery.
        }
        return try await recoverLocalSourceContent(for: module)
    }

    private func usableContent(
        from reader: () async throws -> String,
        outputFormat: ModuleOutputFormat
    ) async throws -> String? {
        let content = try await reader()
        guard !ModuleLines.isBlank(content[...]) else {
            return nil
        }
        guard outputFormat.usesSurgeSyntax else { return content }
        if content.utf8.count > 64 * 1024 {
            return await Task.detached(priority: .userInitiated) { SurgeModuleSanitizer.sanitize(content) }.value
        }
        return SurgeModuleSanitizer.sanitize(content)
    }

    private func recoverLocalSourceContent(for module: RelayModule) async throws -> String {
        guard let sourceURL = URL(string: module.sourceURL), sourceURL.isFileURL else {
            throw RelayError.invalidOutput("模块尚无转换缓存，请先更新该模块。")
        }
        guard module.outputFormat.isNativeOutput(for: sourceURL, sourceFormat: module.sourceFormat) else {
            throw RelayError.invalidOutput("本地来源尚无转换缓存，请先更新该模块。")
        }
        do {
            let data = try Data(contentsOf: sourceURL.standardizedFileURL)
            guard let content = String(data: data, encoding: .utf8) else {
                throw RelayError.invalidOutput("原始本地模块不是有效的 UTF-8 文本。")
            }
            let sanitized = module.outputFormat.usesSurgeSyntax ? SurgeModuleSanitizer.sanitize(content) : content
            try? await writeComponent(sanitized, module.id)
            return sanitized
        } catch let error as RelayError {
            throw error
        } catch {
            throw RelayError.invalidOutput("模块缓存缺失，且无法读取原始本地文件：\(error.localizedDescription)")
        }
    }
}
