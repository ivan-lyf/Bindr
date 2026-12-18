import AppKit
import Testing
@testable import BindrCore
@testable import BindrConvert

/// A throwaway library in a temp folder.
func makeLibrary() throws -> Library {
    let dir = FileManager.default.temporaryDirectory.appending(path: "bindr-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let lib = Library(root: dir)
    try LibraryStore(lib).ensureLibrary()
    return lib
}

@Suite struct SlugTests {
    @Test func courseCodes() {
        #expect(Slug.course("CS 101 – Intro to Programming") == "cs101")
        #expect(Slug.course("BIO 110: Cell Biology") == "bio110")
        #expect(Slug.course("Introduction to Psychology") == "introduction-to-psychology")
        #expect(Slug.course("Biology") == "biology")
    }

    @Test func sectionsAndFiles() {
        #expect(Slug.make("Week 3: Sorting") == "week-03-sorting")
        #expect(Slug.make("Lecture 7.pdf") == "lecture-07-pdf")
        #expect(Slug.make("Café Résumé") == "cafe-resume")
        #expect(Slug.unique("a") { ["a", "a-2"].contains($0) } == "a-3")
        #expect(Slug.humanize("week-03-sorting") == "Week 3 Sorting")
    }
}

@Suite struct FrontMatterTests {
    @Test func roundTrip() {
        var fm = FrontMatter()
        fm["title"] = "Lecture 7: Merge Sort"
        fm["emoji"] = "💻"
        fm.setRaw("ocr_pages", "[12, 13]")
        let text = fm.render() + "\n# Body\n"
        let (parsed, body) = FrontMatter.split(text)
        #expect(parsed["title"] == "Lecture 7: Merge Sort")
        #expect(parsed["emoji"] == "💻")
        #expect(parsed.raw("ocr_pages") == "[12, 13]")
        #expect(body == "# Body\n")
    }

    @Test func noFrontMatter() {
        let (fm, body) = FrontMatter.split("# Just text\n")
        #expect(fm.keys.isEmpty)
        #expect(body == "# Just text\n")
    }
}

@Suite struct LibraryTests {
    @Test func pathsStayInside() throws {
        let lib = try makeLibrary()
        #expect(throws: BindrError.self) { try lib.resolve("../etc/passwd") }
        #expect(throws: BindrError.self) { try lib.resolve("/etc/passwd") }
        #expect(throws: BindrError.self) { try lib.resolve("cs101/../../x") }
        let ok = try lib.resolve("bindr://cs101/week-01/a.md#p3")
        #expect(lib.relativePath(of: ok) == "cs101/week-01/a.md")
    }

    @Test func coursesSectionsAndAgents() throws {
        let lib = try makeLibrary()
        let store = LibraryStore(lib)
        let course = try store.createCourse(name: "CS 101 – Intro to Programming", emoji: "💻")
        #expect(course.slug == "cs101")
        let second = try store.createCourse(name: "CS 101 – Again")
        #expect(second.slug == "cs101-2")
        let section = try store.createSection("cs101", name: "Week 3: Sorting")
        #expect(section.slug == "week-03-sorting")
        #expect(store.sections("cs101").map(\.name) == ["Week 3: Sorting"])

        var renamed = course
        renamed.name = "CS 101 – Renamed"
        try store.updateCourse(renamed)
        #expect(store.course("cs101")?.name == "CS 101 – Renamed")
        #expect(store.courses().map(\.slug) == ["cs101", "cs101-2"])

        // The managed block is rewritten; text outside it is kept.
        let agents = try String(contentsOf: lib.agentsFile, encoding: .utf8)
        #expect(agents.contains("CS 101 – Renamed"))
        try (agents + "\nMy own note.\n").write(to: lib.agentsFile, atomically: true, encoding: .utf8)
        var prefs = Preferences()
        prefs.style = .brief
        try store.regenerateAgents(preferences: prefs)
        let updated = try String(contentsOf: lib.agentsFile, encoding: .utf8)
        #expect(updated.contains("My own note."))
        #expect(updated.contains("Be brief"))
        #expect(updated.components(separatedBy: "bindr:managed:start").count == 2)
    }

    @Test func preferenceOverrides() {
        var p = Preferences()
        p.quiz.length = 5
        let o = p.applying(["style": "beginner", "honesty_guard": "false", "quiz_length": "10"])
        #expect(o.style == .beginner)
        #expect(o.honestyGuard == false)
        #expect(o.quiz.length == 10)
    }
}

@Suite struct ProgressTests {
    func answer(_ topic: String, _ correct: Bool, day: Int) -> StudyEvent {
        let t = Calendar.current.date(byAdding: .day, value: day, to: Date(timeIntervalSince1970: 1_800_000_000))!
        return StudyEvent(t: BindrDate.stamp(t), type: "answer", course: "cs101", topic: topic, correct: correct, q: "Q\(day)")
    }

    @Test func leitnerBoxes() {
        let p = StudyProgress.compute([
            answer("merge-sort", true, day: 0),
            answer("merge-sort", true, day: 1),
            answer("merge-sort", true, day: 4),
            answer("merge-sort", true, day: 11),
        ])
        let tp = p.topics["merge-sort"]!
        #expect(tp.box == 3)
        #expect(tp.status == .mastered)
        let expected = Calendar.current.date(byAdding: .day, value: 11 + 14, to: Date(timeIntervalSince1970: 1_800_000_000))!
        #expect(tp.due == expected)
    }

    @Test func mistakesResolveAfterTwoCorrect() {
        var events = [answer("recursion", false, day: 0)]
        var p = StudyProgress.compute(events)
        #expect(p.openMistakes.count == 1)
        #expect(p.status(of: "recursion") == .shaky)
        #expect(p.topics["recursion"]?.box == 0)

        events.append(answer("recursion", true, day: 1))
        p = StudyProgress.compute(events)
        #expect(p.openMistakes.count == 1)

        events.append(answer("recursion", true, day: 2))
        p = StudyProgress.compute(events)
        #expect(p.openMistakes.isEmpty)
        #expect(p.status(of: "recursion") == .learning)
        #expect(p.fraction(knownTopics: ["recursion", "other"]) == 0.25)
    }

    @Test func logAppendAndRead() throws {
        let lib = try makeLibrary()
        let url = lib.logFile("cs101")
        try StudyLog.append(StudyEvent(type: "session_start", course: "cs101"), to: url)
        try StudyLog.append(StudyEvent(type: "session_end", course: "cs101", summary: "Good."), to: url)
        try "not json\n".data(using: .utf8).map { data in
            let h = try FileHandle(forWritingTo: url); try h.seekToEnd(); try h.write(contentsOf: data); try h.close()
        }
        let events = StudyLog.read(url)
        #expect(events.count == 2)
        #expect(StudyProgress.compute(events).lastSummary == "Good.")
    }
}

@Suite struct SearchTests {
    @Test func indexAndSearch() throws {
        let lib = try makeLibrary()
        let index = try SearchIndex(library: lib)
        let md = """
        ---
        title: Lecture 7
        ---
        <!-- p.1 -->

        ## Divide and conquer

        Merge sort splits the array in half recursively.

        <!-- p.2 -->

        ## Quicksort

        Quicksort picks a pivot and partitions.
        """
        try index.index(path: "cs101/week-03/lecture-07.md", markdown: md)
        let hits = index.search("merging arrays")
        #expect(hits.first?.ref == "cs101/week-03/lecture-07.md#p1")
        #expect(hits.first?.heading == "Divide and conquer")
        #expect(index.search("pivot", course: "cs101").first?.ref == "cs101/week-03/lecture-07.md#p2")
        #expect(index.search("pivot", course: "bio110").isEmpty)
        #expect(index.search("((").isEmpty)
    }
}

@Suite struct TopicTests {
    @Test func extractsUsefulHeadings() {
        let md = "## Agenda\n## Merge Sort <!-- p.3 -->\n### Slide 4\n## Big-O notation\n```\n## not a heading\n```\n## Merge sort\n"
        let topics = Topics.extract(markdown: md, file: nil)
        #expect(topics.map(\.id) == ["merge-sort", "big-o-notation"])
    }
}

@Suite struct ConnectionTests {
    @Test func codexTableIsReplacedNotDuplicated() {
        let original = "model = \"o3\"\n\n[mcp_servers.bindr]\ncommand = \"/old\"\nargs = []\n\n[mcp_servers.other]\ncommand = \"x\"\n"
        let table = "[mcp_servers.bindr]\ncommand = \"/new\"\nargs = [\"--library\", \"/L\"]\n\n"
        let out = Connections.replacingTOMLTable("mcp_servers.bindr", in: original, with: table)
        #expect(out.components(separatedBy: "[mcp_servers.bindr]").count == 2)
        #expect(out.contains("/new"))
        #expect(!out.contains("/old"))
        #expect(out.contains("[mcp_servers.other]"))
        #expect(out.hasPrefix("model = \"o3\""))
    }

    @Test func claudeConfigKeepsOtherServers() throws {
        let lib = try makeLibrary()
        let config = lib.root.appending(path: "claude.json")
        try #"{"mcpServers":{"other":{"command":"x"}},"theme":"dark"}"#.write(to: config, atomically: true, encoding: .utf8)
        try Connections.connectClaude(server: URL(fileURLWithPath: "/Applications/Bindr.app/Contents/MacOS/bindr-mcp"), library: lib, configURL: config)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as! [String: Any]
        let servers = json["mcpServers"] as! [String: Any]
        #expect(servers["other"] != nil)
        #expect((servers["bindr"] as! [String: Any])["command"] as? String == "/Applications/Bindr.app/Contents/MacOS/bindr-mcp")
        #expect(json["theme"] as? String == "dark")
    }
}

@Suite struct ConversionTests {
    @Test func textLayoutJoinsWrappedLines() {
        let paras = TextLayout.paragraphs(["Merge sort is a divide-", "and-conquer algorithm that", "splits arrays.", "", "• First item", "• Second item"])
        #expect(paras == ["Merge sort is a divide-and-conquer algorithm that splits arrays.", "- First item", "- Second item"])
    }

    @Test func importsPlainTextAndRichText() throws {
        let lib = try makeLibrary()
        let store = LibraryStore(lib)
        try store.createCourse(name: "BIO 110")
        let section = try store.createSection("bio110", name: "Week 1")

        let txt = lib.root.appending(path: "Cell notes.txt")
        try "## Mitochondria\n\nThe powerhouse of the cell.\n".write(to: txt, atomically: true, encoding: .utf8)
        let rel = try Importer(library: lib).importFile(txt, course: "bio110", section: section.slug)
        #expect(rel == "bio110/week-01/cell-notes.md")
        let note = try String(contentsOf: lib.resolve(rel), encoding: .utf8)
        #expect(note.contains("source: _sources/week-01/Cell notes.txt"))
        #expect(FileManager.default.fileExists(atPath: lib.sourcesDir("bio110").appending(path: "week-01/Cell notes.txt").path))
        #expect(store.topics("bio110").map(\.id) == ["mitochondria"])
        let index = try String(contentsOf: lib.indexMarkdown("bio110"), encoding: .utf8)
        #expect(index.contains("`mitochondria`"))
        #expect(try SearchIndex(library: lib).search("powerhouse").first?.ref == rel)

        // RTF goes through AppKit's importer; a large bold line becomes a heading.
        let rtf = lib.root.appending(path: "Ribosomes.rtf")
        try #"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\b\fs40 Ribosomes\b0\fs24\par Ribosomes build proteins from amino acids.\par}"#
            .write(to: rtf, atomically: true, encoding: .utf8)
        let rtfRel = try Importer(library: lib).importFile(rtf, course: "bio110", section: section.slug)
        let rtfNote = try String(contentsOf: lib.resolve(rtfRel), encoding: .utf8)
        #expect(rtfNote.contains("## Ribosomes"))
        #expect(rtfNote.contains("Ribosomes build proteins"))
    }

    @Test func importsPDF() throws {
        let lib = try makeLibrary()
        let store = LibraryStore(lib)
        try store.createCourse(name: "CS 101")
        let section = try store.createSection("cs101", name: "Week 3: Sorting")

        // Make a two-page landscape PDF ("slides") with Core Graphics.
        let pdf = lib.root.appending(path: "Lecture 7.pdf")
        var box = CGRect(x: 0, y: 0, width: 800, height: 600)
        let ctx = CGContext(pdf as CFURL, mediaBox: &box, nil)!
        for (title, body) in [("Merge Sort", "Split the array in half, sort each half, then merge them back together."),
                              ("Quicksort", "Pick a pivot, partition the array around it, then recurse on both sides.")] {
            ctx.beginPDFPage(nil)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 28)]
            for (i, line) in [title, body].enumerated() {
                let ct = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attrs))
                ctx.textPosition = CGPoint(x: 40, y: 520 - CGFloat(i) * 60)
                CTLineDraw(ct, ctx)
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()

        let rel = try Importer(library: lib).importFile(pdf, course: "cs101", section: section.slug)
        let note = try String(contentsOf: lib.resolve(rel), encoding: .utf8)
        #expect(note.contains("type: slides"))
        #expect(note.contains("pages: 2"))
        #expect(note.contains("<!-- p.2 -->"))
        #expect(note.contains("## Merge Sort"))
        #expect(store.topics("cs101").map(\.id) == ["merge-sort", "quicksort"])
    }
}

