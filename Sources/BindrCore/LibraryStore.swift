import Foundation

/// Reads and writes the library folder: courses, sections, materials and generated files.
public struct LibraryStore: Sendable {
    public let library: Library
    private var fm: FileManager { .default }

    public init(_ library: Library) {
        self.library = library
    }

    // MARK: - Library setup

    /// Creates the library skeleton if needed. Safe to call on every launch.
    public func ensureLibrary() throws {
        try fm.ensureDirectory(library.metaDir)
        if !fm.fileExists(atPath: library.manifestFile.path) {
            try saveManifest(Manifest())
        }
        if !fm.fileExists(atPath: library.preferencesFile.path) {
            try Preferences().save(library)
        }
        let gitignore = library.root.appending(path: ".gitignore")
        if !fm.fileExists(atPath: gitignore.path) {
            try "_sources/\n.bindr/index.sqlite*\n.bindr/jobs.json\n.bindr/mcp-status.json\n.DS_Store\n"
                .write(atomicallyTo: gitignore)
        }
        let gitattributes = library.root.appending(path: ".gitattributes")
        if !fm.fileExists(atPath: gitattributes.path) {
            try "*.jsonl merge=union\n".write(atomicallyTo: gitattributes)
        }
        if !fm.fileExists(atPath: library.claudeFile.path) {
            try "@AGENTS.md\n".write(atomicallyTo: library.claudeFile)
        }
        try regenerateAgents()
    }

    public func loadManifest() -> Manifest {
        guard let data = try? Data(contentsOf: library.manifestFile),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else { return Manifest() }
        return m
    }

