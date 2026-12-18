import Foundation
import SQLite3

public struct SearchHit: Sendable, Codable, Equatable {
    /// `cs101/week-03-sorting/lecture-07.md#p12`
    public var ref: String
    public var course: String
    public var title: String
    public var heading: String
    public var snippet: String
}

/// Full-text search over converted notes (SQLite FTS5, WAL mode). Always rebuildable from the files.
public final class SearchIndex: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL) throws {
        try FileManager.default.ensureDirectory(url.deletingLastPathComponent())
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw BindrError.invalid("Couldn't open the search index.")
        }
        sqlite3_busy_timeout(db, 3000)
        try exec("PRAGMA journal_mode=WAL;")
        try exec("""
            CREATE VIRTUAL TABLE IF NOT EXISTS chunks USING fts5(
                path UNINDEXED, course UNINDEXED, title, heading, page UNINDEXED, body,
                tokenize = 'porter unicode61 remove_diacritics 2'
            );
            """)
    }

    public convenience init(library: Library) throws {
        try self.init(url: library.indexFile)
    }

    deinit { sqlite3_close(db) }

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw BindrError.invalid("Search index error: \(msg)")
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw BindrError.invalid("Search index error: \(String(cString: sqlite3_errmsg(db)))")
        }
        return stmt
    }

    private func bind(_ stmt: OpaquePointer?, _ values: [String]) {
        for (i, v) in values.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), v, -1, Self.transient)
        }
    }

    // MARK: Writing

    /// Replaces the chunks of one file.
    public func index(path: String, markdown: String) throws {
        lock.lock(); defer { lock.unlock() }
        let course = path.split(separator: "/").first.map(String.init) ?? ""
        try exec("BEGIN IMMEDIATE;")
        do {
            let del = try prepare("DELETE FROM chunks WHERE path = ?;")
            bind(del, [path]); sqlite3_step(del); sqlite3_finalize(del)
            let ins = try prepare("INSERT INTO chunks (path, course, title, heading, page, body) VALUES (?, ?, ?, ?, ?, ?);")
            defer { sqlite3_finalize(ins) }
            let (title, chunks) = Self.chunk(markdown, fallbackTitle: path)
            for c in chunks {
                sqlite3_reset(ins)
                bind(ins, [path, course, title, c.heading, c.page.map(String.init) ?? "", c.body])
                sqlite3_step(ins)
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func remove(path: String) {
        lock.lock(); defer { lock.unlock() }
        if let stmt = try? prepare("DELETE FROM chunks WHERE path = ?;") {
            bind(stmt, [path]); sqlite3_step(stmt); sqlite3_finalize(stmt)
        }
    }

    public func removeCourse(_ course: String) {
        lock.lock(); defer { lock.unlock() }
        if let stmt = try? prepare("DELETE FROM chunks WHERE course = ?;") {
            bind(stmt, [course]); sqlite3_step(stmt); sqlite3_finalize(stmt)
        }
    }

    public func removeAll() throws {
        lock.lock(); defer { lock.unlock() }
        try exec("DELETE FROM chunks;")
    }

    public var chunkCount: Int {
        lock.lock(); defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT count(*) FROM chunks;") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    // MARK: Searching

    public func search(_ query: String, course: String? = nil, limit: Int = 10) -> [SearchHit] {
        let words = query.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let terms = words.map { "\"\($0)\"*" }
        // All words first; if nothing matches, any word.
        let all = run(match: terms.joined(separator: " AND "), course: course, limit: limit)
        return all.isEmpty && words.count > 1 ? run(match: terms.joined(separator: " OR "), course: course, limit: limit) : all
    }

    private func run(match: String, course: String?, limit: Int) -> [SearchHit] {
        lock.lock(); defer { lock.unlock() }
        var sql = "SELECT path, course, title, heading, page, snippet(chunks, 5, '**', '**', '…', 24) FROM chunks WHERE chunks MATCH ?"
        if course != nil { sql += " AND course = ?" }
        sql += " ORDER BY bm25(chunks, 0, 0, 2.0, 4.0, 0, 1.0) LIMIT ?;"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [match] + (course.map { [$0] } ?? []))
        sqlite3_bind_int(stmt, course == nil ? 2 : 3, Int32(max(1, min(limit, 50))))
        var hits: [SearchHit] = []
        func col(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let page = col(4)
            hits.append(SearchHit(
                ref: page.isEmpty ? col(0) : "\(col(0))#p\(page)",
                course: col(1), title: col(2), heading: col(3),
                snippet: col(5).replacingOccurrences(of: "\n", with: " ")
            ))
        }
        return hits
    }

    // MARK: Chunking

    struct Chunk: Equatable {
        var heading: String
        var page: Int?
        var body: String
    }

    /// Splits a note at headings and page markers, keeping chunks around 1,500 characters.
    static func chunk(_ markdown: String, fallbackTitle: String) -> (title: String, chunks: [Chunk]) {
        let (front, body) = FrontMatter.split(markdown)
        let title = front["title"] ?? fallbackTitle
        var chunks: [Chunk] = []
        var current = Chunk(heading: "", page: nil, body: "")
        func flush() {
            let trimmed = current.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { chunks.append(Chunk(heading: current.heading, page: current.page, body: trimmed)) }
            current.body = ""
        }
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = line.trimmingCharacters(in: .whitespaces)
            if let page = pageMarker(s) {
                flush()
                current.page = page
                continue
            }
            if s.hasPrefix("#") {
                flush()
                current.heading = Topics.cleanHeading(String(s.drop(while: { $0 == "#" })))
                if let page = inlinePage(s) { current.page = page }
                continue
            }
            if s.hasPrefix("![") { continue }
            if s.isEmpty && current.body.count > 1500 { flush() }
            current.body += s + "\n"
        }
        flush()
        return (title, chunks)
    }

    /// `<!-- p.12 -->` on its own line.
    static func pageMarker(_ s: String) -> Int? {
        guard s.hasPrefix("<!-- p."), s.hasSuffix("-->") else { return nil }
        return Int(s.dropFirst("<!-- p.".count).dropLast(3).trimmingCharacters(in: .whitespaces))
    }

    /// `## Heading <!-- p.3 -->`
    static func inlinePage(_ s: String) -> Int? {
        guard let r = s.range(of: "<!-- p.") else { return nil }
        return pageMarker(String(s[r.lowerBound...]))
    }

    // MARK: Library-level helpers

    /// Re-indexes every converted note.
    public static func rebuild(_ library: Library) throws {
        let index = try SearchIndex(library: library)
        try index.removeAll()
        let store = LibraryStore(library)
        for path in store.allMaterialPaths() {
            guard let url = try? library.resolve(path), let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            try index.index(path: path, markdown: text)
        }
    }

    static func remove(path: String, library: Library) {
        (try? SearchIndex(library: library))?.remove(path: path)
    }

    static func removeCourse(_ course: String, library: Library) {
        (try? SearchIndex(library: library))?.removeCourse(course)
    }
}
