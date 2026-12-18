import Foundation
import BindrCore

/// The Bindr tools, prompts and resources. Reads the library; writes only by appending to `_study/`.
struct BindrTools {
    let library: Library
    var store: LibraryStore { LibraryStore(library) }

    // MARK: - Definitions

    static func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
    }

    static var courseArg: [String: Any] { ["type": "string", "description": "Course id, e.g. `cs101` (from list_courses)."] }
    static var optionalCourseArg: [String: Any] { ["type": "string", "description": "Course id. Leave out for all courses."] }
    static var readOnly: [String: Any] { ["readOnlyHint": true, "openWorldHint": false] }
    static var appendOnly: [String: Any] { ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false] }

    static var definitions: [[String: Any]] { [
        ["name": "list_courses", "title": "List courses",
         "description": "The student's courses with progress, topics due today, open mistakes and exam dates. Start here.",
         "inputSchema": schema([:]), "annotations": readOnly],
        ["name": "get_course", "title": "Get course",
         "description": "A course's details and INDEX.md (sections → files → topics), plus what's due and the last session summary.",
         "inputSchema": schema(["course": courseArg], required: ["course"]), "annotations": readOnly],
        ["name": "search", "title": "Search notes",
         "description": "Full-text search over the student's converted notes. Returns snippets with `file#page` references to pass to read_material.",
         "inputSchema": schema([
            "query": ["type": "string", "description": "Words to search for."],
            "course": optionalCourseArg,
            "limit": ["type": "integer", "description": "Max results (default 8)."],
         ], required: ["query"]), "annotations": readOnly],
        ["name": "read_material", "title": "Read material",
         "description": "Reads a note in chunks of about 4,000 tokens. Pass a path from INDEX.md or search (e.g. `cs101/week-03-sorting/lecture-07.md`, a `#p12` suffix starts at that page). Use `from` to continue.",
         "inputSchema": schema([
            "path": ["type": "string", "description": "Library-relative path, optionally with #pN."],
            "from": ["type": "integer", "description": "Character offset to continue from (the `next` value)."],
         ], required: ["path"]), "annotations": readOnly],
        ["name": "list_topics", "title": "List topics",
         "description": "Known topic ids for a course with their status. Reuse these ids in record_answer instead of inventing new ones.",
         "inputSchema": schema(["course": courseArg], required: ["course"]), "annotations": readOnly],
        ["name": "get_study_preferences", "title": "Get study preferences",
         "description": "How the student wants to be taught (style, honesty guard, quiz length…), including course overrides.",
         "inputSchema": schema(["course": optionalCourseArg]), "annotations": readOnly],
        ["name": "get_due_reviews", "title": "Get due reviews",
         "description": "Topics due for spaced-repetition review today, most overdue first, plus topics not studied yet.",
         "inputSchema": schema(["course": optionalCourseArg]), "annotations": readOnly],
        ["name": "get_mistakes", "title": "Get mistakes",
         "description": "The student's mistakes (weak spots): question, what they thought, the correct idea and source.",
         "inputSchema": schema([
            "course": courseArg,
            "open_only": ["type": "boolean", "description": "Only unresolved mistakes (default true)."],
         ], required: ["course"]), "annotations": readOnly],
        ["name": "record_answer", "title": "Record answer",
         "description": "Records one quiz answer. Updates spaced repetition and the mistakes list. Call after every answer.",
         "inputSchema": schema([
            "course": courseArg,
            "topic": ["type": "string", "description": "Topic id from list_topics (lowercase-with-dashes)."],
            "correct": ["type": "boolean"],
            "question": ["type": "string", "description": "The question asked."],
            "note": ["type": "string", "description": "For wrong answers: what the student thought."],
            "correct_idea": ["type": "string", "description": "For wrong answers: the correct idea, in one sentence."],
            "ref": ["type": "string", "description": "Source, e.g. `week-03-sorting/lecture-07.md#p12`."],
         ], required: ["course", "topic", "correct", "question"]), "annotations": appendOnly],
        ["name": "start_session", "title": "Start session",
         "description": "Starts a study session. Returns the last session's summary, what's due and the student's preferences.",
         "inputSchema": schema([
            "course": courseArg,
            "mode": ["type": "string", "description": "quiz, flashcards, review, exam-plan, explain or chat."],
         ], required: ["course"]), "annotations": appendOnly],
        ["name": "end_session", "title": "End session",
         "description": "Ends the session with a short summary the student will see next time.",
         "inputSchema": schema([
            "course": courseArg,
            "summary": ["type": "string", "description": "One or two sentences: what went well, what to review."],
         ], required: ["course", "summary"]), "annotations": appendOnly],
        ["name": "save_flashcards", "title": "Save flashcards",
         "description": "Appends flashcards to the course's flashcards.csv (exportable to Anki).",
         "inputSchema": schema([
            "course": courseArg,
            "cards": ["type": "array", "items": [
                "type": "object",
                "properties": ["front": ["type": "string"], "back": ["type": "string"], "topic": ["type": "string"]],
                "required": ["front", "back"],
            ] as [String: Any]],
         ], required: ["course", "cards"]), "annotations": appendOnly],
        ["name": "save_note", "title": "Save note",
         "description": "Saves a Markdown note (summary, exam plan, cheat sheet) into the course's _study/notes/. Never overwrites.",
         "inputSchema": schema([
            "course": courseArg,
            "title": ["type": "string"],
            "markdown": ["type": "string"],
         ], required: ["course", "title", "markdown"]), "annotations": appendOnly],
    ] }

    static var promptDefinitions: [[String: Any]] {
        StudyAction.allCases.map { action in
            var args: [[String: Any]] = [
                ["name": "course", "description": "Course id or name", "required": true],
                ["name": "section", "description": "CourseSection (optional)", "required": false],
            ]
            if action == .explain { args.append(["name": "topic", "description": "Topic to explain", "required": false]) }
            return ["name": action.rawValue, "title": action.title, "description": action.summary, "arguments": args]
        }
    }

    // MARK: - Instructions

    func serverInstructions() -> String {
        let prefs = Preferences.load(library)
        let courses = store.courses()
        let examSoon = courses.contains { ($0.daysToExam() ?? 99) >= 0 && ($0.daysToExam() ?? 99) <= 7 }
        var s = "Bindr is the student's course library. Tutor them from their own material.\n\n"
        s += "How to tutor:\n" + prefs.tutorRules(examSoon: examSoon).map { "- \($0)" }.joined(separator: "\n")
        s += "\n\nHow to use the tools:\n"
        s += "- Call list_courses first. Use get_course for a course's map, then search and read_material to read only the sections you need. Don't ask the student to upload files.\n"
        s += "- Course preferences can differ: call get_study_preferences(course) when you start on a course.\n"
        s += "- When the student asks to study (\"Let's study CS 101\", \"study biology\"), run a session: start_session, go over open mistakes first (get_mistakes), then due topics (get_due_reviews), then material they haven't covered. Ask one question at a time, record_answer after each, and end_session with a one-line summary.\n"
        s += "- Pictures of diagrams and scanned pages are linked in the notes; mention them when relevant.\n"
        if !courses.isEmpty {
            s += "\nCourses: " + courses.map { "\($0.emoji) \($0.name) (`\($0.slug)`)" }.joined(separator: ", ")
        }
        return s
    }

    // MARK: - Calling

    func call(_ name: String, _ a: [String: Any], agent: String) throws -> String {
        switch name {
        case "list_courses": return try listCourses()
        case "get_course": return try getCourse(course(a))
        case "search": return try search(a)
        case "read_material": return try readMaterial(a)
        case "list_topics": return try listTopics(course(a))
        case "get_study_preferences": return try studyPreferences(optionalCourse(a))
        case "get_due_reviews": return try dueReviews(optionalCourse(a))
        case "get_mistakes": return try mistakes(course(a), openOnly: a["open_only"] as? Bool ?? true)
        case "record_answer": return try recordAnswer(a, agent: agent)
        case "start_session": return try startSession(a, agent: agent)
        case "end_session": return try endSession(a, agent: agent)
        case "save_flashcards": return try saveFlashcards(a)
        case "save_note": return try saveNote(a)
        default: throw RPCError(code: -32602, message: "Unknown tool: \(name)")
        }
    }

    // MARK: Arguments

    func string(_ a: [String: Any], _ key: String) throws -> String {
        guard let v = a[key] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BindrError.invalid("Missing `\(key)`.")
        }
        return v
    }

    /// Accepts a course id or a course name ("CS 101").
    func course(_ a: [String: Any]) throws -> Course {
        let raw = try string(a, "course")
        return try findCourse(raw)
    }

    func optionalCourse(_ a: [String: Any]) throws -> Course? {
        guard let raw = a["course"] as? String, !raw.isEmpty else { return nil }
        return try findCourse(raw)
    }

    func findCourse(_ raw: String) throws -> Course {
        let courses = store.courses()
        let needle = raw.trimmingCharacters(in: .whitespaces)
        if let c = courses.first(where: { $0.slug == needle.lowercased() })
            ?? courses.first(where: { $0.name.caseInsensitiveCompare(needle) == .orderedSame })
            ?? courses.first(where: { Slug.course($0.name) == Slug.course(needle) }) {
            return c
        }
        let list = courses.isEmpty ? "There are no courses yet: the student can add one from the Bindr menu bar icon."
            : "Available courses: " + courses.map { "`\($0.slug)` (\($0.name))" }.joined(separator: ", ")
        throw BindrError.invalid("No course “\(raw)”. \(list)")
    }

    func json(_ object: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Read tools

    struct CourseState {
        var events: [StudyEvent]
        var progress: StudyProgress
        var topics: [Topic]
    }

    func state(_ course: Course) -> CourseState {
        let events = StudyLog.read(library.logFile(course.slug))
        return CourseState(events: events, progress: StudyProgress.compute(events), topics: store.topics(course.slug, events: events))
    }

    func listCourses() throws -> String {
        let courses = store.courses()
        guard !courses.isEmpty else {
            return "The library has no courses yet. Ask the student to add one from the Bindr menu bar icon and drop in their course files."
        }
        return json(courses.map { c -> [String: Any] in
            let s = state(c)
            var item: [String: Any] = [
                "course": c.slug, "name": c.name, "emoji": c.emoji,
                "progress_percent": Int((s.progress.fraction(knownTopics: s.topics.map(\.id)) * 100).rounded()),
                "topics": s.topics.count,
                "due_today": s.progress.due().count,
                "open_mistakes": s.progress.openMistakes.count,
                "sections": store.sections(c.slug).map { ["id": $0.slug, "name": $0.name, "files": store.materials(c.slug, section: $0.slug).count] },
            ]
            if let d = c.examDate { item["exam_date"] = BindrDate.dayString(d); item["days_to_exam"] = c.daysToExam() }
            return item
        })
    }

    func getCourse(_ c: Course) throws -> String {
        try? store.regenerateIndex(c.slug)
        let s = state(c)
        var out = "# \(c.emoji) \(c.name) (`\(c.slug)`)\n\n"
        if let days = c.daysToExam(), days >= 0 { out += "Exam in \(days) days (\(BindrDate.dayString(c.examDate!))).\n" }
        out += "Due today: \(s.progress.due().count) · open mistakes: \(s.progress.openMistakes.count) · sessions so far: \(s.progress.sessions)\n"
        if let summary = s.progress.lastSummary { out += "\nLast session: \(summary)\n" }
        let courseNotes = (try? String(contentsOf: library.courseFile(c.slug), encoding: .utf8)).map { FrontMatter.split($0).body } ?? ""
        let trimmedNotes = courseNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty { out += "\n## course.md\n\n\(trimmedNotes)\n" }
        let index = (try? String(contentsOf: library.indexMarkdown(c.slug), encoding: .utf8)) ?? ""
        out += "\n## INDEX.md (paths are relative to `\(c.slug)/`)\n\n\(index)"
        return out
    }

    func search(_ a: [String: Any]) throws -> String {
        let query = try string(a, "query")
        let course = try optionalCourse(a)
        let limit = (a["limit"] as? Int) ?? 8
        let index = try SearchIndex(library: library)
        if index.chunkCount == 0, !store.allMaterialPaths().isEmpty {
            try SearchIndex.rebuild(library)
        }
        let hits = index.search(query, course: course?.slug, limit: limit)
        guard !hits.isEmpty else {
            return "No matches for “\(query)”. Try other words, or browse the course with get_course."
        }
        return json(hits.map { ["ref": $0.ref, "course": $0.course, "file_title": $0.title, "heading": $0.heading, "snippet": $0.snippet] })
    }

    static let chunkCharacters = 16_000

    func readMaterial(_ a: [String: Any]) throws -> String {
        let path = try string(a, "path")
        var url = try library.resolve(path)
        if !FileManager.default.fileExists(atPath: url.path) {
            // Accept course-relative paths as written in INDEX.md, e.g. "week-03/lecture-07.md".
            let candidates = store.courses().compactMap { try? library.resolve("\($0.slug)/\(path)") }
            guard let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
                throw BindrError.notFound("“\(path)”. Use paths from get_course or search")
            }
            url = found
        }
        let rel = library.relativePath(of: url)
        let topLevel = rel.split(separator: "/").first.map(String.init) ?? ""
        guard !topLevel.hasPrefix("."), !rel.contains("/_sources/") else {
            throw BindrError.invalid("That file isn't readable through Bindr. Read the converted notes instead.")
        }
        guard ["md", "csv", "txt", "jsonl"].contains(url.pathExtension.lowercased()) else {
            throw BindrError.invalid("Only notes can be read as text. Images are linked from the notes.")
        }
        try ensureDownloaded(url)
        let text = try String(contentsOf: url, encoding: .utf8)
        var start = (a["from"] as? Int) ?? 0
        if start == 0, let page = path.range(of: "#p").map({ Int(path[$0.upperBound...]) }) ?? nil,
           let marker = text.range(of: "<!-- p.\(page) -->") {
            start = text.distance(from: text.startIndex, to: marker.lowerBound)
        }
        let total = text.count
        start = max(0, min(start, total))
        var endOffset = min(total, start + Self.chunkCharacters)
        let startIndex = text.index(text.startIndex, offsetBy: start)
        var endIndex = text.index(startIndex, offsetBy: endOffset - start)
        if endOffset < total, let nl = text[startIndex..<endIndex].lastIndex(of: "\n"),
           text.distance(from: startIndex, to: nl) > Self.chunkCharacters / 2 {
            endIndex = text.index(after: nl)
            endOffset = text.distance(from: text.startIndex, to: endIndex)
        }
        var out = String(text[startIndex..<endIndex])
        if endOffset < total {
            out += "\n\n[Showing characters \(start)–\(endOffset) of \(total). Continue with read_material(path: \"\(rel)\", from: \(endOffset)).]"
        } else if start > 0 {
            out += "\n\n[End of \(rel).]"
        }
        return out
    }

    /// iCloud "Optimize Mac Storage" may leave placeholders; ask for the real file and wait briefly.
    func ensureDownloaded(_ url: URL) throws {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        guard let status = values?.ubiquitousItemDownloadingStatus, status != .current else { return }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.25)
            let s = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
            if s == .current { return }
        }
        throw BindrError.invalid("This file is still downloading from iCloud. Try again in a moment.")
    }

    func listTopics(_ c: Course) throws -> String {
        let s = state(c)
        guard !s.topics.isEmpty else {
            return "No topics yet for \(c.name). Create short lowercase-with-dashes ids (e.g. `merge-sort`) when you record answers."
        }
        return json(s.topics.map { t -> [String: Any] in
            var item: [String: Any] = ["id": t.id, "title": t.title, "status": s.progress.status(of: t.id).rawValue]
            if let f = t.file { item["file"] = f }
            if let due = s.progress.topics[t.id]?.due { item["next_review"] = BindrDate.dayString(due) }
            return item
        })
    }

    func studyPreferences(_ c: Course?) throws -> String {
        var prefs = Preferences.load(library)
        if let c { prefs = prefs.applying(c.overrides) }
        let examSoon = c.flatMap { $0.daysToExam() }.map { $0 >= 0 && $0 <= 7 } ?? false
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = String(decoding: try enc.encode(prefs), as: UTF8.self)
        return data + "\n\nIn practice:\n" + prefs.tutorRules(examSoon: examSoon).map { "- \($0)" }.joined(separator: "\n")
    }

    func dueReviews(_ only: Course?) throws -> String {
        let courses = only.map { [$0] } ?? store.courses()
        var due: [[String: Any]] = []
        var fresh: [[String: Any]] = []
        for c in courses {
            let s = state(c)
            let titles = Dictionary(s.topics.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            for tp in s.progress.due() {
                due.append(["course": c.slug, "topic": tp.id, "title": titles[tp.id] ?? tp.id, "status": tp.status.rawValue,
                            "due": tp.due.map { BindrDate.dayString($0) } ?? ""])
            }
            for t in s.topics where s.progress.topics[t.id] == nil {
                fresh.append(["course": c.slug, "topic": t.id, "title": t.title])
            }
        }
        return json(["due_today": due, "not_studied_yet": Array(fresh.prefix(20)), "not_studied_total": fresh.count])
    }

    func mistakes(_ c: Course, openOnly: Bool) throws -> String {
        let s = state(c)
        let list = openOnly ? s.progress.openMistakes : s.progress.mistakes
        guard !list.isEmpty else { return openOnly ? "No open mistakes in \(c.name)." : "No mistakes recorded in \(c.name)." }
        return json(list.reversed().map { m -> [String: Any] in
            var item: [String: Any] = ["topic": m.topic, "date": String(m.t.prefix(10)), "resolved": m.resolved]
            if let q = m.question { item["question"] = q }
            if let t = m.thought { item["student_thought"] = t }
            if let f = m.fix { item["correct_idea"] = f }
            if let r = m.ref { item["ref"] = r }
            return item
        })
    }

    // MARK: Write tools (append-only)

    func recordAnswer(_ a: [String: Any], agent: String) throws -> String {
        let c = try course(a)
        let topic = Slug.topic(try string(a, "topic"))
        guard !topic.isEmpty else { throw BindrError.invalid("`topic` must contain letters or numbers.") }
        guard let correct = a["correct"] as? Bool else { throw BindrError.invalid("Missing `correct` (true or false).") }
        let event = StudyEvent(type: "answer", course: c.slug, topic: topic, correct: correct,
                               q: a["question"] as? String, note: a["note"] as? String,
                               fix: a["correct_idea"] as? String, ref: a["ref"] as? String, agent: agent)
        try StudyLog.append(event, to: library.logFile(c.slug))
        try? store.regenerateStudyFiles(c.slug)
        let s = state(c)
        let tp = s.progress.topics[topic]
        var reply = "Recorded \(correct ? "a correct" : "a wrong") answer on `\(topic)`. Status: \(s.progress.status(of: topic).rawValue)"
        if let due = tp?.due { reply += ", next review \(BindrDate.dayString(due))" }
        return reply + "."
    }

    func startSession(_ a: [String: Any], agent: String) throws -> String {
        let c = try course(a)
        let before = state(c)
        try StudyLog.append(StudyEvent(type: "session_start", course: c.slug, mode: a["mode"] as? String, agent: agent),
                            to: library.logFile(c.slug))
        var out = "Session started for \(c.emoji) \(c.name).\n"
        if let summary = before.progress.lastSummary { out += "Last time: \(summary)\n" }
        let due = before.progress.due()
        out += "Due today: " + (due.isEmpty ? "nothing" : due.prefix(10).map(\.id).joined(separator: ", ")) + "\n"
        out += "Open mistakes: \(before.progress.openMistakes.count)\n"
        if let days = c.daysToExam(), days >= 0 { out += "Exam in \(days) days.\n" }
        out += "\n" + (try studyPreferences(c))
        return out
    }

    func endSession(_ a: [String: Any], agent: String) throws -> String {
        let c = try course(a)
        let summary = try string(a, "summary")
        try StudyLog.append(StudyEvent(type: "session_end", course: c.slug, agent: agent, summary: summary),
                            to: library.logFile(c.slug))
        try? store.regenerateStudyFiles(c.slug)
        return "Session saved. The student will see your summary next time."
    }

    func saveFlashcards(_ a: [String: Any]) throws -> String {
        let c = try course(a)
        guard let cards = a["cards"] as? [[String: Any]], !cards.isEmpty else { throw BindrError.invalid("`cards` is empty.") }
        let url = library.studyDir(c.slug).appending(path: "flashcards.csv")
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var text = fm.fileExists(atPath: url.path) ? "" : "front,back,topic,added\n"
        func field(_ s: String) -> String {
            let needsQuotes = s.contains(",") || s.contains("\"") || s.contains("\n")
            return needsQuotes ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var saved = 0
        for card in cards {
            guard let front = card["front"] as? String, let back = card["back"] as? String, !front.isEmpty else { continue }
            let topic = (card["topic"] as? String).map(Slug.topic) ?? ""
            text += [front, back, topic, BindrDate.dayString(Date())].map(field).joined(separator: ",") + "\n"
            saved += 1
        }
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        return "Saved \(saved) flashcards to \(c.slug)/_study/flashcards.csv."
    }

    func saveNote(_ a: [String: Any]) throws -> String {
        let c = try course(a)
        let title = try string(a, "title")
        let markdown = try string(a, "markdown")
        let dir = library.notesDir(c.slug)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = Slug.unique("\(BindrDate.dayString(Date()))-\(Slug.make(title, maxLength: 50))") {
            FileManager.default.fileExists(atPath: dir.appending(path: "\($0).md").path)
        }
        var front = FrontMatter()
        front["title"] = title
        front.setRaw("created", BindrDate.dayString(Date()))
        let url = dir.appending(path: "\(base).md")
        try Data((front.render() + "\n" + markdown + "\n").utf8).write(to: url, options: .withoutOverwriting)
        return "Saved “\(title)” to \(library.relativePath(of: url))."
    }

    // MARK: - Prompts

    func prompt(_ name: String, _ args: [String: Any]) throws -> [String: Any] {
        guard let action = StudyAction(rawValue: name) else { throw RPCError.invalidParams("Unknown prompt: \(name)") }
        let raw = (args["course"] as? String) ?? ""
        let c = raw.isEmpty ? store.courses().first : try findCourse(raw)
        guard let c else { throw BindrError.invalid("There are no courses yet.") }
        let section = (args["section"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let topic = (args["topic"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let text = action.prompt(courseName: c.name, course: c.slug, section: section, topic: topic)
        return ["description": action.summary,
                "messages": [["role": "user", "content": ["type": "text", "text": text]]]]
    }

    // MARK: - Resources

    func resourceList() -> [[String: Any]] {
        store.courses().flatMap { c in
            store.sections(c.slug).flatMap { s in
                store.materials(c.slug, section: s.slug).map { m in
                    ["uri": "bindr://\(m.path)", "name": m.path, "title": "\(c.name) · \(s.name) · \(m.title)",
                     "mimeType": "text/markdown"] as [String: Any]
                }
            }
        }
    }

    func readResource(_ uri: String) throws -> [String: Any] {
        guard uri.hasPrefix("bindr://") else { throw RPCError.invalidParams("Unknown resource: \(uri)") }
        let url = try library.resolve(uri)
        guard url.pathExtension == "md", !library.relativePath(of: url).hasPrefix(".") else {
            throw RPCError.invalidParams("Unknown resource: \(uri)")
        }
        try ensureDownloaded(url)
        let text = try String(contentsOf: url, encoding: .utf8)
        return ["contents": [["uri": uri, "mimeType": "text/markdown", "text": text]]]
    }
}
