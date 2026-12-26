import AppKit
import SwiftUI

/// Keeps the app resident in the menu bar by turning the main window's close
/// button into a hide action. Adapted from upstream EEliberto/SurgeRelay-macOS.
@MainActor
struct MainWindowCloseBehavior: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.model = model
        DispatchQueue.main.async { context.coordinator.install(on: view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.model = model
        DispatchQueue.main.async { context.coordinator.install(on: view.window) }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var model: AppModel?
        private weak var window: NSWindow?

        func install(on candidate: NSWindow?) {
            guard let candidate, window !== candidate,
                  let closeButton = candidate.standardWindowButton(.closeButton) else { return }
            candidate.titlebarSeparatorStyle = .line
            window = candidate
            closeButton.target = self
            closeButton.action = #selector(hideMainWindow)
        }

        @objc private func hideMainWindow() {
            if let leave = model?.leaveEditor { leave { [weak self] in self?.hide() } }
            else { hide() }
        }

        private func hide() {
            window?.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
