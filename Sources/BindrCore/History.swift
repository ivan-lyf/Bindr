import Foundation
import CryptoKit

/// One saved state of a file in the library's history.
public struct FileVersion: Sendable, Identifiable, Hashable {
    /// The commit that first recorded this content.
    public let commit: String
    /// The blob id of the file's content in that commit.
    public let blob: String
    public let date: Date
    public let message: String
    public var id: String { commit }
}

/// Local version history for the library, stored as a standard Git repository.
///
/// The repository data lives in `~/Library/Application Support/Bindr/git/<library-id>`, outside
/// Documents, so iCloud never syncs (and corrupts) it. The library holds only a one-line `.git`
/// file pointing there, so `git log` and coding agents still see a normal repository.
///
/// Bindr writes loose objects with its own small writer (SHA-1 + zlib, no third-party code)
/// and never needs the macOS developer tools. It commits the whole library as a snapshot,
/// with no staging index, skipping what `.gitignore` lists (originals, search index, caches).
public struct History: Sendable {
    public let library: Library
    public let gitDir: URL

    /// - Parameter storage: where to keep the repository; defaults to Application Support.
    public init(library: Library, storage: URL? = nil) {
        self.library = library
        gitDir = storage ?? History.defaultStorage(for: library)
    }

    public static func defaultStorage(for library: Library) -> URL {
        let id = LibraryStore(library).loadManifest().id
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "Bindr/git/\(id)", directoryHint: .isDirectory)
    }

    private var fm: FileManager { .default }
    /// False when the student already keeps their own Git repository in the library folder:
    /// Bindr then keeps its history separately and leaves theirs alone.
    private var linksLibrary: Bool { !fm.isDirectory(library.root.appending(path: ".git")) }

    // MARK: - Setup

    /// Creates the repository if needed and points the library's `.git` file at it.
    public func ensure() throws {
        try fm.ensureDirectory(gitDir.appending(path: "objects", directoryHint: .isDirectory))
        try fm.ensureDirectory(gitDir.appending(path: "refs/heads", directoryHint: .isDirectory))
        try fm.ensureDirectory(gitDir.appending(path: "refs/tags", directoryHint: .isDirectory))
        let head = gitDir.appending(path: "HEAD")
        if !fm.fileExists(atPath: head.path) {
            try "ref: refs/heads/main\n".write(atomicallyTo: head)
        }
        let config = gitDir.appending(path: "config")
        if !fm.fileExists(atPath: config.path) {
            // gc.auto = 0: Bindr reads loose objects only, so Git must never pack them on its own.
            try """
            [core]
            \trepositoryformatversion = 0
            \tfilemode = false
            \tbare = false
            \tprecomposeunicode = true
            [gc]
            \tauto = 0

            """.write(atomicallyTo: config)
        }
        if linksLibrary {
            // Rewritten on every launch, so a library synced from another Mac points at this Mac's history.
            try "gitdir: \(gitDir.path)\n".writeIfChanged(to: library.root.appending(path: ".git"))
        }
    }

    // MARK: - Snapshots

    /// Records the current state of the whole library. Returns the new commit id,
    /// or nil when nothing changed since the last snapshot.
    @discardableResult
    public func commit(_ message: String, date: Date = Date()) throws -> String? {
        try ensure()
        return try withLock {
            var cache = StatCache.load(gitDir)
            var seen = Set<String>()
            let tree = try writeTree(library.root, prefix: "", cache: &cache, seen: &seen) ?? writeObject("tree", Data())
            cache.entries = cache.entries.filter { seen.contains($0.key) }
            cache.save(gitDir)

            let parent = headCommit()
            if let parent, (try? readCommit(parent))?.tree == tree { return nil }

            let signature = "Bindr <bindr@localhost> \(Int(date.timeIntervalSince1970)) \(History.timezone(date))"
            var text = "tree \(tree)\n"
            if let parent { text += "parent \(parent)\n" }
            text += "author \(signature)\ncommitter \(signature)\n\n\(message)\n"
            let id = try writeObject("commit", Data(text.utf8))
            try "\(id)\n".write(atomicallyTo: headRefURL())
            if linksLibrary { try? writeIndex(tree: tree) }
            return id
        }
    }

    /// Saved versions of a library-relative file, newest first. Consecutive snapshots with
    /// the same content are one version, dated when that content first appeared.
    public func versions(of path: String, limit: Int = 50, maxCommits: Int = 2000) -> [FileVersion] {
        guard let path = normalized(path) else { return [] }
        var runs: [(commit: String, info: CommitInfo, blob: String?)] = []
        var next = headCommit()
        var walked = 0
        while let id = next, walked < maxCommits, let info = try? readCommit(id) {
            let blob = try? lookup(path, inTree: info.tree)
            if let last = runs.last, last.blob == blob {
                runs[runs.count - 1] = (id, info, blob)   // keep the oldest commit of the run
            } else {
                if runs.filter({ $0.blob != nil }).count > limit { break }
                runs.append((id, info, blob))
            }
            next = info.parent
            walked += 1
        }
        return runs.compactMap { run in
            run.blob.map { FileVersion(commit: run.commit, blob: $0, date: run.info.date, message: run.info.message) }
        }.prefix(limit).map { $0 }
    }

    /// The saved content of a version.
    public func contents(of version: FileVersion) throws -> Data {
        let (type, data) = try readObject(version.blob)
        guard type == "blob" else { throw BindrError.invalid("That version isn't a file.") }
        return data
    }

    /// The blob id the file would have right now, to mark which version is current.
    public func currentBlob(of path: String) -> String? {
        guard let url = try? library.resolve(path), let data = try? Data(contentsOf: url) else { return nil }
        return History.objectID("blob", data)
    }

    /// Puts an earlier version back. The current content is saved first, so restoring can be undone.
    public func restore(_ path: String, to version: FileVersion) throws {
        let url = try library.resolve(path)
        let data = try contents(of: version)
        let name = url.deletingPathExtension().lastPathComponent
        try commit("Before restoring “\(name)”")
        try fm.ensureDirectory(url.deletingLastPathComponent())
        try data.write(to: url, options: .atomic)
        let when = version.date.formatted(date: .abbreviated, time: .shortened)
        try commit("Restored “\(name)” from \(when)")
    }

    // MARK: - What gets saved

    /// Mirrors the `.gitignore` Bindr writes: originals, the search index and app caches stay out.
    static func isIgnored(_ relative: String, name: String, isDirectory: Bool) -> Bool {
        if name == ".DS_Store" || name == ".git" || name == ".Trash" { return true }
        if isDirectory && name == "_sources" { return true }
        if relative.hasPrefix(".bindr/") {
            return name.hasPrefix("index.sqlite") || name == "jobs.json" || name == "mcp-status.json"
        }
        return false
    }

    static let maxFileSize = 50 * 1024 * 1024

    /// Writes the tree for a folder and returns its id, or nil if nothing in it is saved.
    private func writeTree(_ dir: URL, prefix: String, cache: inout StatCache, seen: inout Set<String>) throws -> String? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return nil }
        var entries: [(name: String, isTree: Bool, id: String)] = []
        let names = Set(items.map(\.lastPathComponent))
        for item in items {
            // Git on macOS stores names precomposed (precomposeunicode), so "é" matches either way.
            let name = item.lastPathComponent.precomposedStringWithCanonicalMapping
            let values = try? item.resourceValues(forKeys: Set(keys))
            let isDir = values?.isDirectory ?? false
            let relative = prefix + name
            if History.isIgnored(relative, name: name, isDirectory: isDir) || values?.isSymbolicLink == true { continue }
            if isDir {
                if let id = try writeTree(item, prefix: relative + "/", cache: &cache, seen: &seen) {
                    entries.append((name, true, id))
                }
                continue
            }
            // An iCloud placeholder (".name.icloud") stands for a file that was moved to the cloud:
            // keep its last known content instead of recording it as deleted.
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                let realPath = prefix + real
                if !names.contains(real), let entry = cache.entries[realPath] {
                    entries.append((real, false, entry.id))
                    seen.insert(realPath)
                }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let size = values?.fileSize ?? 0
            if size > History.maxFileSize { continue }
            let mtime = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
            seen.insert(relative)
            if let entry = cache.entries[relative], entry.size == size, entry.mtime == mtime,
               fm.fileExists(atPath: objectURL(entry.id).path) {
                entries.append((name, false, entry.id))
                continue
            }
            guard let data = try? Data(contentsOf: item) else { continue }
            let id = try writeObject("blob", data)
            cache.entries[relative] = .init(mtime: mtime, size: size, id: id)
            entries.append((name, false, id))
        }
        guard !entries.isEmpty else { return nil }
        // Git orders entries by bytes, comparing folders as if their name ended in "/".
        entries.sort { a, b in
            Array((a.name + (a.isTree ? "/" : "")).utf8).lexicographicallyPrecedes(Array((b.name + (b.isTree ? "/" : "")).utf8))
        }
        var data = Data()
        for e in entries {
            data.append(contentsOf: Array("\(e.isTree ? "40000" : "100644") \(e.name)".utf8))
            data.append(0)
            data.append(History.rawID(e.id))
        }
        return try writeObject("tree", data)
    }

    // MARK: - Reading

    struct CommitInfo {
        var tree: String
        var parent: String?
        var date: Date
        var message: String
    }

    func headCommit() -> String? {
        guard let url = try? headRefURL() else { return nil }
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if History.isObjectID(id) { return id }
        }
        // A ref Git packed itself.
        let ref = refName()
        if let packed = try? String(contentsOf: gitDir.appending(path: "packed-refs"), encoding: .utf8) {
            for line in packed.split(separator: "\n") where line.hasSuffix(" \(ref)") {
                let id = String(line.prefix(40))
                if History.isObjectID(id) { return id }
            }
        }
        return nil
    }

    private func refName() -> String {
        let head = (try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8)) ?? ""
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: ") { return String(trimmed.dropFirst(5)) }
        return "refs/heads/main"
    }

    private func headRefURL() throws -> URL {
        let ref = refName()
        guard ref.hasPrefix("refs/"), !ref.contains("..") else { throw BindrError.invalid("Unusual history setup.") }
        return gitDir.appending(path: ref)
    }

    func readCommit(_ id: String) throws -> CommitInfo {
        let (type, data) = try readObject(id)
        guard type == "commit", let text = String(data: data, encoding: .utf8) else {
            throw BindrError.invalid("Damaged history entry.")
        }
        let parts = text.components(separatedBy: "\n\n")
        var tree = "", parent: String?, date = Date.distantPast
        for line in parts[0].split(separator: "\n") {
            if line.hasPrefix("tree ") { tree = String(line.dropFirst(5)) }
            else if line.hasPrefix("parent "), parent == nil { parent = String(line.dropFirst(7)) }
            else if line.hasPrefix("committer ") {
                let fields = line.split(separator: " ")
                if fields.count >= 2, let seconds = TimeInterval(fields[fields.count - 2]) {
                    date = Date(timeIntervalSince1970: seconds)
                }
            }
        }
        let message = parts.dropFirst().joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return CommitInfo(tree: tree, parent: parent, date: date, message: message)
    }

    /// Finds the blob for a path inside a tree.
    func lookup(_ path: String, inTree tree: String) throws -> String? {
        var current = tree
        let components = path.split(separator: "/").map(String.init)
        for (i, component) in components.enumerated() {
            let (type, data) = try readObject(current)
            guard type == "tree" else { return nil }
            guard let entry = History.parseTree(data).first(where: { $0.name == component }) else { return nil }
            let isLast = i == components.count - 1
            if isLast { return entry.isTree ? nil : entry.id }
            guard entry.isTree else { return nil }
            current = entry.id
        }
        return nil
    }

    static func parseTree(_ data: Data) -> [(name: String, isTree: Bool, id: String)] {
        var result: [(String, Bool, String)] = []
        let bytes = [UInt8](data)
        var i = 0
        while i < bytes.count {
            guard let space = bytes[i...].firstIndex(of: 0x20),
                  let nul = bytes[space...].firstIndex(of: 0), nul + 20 < bytes.count + 1 else { break }
            let mode = String(decoding: bytes[i..<space], as: UTF8.self)
            let name = String(decoding: bytes[(space + 1)..<nul], as: UTF8.self)
            let id = bytes[(nul + 1)..<(nul + 21)].map { String(format: "%02x", $0) }.joined()
            result.append((name, mode == "40000", id))
            i = nul + 21
        }
        return result
    }

    private func normalized(_ path: String) -> String? {
        guard let url = try? library.resolve(path) else { return nil }
        let rel = library.relativePath(of: url).precomposedStringWithCanonicalMapping
        return rel.isEmpty ? nil : rel
    }

    // MARK: - Git index

    /// Writes Git's staging index to match a snapshot, so `git status` in the library shows
    /// a clean tree. Bindr itself never reads it.
    private func writeIndex(tree: String) throws {
        var files: [(path: String, id: String)] = []
        func walk(_ id: String, _ prefix: String) throws {
            let (_, data) = try readObject(id)
            for entry in History.parseTree(data) {
                if entry.isTree { try walk(entry.id, prefix + entry.name + "/") }
                else { files.append((prefix + entry.name, entry.id)) }
            }
        }
        try walk(tree, "")
        files.sort { Array($0.path.utf8).lexicographicallyPrecedes(Array($1.path.utf8)) }

        var data = Data("DIRC".utf8)
        func put32(_ v: UInt32) { data.append(contentsOf: [UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }
        put32(2)
        put32(UInt32(files.count))
        for file in files {
            let start = data.count
            var st = stat()
            let hasStat = lstat(library.root.appending(path: file.path).path, &st) == 0
            let fields: [Int] = hasStat
                ? [st.st_ctimespec.tv_sec, st.st_ctimespec.tv_nsec, st.st_mtimespec.tv_sec, st.st_mtimespec.tv_nsec,
                   Int(st.st_dev), Int(st.st_ino), 0o100644, Int(st.st_uid), Int(st.st_gid), Int(st.st_size)]
                : [0, 0, 0, 0, 0, 0, 0o100644, 0, 0, 0]
            for f in fields { put32(UInt32(truncatingIfNeeded: f)) }
            data.append(History.rawID(file.id))
            let pathBytes = Array(file.path.utf8)
            let flags = UInt16(min(pathBytes.count, 0xFFF))
            data.append(contentsOf: [UInt8(flags >> 8), UInt8(flags & 0xFF)])
            data.append(contentsOf: pathBytes)
            let length = data.count - start
            data.append(contentsOf: [UInt8](repeating: 0, count: 8 - length % 8))
        }
        data.append(contentsOf: Insecure.SHA1.hash(data: data))
        try data.write(to: gitDir.appending(path: "index"), options: .atomic)
    }

    // MARK: - Objects

    private func objectURL(_ id: String) -> URL {
        gitDir.appending(path: "objects/\(id.prefix(2))/\(id.dropFirst(2))")
    }

    @discardableResult
    func writeObject(_ type: String, _ content: Data) throws -> String {
        var object = Data("\(type) \(content.count)".utf8)
        object.append(0)
        object.append(content)
        let id = Insecure.SHA1.hash(data: object).map { String(format: "%02x", $0) }.joined()
        let url = objectURL(id)
        if fm.fileExists(atPath: url.path) { return id }
        try fm.ensureDirectory(url.deletingLastPathComponent())
        try Zlib.compress(object).write(to: url, options: .atomic)
        return id
    }

    func readObject(_ id: String) throws -> (type: String, data: Data) {
        guard History.isObjectID(id) else { throw BindrError.invalid("Bad history id.") }
        guard let compressed = try? Data(contentsOf: objectURL(id)) else {
            throw BindrError.notFound("This part of the history isn't available.")
        }
        let object = try Zlib.decompress(compressed)
        guard let nul = object.firstIndex(of: 0) else { throw BindrError.invalid("Damaged history entry.") }
        let header = String(decoding: object[object.startIndex..<nul], as: UTF8.self)
        let type = String(header.split(separator: " ").first ?? "")
        return (type, Data(object[(nul + 1)...]))
    }

    static func objectID(_ type: String, _ content: Data) -> String {
        var object = Data("\(type) \(content.count)".utf8)
        object.append(0)
        object.append(content)
        return Insecure.SHA1.hash(data: object).map { String(format: "%02x", $0) }.joined()
    }

    static func isObjectID(_ s: String) -> Bool {
        s.count == 40 && s.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    static func rawID(_ hex: String) -> Data {
        var data = Data(capacity: 20)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16) ?? 0)
            index = next
        }
        return data
    }

    static func timezone(_ date: Date) -> String {
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let minutes = abs(seconds) / 60
        return String(format: "%@%02d%02d", sign, minutes / 60, minutes % 60)
    }

    /// Serializes snapshots across threads and processes.
    private func withLock<T>(_ body: () throws -> T) throws -> T {
        let fd = open(gitDir.appending(path: "bindr.lock").path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return try body() }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}

