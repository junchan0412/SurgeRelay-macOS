import SwiftUI

struct WorkspaceOverviewView: View {
    @Environment(AppModel.self) private var model
    let addModule: () -> Void
    let editModule: (RelayModule) -> Void
    let scanLocalModules: () -> Void
    let filterModules: (ModuleFilter) -> Void

    private var summary: ModuleCollectionSummary { model.moduleSummary }
    private var attention: [RelayModule] {
        Array(model.modules.lazy.filter {
            ModuleFilter.attention.matches($0)
        }.prefix(4))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if model.modules.isEmpty {
                    headerTitleBlock
                    onboarding
                } else {
                    header
                    metrics
                    if summary.attentionCount > 0 { attentionSection }
                }
                if !model.modules.isEmpty || !model.updateHistory.isEmpty {
                    recentActivity
                }
                destinations
            }
            .frame(maxWidth: 960, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Design.Palette.canvas)
        .accessibilityIdentifier("workspace.overview")
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                headerTitleBlock
                Spacer(minLength: 12)
                headerActionButtons
            }
            VStack(alignment: .leading, spacing: 12) {
                headerTitleBlock
                headerActionButtons
            }
        }
    }

    private var headerTitleBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("模块工作台").font(Design.pageTitle)
            Group {
                if model.workActivity.isActive {
                    Label(model.workActivity.title, systemImage: "arrow.triangle.2.circlepath")
                } else if summary.totalCount == 0 {
                    Text(model.workspaceName)
                } else if summary.attentionCount > 0 {
                    Label("\(summary.attentionCount) 个模块需要处理", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(Design.Palette.warning)
                } else {
                    Label("没有需要处理的问题", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Design.Palette.success)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
    }

    private var headerActionButtons: some View {
        HStack(spacing: 8) {
            Button {
                model.startUpdateAll()
            } label: {
                Label("更新全部", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(!model.updateAdmission.isAccepted)
            .help(model.updateAdmission.isAccepted ? "更新全部可更新模块" : model.updateAdmission.message)

            Button(action: scanLocalModules) {
                Label("扫描本地模块", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.bordered)
            .disabled(model.isWorking)

            Button(action: addModule) {
                Label("添加模块", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("workspace.add")
        }
        .controlSize(.regular)
    }

    private var metrics: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            metric("全部模块", summary.totalCount, .all)
            metric("可更新", summary.updateableCount, .updatable)
            metric("有本地副本", summary.localCount, .local)
            metric("需要处理", summary.attentionCount, .attention)
        }
        .padding(8)
        .background(alignment: .trailing) {
            RelayWave().frame(maxWidth: 490).accessibilityHidden(true)
        }
        .background(LinearGradient(colors: [Design.Palette.panelStart, Design.Palette.panelEnd],
                                   startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: Design.Radius.large))
    }

    private func metric(_ title: String, _ count: Int, _ filter: ModuleFilter) -> some View {
        Button { filterModules(filter) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text(title).font(.system(size: 12, weight: .medium))
                    if count > 0 {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    }
                }
                .foregroundStyle(Design.Palette.panelLabel)
                Text(count, format: .number)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(filter == .attention && count > 0 ? Design.Palette.panelWarning : Color.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .hoverHighlight(color: .white)
        }
        .buttonStyle(.plain)
        .disabled(count == 0)
        .help(count == 0 ? "暂无匹配的模块" : "筛选\(title)")
        .accessibilityLabel("\(title)：\(count)")
        .accessibilityIdentifier("workspace.metric.\(filter.rawValue)")
    }

    private var onboarding: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(systemName: "square.stack.3d.up.badge.automatic")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Design.Palette.accent)
                .frame(width: 54, height: 54)
                .background(Design.Palette.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text("开始管理第一个模块")
                    .font(.system(size: 15, weight: .semibold))
                Text("添加 Surge、Loon、Quantumult X 远程地址，或直接扫描现有本地模块目录纳入同步管理。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("添加模块", systemImage: "plus", action: addModule)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("workspace.add")
                    Button("扫描本地模块", systemImage: "folder.badge.plus", action: scanLocalModules)
                        .buttonStyle(.bordered)
                        .disabled(model.isWorking)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .detailCard(radius: Design.Radius.large)
    }

    private var attentionSection: some View {
        let visibleAttention = attention
        return VStack(alignment: .leading, spacing: 8) {
            WorkspaceSectionHeader(title: "待处理", actionTitle: "查看全部") {
                filterModules(.attention)
            }
            GroupedCardStack(dividerInset: 42) {
                ForEach(visibleAttention) { module in
                    HStack(spacing: 10) {
                        Button { model.selectedModuleID = module.id } label: {
                            HStack(spacing: 10) {
                                ModuleIconView(module: module, size: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(module.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        MetadataPill(
                                            attentionBadge(for: module),
                                            tint: module.state == .failed || module.localOutputError != nil ? Design.Palette.error : Design.Palette.warning
                                        )
                                    }
                                    Text(attentionMessage(for: module))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(module.name)，\(attentionMessage(for: module))")
                        .accessibilityHint("查看模块详情")

                        if module.state == .failed, model.updateAdmission(for: module).isAccepted {
                            Button("重试") {
                                model.startUpdate(moduleID: module.id)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if module.state == .failed,
                           UpdateFailureFormatter.isUnavailableSourceFailure(module.lastError ?? "") {
                            Button("检查来源") { editModule(module) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("检查原始链接或替换来源地址；原缓存保持不变")
                        }
                        Button {
                            model.selectedModuleID = module.id
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkspaceSectionHeader(title: "发布去向", actionTitle: "发布设置…") { openPublishingSettings() }
            GroupedCardStack(dividerInset: 42, horizontalPadding: 4, verticalPadding: 4) {
                WorkspaceDestinationCard(
                    title: "本地目录",
                    symbol: "externaldrive",
                    enabled: model.settings.publishToLocal,
                    configured: localStorageFormats.contains { !model.settings.localModuleDirectory(for: $0).isEmpty },
                    detail: localStorageFormats.isEmpty ? "尚未启用客户端本地目录" : localStorageFormats.map(\.title).joined(separator: " · "),
                    caption: "\(localStorageFormats.count) 个客户端已启用 · \(model.modules.lazy.filter(\.hasLocalStorageTarget).count) 个模块含本地副本",
                    action: openPublishingSettings
                )
                WorkspaceDestinationCard(
                    title: "GitHub 分发",
                    symbol: "cloud",
                    enabled: model.settings.publishToGitHub,
                    configured: model.settings.github.isConfigured,
                    detail: model.settings.github.isConfigured
                        ? "\(model.settings.github.owner)/\(model.settings.github.repository)" : "尚未连接 GitHub 仓库",
                    caption: model.settings.publishToGitHub
                        ? "\(model.modules.lazy.filter(\.hasGitHubStorageTarget).count) 个模块 · 分支 \(model.settings.github.branch)" : "连接仓库以生成固定订阅地址",
                    action: openPublishingSettings
                )
            }
        }
    }

    private var localStorageFormats: [ModuleOutputFormat] {
        ModuleOutputFormat.allCases.filter { model.settings.isLocalPublishingEnabled(for: $0) }
    }

    private var recentActivity: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkspaceSectionHeader(title: "最近活动", actionTitle: "全部记录") {
                model.selectedModuleID = AppModel.activitySelectionID
            }
            if model.updateHistory.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                    Text("执行模块更新或发布后，最近的操作记录会显示在这里。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .detailCard()
            } else {
                GroupedCardStack(dividerInset: 40, horizontalPadding: 0, verticalPadding: 2) {
                    ForEach(Array(model.updateHistory.prefix(4))) { entry in
                        if model.modules.contains(where: { $0.id == entry.moduleID }) {
                            Button { model.selectedModuleID = entry.moduleID } label: {
                                ActivityHistoryRow(entry: entry).contentShape(Rectangle()).hoverHighlight()
                            }
                            .buttonStyle(.plain)
                            .help("打开模块")
                        } else {
                            ActivityHistoryRow(entry: entry)
                        }
                    }
                }
            }
        }
    }

    private func openPublishingSettings() {
        model.settingsPage = .publishing
        model.presentsSettings = true
    }

    private func attentionBadge(for module: RelayModule) -> String {
        if module.localOutputError != nil { return "本地异常" }
        if module.state == .failed { return "更新失败" }
        if module.hasSyncConflict { return "同步冲突" }
        return "编辑冲突"
    }

    private func attentionMessage(for module: RelayModule) -> String {
        if let error = module.localOutputError { return error.components(separatedBy: .newlines).first ?? error }
        if module.state == .failed {
            if UpdateFailureFormatter.isUnavailableSourceFailure(module.lastError ?? "") {
                return module.contentHash == nil
                    ? "来源返回 404/410，检查链接或替换地址"
                    : "来源返回 404/410，已保留上次缓存"
            }
            return module.failureSummary ?? "更新失败，请查看错误详情"
        }
        if module.hasSyncConflict { return "本地发布文件与 GitHub 内容不同，需要选择保留的版本" }
        return "上游内容已变化，需要检查本地编辑"
    }
}

struct WorkspaceSectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
            Spacer()
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .medium))
            }
        }
    }
}

private struct WorkspaceDestinationCard: View {
    let title: String
    let symbol: String
    let enabled: Bool
    let configured: Bool
    let detail: String
    let caption: String
    let action: () -> Void

    private var statusTitle: String { enabled ? (configured ? "已开启" : "待配置") : "未开启" }
    private var statusColor: Color { enabled ? (configured ? Design.Palette.success : Design.Palette.warning) : .secondary }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Design.Palette.icon).frame(width: 20)
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                MetadataPill(statusTitle, tint: enabled ? statusColor : nil).fixedSize()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
            .contentShape(Rectangle())
            .hoverHighlight()
        }
        .buttonStyle(.plain)
        .help("\(detail)\n\(caption)")
        .accessibilityLabel("\(title)，\(statusTitle)")
        .accessibilityValue("\(detail)，\(caption)")
        .accessibilityHint("打开发布设置")
    }
}

private struct RelayWave: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let gradient = Gradient(colors: [
                .clear,
                Color(red: 0.506, green: 0.729, blue: 1).opacity(0.30),
                Color(red: 0.757, green: 0.647, blue: 1).opacity(0.62)
            ])
            let stroke = GraphicsContext.Shading.linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
            for index in 0..<22 {
                let t = CGFloat(index) / 21
                var line = Path()
                line.move(to: CGPoint(x: 0, y: h * 1.06))
                line.addCurve(to: CGPoint(x: w, y: h * (0.06 + t * 0.89)),
                              control1: CGPoint(x: w / 3, y: h * (1.12 - t * 0.62)),
                              control2: CGPoint(x: w * 0.722, y: h * (1.52 - t * 0.25)))
                context.stroke(line, with: stroke, lineWidth: 0.8)
            }
        }
    }
}
