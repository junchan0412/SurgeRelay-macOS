import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    private var selection: Binding<SettingsPage?> {
        Binding(get: { model.settingsPage }, set: { if let page = $0 { model.settingsPage = page } })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section {
                    ForEach(SettingsPage.allCases) { page in
                        let isSelected = model.settingsPage == page
                        Button {
                            model.settingsPage = page
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: page.systemImage)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Design.Palette.accent : .secondary)
                                    .frame(width: 20, alignment: .center)
                                Text(page.title)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Design.Palette.accent : .primary)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .tag(page)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("settings.tab.\(page.rawValue)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                } header: {
                    Text("设置")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 164, ideal: 184, max: 200)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.settingsPage.title)
                            .font(Design.pageTitle)
                        Text(pageDescription)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 8)

                selectedSettingsContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Design.Palette.canvas)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 760, minHeight: 480)
        .tint(Design.Palette.accent)
        .task {
            if !AppRuntimeOptions.isUIQAMode {
                model.ensureGitHubTokenLoaded()
            }
        }
    }

    private var pageDescription: String {
        switch model.settingsPage {
        case .general: "配置外观、自动同步与内置引擎更新。"
        case .workspaces: "管理独立工作区、目录迁移与可复用模板。"
        case .publishing: "管理各客户端本地目录与 GitHub 仓库分发。"
        case .sharedModules: "同步模块清单并查看目录与本机的差异。"
        case .sourceHealth: "仅检查来源可达性、状态码和缓存可用性。"
        case .credentials: "管理保存在本机 AES-256-GCM 加密文件中的令牌。"
        case .diagnostics: "查看签名状态、运行环境自检与崩溃报告。"
        }
    }

    @ViewBuilder
    private var selectedSettingsContent: some View {
        switch model.settingsPage {
        case .general: SettingsGeneralView()
        case .workspaces: SettingsWorkspacesView()
        case .publishing: SettingsPublishingView()
        case .sharedModules: SharedModuleRegistryView()
        case .sourceHealth: SourceHealthView()
        case .credentials: SettingsCredentialsView()
        case .diagnostics: SettingsDiagnosticsView()
        }
    }

}
