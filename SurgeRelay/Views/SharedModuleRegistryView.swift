import SwiftUI

struct SharedModuleRegistryView: View {
    @Environment(AppModel.self) private var model
    @State private var report: LocalModuleScanReport?
    @State private var scanError: String?
    @State private var isChecking = false

    var body: some View {
        SettingsForm {
            SettingsSection("跨设备模块清单") {
                Toggle("同步模块清单", isOn: Binding(
                    get: { model.settings.syncModuleRegistryAcrossDevices },
                    set: { model.setSyncModuleRegistryAcrossDevices($0) }
                ))
                .accessibilityIdentifier("settings.shared-registry.enabled")
                Text("在每台 Mac 上选择相同的 Surge iCloud 模块根目录并启用。同步名称、来源地址、客户端、标签和转换选项；不上传参数覆盖、凭据或缓存。来源地址本身可能含有私人信息。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("本机设备 ID：\(model.sharedModuleRegistryStatus.deviceID?.uuidString ?? "尚未启用")")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text("工作区 ID：\(model.workspaceID.uuidString)。默认工作区跨 Mac 共用；自建工作区需沿用同一工作区 ID 才合并。")
                    .font(.caption)
                    .textSelection(.enabled)
                Text("合并规则：逻辑时钟较新者优先，同一时钟由设备 ID 决定；删除只同步登记，不主动删除磁盘源文件。离线修改在恢复连接后合并，冲突保留双方设备清单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = model.sharedModuleRegistryStatus.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.warning)
                }
                Button(model.isSynchronizingSharedModuleRegistry ? "同步中…" : "立即同步") {
                    Task { await model.synchronizeSharedModuleRegistry() }
                }
                .disabled(!model.settings.syncModuleRegistryAcrossDevices || model.isWorking || model.isSynchronizingSharedModuleRegistry)
            }
            SettingsSection("只读差异预览") {
                Text("本机登记：\(model.modules.count) 个；共享清单：\(model.sharedModuleRegistryStatus.mergedModuleCount) 个；设备：\(model.sharedModuleRegistryStatus.deviceCount) 台")
                if let report {
                    Text("目录中的模块文件：\(report.candidates.count + report.skippedFiles.count) 个；未接管：\(report.candidates.count) 个；清单冲突：\(model.sharedModuleRegistryStatus.conflictCount) 个")
                        .font(.caption)
                    Text("文件数来自所有已启用客户端目录，仅计已下载且可识别的模块文件；不表示当前 Surge 配置中的启用数量。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(report.candidates) { item in
                        Text("未接管 · \(item.outputFormat.title) · \(item.relativePath)")
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                if let scanError { Text(scanError).font(.caption).foregroundStyle(Design.Palette.warning) }
                ForEach(model.sharedModuleRegistryConflicts) { conflict in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(conflict.moduleName).font(.caption.bold())
                        Text("保留设备 \(conflict.winningDeviceID.uuidString)；差异：\(conflict.differingFields.isEmpty ? "删除与修改" : conflict.differingFields.joined(separator: "、"))")
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                ForEach(model.modules.filter { $0.localOutputError?.hasPrefix("跨设备") == true }) { module in
                    Text("\(module.name)：\(module.localOutputError ?? "")")
                        .font(.caption).foregroundStyle(Design.Palette.warning).textSelection(.enabled)
                }
                Button(isChecking ? "检查中…" : "刷新只读差异") { Task { await refreshDifference() } }
                    .disabled(isChecking || model.isWorking)
            }
        }
        .task { await refreshDifference() }
    }

    private func refreshDifference() async {
        guard !isChecking, !model.isWorking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let current = try await model.scanExistingLocalModules(reportsProgress: false)
            guard !Task.isCancelled else { return }
            report = current
            scanError = nil
        } catch {
            scanError = error.localizedDescription
        }
    }
}
