import Foundation

/// Finds the study topics in a converted note: a handful per lecture, not one per slide.
///
/// Headings are cleaned (prefixes like "Example:" dropped), junk is skipped (code, questions,
/// sizes, names), related headings are merged ("direct-mapped cache" + "direct-mapped cache
/// problems"), and only the topics with the most material under them are kept.
public enum Topics {
    /// Most topics kept per note: slides repeat a topic over many pages; documents are more varied.
    public static let maxPerSlideDeck = 6
    public static let maxPerDocument = 8

    static let noise: Set<String> = [
        "agenda", "outline", "overview", "questions", "any questions", "thank you", "thanks",
        "references", "bibliography", "contents", "table of contents", "announcements",
        "reminders", "logistics", "today", "recap", "review", "summary", "learning objectives",
        "learning goals", "objectives", "speaker notes", "notes", "appendix", "acknowledgements",
        "academic integrity", "office hours", "course outline", "syllabus", "grading", "schedule",
        "challenges", "challenge", "constraints", "some constraints", "motivation", "introduction",
        "background", "conclusion", "conclusions", "discussion", "problems", "key idea", "key ideas",
        "milestones", "next time", "coming up", "what's next", "takeaways", "key takeaways",
    ]

    /// Words before a colon that only say what kind of slide it is.
    static let prefixes: Set<String> = [
        "example", "examples", "summary", "recap", "review", "interlude", "aside", "note",
        "exercise", "quiz", "q", "question", "let’s check", "let's check", "finding reuse",
        "case study", "activity", "demo", "warm-up", "warmup", "part", "bonus", "recall", "reminder",
    ]

