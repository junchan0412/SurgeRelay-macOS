import SwiftUI

struct SourceHealthView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var showsOnlyFailures = false

    private var visible: [SourceHealthSnapshot] {
        model.sourceHealthSnapshots.filter {
            (!showsOnlyFailures || !$0.isReachable)
                && (query.isEmpty || $0.moduleName.localizedCaseInsensitiveContains(query)
                    || $0.sourceURL.localizedCaseInsensitiveContains(query)
                    || $0.message.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        SettingsForm {
            SettingsSection("来源健康检查") {
                Toggle("每六小时检查来源", isOn: Binding(
                    get: { model.settings.checksSourceHealthAutomatically },
                    set: { model.setChecksSourceHealthAutomatically($0) }
                ))
                Text("检查 HTTP 状态码、本地来源可读性与缓存是否存在。优先 HEAD，不支持时请求一个字节；不会转换、更新或发布模块。关闭软件期间不执行检查。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(model.isCheckingSourceHealth ? "检查中…" : "仅检查全部来源") {
                    Task { await model.checkSourceHealth() }
                }
                .disabled(model.isWorking || model.isCheckingSourceHealth)
            }
            SettingsSection("检查结果") {
                TextField("搜索模块、地址或结果", text: $query).textFieldStyle(.roundedBorder)
                Toggle("仅显示异常", isOn: $showsOnlyFailures)
                Text("\(model.sourceHealthSnapshots.filter(\.isReachable).count)/\(model.sourceHealthSnapshots.count) 个来源可访问；结果仅保存在本机")
                    .font(.caption)
                ForEach(visible) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Label(item.moduleName, systemImage: item.isReachable ? "checkmark.circle" : "exclamationmark.triangle")
                            .foregroundStyle(item.isReachable ? Design.Palette.success : Design.Palette.warning)
                        Text(item.message).font(.caption).textSelection(.enabled)
                        Text("\(item.statusCode.map { "HTTP \($0)" } ?? "无 HTTP 状态码") · \(item.hasCache ? "已保留缓存" : "无缓存") · \(item.checkedAt.formatted(date: .numeric, time: .shortened))")
                            .font(.caption2).foregroundStyle(.secondary)
                        if let previous = item.previousStatusCode, previous != item.statusCode {
                            Text("状态变化：\(previous) → \(item.statusCode.map(String.init) ?? "请求失败")")
                                .font(.caption2).foregroundStyle(Design.Palette.warning)
                        }
                        Text(item.sourceURL).font(.caption.monospaced()).textSelection(.enabled)
                        Button("查看模块") { model.presentsSettings = false; model.selectedModuleID = item.moduleID }
                    }.padding(.vertical, 6)
                }
                if visible.isEmpty { Text("暂无匹配结果；可点击“仅检查全部来源”开始检查。") }
            }
        }
    }
}
