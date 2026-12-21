import Foundation
import CoreServices

/// Watches the library folder with FSEvents and calls back once things settle, so the popover
/// shows what the AI or Finder just changed, without polling. While nothing changes, Bindr
/// does no work at all.
final class LibraryWatcher: @unchecked Sendable {
    /// What changed: notes and course files, or only the study logs and status that the AI writes.
    struct Change: OptionSet, Sendable {
        let rawValue: Int
        static let files = Change(rawValue: 1)
        static let status = Change(rawValue: 2)
    }

    private let root: URL
    private let onChange: @MainActor (Change) -> Void
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "Bindr.LibraryWatcher")

    init(root: URL, onChange: @escaping @MainActor (Change) -> Void) {
        self.root = root.resolvingSymlinksInPath()
        self.onChange = onChange
    }

    deinit { stop() }

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<LibraryWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            watcher.handle(Array(list.prefix(count)))
        }
        // One second of latency batches a burst of writes (a conversion, a quiz answer) into one call.
        stream = FSEventStreamCreate(nil, callback, &context, [root.path] as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagIgnoreSelf | kFSEventStreamCreateFlagUseCFTypes))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func handle(_ paths: [String]) {
        var change: Change = []
        let prefix = root.path + "/"
        for path in paths {
            let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
            let change1 = Self.classify(relative)
            change.formUnion(change1)
        }
        guard !change.isEmpty else { return }
        let onChange = self.onChange
        Task { @MainActor in onChange(change) }
    }

    /// Which paths matter: the search index, conversion queue, `.git` and Finder litter don't.
    static func classify(_ relative: String) -> Change {
        let name = (relative as NSString).lastPathComponent
        if name == ".DS_Store" || relative.hasPrefix(".git") || relative.contains("/.git/") { return [] }
        if relative.hasPrefix(".bindr/") {
            if name == "mcp-status.json" { return .status }
            if name.hasPrefix("index.sqlite") || name == "jobs.json" { return [] }
            return .files
        }
        if relative.contains("/_study/") { return [.files, .status] }
        return .files
    }
}
