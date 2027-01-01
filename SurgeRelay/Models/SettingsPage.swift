import Foundation

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, workspaces, publishing, sharedModules, sourceHealth, credentials, diagnostics

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "通用"
        case .workspaces: "工作区与模板"
        case .publishing: "发布"
        case .sharedModules: "跨设备模块"
        case .sourceHealth: "来源健康"
        case .credentials: "凭据"
        case .diagnostics: "诊断"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .workspaces: "square.stack.3d.up"
        case .publishing: "square.and.arrow.up"
        case .sharedModules: "externaldrive.badge.icloud"
        case .sourceHealth: "heart.text.square"
        case .credentials: "key"
        case .diagnostics: "waveform.path.ecg"
        }
    }
}
