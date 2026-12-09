import SwiftUI

struct ArgumentsSection: View {
    let module: RelayModule
    @Binding var argumentInfo: ModuleArgumentInfo

    @Environment(AppModel.self) private var model

    var body: some View {
        if !argumentInfo.definitions.isEmpty {
            DetailInfoSection(
                "模块参数",
                trailingActionTitle: module.argumentOverrides.isEmpty ? nil : "恢复默认值",
                trailingAction: module.argumentOverrides.isEmpty ? nil : {
                    model.resetModuleArguments(moduleID: module.id)
                }
            ) {
                ForEach(argumentInfo.definitions) { definition in
                    argumentControl(definition)
                }
                HStack {
                    Text("设置发布默认值；在目标客户端内仍可按需覆盖参数。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 6)

                if let help = argumentInfo.helpText {
                    DisclosureGroup("参数说明") {
                        Text(help)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                }
            }
            .disabled(model.isWorking)
        }
    }

    @ViewBuilder
    private func argumentControl(_ definition: ModuleArgumentDefinition) -> some View {
        if ["true", "false"].contains(definition.defaultValue.lowercased()) {
            DetailControlRow(label: definition.key, icon: "switch.2") {
                Toggle(definition.key, isOn: Binding(
                    get: { argumentValue(for: definition).lowercased() == "true" },
                    set: { enabled in
                        model.setModuleArgument(
                            moduleID: module.id,
                            key: definition.key,
                            value: enabled ? "true" : "false",
                            defaultValue: definition.defaultValue
                        )
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        } else {
            let value = argumentValue(for: definition)
            DetailControlRow(label: definition.key, icon: "text.cursor") {
                TextField(
                    definition.key,
                    text: Binding(
                        get: { argumentValue(for: definition) },
                        set: { newValue in
                            model.setModuleArgument(
                                moduleID: module.id,
                                key: definition.key,
                                value: newValue,
                                defaultValue: definition.defaultValue
                            )
                        }
                    ),
                    prompt: Text(definition.defaultValue)
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 160, maxWidth: 280)
            }
            .help("默认值：\(definition.defaultValue)；当前值：\(value)")
        }
    }

    private func argumentValue(for definition: ModuleArgumentDefinition) -> String {
        model.modules.first(where: { $0.id == module.id })?.argumentOverrides[definition.key] ?? definition.defaultValue
    }
}