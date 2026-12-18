import Foundation

/// A minimal, order-preserving YAML front matter block (`key: value` lines only).
public struct FrontMatter: Sendable, Equatable {
    /// Raw (already YAML-encoded) values, in order.
    public private(set) var entries: [(key: String, raw: String)] = []

    public init() {}

    public static func == (a: FrontMatter, b: FrontMatter) -> Bool {
        a.entries.map(\.key) == b.entries.map(\.key) && a.entries.map(\.raw) == b.entries.map(\.raw)
    }

    public var keys: [String] { entries.map(\.key) }

    public subscript(key: String) -> String? {
        get { raw(key).map(Self.unquote) }
        set {
            if let newValue { setRaw(key, Self.quote(newValue)) } else { remove(key) }
        }
    }

    public func raw(_ key: String) -> String? {
        entries.first(where: { $0.key == key })?.raw
    }

    public mutating func setRaw(_ key: String, _ raw: String) {
        if let i = entries.firstIndex(where: { $0.key == key }) {
            entries[i].raw = raw
        } else {
            entries.append((key, raw))
        }
    }

    public mutating func remove(_ key: String) {
        entries.removeAll { $0.key == key }
    }

    public func render() -> String {
        var out = "---\n"
        for e in entries { out += "\(e.key): \(e.raw)\n" }
        return out + "---\n"
    }

    /// Splits a document into its front matter and body.
    public static func split(_ text: String) -> (FrontMatter, body: String) {
        var fm = FrontMatter()
        guard text.hasPrefix("---\n") || text.hasPrefix("---\r\n") else { return (fm, text) }
        let lines = text.components(separatedBy: "\n")
        var i = 1
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line == "---" {
                let body = lines[(i + 1)...].joined(separator: "\n")
                return (fm, body.hasPrefix("\n") ? String(body.dropFirst()) : body)
            }
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { fm.setRaw(key, value) }
            }
            i += 1
        }
        return (FrontMatter(), text) // no closing fence: treat as plain text
    }

    // MARK: Quoting

    static func quote(_ value: String) -> String {
        let needsQuotes = value.isEmpty
            || value.contains(": ") || value.contains(" #") || value.contains("\n")
            || value.hasPrefix(" ") || value.hasSuffix(" ")
            || "[]{}\"'#&*!|>%@`-?,".contains(value.first!)
            || ["true", "false", "null", "yes", "no"].contains(value.lowercased())
        guard needsQuotes else { return value }
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\(value)\""
    }

    static func unquote(_ raw: String) -> String {
        if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") {
            if let data = raw.data(using: .utf8),
               let s = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String {
                return s
            }
            return String(raw.dropFirst().dropLast())
        }
        if raw.count >= 2, raw.hasPrefix("'"), raw.hasSuffix("'") {
            return String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return raw
    }
}
