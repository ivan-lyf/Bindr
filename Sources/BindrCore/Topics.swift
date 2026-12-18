import Foundation

/// Finds candidate study topics in converted notes (their `##` and `###` headings).
public enum Topics {
    static let noise: Set<String> = [
        "agenda", "outline", "overview", "questions", "any questions", "thank you", "thanks",
        "references", "bibliography", "contents", "table of contents", "announcements",
        "reminders", "logistics", "today", "recap", "review", "summary", "learning objectives",
        "learning goals", "objectives", "speaker notes", "notes", "appendix", "acknowledgements",
    ]

    public static func extract(markdown: String, file: String?) -> [Topic] {
        let (_, body) = FrontMatter.split(markdown)
        var seen = Set<String>()
        var topics: [Topic] = []
        var inFence = false
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inFence.toggle(); continue }
            guard !inFence, line.hasPrefix("## ") || line.hasPrefix("### ") else { continue }
            let title = cleanHeading(String(line.drop(while: { $0 == "#" })))
            guard isTopic(title) else { continue }
            let id = Slug.topic(title)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            topics.append(Topic(id: id, title: title, file: file))
        }
        return topics
    }

    static func cleanHeading(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "<!--") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        return t.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":.-–—")))
    }

    static func isTopic(_ title: String) -> Bool {
        guard (3...80).contains(title.count) else { return false }
        let lower = title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "?!"))
        if noise.contains(lower) { return false }
        // "Page 3", "Slide 12", "Lecture 7", "Week 3", pure numbers
        let words = lower.split(separator: " ")
        if words.count <= 2, let last = words.last, Int(last) != nil,
           ["page", "slide", "lecture", "week", "chapter", "part", "section", "lab", "tutorial"].contains(String(words.first!)) {
            return false
        }
        if lower.allSatisfy({ $0.isNumber || $0.isPunctuation || $0.isWhitespace }) { return false }
        return true
    }
}
