import AppKit
import Quartz

/// Shows notes and originals in the system Quick Look panel (Space, as in Finder).
@MainActor
final class QuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLook()
    private var urls: [URL] = []
    /// Keeps the popover open while the panel is up; called with false when it closes.
    var setPinned: (Bool) -> Void = { _ in }

    var isVisible: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func toggle(_ url: URL) {
        if isVisible, urls == [url] {
            QLPreviewPanel.shared().orderOut(nil)
            setPinned(false)
            return
        }
        urls = [url]
        guard let panel = QLPreviewPanel.shared() else { return }
        setPinned(true)
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { urls[index] as NSURL }
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { setPinned(false) }
    }
}
