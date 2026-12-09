import SwiftUI

struct AdvancedSection: View {
    let module: RelayModule

    var body: some View {
        if let summary = module.scriptHubOptions.configuredSummary {
            DetailInfoSection("转换高级选项") {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12))
                        .foregroundStyle(Design.Palette.icon)
                        .frame(width: Design.Row.iconWidth)
                    Text(summary)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
            }
        }
    }
}