/// Remembers file sizes and dates, so unchanged files aren't hashed again on every snapshot.
struct StatCache: Codable {
    struct Entry: Codable { var mtime: Double; var size: Int; var id: String }
    var entries: [String: Entry] = [:]

    static func load(_ gitDir: URL) -> StatCache {
        guard let data = try? Data(contentsOf: gitDir.appending(path: "bindr-stat.json")),
              let cache = try? JSONDecoder().decode(StatCache.self, from: data) else { return StatCache() }
        return cache
    }

    func save(_ gitDir: URL) {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: gitDir.appending(path: "bindr-stat.json"), options: .atomic)
        }
    }
}

/// zlib streams (RFC 1950) around Foundation's raw deflate, the format Git stores objects in.
enum Zlib {
    static func compress(_ data: Data) throws -> Data {
        let deflated = try (data as NSData).compressed(using: .zlib) as Data
        var out = Data([0x78, 0x9C])
        out.append(deflated)
        let checksum = adler32(data)
        out.append(contentsOf: [UInt8(checksum >> 24), UInt8(checksum >> 16 & 0xFF), UInt8(checksum >> 8 & 0xFF), UInt8(checksum & 0xFF)])
        return out
    }

    static func decompress(_ data: Data) throws -> Data {
        guard data.count >= 6 else { throw BindrError.invalid("Damaged history entry.") }
        let raw = data.subdata(in: (data.startIndex + 2)..<(data.endIndex - 4))
        return try (raw as NSData).decompressed(using: .zlib) as Data
    }

    static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var index = 0
            let count = buffer.count
            while index < count {
                let end = min(index + 5552, count)
                for i in index..<end {
                    a &+= UInt32(buffer[i])
                    b &+= a
                }
                a %= 65521
                b %= 65521
                index = end
            }
        }
        return (b << 16) | a
    }
}