    public func saveManifest(_ m: Manifest) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try fm.ensureDirectory(library.metaDir)
        try enc.encode(m).write(to: library.manifestFile, options: .atomic)
    }

    // MARK: - Courses

    /// Courses in the student's order, plus any course folders created outside the app.
    public func courses() -> [Course] {
        let order = loadManifest().courses
        let dirs = (try? fm.contentsOfDirectory(at: library.root, includingPropertiesForKeys: nil)) ?? []
        let found = dirs
            .filter { fm.fileExists(atPath: $0.appending(path: "course.md").path) }
            .map(\.lastPathComponent)
        let ordered = order.filter(found.contains) + found.filter { !order.contains($0) }.sorted()
        return ordered.compactMap(course)
    }

    public func course(_ slug: String) -> Course? {
        guard !slug.contains("/"), !slug.hasPrefix("."), !slug.hasPrefix("_"),
              let text = try? String(contentsOf: library.courseFile(slug), encoding: .utf8) else { return nil }
        let (front, _) = FrontMatter.split(text)
        var overrides: [String: String] = [:]
        for key in front.keys where !Course.knownKeys.contains(key) {
            overrides[key] = front[key]
        }
        return Course(
            slug: slug,
            name: front["name"] ?? Slug.humanize(slug),
            emoji: front["emoji"] ?? "📘",
            icon: front["icon"].flatMap { $0.isEmpty ? nil : $0 },
            color: front["color"] ?? "blue",
            examDate: front["exam_date"].flatMap { BindrDate.day($0) },
            overrides: overrides
        )
    }

    @discardableResult
    public func createCourse(name: String, emoji: String = "📘", icon: String? = nil, color: String = "blue", examDate: Date? = nil) throws -> Course {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BindrError.invalid("Give the course a name.") }
        let slug = Slug.unique(Slug.course(trimmed)) { fm.fileExists(atPath: library.courseDir($0).path) || $0.hasPrefix("_") }
        let course = Course(slug: slug, name: trimmed, emoji: icon.map(Course.emoji(for:)) ?? (emoji.isEmpty ? "📘" : emoji),
                            icon: icon, color: color, examDate: examDate)
        try fm.ensureDirectory(library.courseDir(slug))
        try fm.ensureDirectory(library.studyDir(slug))
        try writeCourseFile(course, body: nil)
        var m = loadManifest()
        m.courses.removeAll { $0 == slug }
        m.courses.append(slug)
        try saveManifest(m)
        try regenerateIndex(slug)
        try regenerateStudyFiles(slug)
        try regenerateAgents()
        return course
    }

    /// Saves name, emoji, color and exam date. The folder slug never changes.
    public func updateCourse(_ course: Course) throws {
        let existing = try? String(contentsOf: library.courseFile(course.slug), encoding: .utf8)
        let body = existing.map { FrontMatter.split($0).body }
        try writeCourseFile(course, body: body)
        try regenerateIndex(course.slug)
        try regenerateAgents()
    }

    private func writeCourseFile(_ course: Course, body: String?) throws {
        var front = FrontMatter()
        front["name"] = course.name
        front["emoji"] = course.icon.map(Course.emoji(for:)) ?? course.emoji
        if let icon = course.icon { front["icon"] = icon }
        front["color"] = course.color
        if let d = course.examDate { front.setRaw("exam_date", BindrDate.dayString(d)) }
        for (k, v) in course.overrides.sorted(by: { $0.key < $1.key }) { front[k] = v }
        let text = front.render() + (body ?? "\n# \(course.name)\n\nNotes about this course for your tutor can go here.\n")
        try text.write(atomicallyTo: library.courseFile(course.slug))
    }

    public func moveCourse(from: Int, to: Int) throws {
        var m = loadManifest()
        m.courses = courses().map(\.slug)
        guard m.courses.indices.contains(from) else { return }
        let slug = m.courses.remove(at: from)
        m.courses.insert(slug, at: min(max(0, to), m.courses.count))
        try saveManifest(m)
        try regenerateAgents()
    }

    /// Moves the course folder to the Trash (recoverable).
    public func deleteCourse(_ slug: String) throws {
        guard course(slug) != nil else { throw BindrError.notFound("that course") }
        try fm.trashItem(at: library.courseDir(slug), resultingItemURL: nil)
        var m = loadManifest()
        m.courses.removeAll { $0 == slug }
        m.sections = m.sections.filter { !$0.key.hasPrefix(slug + "/") }
        try saveManifest(m)
        SearchIndex.removeCourse(slug, library: library)
        try regenerateAgents()
    }

    // MARK: - Sections

    public func sections(_ course: String) -> [CourseSection] {
        let names = loadManifest().sections
        let dirs = (try? fm.contentsOfDirectory(at: library.courseDir(course), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return dirs
            .filter { fm.isDirectory($0) }
            .map(\.lastPathComponent)
            .filter { !$0.hasPrefix("_") && !$0.hasPrefix(".") && !$0.hasSuffix(".assets") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { CourseSection(course: course, slug: $0, name: names["\(course)/\($0)"] ?? Slug.humanize($0)) }
    }

    @discardableResult
    public func createSection(_ course: String, name: String) throws -> CourseSection {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BindrError.invalid("Give the section a name.") }
        guard self.course(course) != nil else { throw BindrError.notFound("that course") }
        if let existing = sections(course).first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let slug = Slug.unique(Slug.make(trimmed)) {
            $0.hasPrefix("_") || fm.fileExists(atPath: library.sectionDir(course, $0).path)
        }
        try fm.ensureDirectory(library.sectionDir(course, slug))
        var m = loadManifest()
        m.sections["\(course)/\(slug)"] = trimmed
        try saveManifest(m)
        try regenerateIndex(course)
        return CourseSection(course: course, slug: slug, name: trimmed)
    }

    public func renameSection(_ section: CourseSection, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var m = loadManifest()
        m.sections[section.id] = trimmed
        try saveManifest(m)
        try regenerateIndex(section.course)
    }

    // MARK: - Materials

    public func materials(_ course: String, section: String) -> [StudyMaterial] {
        let dir = library.sectionDir(course, section)
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "md" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { material(at: $0) }
    }

    public func material(at url: URL) -> StudyMaterial {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let (front, _) = FrontMatter.split(text)
        return StudyMaterial(
            path: library.relativePath(of: url),
            title: front["title"] ?? url.deletingPathExtension().lastPathComponent,
            type: front["type"] ?? "notes",
            pages: front["pages"].flatMap { Int($0) },
            source: front["source"]
        )
    }

    /// Every converted note in a course (or the whole library), library-relative.
    public func allMaterialPaths(course: String? = nil) -> [String] {
        let slugs = course.map { [$0] } ?? courses().map(\.slug)
        return slugs.flatMap { c in sections(c).flatMap { s in materials(c, section: s.slug).map(\.path) } }
    }

    /// Moves a converted note, its images and its original to the Trash.
    /// Returns each file's original and Trash location, so the removal can be undone.
    @discardableResult
    public func deleteMaterial(_ material: StudyMaterial) throws -> [(from: URL, trashed: URL)] {
        let url = try library.resolve(material.path)
        let course = material.path.split(separator: "/").first.map(String.init) ?? ""
        var moved: [(URL, URL)] = []
        func trash(_ item: URL) throws {
            var result: NSURL?
            try fm.trashItem(at: item, resultingItemURL: &result)
            if let result { moved.append((item, result as URL)) }
        }
        let assets = url.deletingPathExtension().appendingPathExtension("assets")
        if fm.fileExists(atPath: assets.path) { try? trash(assets) }
        if let source = material.source, let src = try? library.resolve("\(course)/\(source)"),
           fm.fileExists(atPath: src.path) {
            try? trash(src)
        }
        try trash(url)
        SearchIndex.remove(path: material.path, library: library)
        try regenerateIndex(course)
        return moved
    }

    /// Puts files removed by `deleteMaterial` back where they were.
    public func undoDelete(_ moved: [(from: URL, trashed: URL)], material: StudyMaterial) throws {
        for item in moved where fm.fileExists(atPath: item.trashed.path) && !fm.fileExists(atPath: item.from.path) {
            try fm.ensureDirectory(item.from.deletingLastPathComponent())
            try fm.moveItem(at: item.trashed, to: item.from)
        }
        let url = try library.resolve(material.path)
        if let markdown = try? String(contentsOf: url, encoding: .utf8) {
            try? SearchIndex(library: library).index(path: material.path, markdown: markdown)
        }
        let course = material.path.split(separator: "/").first.map(String.init) ?? ""
        try regenerateIndex(course)
    }

    // MARK: - Topics

    /// Topics from headings in a course's notes, then topics the AI added through the log.
    public func topics(_ course: String, events: [StudyEvent]? = nil) -> [Topic] {
        var result: [Topic] = []
        var seen = Set<String>()
        for path in allMaterialPaths(course: course) {
            guard let url = try? library.resolve(path),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for t in Topics.extract(markdown: text, file: path) where seen.insert(t.id).inserted {
                result.append(t)
            }
        }
        for e in events ?? StudyLog.read(library.logFile(course)) {
            if let id = e.topic, !id.isEmpty, seen.insert(id).inserted {
                result.append(Topic(id: id, title: Slug.humanize(id)))
            }
        }
        return result
    }

    // MARK: - Generated files

    /// `INDEX.md`: sections → files → topics. Generated; never edited by hand.
    public func regenerateIndex(_ courseSlug: String) throws {
        guard let course = course(courseSlug) else { return }
        var out = "# \(course.emoji) \(course.name): index\n\n"
        out += "_Generated by Bindr. Don't edit; it's rebuilt when files change._\n\n"
        if let days = course.daysToExam() {
            out += days >= 0 ? "Exam on \(BindrDate.dayString(course.examDate!)) (in \(days) days).\n\n" : "Exam was on \(BindrDate.dayString(course.examDate!)).\n\n"
        }
        let secs = sections(courseSlug)
        if secs.isEmpty { out += "No material yet.\n" }
        for s in secs {
            out += "## \(s.name) (`\(s.slug)/`)\n\n"
            let mats = materials(courseSlug, section: s.slug)
            if mats.isEmpty { out += "_Empty._\n\n"; continue }
            for m in mats {
                let rel = String(m.path.dropFirst(courseSlug.count + 1))
                var line = "- [\(m.title)](\(rel)) · \(m.type)"
                if let p = m.pages { line += ", \(p) pages" }
                out += line + "\n"
                if let url = try? library.resolve(m.path), let text = try? String(contentsOf: url, encoding: .utf8) {
                    let ts = Topics.extract(markdown: text, file: m.path)
                    if !ts.isEmpty {
                        out += "  - Topics: " + ts.prefix(40).map { "`\($0.id)` \($0.title)" }.joined(separator: " · ") + "\n"
                    }
                }
            }
            out += "\n"
        }
        try out.writeIfChanged(to: library.indexMarkdown(courseSlug))
    }

    /// `progress.md` and `mistakes.md`, generated from `log.jsonl`.
    public func regenerateStudyFiles(_ courseSlug: String, now: Date = Date()) throws {
        guard let course = course(courseSlug) else { return }
        let events = StudyLog.read(library.logFile(courseSlug))
        let progress = StudyProgress.compute(events)
        let topics = self.topics(courseSlug, events: events)
        let titles = Dictionary(topics.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })

        var p = "# Progress: \(course.name)\n\n_Generated by Bindr from `log.jsonl`. Record progress with the Bindr tools._\n\n"
        p += "Overall: \(Int((progress.fraction(knownTopics: topics.map(\.id)) * 100).rounded()))% · "
        p += "\(progress.due(asOf: now).count) due today · \(progress.openMistakes.count) open mistakes\n\n"
        if !progress.topics.isEmpty {
            p += "| Topic | Status | Next review | Right / wrong |\n|---|---|---|---|\n"
            for tp in progress.topics.values.sorted(by: { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }) {
                let due = tp.due.map { BindrDate.dayString($0) } ?? "–"
                p += "| \(titles[tp.id] ?? tp.id) (`\(tp.id)`) | \(tp.status.rawValue) | \(due) | \(tp.correct) / \(tp.wrong) |\n"
            }
            p += "\n"
        }
        let untouched = topics.filter { progress.topics[$0.id] == nil }
        if !untouched.isEmpty {
            p += "## Not studied yet\n\n" + untouched.prefix(60).map { "- \($0.title) (`\($0.id)`)" }.joined(separator: "\n") + "\n\n"
        }
        if let s = progress.lastSummary {
            p += "## Last session\n\n\(s)\n"
        }
        try p.writeIfChanged(to: library.studyDir(courseSlug).appending(path: "progress.md"))

        var m = "# Mistakes: \(course.name)\n\n_Generated by Bindr. A mistake is resolved after two later correct answers on its topic._\n\n"
        let open = progress.mistakes.filter { !$0.resolved }.reversed()
        m += "## Open (\(open.count))\n\n"
        if open.isEmpty { m += "None. 🎉\n\n" }
        for x in open {
            m += "### \(titles[x.topic] ?? x.topic) · \(x.t.prefix(10))\n\n"
            if let q = x.question { m += "- **Question:** \(q)\n" }
            if let t = x.thought { m += "- **What I thought:** \(t)\n" }
            if let f = x.fix { m += "- **Correct idea:** \(f)\n" }
            if let r = x.ref { m += "- **Source:** `\(r)`\n" }
            m += "\n"
        }
        let resolved = progress.mistakes.filter(\.resolved).reversed()
        if !resolved.isEmpty {
            m += "## Resolved\n\n" + resolved.map { "- \(titles[$0.topic] ?? $0.topic): \($0.question ?? "")" }.joined(separator: "\n") + "\n"
        }
        try m.writeIfChanged(to: library.studyDir(courseSlug).appending(path: "mistakes.md"))
    }

    static let managedStart = "<!-- bindr:managed:start -->"
    static let managedEnd = "<!-- bindr:managed:end -->"

    /// Rewrites only the managed block of `AGENTS.md`; anything outside the markers is kept.
    public func regenerateAgents(preferences: Preferences? = nil) throws {
        let prefs = preferences ?? Preferences.load(library)
        let courses = courses()
        var block = "\(Self.managedStart)\n## How to tutor\n\n"
        block += "_From the student's “How I learn” settings in Bindr. This block is rewritten automatically._\n\n"
        block += prefs.tutorRules().map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        block += "## Courses\n\n"
        if courses.isEmpty { block += "No courses yet.\n" }
        for c in courses {
            var line = "- \(c.emoji) **\(c.name)**: `\(c.slug)/` (start with `\(c.slug)/INDEX.md`)"
            if let d = c.examDate, let days = c.daysToExam(), days >= 0 {
                line += ", exam \(BindrDate.dayString(d))"
            }
            block += line + "\n"
        }
        block += "\(Self.managedEnd)"

        let url = library.agentsFile
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? Self.agentsTemplate
        if let s = text.range(of: Self.managedStart), let e = text.range(of: Self.managedEnd), s.lowerBound < e.lowerBound {
            text.replaceSubrange(s.lowerBound..<e.upperBound, with: block)
        } else {
            text += "\n" + block + "\n"
        }
        try text.writeIfChanged(to: url)
    }

    static let agentsTemplate = """
    # Bindr study library

    This folder is a student's course library, managed by the Bindr app. You are their tutor.

    \(managedStart)
    \(managedEnd)

    ## How this library is organized

    - Each course is a folder (for example `cs101/`). `course.md` has the course name and exam date; `INDEX.md` maps sections → files → topics. Read `INDEX.md` first.
    - CourseSection folders hold converted notes as Markdown. Page markers look like `<!-- p.12 -->`; cite them as `week-03-sorting/lecture-07.md#p12`.
    - `*.assets/` folders hold page images, diagrams and scanned pages. Look at them when the text mentions a figure or when a page was read with OCR.
    - `_sources/` holds the original files. Prefer the converted notes.

    ## Recording progress

    - Files in `_study/` are generated by Bindr. Don't edit them by hand.
    - Record progress only with the Bindr tools: `start_session`, `record_answer`, `end_session`, `save_flashcards`, `save_note`.
    - Before quizzing, call `list_topics` and reuse existing topic ids instead of inventing new ones.

    """
}
