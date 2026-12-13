import Foundation

enum RelayError: LocalizedError, Sendable {
    case invalidSourceURL
    case invalidServiceURL
    case duplicateSourceURL
    case moduleMissing
    case invalidOutput(String)
    case localOutputConflict(String)
    case httpFailure(status: Int, message: String)
    case githubNotConfigured
    case githubTokenMissing
    case noFilesToPublish

    var errorDescription: String? {
        switch self {
        case .invalidSourceURL: "来源地址无效。请输入完整的 http://、https:// 地址或有效的本地文件路径。"
        case .invalidServiceURL: "Script-Hub 服务地址无效。请在设置中检查服务地址格式（需包含 http:// 或 https://）。"
        case .duplicateSourceURL: "该模块已经添加，不能重复添加。可在侧边栏搜索并直接编辑现有模块。"
        case .moduleMissing: "模块已删除，保存未执行。可取消这项排队保存。"
        case .invalidOutput(let message): "转换结果无效：\(message)"
        case .localOutputConflict(let path): "目标文件 \(path) 已存在且不属于 Surge Relay 管理。请比较差异，备份原文件后接管更新。"
        case .httpFailure(let status, let message): "网络请求失败（HTTP \(status)）：\(message)"
        case .githubNotConfigured: "请先在「设置 -> 发布」中填写 GitHub 仓库信息（owner/repo）。"
        case .githubTokenMissing: "请先在「设置 -> 凭据」中保存 GitHub Token。"
        case .noFilesToPublish: "没有可发布的模块文件。请先更新至少一个启用了发布目标的模块。"
        }
    }
}
