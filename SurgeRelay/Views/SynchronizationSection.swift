import SwiftUI

struct SynchronizationSection: View {
    let module: RelayModule
    let loadSyncComparison: () -> Void

    @Environment(AppModel.self) private var model

    private var canCompareSync: Bool {
        module.hasLocalStorageTarget && module.hasGitHubStorageTarget
    }

    var body: some View {
        let showsSyncAction = canCompareSync && module.syncConflict == nil
        return DetailInfoSection(
            "同步状态",
            trailingActionTitle: showsSyncAction ? "比较本地与 GitHub…" : nil,
            trailingAction: showsSyncAction ? loadSyncComparison : nil
        ) {
            detailRow("缓存状态", value: module.state.title, icon: module.state.systemImage)
            detailRow("上次更新", value: module.lastUpdatedAt?.formatted(date: .long, time: .standard) ?? "从未更新", icon: "clock")
            detailRow("来源检查", value: module.sourceCheckedAt?.formatted(date: .long, time: .standard) ?? "尚未检查", icon: "dot.radiowaves.left.and.right")
            detailRow(
                "刷新策略",
                value: module.refreshIntervalMinutes.map { ModuleRefreshPlanner.intervalTitle($0) }
                    ?? "继承全局（\(ModuleRefreshPlanner.intervalTitle(model.settings.refreshIntervalMinutes))）",
                icon: "clock.arrow.circlepath"
            )
            if module.consecutiveFailureCount > 0 {
                detailRow("连续失败", value: "\(module.consecutiveFailureCount) 次；手动更新可跳过普通退避", icon: "exclamationmark.triangle")
            }
            if let date = ModuleRefreshPlanner.nextDueDate(for: module, among: model.modules, globalIntervalMinutes: model.settings.refreshIntervalMinutes) {
                detailRow("下次自动检查", value: date.formatted(date: .long, time: .standard), icon: "calendar.badge.clock")
            }
            if let date = ModuleRefreshPlanner.serverDeadline(for: module, among: model.modules), date > .now {
                detailRow("服务器限流", value: "不早于 \(date.formatted(date: .long, time: .standard))；手动更新也会等待", icon: "hourglass")
            }
            DisclosureGroup("技术信息与校验值") {
                VStack(alignment: .leading, spacing: 0) {
                    detailRow("创建时间", value: module.createdAt.formatted(date: .long, time: .standard), icon: "calendar")
                    detailRow(
                        "内容 hash",
                        value: module.contentHash.map { String($0.prefix(12)) } ?? "尚未生成",
                        icon: "number",
                        monospaced: true,
                        copyValue: module.contentHash
                    )
                    if let sourceContentHash = module.sourceContentHash {
                        detailRow("来源 hash", value: String(sourceContentHash.prefix(12)), icon: "number", monospaced: true, copyValue: sourceContentHash)
                    }
                    if let sourceETag = module.sourceETag {
                        detailRow("来源 ETag", value: sourceETag, icon: "tag", monospaced: true, copyValue: sourceETag)
                    }
                    if let sourceLastModified = module.sourceLastModified {
                        detailRow("来源修改时间", value: sourceLastModified, icon: "calendar.badge.clock", monospaced: true)
                    }
                    detailRow(
                        "转换引擎",
                        value: module.conversionEngineRevision.map { String($0.prefix(12)) } ?? "原生格式",
                        icon: "cpu",
                        monospaced: module.conversionEngineRevision != nil,
                        copyValue: module.conversionEngineRevision
                    )
                }
                .padding(.top, 4)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
        }
    }

    private func detailRow(
        _ label: String,
        value: String,
        icon: String,
        monospaced: Bool = false,
        copyValue: String? = nil
    ) -> some View {
        DetailInfoRow(label: label, value: value, icon: icon, monospaced: monospaced, copyValue: copyValue)
    }
}