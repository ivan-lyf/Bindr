import Foundation
import BindrCore

/// Adds a file to a course section: keeps the original, converts it, indexes it and updates `INDEX.md`.
public struct Importer: Sendable {
    public let library: Library

    public init(library: Library) {
        self.library = library
    }

    /// Returns the library-relative path of the new note.
    @discardableResult
    public func importFile(_ source: URL, course: String, section: String,
                           progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> String {
        let fm = FileManager.default
        guard Converter.isSupported(source) else {
            throw BindrError.unsupported("“\(source.lastPathComponent)”")
        }
        guard fm.fileExists(atPath: source.path) else { throw BindrError.notFound("“\(source.lastPathComponent)”") }
        let store = LibraryStore(library)
        guard store.course(course) != nil else { throw BindrError.notFound("that course") }

        let sectionDir = library.sectionDir(course, section)
        try fm.createDirectory(at: sectionDir, withIntermediateDirectories: true)

        // 1. Keep the original in _sources/<section>/ (unless it's already there).
        let sourcesSection = library.sourcesDir(course).appending(path: section, directoryHint: .isDirectory)
        try fm.createDirectory(at: sourcesSection, withIntermediateDirectories: true)
        let original: URL
        if source.deletingLastPathComponent().standardizedFileURL == sourcesSection.standardizedFileURL {
            original = source
        } else {
            original = uniqueURL(in: sourcesSection, name: source.lastPathComponent)
            try fm.copyItem(at: source, to: original)
        }

        // 2. Pick a free note name: "Lecture 7.pdf" → lecture-07.md
        let base = Slug.unique(Slug.make(source.deletingPathExtension().lastPathComponent)) {
            fm.fileExists(atPath: sectionDir.appending(path: "\($0).md").path)
                || fm.fileExists(atPath: sectionDir.appending(path: "\($0).assets").path)
        }
        let note = sectionDir.appending(path: "\(base).md")
        let assets = AssetsFolder(url: sectionDir.appending(path: "\(base).assets", directoryHint: .isDirectory),
                                  relative: "\(base).assets")

        // 3. Convert.
        let output: ConversionOutput
        do {
            output = try Converter.convert(original, assets: assets, progress: progress)
        } catch {
            try? fm.removeItem(at: assets.url)
            throw error
        }

        // 4. Write the note with front matter.
        var front = FrontMatter()
        front["title"] = Slug.title(fromFileName: source.deletingPathExtension().lastPathComponent)
        front["source"] = "_sources/\(section)/\(original.lastPathComponent)"
        front["type"] = output.type
        if let pages = output.pages { front.setRaw("pages", String(pages)) }
        if !output.ocrPages.isEmpty { front.setRaw("ocr_pages", "[" + output.ocrPages.map(String.init).joined(separator: ", ") + "]") }
        front.setRaw("converted", BindrDate.dayString(Date()))
        front["converter"] = BindrInfo.converterName
        let markdown = front.render() + "\n" + output.body
        try Data(markdown.utf8).write(to: note, options: .atomic)
        if let contents = try? fm.contentsOfDirectory(atPath: assets.url.path), contents.isEmpty {
            try? fm.removeItem(at: assets.url)
        }

        // 5. Index and regenerate the course map.
        let rel = library.relativePath(of: note)
        try? SearchIndex(library: library).index(path: rel, markdown: markdown)
        try store.regenerateIndex(course)
        return rel
    }

    private func uniqueURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var url = dir.appending(path: name)
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = dir.appending(path: ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