    public static func extract(markdown: String, file: String?) -> [Topic] {
        let (front, body) = FrontMatter.split(markdown)
        let isSlides = front["type"] == "slides"

        // 1. Headings with the amount of text under each.
        var sections: [(title: String, words: Int)] = []
        var inFence = false
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inFence.toggle(); continue }
            if !inFence, line.hasPrefix("## ") || line.hasPrefix("### ") {
                sections.append((cleanHeading(String(line.drop(while: { $0 == "#" }))), 0))
            } else if !sections.isEmpty, !line.hasPrefix("<!--"), !line.hasPrefix("!["), !line.hasPrefix("**Text found"),
                      isProse(line) {
                sections[sections.count - 1].words += line.split(separator: " ").count
            }
        }

        // 2. Group related headings, in order of first appearance.
        var groups: [(key: String, title: String, words: Int)] = []
        for s in sections {
            let title = stripPrefix(s.title)
            guard isTopic(title) else {
                // Text under a skipped heading still belongs to the topic before it.
                if !groups.isEmpty { groups[groups.count - 1].words += s.words }
                continue
            }
            let key = normalize(title)
            if let i = groups.firstIndex(where: { related($0.key, key) }) {
                groups[i].words += s.words + 1
                // Keep the shorter, more general title ("direct-mapped cache", not "… problems").
                if key.count < groups[i].key.count || (key == groups[i].key && title.count < groups[i].title.count) {
                    groups[i].key = key; groups[i].title = title
                }
            } else {
                groups.append((key, title, s.words + 1))
            }
        }

        // 3. Keep the topics with the most material, in their original order.
        // Longer decks get a few more (one per ~6 slides), never more than 10.
        let pages = Int(front["pages"] ?? "") ?? 0
        let limit = isSlides ? min(10, max(maxPerSlideDeck, pages / 6)) : maxPerDocument
        let kept = Set(groups.indices.sorted { groups[$0].words > groups[$1].words }.prefix(limit))
        var seen = Set<String>()
        var topics: [Topic] = []
        for i in groups.indices where kept.contains(i) {
            let id = Slug.topic(groups[i].title)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            topics.append(Topic(id: id, title: groups[i].title, file: file))
        }
        return topics
    }

    static func cleanHeading(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "<!--") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        return t.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":.-–—")))
    }

    /// Counts toward a topic's weight: sentences and bullets, not code listings or diagram labels.
    static func isProse(_ line: String) -> Bool {
        let letters = line.filter(\.isLetter).count
        guard letters >= 12, line.split(separator: " ").count >= 3 else { return false }
        if line.contains(where: { ";{}=[]#".contains($0) }) { return false }
        return Double(letters) / Double(max(line.count, 1)) > 0.6
    }

    /// Slides about the course rather than the subject.
    static let housekeeping = [
        "expectation", "thank", "who we are", "team work", "teamwork", "in groups", "course strat",
        "survival", "office hour", "welcome", "integrity", "how to succeed", "course structure",
        "evaluation", "assessment", "deadline", "contact", "about me", "introductions",
        "agenda", "end of", "not on exam", "not on the exam", "summary of", "where the time goes", "synchronous",
    ]

    /// Words a real heading doesn't end on: "with VM we can".
    static let danglingEnds: Set<String> = [
        "a", "an", "the", "of", "to", "with", "and", "or", "we", "can", "is", "are", "for", "in", "on", "by", "from",
    ]

    /// "3.1  Strategic context" → "Strategic context"; "Example: matrix multiplication" →
    /// "matrix multiplication"; "cache-aware optimization summary" → "cache-aware optimization".
    static func stripPrefix(_ title: String) -> String {
        var title = title.replacingOccurrences(of: #"^\s*(\d+(\.\d+)*\.?|[A-Za-z]\.|[IVX]+\.)\s+"#, with: "", options: .regularExpression)
        for suffix in [" summary", " overview", " recap", " review"] where title.lowercased().hasSuffix(suffix) && title.count > suffix.count + 3 {
            title = String(title.dropLast(suffix.count))
        }
        title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        guard let colon = title.firstIndex(of: ":") else { return title }
        let head = title[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard prefixes.contains(head) else { return title }
        return title[title.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }

    /// Lowercase, singular words, no punctuation: "Set-associative caches" → "set associative cache".
    static func normalize(_ title: String) -> String {
        title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
            .joined(separator: " ")
    }

    /// The same topic when one title starts with the other ("direct mapped cache" / "direct mapped cache problem").
    static func related(_ a: String, _ b: String) -> Bool {
        a == b || a.hasPrefix(b + " ") || b.hasPrefix(a + " ")
    }

    static func isTopic(_ title: String) -> Bool {
        guard (3...80).contains(title.count) else { return false }
        let lower = title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "!"))
        if noise.contains(lower) { return false }
        if housekeeping.contains(where: { lower.contains($0) }) { return false }
        // Times and dates: "11:00 to 11:50 am", "July 7".
        if lower.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) != nil { return false }
        if lower.range(of: #"^(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.? \d{1,2}\b"#, options: .regularExpression) != nil { return false }
        // Questions to the class ("Which Canadian provinces are…"), quotes and personal asides.
        if lower.hasSuffix("?") { return false }
        if let first = lower.split(separator: " ").first, ["what", "which", "who", "when", "where", "why"].contains(String(first)),
           lower.split(separator: " ").count > 3 { return false }
        if lower.hasPrefix("my ") || lower.hasPrefix("your ") || lower.hasPrefix("our ") { return false }
        // A course code on its own ("CPEN221").
        if title.range(of: #"^[A-Z]{2,5}\s?\d{3}[A-Z]?$"#, options: .regularExpression) != nil { return false }
        if let c = title.first, "“\"'‘«".contains(c) { return false }
        // Code and formulas: "N = 64; T = 16;", "ldr x0, [addr]".
        if title.contains(where: { ";=[]{}<>|\\".contains($0) }) || title.contains("//") { return false }
        let words = lower.split(separator: " ")
        if let last = words.last, words.count > 1, danglingEnds.contains(String(last)) { return false }
        // A lone short lowercase word is usually a code or diagram label ("text", "print"); a
        // longer one ("coalescing") or an acronym ("TLB") is a real topic.
        if words.count == 1, title.count < 8, title == title.lowercased() { return false }
        // Diagram labels: "c c", "32KB each".
        if words.allSatisfy({ $0.count <= 2 }) { return false }
        if words.count <= 3, words.contains(where: { $0.range(of: #"^\d+(\.\d+)?[a-z]{0,3}$"#, options: .regularExpression) != nil }) {
            return false
        }
        // A lone short name ("Nina"); acronyms like "TLB" and lowercase terms stay.
        if words.count == 1, title.count < 5, title.first?.isUppercase == true, title.dropFirst().allSatisfy(\.isLowercase) {
            return false
        }
        // "Page 3", "Slide 12", "Lecture 7", "Week 3"
        if words.count <= 2, let last = words.last, Int(last) != nil,
           ["page", "slide", "lecture", "week", "chapter", "part", "section", "lab", "tutorial"].contains(String(words.first!)) {
            return false
        }
        if lower.allSatisfy({ $0.isNumber || $0.isPunctuation || $0.isWhitespace }) { return false }
        return true
    }
}
