import AppKit
import SwiftUI

@main
struct NotchDropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var panelsCoordinator: NotchPanelsCoordinator?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let model = AppModel()
        let coordinator = NotchPanelsCoordinator(model: model)
        self.model = model
        panelsCoordinator = coordinator
        statusController = StatusItemController(panelsCoordinator: coordinator)
        coordinator.showOnEveryScreen()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelsCoordinator?.stop()
        model?.stop()
    }

    @objc private func screenConfigurationChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.panelsCoordinator?.rebuildPanels()
        }
    }
}

@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private weak var panelsCoordinator: NotchPanelsCoordinator?
    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        let quitItem = NSMenuItem(title: "Quit NotchDrop", action: #selector(quitApplication), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }()

    init(panelsCoordinator: NotchPanelsCoordinator) {
        self.panelsCoordinator = panelsCoordinator
        super.init()

        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "rectangle.topthird.inset.filled",
                accessibilityDescription: "Open NotchDrop"
            )
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "NotchDrop"
        }
    }

    @objc private func togglePanel() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            item.menu = contextMenu
            item.button?.performClick(nil)
            item.menu = nil
            return
        }
        panelsCoordinator?.togglePanel(at: NSEvent.mouseLocation)
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }
}
