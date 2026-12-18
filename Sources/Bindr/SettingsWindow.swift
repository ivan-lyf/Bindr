import AppKit
import SwiftUI

/// A standard Mac settings window with toolbar tabs, opened with ⌘, or the gear in the popover.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func pane(_ title: String, _ symbol: String, _ view: some View) {
            let host = NSHostingController(rootView: view.environmentObject(model))
            host.sizingOptions = [.preferredContentSize]
            host.title = title
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        pane("General", "gearshape", GeneralSettings())
        pane("Learning", "graduationcap", LearningSettings())
        pane("Connections", "link", ConnectionsSettings())
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("BindrSettings")
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(tab: Int? = nil) {
        if let tab, let tabs = window?.contentViewController as? NSTabViewController, tab < tabs.tabViewItems.count {
            tabs.selectedTabViewItemIndex = tab
        }
        model.closePopover()
        NSApp.activate()
        if window?.isVisible == false { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
