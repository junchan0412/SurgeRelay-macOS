import SwiftUI

struct ModuleEditorBasicInfoSection: View {
    @Binding var name: String
    @Binding var moduleDescription: String
    @Binding var storageTargets: Set<ModuleStorageLocation>
    @Binding var category: String
    @Binding var outputFolder: String
    let initialSource: ModuleInitialSource
    let relationshipHint: String
    let relationshipIsWarning: Bool
    let commonCategories: [String]
    let folders: [String]
    let onCreateFolder: () -> Void

    var body: some View {
        ModuleEditorSection("基本信息") {
            ModuleEditorTextFieldRow(
                title: "显示名称",
                icon: "textformat",
                text: $name,
                prompt: "例如：YouTube 去广告",
                accessibilityIdentifier: "module-editor.name"
            )
            ModuleEditorTextFieldRow(
                title: "注释",
                icon: "text.alignleft",
                text: $moduleDescription,
                prompt: "模块说明（留空保留来源说明）"
            )
            ModuleEditorControlRow("模块存放", icon: "arrow.triangle.2.circlepath") {
                ModuleEditorStorageTargetsPicker(storageTargets: $storageTargets)
            }
            ModuleEditorInfoRow(
                relationshipIsWarning ? "发布目标未开启" : "初始来源",
                icon: relationshipIsWarning ? "exclamationmark.triangle" : initialSource.systemImage
            ) {
                Text(relationshipIsWarning ? relationshipHint : initialSource.title)
                    .font(.caption)
                    .foregroundStyle(relationshipIsWarning ? Design.Palette.warning : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ModuleEditorControlRow("模块标签", icon: "tag") {
                HStack(spacing: 8) {
                    TextField("模块标签", text: $category, prompt: Text("例如：广告过滤"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("module-editor.category")
                    Menu("常用标签") {
                        ForEach(commonCategories, id: \.self) { option in
                            Button { category = option } label: {
                                if category == option {
                                    Label(option, systemImage: "checkmark")
                                } else {
                                    Text(option)
                                }
                            }
                        }
                    }
                    .disabled(commonCategories.isEmpty)
                    .fixedSize()
                    .help(commonCategories.isEmpty ? "当前工作区还没有模块标签，可手动输入。" : "选择当前工作区已使用的标签")
                    .accessibilityIdentifier("module-editor.common-categories")
                }
            }
            ModuleEditorControlRow("存放文件夹", icon: "folder") {
                ModuleEditorFolderPicker(
                    outputFolder: $outputFolder,
                    folders: folders,
                    onCreateFolder: onCreateFolder
                )
            }
        }
    }
}

struct ModuleEditorIconSection: View {
    @Binding var iconURL: String
    let displayedIconPreviewURL: URL?
    let hasCustomIconInput: Bool
    let customIconInputIsInvalid: Bool
    let iconURLHint: String

    var body: some View {
        ModuleEditorSection("图标") {
            ModuleEditorControlRow("图标 URL", icon: "photo") {
                HStack(spacing: 8) {
                    TextField("图标 URL", text: $iconURL, prompt: Text("https://example.com/icon.png"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                    if hasCustomIconInput {
                        Button {
                            iconURL = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                        .help("清空自定义图标")
                    }
                    DraftModuleIconPreview(
                        url: displayedIconPreviewURL,
                        size: 30,
                        isInvalid: customIconInputIsInvalid
                    )
                }
            }
            ModuleEditorInfoRow(customIconInputIsInvalid ? "检查" : "兼容性", icon: customIconInputIsInvalid ? "exclamationmark.triangle" : "info.circle") {
                Text(iconURLHint)
                    .font(.caption)
                    .foregroundStyle(customIconInputIsInvalid ? Design.Palette.warning : .secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ModuleEditorPublishingSection: View {
    @Binding var outputFileName: String
    @Binding var outputFormat: ModuleOutputFormat
    let publishedRelativePath: String
    let outputPathNotice: ModuleOutputPathNotice?

    var body: some View {
        ModuleEditorSection("输出") {
            ModuleEditorControlRow("输出客户端", icon: "arrow.triangle.2.circlepath") {
                Picker("输出客户端", selection: $outputFormat) {
                    ForEach(ModuleOutputFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("module-editor.output-format")
            }
            ModuleEditorTextFieldRow(title: "输出文件名", icon: "doc", text: $outputFileName, prompt: "留空时根据显示名称生成")
            ModuleEditorInfoRow("输出路径", icon: "folder") {
                ModuleEditorOutputPathRow(
                    relativePath: publishedRelativePath,
                    notice: outputPathNotice
                )
            }
        }
    }
}

struct ModuleEditorSourceSection: View {
    @Binding var sourceURL: String
    @Binding var sourceFormat: ModuleSourceFormat

    var body: some View {
        ModuleEditorSection("更新来源") {
            ModuleEditorTextFieldRow(
                title: "更新地址",
                icon: "link",
                text: $sourceURL,
                prompt: "https://example.com/module.plugin 或 file:///.../Demo.sgmodule",
                accessibilityIdentifier: "module-editor.source-url"
            )
            ModuleEditorControlRow("来源格式", icon: "doc.text") {
                Picker("来源格式", selection: $sourceFormat) {
                    ForEach(ModuleSourceFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220, alignment: .leading)
            }
            ModuleEditorInfoRow("支持格式", icon: "info.circle") {
                Text("自动识别 Surge、Loon 与 Quantumult X，也支持本地模块文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ModuleEditorConversionSection: View {
    @Binding var isAdvancedExpanded: Bool
    @Binding var scriptHubOptions: ScriptHubOptions
    let isNativeModule: Bool

    var body: some View {
        ModuleEditorSection("转换") {
            Button {
                withAnimation(.snappy) { isAdvancedExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .rotationEffect(.degrees(isAdvancedExpanded ? 90 : 0))
                    Text("高级")
                    Spacer()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isAdvancedExpanded {
                if isNativeModule {
                    Label(
                        "来源与输出客户端兼容，将保留原生格式生成独立输出；高级转换选项不会应用。",
                        systemImage: "arrow.triangle.branch"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                } else {
                    ScriptHubAdvancedOptionsView(options: $scriptHubOptions)
                }
            }
            Text("跨客户端转换使用 Script-Hub 的格式和脚本转换控制。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
