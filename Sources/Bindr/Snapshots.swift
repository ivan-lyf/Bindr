#if DEBUG
import AppKit
import SwiftUI
import BindrCore

/// Development aid: renders every popover screen to PNGs and quits.
/// Run `BINDR_SNAPSHOTS=<folder> .build/debug/Bindr -libraryPath <library> -onboarded YES`.
@MainActor
enum Snapshots {
    static func runIfRequested() -> Bool {
        guard let out = ProcessInfo.processInfo.environment["BINDR_SNAPSHOTS"] else { return false }
        let folder = URL(fileURLWithPath: out, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel(library: Library(root: AppModel.storedLibraryRoot))
        let first = model.courses.max { $0.review.count < $1.review.count }
        let material = model.courses.flatMap { $0.sections.flatMap(\.materials) }
            .max { model.history.versions(of: $0.path).count < model.history.versions(of: $1.path).count }
        var screens: [(String, () -> Void)] = [
            ("1-home", { model.route = [] }),
            ("4-connect", { model.route = [.connect] }),
            ("5-new-course", { model.route = [.newCourse] }),
            ("7-onboarding", { model.route = []; model.onboarded = false }),
        ]
        if let first {
            screens.append(("2-course", { model.route = [.course(first.course.slug)] }))
            screens.append(("6-add-to", {
                model.pendingDrop = PendingDrop(urls: [URL(fileURLWithPath: "/tmp/Lecture 10.pdf")], course: first.course.slug, section: nil)
            }))
        }
        if let material {
            screens.append(("8-history", { model.route = [.history(material)] }))
        }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (name, setUp) in screens {
                model.pendingDrop = nil
                model.onboarded = true
                setUp()
                let host = NSHostingView(rootView: RootView().environmentObject(model))
                let size = AppModel.popoverSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                window.backgroundColor = .windowBackgroundColor
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.contentView = host
                window.center()
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1.2))
                // Capture the real window: offscreen rendering drops SwiftUI text and materials.
                let suffix = appearance == .aqua ? "light" : "dark"
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), folder.appending(path: "\(name)-\(suffix).png").path]
                try? capture.run()
                capture.waitUntilExit()
                window.orderOut(nil)
            }
        }
        // The settings window, one image per tab.
        let settings = SettingsWindowController(model: model)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (i, name) in ["general", "learning", "connections"].enumerated() {
                guard let window = settings.window, let tabs = window.contentViewController as? NSTabViewController else { break }
                window.appearance = NSAppearance(named: appearance)
                tabs.selectedTabViewItemIndex = i
                window.center()
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1.2))
                let suffix = appearance == .aqua ? "light" : "dark"
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), folder.appending(path: "9-settings-\(name)-\(suffix).png").path]
                try? capture.run()
                capture.waitUntilExit()
            }
        }
        settings.window?.orderOut(nil)

        // The real popover over the desktop, to show the system glass material around it.
        if let screen = NSScreen.main {
            let anchor = NSWindow(contentRect: NSRect(x: screen.frame.midX - 10, y: screen.visibleFrame.maxY - 2, width: 20, height: 2),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            anchor.backgroundColor = .clear
            anchor.level = .statusBar
            anchor.orderFrontRegardless()
            let popover = NSPopover()
            popover.behavior = .applicationDefined
            popover.animates = false
            popover.contentSize = AppModel.popoverSize
            popover.contentViewController = NSHostingController(rootView: RootView().environmentObject(model))
            var routes: [(String, [Route])] = [("home", [])]
            if let first { routes.append(("course", [.course(first.course.slug)])) }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                for (name, route) in routes {
                    model.pendingDrop = nil
                    model.route = route
                    if !popover.isShown, let view = anchor.contentView {
                        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
                    }
                    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                    guard let frame = popover.contentViewController?.view.window?.frame else { continue }
                    let top = screen.frame.maxY - frame.maxY
                    let rect = "\(Int(frame.minX) - 60),\(Int(top) - 30),\(Int(frame.width) + 120),\(Int(frame.height) + 90)"
                    let suffix = appearance == .aqua ? "light" : "dark"
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-x", "-R", rect, folder.appending(path: "10-popover-\(name)-\(suffix).png").path]
                    try? capture.run()
                    capture.waitUntilExit()
                }
            }
            popover.close()
            anchor.orderOut(nil)
            NSApp.appearance = nil
        }
        return true
    }
}
#endif
