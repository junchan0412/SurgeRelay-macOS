import Foundation

struct SourceHealthSnapshot: Identifiable, Codable, Equatable, Sendable {
    var moduleID: UUID
    var moduleName: String
    var sourceURL: String
    var checkedAt: Date
    var statusCode: Int?
    var isReachable: Bool
    var hasCache: Bool
    var previousStatusCode: Int?
    var message: String
    var retryAt: Date?

    var id: UUID { moduleID }
}

actor SourceHealthService {
    private let httpClient: BoundedHTTPClient

    init(configuration: URLSessionConfiguration = .ephemeral) {
        httpClient = BoundedHTTPClient(configuration: configuration)
    }

    func check(_ module: RelayModule, hasCache: Bool,
               previous: SourceHealthSnapshot? = nil, now: Date = .now) async throws -> SourceHealthSnapshot {
        try Task.checkCancellation()
        let source = module.updateSourceURL
        let displayURL = DiagnosticReportBuilder.redactedSourceURL(source)
        var result = SourceHealthSnapshot(moduleID: module.id, moduleName: module.name,
            sourceURL: displayURL, checkedAt: now, isReachable: false, hasCache: hasCache,
            previousStatusCode: previous?.sourceURL == displayURL ? previous?.statusCode : nil, message: "")
        guard let url = URL(string: source) else {
            result.message = "来源地址无效，请编辑模块修正地址"
            return result
        }
        if url.isFileURL {
            do {
                _ = try SourceRevisionService.readLocalSource(url)
                result.isReachable = true
                result.message = "本地来源可读取"
            } catch { result.message = "本地来源不可读取：\(error.localizedDescription)" }
            return result
        }
        guard ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else {
            result.message = "只支持 HTTP、HTTPS 或本地文件来源"
            return result
        }
        if let retryAt = previous?.retryAt, previous?.sourceURL == displayURL, retryAt > now {
            result.statusCode = previous?.statusCode
            result.retryAt = retryAt
            result.message = "等待服务器 Retry-After 截止时间，未发送新请求"
            return result
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        request.httpMethod = "HEAD"
        do {
            var response = try await httpClient.data(for: request).1
            if let http = response as? HTTPURLResponse, [405, 501].contains(http.statusCode) {
                request.httpMethod = "GET"
                request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                response = try await httpClient.data(for: request).1
            }
            guard let http = response as? HTTPURLResponse else {
                result.message = "来源没有返回 HTTP 响应"
                return result
            }
            result.statusCode = http.statusCode
            result.retryAt = SourceRetryAfterError.response(http, requestedURL: url, now: now)?.retryAt
            result.isReachable = (200..<300).contains(http.statusCode) || http.statusCode == 304
            switch http.statusCode {
            case 200..<300, 304: result.message = "来源可访问"
            case 404: result.message = "来源未找到；检查分支、路径或访问权限"
            case 410: result.message = "来源已移除，请替换地址"
            case 401, 403: result.message = "来源拒绝访问；检查权限或访问限制"
            case 429: result.message = "访问频率受限，稍后重试"
            default: result.message = "来源返回 HTTP \(http.statusCode)"
            }
        } catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch {
            result.message = UpdateFailureFormatter.detailedMessage(for: error, sourceURL: displayURL)
        }
        return result
    }
}
