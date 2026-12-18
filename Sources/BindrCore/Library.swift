import Foundation

/// Errors shown to the student or returned to the AI. Messages are plain English.
public enum BindrError: Error, LocalizedError, Equatable {
    case outsideLibrary(String)
    case notFound(String)
    case unsupported(String)
    case invalid(String)
    case conversionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .outsideLibrary(let p): "“\(p)” is outside the Bindr library."
        case .notFound(let what): "Couldn't find \(what)."
        case .unsupported(let what): "Bindr can't read \(what) yet."
        case .invalid(let why): why
        case .conversionFailed(let why): "Conversion failed: \(why)"
        }
    }
}

/// The library folder (default `~/Documents/Bindr`) and every path inside it.
/// Files are the single source of truth: the app and `bindr-mcp` both use this.
public struct Library: Sendable, Hashable {
    public let root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Documents/Bindr", directoryHint: .isDirectory)
    }

    // MARK: Library-level files

    public var metaDir: URL { root.appending(path: ".bindr", directoryHint: .isDirectory) }
    public var manifestFile: URL { metaDir.appending(path: "library.json") }
    public var preferencesFile: URL { metaDir.appending(path: "preferences.json") }
    public var jobsFile: URL { metaDir.appending(path: "jobs.json") }
    public var statusFile: URL { metaDir.appending(path: "mcp-status.json") }
    public var indexFile: URL { metaDir.appending(path: "index.sqlite") }
    public var agentsFile: URL { root.appending(path: "AGENTS.md") }
    public var claudeFile: URL { root.appending(path: "CLAUDE.md") }
    public var projectMCPFile: URL { root.appending(path: ".mcp.json") }

    // MARK: Course-level paths

    public func courseDir(_ course: String) -> URL {
        root.appending(path: course, directoryHint: .isDirectory)
    }
    public func courseFile(_ course: String) -> URL { courseDir(course).appending(path: "course.md") }
    public func indexMarkdown(_ course: String) -> URL { courseDir(course).appending(path: "INDEX.md") }
    public func sectionDir(_ course: String, _ section: String) -> URL {
        courseDir(course).appending(path: section, directoryHint: .isDirectory)
    }
    public func sourcesDir(_ course: String) -> URL {
        courseDir(course).appending(path: "_sources", directoryHint: .isDirectory)
    }
    public func studyDir(_ course: String) -> URL {
        courseDir(course).appending(path: "_study", directoryHint: .isDirectory)
    }
    public func logFile(_ course: String) -> URL { studyDir(course).appending(path: "log.jsonl") }
    public func notesDir(_ course: String) -> URL {
        studyDir(course).appending(path: "notes", directoryHint: .isDirectory)
    }

    // MARK: Safety

    private var resolvedRootPath: String {
        root.resolvingSymlinksInPath().path
    }

    /// Resolves a library-relative path (or `bindr://` URI) and guarantees it stays inside the library.
    public func resolve(_ relative: String) throws -> URL {
        var rel = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        if rel.hasPrefix("bindr://") { rel.removeFirst("bindr://".count) }
        if let hash = rel.firstIndex(of: "#") { rel = String(rel[..<hash]) }
        guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.hasPrefix("~") else {
            throw BindrError.outsideLibrary(relative)
        }
        let url = root.appending(path: rel).standardizedFileURL.resolvingSymlinksInPath()
        let base = resolvedRootPath
        guard url.path == base || url.path.hasPrefix(base + "/") else {
            throw BindrError.outsideLibrary(relative)
        }
        return url
    }

    /// The path of `url` relative to the library root, using `/` separators.
    public func relativePath(of url: URL) -> String {
        let p = url.standardizedFileURL.resolvingSymlinksInPath().path
        let base = resolvedRootPath + "/"
        return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
    }
}

// MARK: - Small file helpers

extension FileManager {
    func ensureDirectory(_ url: URL) throws {
        try createDirectory(at: url, withIntermediateDirectories: true)
    }

    func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}

extension String {
    func write(atomicallyTo url: URL) throws {
        try FileManager.default.ensureDirectory(url.deletingLastPathComponent())
        try Data(utf8).write(to: url, options: .atomic)
    }

    /// Writes only if the content changed, so file watchers and iCloud stay quiet.
    func writeIfChanged(to url: URL) throws {
        if let old = try? String(contentsOf: url, encoding: .utf8), old == self { return }
        try write(atomicallyTo: url)
    }
}

/// Dates are stored as ISO 8601 (`2026-12-15T14:02:00Z`) and days as `2026-12-15`.
public enum BindrDate {
    public static func stamp(_ date: Date = Date()) -> String {
        date.formatted(.iso8601)
    }

    public static func parse(_ s: String) -> Date? {
        if let d = try? Date(s, strategy: .iso8601) { return d }
        // Accept the short form used in the plan: 2026-12-15T14:02Z
        if s.hasSuffix("Z"), s.count == 17, let d = try? Date(String(s.dropLast()) + ":00Z", strategy: .iso8601) {
            return d
        }
        return day(s)
    }

    public static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func day(_ s: String, calendar: Calendar = .current) -> Date? {
        let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Whole days from today until `date` (negative if past).
    public static func daysUntil(_ date: Date, from now: Date = Date(), calendar: Calendar = .current) -> Int {
        let a = calendar.startOfDay(for: now), b = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}
