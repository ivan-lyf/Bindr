import AppKit
import BindrCore

/// Word, RTF, OpenDocument and HTML → Markdown using AppKit's built-in text importers.
/// Headings come from font size and bold, lists from paragraph list styles, tables from text tables.
enum RichTextConverter {
    static func convert(_ url: URL) throws -> ConversionOutput {
        let ext = url.pathExtension.lowercased()
        let type: NSAttributedString.DocumentType? = switch ext {
        case "docx": .officeOpenXML
        case "doc": .docFormat
        case "rtf": .rtf
        case "rtfd": .rtfd
        case "odt": .openDocument
        case "html", "htm": .html
        default: nil
        }
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        if let type { options[.documentType] = type }
        let attributed: NSAttributedString
        do {
            attributed = try NSAttributedString(url: url, options: options, documentAttributes: nil)
        } catch {
            throw BindrError.conversionFailed("the document couldn't be opened.")
        }
        return ConversionOutput(body: markdown(from: attributed), type: "document")
    }

    struct Paragraph {
        var text: String
        var size: CGFloat
        var bold: Bool
        var listLevel: Int
        var cell: (table: NSTextTable, row: Int, column: Int)?
    }

    static func markdown(from attributed: NSAttributedString) -> String {
        let ns = attributed.string as NSString
        var paragraphs: [Paragraph] = []
        var sizeWeights: [CGFloat: Int] = [:]

        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { sub, range, _, _ in
            guard let sub else { return }
            var text = sub.trimmingCharacters(in: .whitespaces)
            let style = range.length > 0 ? attributed.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle : nil
            var maxSize: CGFloat = 0
            var boldChars = 0, letters = 0
            if range.length > 0 {
                attributed.enumerateAttribute(.font, in: range) { value, r, _ in
                    guard let font = value as? NSFont else { return }
                    let chunk = ns.substring(with: r)
                    let visible = chunk.filter { !$0.isWhitespace }.count
                    letters += visible
                    sizeWeights[font.pointSize, default: 0] += visible
                    if visible > 0 { maxSize = max(maxSize, font.pointSize) }
                    if font.fontDescriptor.symbolicTraits.contains(.bold) { boldChars += visible }
                }
            }
            let listLevel = style?.textLists.count ?? 0
            if listLevel > 0 {
                // AppKit puts the list marker in the text as "\t•\t" or "\t1.\t".
                if let r = text.range(of: #"^\t*[^\t]{1,6}\t"#, options: .regularExpression) { text.removeSubrange(r) }
                text = text.trimmingCharacters(in: .whitespaces)
            }
            var cell: (NSTextTable, Int, Int)?
            if let block = style?.textBlocks.last as? NSTextTableBlock {
                cell = (block.table, block.startingRow, block.startingColumn)
            }
            paragraphs.append(Paragraph(text: text, size: maxSize, bold: letters > 0 && boldChars * 10 >= letters * 9,
                                        listLevel: listLevel, cell: cell))
        }

        let base = sizeWeights.max { $0.value < $1.value }?.key ?? 12
        var out: [String] = []
        var i = 0
        while i < paragraphs.count {
            let p = paragraphs[i]
            if let cell = p.cell {
                // Collect the whole table.
                var rows: [Int: [Int: String]] = [:]
                var j = i
                while j < paragraphs.count, let c = paragraphs[j].cell, c.table === cell.table {
                    let existing = rows[c.row]?[c.column]
                    rows[c.row, default: [:]][c.column] = existing.map { $0 + " " + paragraphs[j].text } ?? paragraphs[j].text
                    j += 1
                }
                out.append(table(rows))
                i = j
                continue
            }
            i += 1
            guard !p.text.isEmpty else { continue }
            let text = p.text.replacingOccurrences(of: "\u{2028}", with: " ")
            if p.listLevel > 0 {
                let line = String(repeating: "  ", count: p.listLevel - 1) + "- " + text
                if let last = out.last, last.hasPrefix("- ") || last.hasPrefix("  ") {
                    out[out.count - 1] += "\n" + line
                } else {
                    out.append(line)
                }
                continue
            }
            let short = text.count <= 100 && !text.hasSuffix(".")
            if p.size >= base * 1.8 && short {
                out.append("# " + text)
            } else if p.size >= base * 1.25 && short {
                out.append("## " + text)
            } else if (p.size >= base * 1.08 || p.bold) && short && text.count <= 80 {
                out.append("### " + text)
            } else {
                out.append(TextLayout.escape(text))
            }
        }
        return out.joined(separator: "\n\n") + "\n"
    }

    static func table(_ rows: [Int: [Int: String]]) -> String {
        let columns = (rows.values.flatMap(\.keys).max() ?? 0) + 1
        func cell(_ s: String?) -> String {
            (s ?? "").replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
        }
        var lines: [String] = []
        for (n, r) in rows.keys.sorted().enumerated() {
            lines.append("| " + (0..<columns).map { cell(rows[r]?[$0]) }.joined(separator: " | ") + " |")
            if n == 0 { lines.append("|" + String(repeating: "---|", count: columns)) }
        }
        return lines.joined(separator: "\n")
    }
}