@Suite struct HistoryTests {
    func makeHistory() throws -> (Library, History) {
        let lib = try makeLibrary()
        let storage = FileManager.default.temporaryDirectory.appending(path: "bindr-git-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (lib, History(library: lib, storage: storage))
    }

    @Test func zlibRoundTrip() throws {
        let text = Data(String(repeating: "merge sort splits the list in half. ", count: 400).utf8)
        #expect(try Zlib.decompress(Zlib.compress(text)) == text)
        #expect(Zlib.adler32(Data("Wikipedia".utf8)) == 0x11E60398)
        // Same id Git gives `printf 'hello\n' | git hash-object --stdin`.
        #expect(History.objectID("blob", Data("hello\n".utf8)) == "ce013625030ba8dba906f756967f9e9ca394464a")
    }

    @Test func snapshotsVersionsAndRestore() throws {
        let (lib, history) = try makeHistory()
        let store = LibraryStore(lib)
        let course = try store.createCourse(name: "CS 101")
        let section = try store.createSection(course.slug, name: "Week 1")
        let note = lib.sectionDir(course.slug, section.slug).appending(path: "lecture-01.md")
        try "# Lecture 1\nFirst draft\n".write(atomicallyTo: note)
        try FileManager.default.ensureDirectory(lib.sourcesDir(course.slug))
        try "original".write(atomicallyTo: lib.sourcesDir(course.slug).appending(path: "Lecture 1.pdf"))

        let first = try history.commit("Added Lecture 1")
        #expect(first != nil)
        #expect(try history.commit("Nothing changed") == nil)

        try "# Lecture 1\nSecond draft\n".write(atomicallyTo: note)
        try #require(try history.commit("Edited Lecture 1") != nil)

        let path = lib.relativePath(of: note)
        let versions = history.versions(of: path)
        #expect(versions.count == 2)
        #expect(versions.first?.message == "Edited Lecture 1")
        #expect(versions.first?.blob == history.currentBlob(of: path))
        #expect(String(decoding: try history.contents(of: versions[1]), as: UTF8.self).contains("First draft"))

        // Originals and caches are never saved.
        let head = try #require(history.headCommit())
        let tree = try history.readCommit(head).tree
        #expect(try history.lookup("\(course.slug)/_sources/Lecture 1.pdf", inTree: tree) == nil)
        #expect(try history.lookup("AGENTS.md", inTree: tree) != nil)

        try history.restore(path, to: versions[1])
        #expect(try String(contentsOf: note, encoding: .utf8).contains("First draft"))
        let after = history.versions(of: path)
        #expect(after.count == 3)
        #expect(after.first?.message.hasPrefix("Restored") == true)
        #expect(after[1].message.hasPrefix("Before restoring") || after[1].message == "Edited Lecture 1")

        // The library points at the repository through a one-line .git file.
        let gitFile = try String(contentsOf: lib.root.appending(path: ".git"), encoding: .utf8)
        #expect(gitFile == "gitdir: \(history.gitDir.path)\n")
    }

    @Test func gitReadsTheRepository() throws {
        let git = URL(fileURLWithPath: "/usr/bin/git")
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        probe.arguments = ["-p"]
        probe.standardOutput = FileHandle.nullDevice
        probe.standardError = FileHandle.nullDevice
        try probe.run(); probe.waitUntilExit()
        guard probe.terminationStatus == 0 else { return }   // no developer tools: nothing to compare with

        let (lib, history) = try makeHistory()
        let course = try LibraryStore(lib).createCourse(name: "BIO 110")
        try "Cells\n".write(atomicallyTo: lib.courseDir(course.slug).appending(path: "notes é.md"))
        try history.commit("One")
        try "Cells and more\n".write(atomicallyTo: lib.courseDir(course.slug).appending(path: "notes é.md"))
        try history.commit("Two")

        func run(_ args: [String]) throws -> (Int32, String) {
            let p = Process()
            p.executableURL = git
            p.arguments = ["-C", lib.root.path] + args
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try p.run()
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return (p.terminationStatus, out)
        }
        let fsck = try run(["fsck", "--strict", "--no-dangling"])
        #expect(fsck.0 == 0, "\(fsck.1)")
        let log = try run(["log", "--format=%s"])
        #expect(log.1 == "Two\nOne\n")
        let status = try run(["status", "--porcelain"])
        #expect(status.0 == 0)
        #expect(status.1.isEmpty, "\(status.1)")
    }
}

@Test func titlesFromFileNames() {
    #expect(Slug.title(fromFileName: "caches_1") == "Caches 1")
    #expect(Slug.title(fromFileName: "fnh_200_2026s_lesson_01_and_orientation") == "FNH 200 2026s Lesson 1 and Orientation")
    #expect(Slug.title(fromFileName: "virtual_memory_1") == "Virtual Memory 1")
    #expect(Slug.title(fromFileName: "Lecture 7 - Merge Sort") == "Lecture 7 - Merge Sort")
    #expect(Slug.title(fromFileName: "the-cell") == "The Cell")
}

@Test func symbolFontArrows() {
    #expect(PDFConverter.fixSymbolArrows("TLB hit à profit, VPNàPPN") == "TLB hit → profit, VPN→PPN")
    #expect(PDFConverter.fixSymbolArrows("Il est allé à Paris") == "Il est allé à Paris")
    #expect(PDFConverter.fixSymbolArrows("address translation, naïve\nüstop programs") == "address translation, naïve\n✓ stop programs")
}

@Test func topicsFromSlidesAreFewAndClean() {
    func slide(_ heading: String, _ body: String = "- this slide explains the idea in a few plain words for students") -> String {
        "## \(heading)\n\n\(body)\n"
    }
    let md = "---\ntype: slides\n---\n" + [
        slide("Nina"), slide("temporal reuse"), slide("direct-mapped cache"), slide("direct-mapped cache problems"),
        slide("32KB each"), slide("N = 64; T = 16;"), slide("let’s check: is y reused for every r?"),
        slide("summary: set-associative caches"), slide("set-associative cache"), slide("c c"), slide("text"),
        slide("with VM we can"), slide("11:00 to 11:50 am"), slide("Example: matrix multiplication"),
        slide("prefetching"), slide("replacement policies"), slide("multicore reuse"), slide("TLB considerations"),
    ].joined()
    let titles = Topics.extract(markdown: md, file: "c/s/f.md").map(\.title)
    #expect(titles.count <= Topics.maxPerSlideDeck)
    #expect(titles.contains("direct-mapped cache"))
    #expect(titles.contains("set-associative cache"))
    for junk in ["Nina", "32KB each", "c c", "text", "with VM we can", "11:00 to 11:50 am", "direct-mapped cache problems"] {
        #expect(!titles.contains(junk), "kept \(junk)")
    }
    #expect(!titles.contains { $0.contains("=") || $0.hasSuffix("?") })
}

@Test func documentHeadingsLoseTheirNumbers() {
    let md = "---\ntype: document\n---\n### 3.1  Strategic context\n\nNintendo competes on differentiation rather than cost leadership today.\n"
    #expect(Topics.extract(markdown: md, file: nil).map(\.title) == ["Strategic context"])
}
