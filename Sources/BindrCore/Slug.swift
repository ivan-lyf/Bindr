import Foundation

/// Short, stable folder and topic names: "Week 3: Sorting" → `week-03-sorting`.
public enum Slug {
    public static func make(_ text: String, padNumbers: Bool = true, maxLength: Int = 60) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .lowercased()
        var parts: [String] = []
        var current = ""
        for ch in folded {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                current.append(ch)
            } else if !current.isEmpty {
                parts.append(current)
                current = ""
            }
        }
        if !current.isEmpty { parts.append(current) }
        if padNumbers {
            parts = parts.map { $0.count == 1 && $0.allSatisfy(\.isNumber) ? "0" + $0 : $0 }
        }
        var slug = parts.joined(separator: "-")
        if slug.count > maxLength {
            slug = String(slug.prefix(maxLength))
            while slug.hasSuffix("-") { slug.removeLast() }
        }
        return slug
    }

    /// Course folders use the course code when there is one: "CS 101 – Intro" → `cs101`.
    public static func course(_ name: String) -> String {
        var code = name
        for sep in [" – ", " — ", " - ", ":", "|", "("] {
            if let r = code.range(of: sep) { code = String(code[..<r.lowerBound]) }
        }
        let compact = make(code, padNumbers: false).replacingOccurrences(of: "-", with: "")
        if (2...12).contains(compact.count) { return compact }
        let full = make(name, padNumbers: false, maxLength: 40)
        return full.isEmpty ? "course" : full
    }

    public static func topic(_ heading: String) -> String {
        make(heading, padNumbers: false, maxLength: 50)
    }

    /// Appends `-2`, `-3`… until `taken` says the name is free.
    public static func unique(_ base: String, taken: (String) -> Bool) -> String {
        let base = base.isEmpty ? "untitled" : base
        if !taken(base) { return base }
        var n = 2
        while taken("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }

    /// Turns a slug back into something readable when no display name is stored.
    public static func humanize(_ slug: String) -> String {
        let words = slug.split(separator: "-").map { word -> String in
            if let n = Int(word) { return String(n) }
            return word.prefix(1).uppercased() + word.dropFirst()
        }
        return words.joined(separator: " ")
    }
}
