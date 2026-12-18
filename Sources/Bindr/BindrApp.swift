import AppKit

@main
@MainActor
enum BindrApp {
    static func main() {
        let app = NSApplication.shared
        #if DEBUG
        app.setActivationPolicy(.accessory)
        if Snapshots.runIfRequested() { return }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        // Menu bar only: no Dock icon, no main window (also set by LSUIElement in Info.plist).
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
