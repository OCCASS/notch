import AppKit
import Combine
import SwiftUI

enum PanelTab: String, CaseIterable, Identifiable {
    case music
    case screenshots
    case clipboard
    case todo
    case calendar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "Music"
        case .screenshots: "Shots"
        case .clipboard: "Clipboard"
        case .todo: "ToDo"
        case .calendar: "Calendar"
        }
    }

    var icon: String {
        switch self {
        case .music: "waveform"
        case .screenshots: "camera.viewfinder"
        case .clipboard: "doc.on.clipboard"
        case .todo: "checkmark.circle"
        case .calendar: "calendar"
        }
    }
}

@MainActor
final class PanelState: ObservableObject {
    @Published var isExpanded = false
    @Published var contentVisible = false
    @Published var selectedTab: PanelTab = .music
    @Published var topChromeHeight: CGFloat = 42
    @Published var hasHardwareNotch = true
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchPanelController {
    let model: AppModel
    let state = PanelState()

    private let panel: NotchPanel
    private let screen: NSScreen
    private var collapseWorkItem: DispatchWorkItem?
    private var contentWorkItem: DispatchWorkItem?
    private var frameWorkItem: DispatchWorkItem?
    private var globalMouseMonitor: Any?
    private var modalIsPresented = false
    private var contentRevealNotBefore = Date.distantPast
    private var suppressHoverUntil = Date.distantPast

    private let expandedWidth: CGFloat = 690
    private let contentAreaHeight: CGFloat = 182

    init(model: AppModel, screen: NSScreen) {
        self.model = model
        self.screen = screen
        panel = NotchPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none

        let root = NotchRootView(
            model: model,
            state: state,
            onHoverChanged: { [weak self] hovering in self?.hoverChanged(hovering) },
            onModalPresentationChanged: { [weak self] presented in
                self?.modalPresentationChanged(presented)
            }
        )
        panel.contentView = NSHostingView(rootView: root)
        panel.contentView?.wantsLayer = true

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.updatePointerState() }
        }
    }

    func showCollapsed() {
        state.isExpanded = false
        state.contentVisible = false
        reposition(animated: false)
        panel.orderFrontRegardless()
    }

    func stopTrackingPointer() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        collapseWorkItem?.cancel()
        contentWorkItem?.cancel()
        frameWorkItem?.cancel()
        panel.orderOut(nil)
    }

    func toggle() {
        state.isExpanded ? collapse() : expand()
    }

    func expand() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        frameWorkItem?.cancel()
        frameWorkItem = nil
        contentWorkItem?.cancel()
        contentWorkItem = nil
        applyMetrics(for: screen)
        state.contentVisible = false
        state.isExpanded = true
        contentRevealNotBefore = Date().addingTimeInterval(0.10)
        reposition(animated: true)
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state.isExpanded else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                self.state.contentVisible = true
            }
        }
        contentWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.105, execute: work)
    }

    func collapse() {
        beginCollapse(force: true)
    }

    private func beginCollapse(force: Bool) {
        guard force || !modalIsPresented else {
            revealContentIfNeeded()
            return
        }

        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        contentWorkItem?.cancel()
        contentWorkItem = nil
        frameWorkItem?.cancel()
        frameWorkItem = nil

        if force {
            suppressHoverUntil = Date().addingTimeInterval(0.50)
        }

        withAnimation(.easeOut(duration: 0.10)) {
            state.contentVisible = false
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !force, self.pointerIsInsidePanel() {
                self.revealContentIfNeeded()
                return
            }
            self.state.isExpanded = false
            self.reposition(animated: true)
        }
        frameWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055, execute: work)
    }

    func reposition(animated: Bool) {
        applyMetrics(for: screen)

        let size = panelSize(expanded: state.isExpanded)
        let target = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = state.isExpanded ? 0.46 : 0.32
                context.timingFunction = state.isExpanded
                    ? CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.30, 1.0)
                    : CAMediaTimingFunction(controlPoints: 0.40, 0.0, 0.20, 1.0)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }

    private func applyMetrics(for screen: NSScreen) {
        let hasHardwareNotch = screen.safeAreaInsets.top > 0 &&
            (screen.auxiliaryTopLeftArea != nil || screen.auxiliaryTopRightArea != nil)
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        let topChromeHeight: CGFloat

        if hasHardwareNotch {
            topChromeHeight = screen.safeAreaInsets.top
        } else {
            topChromeHeight = min(max(menuBarHeight, 26), 32)
        }

        if state.hasHardwareNotch != hasHardwareNotch {
            state.hasHardwareNotch = hasHardwareNotch
        }
        if abs(state.topChromeHeight - topChromeHeight) > 0.5 {
            state.topChromeHeight = topChromeHeight
        }
    }

    private func panelSize(expanded: Bool) -> NSSize {
        if expanded {
            return NSSize(
                width: expandedWidth,
                height: contentAreaHeight + state.topChromeHeight
            )
        }
        return NSSize(
            width: state.hasHardwareNotch ? hardwareNotchWidth() : 188,
            height: state.topChromeHeight
        )
    }

    private func hardwareNotchWidth() -> CGFloat {
        guard let leftArea = screen.auxiliaryTopLeftArea,
              let rightArea = screen.auxiliaryTopRightArea else {
            return 220
        }
        return max(rightArea.minX - leftArea.maxX, 180)
    }

    private func hoverChanged(_ hovering: Bool) {
        guard Date() >= suppressHoverUntil else { return }
        if hovering {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            if !state.isExpanded {
                expand()
            } else {
                revealContentIfNeeded()
            }
        } else {
            DispatchQueue.main.async { [weak self] in self?.updatePointerState() }
        }
    }

    private func modalPresentationChanged(_ presented: Bool) {
        modalIsPresented = presented
        if presented {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            frameWorkItem?.cancel()
            frameWorkItem = nil
            revealContentIfNeeded()
        } else {
            updatePointerState()
        }
    }

    private func updatePointerState() {
        guard Date() >= suppressHoverUntil else { return }
        if modalIsPresented {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            revealContentIfNeeded()
            return
        }
        if pointerIsInsidePanel() {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            if !state.isExpanded {
                expand()
            } else {
                revealContentIfNeeded()
            }
        } else if state.isExpanded, collapseWorkItem == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.collapseWorkItem = nil
                self.beginCollapse(force: false)
            }
            collapseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        }
    }

    private func pointerIsInsidePanel() -> Bool {
        panel.frame.insetBy(dx: -10, dy: -8).contains(NSEvent.mouseLocation)
    }

    func containsScreenPoint(_ point: NSPoint) -> Bool {
        screen.frame.contains(point)
    }

    private func revealContentIfNeeded() {
        guard state.isExpanded,
              !state.contentVisible,
              Date() >= contentRevealNotBefore else { return }
        frameWorkItem?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            state.contentVisible = true
        }
    }
}

@MainActor
final class NotchPanelsCoordinator {
    let model: AppModel
    private var controllers: [NotchPanelController] = []

    init(model: AppModel) {
        self.model = model
    }

    func showOnEveryScreen() {
        rebuildPanels()
    }

    func rebuildPanels() {
        controllers.forEach { $0.stopTrackingPointer() }
        controllers = NSScreen.screens.map { screen in
            let controller = NotchPanelController(model: model, screen: screen)
            controller.showCollapsed()
            return controller
        }
    }

    func togglePanel(at point: NSPoint) {
        let controller = controllers.first { $0.containsScreenPoint(point) }
            ?? controllers.first
        controller?.toggle()
    }

    func stop() {
        controllers.forEach { $0.stopTrackingPointer() }
        controllers.removeAll()
    }
}
