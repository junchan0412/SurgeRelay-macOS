import Foundation

@MainActor
extension AppModel {
    func startNetworkRecoveryMonitor() {
        networkPathMonitor.onBecameReachable = { [weak self] in
            Task { @MainActor [weak self] in self?.handleNetworkBecameReachable() }
        }
        networkPathMonitor.start()
    }

    func handleNetworkBecameReachable() {
        guard workspaceIsActive, !isWorkspaceTransitioning else { return }
        scheduleSharedModuleRegistrySync()
        if settings.publishToGitHub, settings.automaticallyPublish, !isWorking,
           automaticPublishRunsAt == nil {
            statusMessage = "网络已恢复，已重新排队自动发布"
            scheduleAutomaticPublish()
        }
    }
}
