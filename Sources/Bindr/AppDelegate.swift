import AppKit
import Combine
import SwiftUI
import BindrCore
import BindrConvert

/// The menu bar shell: an `NSStatusItem` that accepts file drops, and an `NSPopover` hosting SwiftUI.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSDraggingDestination {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var model: AppModel!
    private var hotKey: HotKey?
    private lazy var settingsWindow = SettingsWindowController(model: model)
    private var cancellables = Set<AnyCancellable>()
    private var dragHover = false { didSet { updateIcon(model.iconState) } }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel(library: Library(root: AppModel.storedLibraryRoot))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityTitle("Bindr")
            button.toolTip = "Bindr: drop course files here"
            // NSWindow forwards drag-and-drop to its delegate, so the icon itself accepts files.
            button.window?.registerForDraggedTypes([.fileURL])
            button.window?.delegate = self
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: AppModel.popoverSize.width, height: AppModel.popoverSize.height)
        popover.contentViewController = NSHostingController(rootView: RootView().environmentObject(model))

        model.showPopover = { [weak self] in self?.showPopover() }
        model.openSettings = { [weak self] tab in self?.settingsWindow.show(tab: tab) }
        NSApp.mainMenu = Self.mainMenu(target: self)
        model.closePopover = { [weak self] in self?.popover.performClose(nil) }
        model.setPopoverPinned = { [weak self] pinned in self?.popover.behavior = pinned ? .applicationDefined : .transient }
        QuickLook.shared.setPinned = { [weak self] pinned in self?.popover.behavior = pinned ? .applicationDefined : .transient }
        model.$iconState
            .sink { [weak self] state in self?.updateIcon(state) }
            .store(in: &cancellables)

        hotKey = HotKey { [weak self] in self?.togglePopover() }

        if !model.onboarded {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showPopover() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // "Open With → Bindr" and files dropped on the app in Finder.
        model.receive(urls)
        showPopover()
    }

    // MARK: Clicks

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        model.reload()
        model.snapshot()
        NSApp.activate()
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Add Files…", action: #selector(addFiles), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Open Library in Finder", action: #selector(openLibrary), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Bindr", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func addFiles() {
        model.chooseFiles(course: nil)
    }

    @objc private func openLibrary() {
        NSWorkspace.shared.open(model.library.root)
    }

    @objc func openSettings() {
        settingsWindow.show()
    }

    /// Never shown (menu bar apps have no menu bar of their own), but it makes the standard
    /// shortcuts work: ⌘, ⌘W ⌘Q and the Edit commands in text fields.
    private static func mainMenu(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        let app = NSMenu(title: "Bindr")
        app.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = target
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Bindr", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for menu in [app, file, edit] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    // MARK: Drag and drop on the icon

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(sender).isEmpty else { return [] }
        dragHover = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        return .copy
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragHover ? .copy : []
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        dragHover = false
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dragHover = false
        let urls = fileURLs(sender)
        guard !urls.isEmpty else { return false }
        model.receive(urls)
        showPopover()
        return true
    }

    // MARK: Icon

    private func updateIcon(_ state: AppModel.IconState) {
        guard let button = statusItem?.button else { return }
        let image: NSImage?
        if dragHover {
            image = NSImage(systemSymbolName: "books.vertical.fill", accessibilityDescription: "Drop to add to Bindr")
        } else {
            switch state {
            case .idle:
                image = NSImage(systemSymbolName: "books.vertical", accessibilityDescription: "Bindr")
            case .converting(let progress):
                image = Self.ringImage(progress)
            case .done:
                image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "Ready to study")
            case .attention:
                image = Self.badgedImage()
            }
        }
        image?.isTemplate = true
        button.image = image
    }

    /// A small circular progress ring, drawn as a template image so it follows the menu bar's colors.
    private static func ringImage(_ progress: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let r = rect.insetBy(dx: 2.5, dy: 2.5)
            let track = NSBezierPath(ovalIn: r)
            track.lineWidth = 2
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()
            let arc = NSBezierPath()
            let center = NSPoint(x: r.midX, y: r.midY)
            let end = 90 - 360 * max(0.04, min(1, progress))
            arc.appendArc(withCenter: center, radius: r.width / 2, startAngle: 90, endAngle: end, clockwise: true)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()
            return true
        }
        image.accessibilityDescription = "Converting \(Int(progress * 100))%"
        return image
    }

    private static func badgedImage() -> NSImage {
        let base = NSImage(systemSymbolName: "books.vertical", accessibilityDescription: "Bindr needs attention")
        return NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            base?.draw(in: rect.insetBy(dx: 1, dy: 1))
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.maxX - 6, y: rect.maxY - 6, width: 6, height: 6)).fill()
            return true
        }
    }
}
