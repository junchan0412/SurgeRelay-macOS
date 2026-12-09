import SwiftUI

struct SourceAndStorageSection: View {
    let module: RelayModule

    @Environment(AppModel.self) private var model

    private var sourceAddressDisplay: String {
        let sourceURL = module.updateSourceURL
        if let url = URL(string: sourceURL), url.isFileURL {
            return url.path
        }
        return sourceURL.removingPercentEncoding ?? sourceURL
    }

    private var sourceAddressCopyValue: String {
        let sourceURL = module.updateSourceURL
        if let url = URL(string: sourceURL), url.isFileURL {
            return url.path
        }
        return sourceURL
    }

    private var registeredSourceAddress: (display: String, copyValue: String)? {
        guard let initialSourceURL = module.initialSourceURL,
              !ModuleSourceIdentity.matches(initialSourceURL, module.sourceURL) else {
            return nil
        }
        if let url = URL(string: module.sourceURL), url.isFileURL {
            return (url.path, url.path)
        }
        return (
            module.sourceURL.removingPercentEncoding ?? module.sourceURL,
            module.sourceURL
        )
    }

    private var localStoragePath: String? {
        guard module.hasLocalStorageTarget else { return nil }
        return module.localStorageRelativePath ?? module.publishedRelativePath
    }

    private var standaloneStorageDescription: String { module.standaloneStorageDetail }

    private var iconURLDisplay: String? {
        module.customIconURL ?? module.iconURL
    }

    var body: some View {
        detailSection("管理关系") {
            detailRow("更新地址", value: sourceAddressDisplay, icon: "link", monospaced: true, copyValue: sourceAddressCopyValue)
            detailRow("发布位置", value: standaloneStorageDescription, icon: module.standaloneStorageSystemImage)
            detailRow(
                "输出路径",
                value: module.publishedRelativePath,
                icon: "doc.badge.gearshape",
                monospaced: true,
                copyValue: module.publishedRelativePath
            )
            DisclosureGroup("更多来源与显示元数据") {
                VStack(alignment: .leading, spacing: 0) {
                    detailRow("初始来源", value: module.initialSource.title, icon: module.initialSource.systemImage)
                    if let initialSourceURL = module.initialSourceURL,
                       !ModuleSourceIdentity.matches(initialSourceURL, module.updateSourceURL) {
                        detailRow("订阅原始地址", value: initialSourceURL, icon: "link", monospaced: true, copyValue: initialSourceURL)
                    }
                    if let localStoragePath, localStoragePath != module.publishedRelativePath {
                        detailRow("本地相对路径", value: localStoragePath, icon: "folder", monospaced: true, copyValue: localStoragePath)
                    }
                    if let registeredSourceAddress {
                        detailRow("登记地址", value: registeredSourceAddress.display, icon: "link", monospaced: true, copyValue: registeredSourceAddress.copyValue)
                    }
                    detailRow("来源格式", value: module.sourceFormatDisplayTitle, icon: "doc.text")
                    detailRow("输出客户端", value: module.outputFormat.title, icon: "arrow.triangle.2.circlepath")
                    if let subscription = module.scriptHubSubscription {
                        detailRow("来源记录", value: subscription.displaySummary, icon: "point.3.connected.trianglepath.dotted")
                        detailRow("模块链接", value: subscription.subscriptionURL, icon: "link.badge.plus", monospaced: true, copyValue: subscription.subscriptionURL)
                        if let outputName = subscription.outputName {
                            detailRow("原输出名", value: outputName, icon: "doc.text", monospaced: true)
                        }
                    }
                    detailRow("模块标签", value: module.category.isEmpty ? "未设置" : module.category, icon: "tag")
                    detailRow("存放文件夹", value: ModuleOutputFolder.displayTitle(for: module.outputFolder), icon: "folder")
                    detailRow("图标来源", value: module.iconSourceDescription, icon: "photo")
                    if let iconURLDisplay {
                        detailRow("图标地址", value: iconURLDisplay, icon: "link", monospaced: true, copyValue: iconURLDisplay)
                    }
                }
                .padding(.top, 4)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
        }
    }

    private func detailSection<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        DetailInfoSection(title, content: content)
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