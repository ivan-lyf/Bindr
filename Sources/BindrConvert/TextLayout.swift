import Foundation

/// Turns raw extracted text (PDF text layers, OCR lines) into readable Markdown paragraphs.
enum TextLayout {
    /// Includes the private-use Symbol/Wingdings bullets (U+F0A7, U+F0B7) that Office PDFs often contain.
    static let bulletMarks = Set("•◦▪▫‣○●■□➢►▶\u{F0A7}\u{F0B7}–—-*✓✔")

    /// Returns the text without its bullet mark, or nil if the line isn't a bullet.
    static func bullet(_ line: String) -> String? {
        guard let first = line.first, bulletMarks.contains(first) else { return nil }
        let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
        // "-" or "–" followed directly by a digit is more likely a negative number or range.
        if (first == "-" || first == "–"), rest.first?.isNumber == true, !line.dropFirst().hasPrefix(" ") { return nil }
        return rest.isEmpty ? nil : rest
    }

    /// Escapes characters that would accidentally become Markdown structure at the start of a line.
    static func escape(_ line: String) -> String {
        guard let first = line.first else { return line }
        if first == "#" || first == ">" { return "\\" + line }
        if line.hasPrefix("```") { return "\\" + line }
        return line
    }

    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Slides: keep every line separate; bullets become list items.
    static func slideBlocks(_ lines: [String]) -> [String] {
        var out: [String] = []
        for line in lines where !line.isEmpty {
            if let b = bullet(line) {
                out.append("- " + b)
            } else if let last = out.last, last.hasPrefix("- "), line.first?.isLowercase == true {
                out[out.count - 1] += " " + line   // a wrapped bullet
            } else {
                out.append(escape(line))
            }
        }
        return out
    }

    /// Documents: join wrapped lines into paragraphs and fix end-of-line hyphenation.
    static func paragraphs(_ lines: [String]) -> [String] {
        var out: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty { out.append(current) }
            current = ""
        }
        for line in lines {
            if line.isEmpty { flush(); continue }
            if let b = bullet(line) {
                flush()
                current = "- " + b
                continue
            }
            if current.isEmpty {
                current = escape(line)
                continue
            }
            let endsSentence = current.last.map { ".?!:;".contains($0) } ?? false
            let startsNew = line.first.map { $0.isUppercase || $0.isNumber } ?? false
            if endsSentence && startsNew && current.count < 90 {
                // Short line ending a sentence (a heading-ish line or last line of a paragraph).
                flush()
                current = escape(line)
            } else if current.hasSuffix("-"), current.dropLast().last?.isLetter == true, line.first?.isLowercase == true {
                // "algo-" + "rithm" → "algorithm", but "divide-" + "and-conquer" keeps its hyphen.
                let nextWord = line.prefix { !$0.isWhitespace }
                current = (nextWord.contains("-") ? current : String(current.dropLast())) + line
            } else {
                current += " " + line
            }
        }
        flush()
        return out
    }
}
