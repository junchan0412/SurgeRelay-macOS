import AppKit
import SwiftUI

struct SettingsGeneralView: View {
    @Environment(AppModel.self) private var model
    @State private var isCheckingUpdate = false

    var body: some View {
        SettingsForm {
            generalSection
            LibraryPreferencesView()
            automationSection
            scriptHubSection
        }
    }

    private var generalSection: some View {
        SettingsSection("通用") {
            SettingsControlRow("外观", icon: "circle.lefthalf.filled") {
                Picker("外观", selection: Binding(
                    get: { model.settings.appearancePreference },
                    set: { model.setAppearancePreference($0) }
                )) {
                    Text("跟随系统").tag(AppearancePreference.system)
                    Text("浅色").tag(AppearancePreference.light)
                    Text("深色").tag(AppearancePreference.dark)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 260, alignment: .leading)
            }
            SettingsControlRow("配置储存目录", icon: "folder") {
                HStack(spacing: 8) {
                    SettingsPathSelectionControl(
                        path: model.configurationDirectoryPath,
                        chooseAction: chooseDirectory
                    )
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            URL(filePath: model.configurationDirectoryPath, directoryHint: .isDirectory)
                        ])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("在 Finder 中显示")
                    .buttonStyle(.borderless)
                }
            }
            SettingsInfoRow("工作区迁移", icon: "arrow.right.doc.on.clipboard") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("配置目录只移动配置内容。完整工作区迁移包含缓存，可在“工作区与模板”中操作。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("前往工作区…") { model.settingsPage = .workspaces }
                }
            }
            SettingsControlRow("软件更新", icon: "arrow.down.circle") {
                Button("检查更新", systemImage: "arrow.clockwise") {
                    model.presentsUpdateChecker = true
                }
            }
        }
    }

    private var automationSection: some View {
        SettingsSection("自动化") {
            SettingsToggleRow(
                "启动时更新模块",
                icon: "arrow.triangle.2.circlepath",
                isOn: Binding(
                    get: { model.settings.automaticallyUpdateOnLaunch },
                    set: { model.setAutomaticallyUpdateOnLaunch($0) }
                ),
                subtitle: "关闭后打开软件不会自动更新模块；若开启了定时刷新，将从本次启动起重新计时。"
            )
            .accessibilityIdentifier("settings.automatically-update-on-launch")
            SettingsControlRow("刷新间隔", icon: "clock.arrow.circlepath") {
                Picker("刷新间隔", selection: Binding(
                    get: { model.settings.refreshIntervalMinutes },
                    set: { model.setRefreshIntervalMinutes($0) }
                )) {
                    Text("手动").tag(0)
                    Text("每 15 分钟").tag(15)
                    Text("每小时").tag(60)
                    Text("每 6 小时").tag(360)
                    Text("每 12 小时").tag(720)
                }
                .labelsHidden()
                .frame(maxWidth: 220, alignment: .leading)
            }
            SettingsToggleRow("登录时启动", icon: "power", isOn: Binding(
                get: { model.settings.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            SettingsToggleRow("自动发布", icon: "arrow.up.doc", isOn: Binding(
                get: { model.settings.automaticallyPublish },
                set: {
                    model.settings.automaticallyPublish = $0
                    model.saveSettings()
                }
            ))
            SettingsToggleRow(
                "同步本地模块改动",
                icon: "externaldrive.badge.icloud",
                isOn: Binding(
                    get: { model.settings.watchesLocalModuleChanges },
                    set: { model.setWatchesLocalModuleChanges($0) }
                ),
                subtitle: "本地模块源文件在磁盘上被修改后立即重新转换并刷新输出，无需等待刷新间隔。"
            )
            SettingsToggleRow(
                "同步本地文件删除",
                icon: "trash.slash",
                isOn: Binding(
                    get: { model.settings.syncsLocalModuleDeletions },
                    set: { model.setSyncsLocalModuleDeletions($0) }
                ),
                subtitle: "磁盘上的本地模块被直接删除后自动同步移除（双目标仅取消本地存放）；关闭后仅标记缺失，不会自动恢复。"
            )
            .accessibilityIdentifier("settings.sync-local-deletions")
            SettingsControlRow("本地来源检查", icon: "arrow.triangle.2.circlepath.circle") {
                Button("立即检查", systemImage: "magnifyingglass") {
                    Task { await model.syncChangedLocalSources(reason: .manual) }
                }
                .disabled(!model.settings.watchesLocalModuleChanges && !model.settings.syncsLocalModuleDeletions)
                .help("立即检查全部本地模块文件的修改与外部删除")
            }
        }
    }

    private var scriptHubSection: some View {
        SettingsSection("Script-Hub") {
            SettingsCopyableInfoRow(
                "版本",
                value: model.upstreamState.revision.map { String($0.prefix(7)) } ?? "—",
                icon: "number",
                monospaced: true
            )
            SettingsCopyableInfoRow(
                "固定来源",
                value: model.upstreamState.sourceDescription ?? "尚未验证",
                icon: "pin"
            )
            SettingsCopyableInfoRow(
                "上游 revision",
                value: model.upstreamState.upstreamRevision.map { String($0.prefix(12)) } ?? "—",
                icon: "arrow.triangle.branch",
                monospaced: true
            )
            SettingsCopyableInfoRow(
                "脚本 hash",
                value: model.upstreamState.scriptHashes.isEmpty ? "尚未记录" : "\(model.upstreamState.scriptHashes.count) 个脚本已记录",
                icon: "checklist"
            )
            SettingsCopyableInfoRow(
                "上次检查",
                value: model.upstreamState.lastCheckedAt?.formatted(date: .abbreviated, time: .shortened) ?? "尚未检查",
                icon: "clock"
            )
            SettingsControlRow("上游模块", icon: "link") {
                TextField("上游模块", text: stringBinding(\.scriptHubModuleURL))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
            SettingsToggleRow("自动更新", icon: "arrow.triangle.2.circlepath", isOn: Binding(
                get: { model.settings.automaticallyUpdateScriptHub },
                set: {
                    model.settings.automaticallyUpdateScriptHub = $0
                    model.saveSettings()
                }
            ))
            SettingsControlRow("操作", icon: "ellipsis.circle") {
                HStack(spacing: 8) {
                    Button("检查更新", systemImage: "arrow.clockwise") {
                        Task {
                            isCheckingUpdate = true
                            await model.refreshScriptHub(showProgress: false)
                            isCheckingUpdate = false
                        }
                    }
                    .disabled(isCheckingUpdate)
                    if isCheckingUpdate {
                        ProgressView().controlSize(.small)
                        Text("正在检查…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let error = model.upstreamState.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Design.Palette.warning)
                    .textSelection(.enabled)
            }
        }
    }

    private func stringBinding(_ keyPath: WritableKeyPath<AppSettings, String>) -> Binding<String> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: {
                model.settings[keyPath: keyPath] = $0
                model.saveSettings()
            }
        )
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(filePath: model.configurationDirectoryPath, directoryHint: .isDirectory)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.useConfigurationDirectory(url.path)
    }
}

private struct LibraryPreferencesView: View {
    @Environment(AppModel.self) private var model
    @State private var incoming: WorkspacePreferences?
    @State private var message: String?
    @State private var restoring = false
    private var current: WorkspacePreferences { WorkspacePreferences(settings: model.settings, templates: model.moduleTemplates) }

    var body: some View {
        SettingsSection("快捷键与设置备份") {
            shortcut("搜索模块", \.search)
            shortcut("添加模块", \.add)
            shortcut("更新当前模块", \.refresh)
            shortcut("切换工作区", \.workspace)
            SettingsControlRow("工作区偏好", icon: "archivebox") {
                Button("导出…") { exportBackup() }
                Button("恢复…") { readBackup() }
                Button("重置快捷键") { model.settings.moduleShortcuts = ModuleShortcuts(); model.saveSettings() }
            }
            SettingsInfoRow("备份范围", icon: "info.circle") {
                Text("包含外观、刷新间隔、启动更新、快捷键、常用标签、筛选和模板。跳过凭据、路径、发布与服务设置、模块和缓存。搜索词和模板可能包含私人信息，请妥善保存。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message { Text(message).font(.caption) }
        }
        .sheet(isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } })) {
            if let incoming {
                VStack(alignment: .leading) {
                    Text("恢复预览 · \(model.workspaceName)").font(.headline)
                    Text("保留本工作区独有的标签、筛选和模板。凭据、模块及发布目录不变。")
                    List(Array(incoming.differences(from: current).enumerated()), id: \.offset) { Text($0.element) }
                    HStack {
                        Button("取消", role: .cancel) { self.incoming = nil }
                        Spacer()
                        Button("确认恢复") { restore(incoming) }.disabled(model.isWorking).buttonStyle(.borderedProminent)
                    }
                }.padding(20).frame(width: 460, height: 400).disabled(restoring).interactiveDismissDisabled(restoring)
            }
        }
    }

    private func shortcut(_ title: String, _ key: WritableKeyPath<ModuleShortcuts, String>) -> some View {
        SettingsControlRow(title, icon: "keyboard") {
            Picker(title, selection: Binding(get: { model.settings.moduleShortcuts[keyPath: key] }, set: { value in
                model.settings.moduleShortcuts[keyPath: key] = value
                model.saveSettings()
            })) {
                ForEach(ModuleShortcuts.keys, id: \.self) { value in
                    Text("⌘" + value.uppercased()).tag(value).disabled(!available(value, for: key))
                }
            }.labelsHidden().fixedSize()
        }
    }

    private func available(_ value: String, for key: WritableKeyPath<ModuleShortcuts, String>) -> Bool {
        var keys = model.settings.moduleShortcuts
        keys[keyPath: key] = value
        return keys.valid
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "SurgeRelay-settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(current).write(to: url, options: .atomic); message = "已导出设置" }
        catch { message = error.localizedDescription }
    }

    private func readBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let backup = try JSONDecoder().decode(WorkspacePreferences.self, from: Data(contentsOf: url))
            try backup.validate()
            incoming = backup
        } catch { message = error.localizedDescription }
    }

    private func restore(_ backup: WorkspacePreferences) {
        restoring = true
        Task {
            defer { restoring = false; incoming = nil }
            do {
                guard model.workspaceIsActive, !model.isWorkspaceTransitioning, !model.isWorking else { throw PreviewContentSaveError.busy }
                var settings = model.settings
                var templates = model.moduleTemplates
                try backup.merge(into: &settings, templates: &templates)
                model.settings = settings
                model.moduleTemplates = templates
                model.enqueueConfiguration(templates, fileName: "module-templates.json")
                model.saveSettings()
                model.applyAppearancePreference()
                model.restartScheduler()
                try await model.flushPersistence()
                message = "已恢复设置"
            } catch { message = error.localizedDescription }
        }
    }
}
