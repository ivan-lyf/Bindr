import Foundation
import BindrCore

/// PowerPoint → Markdown by reading the slide XML directly (a .pptx is a zip of XML files).
/// Keeps titles, bullet levels, tables, speaker notes and the pictures placed on each slide.
enum PPTXConverter {
    static func convert(_ url: URL, assets: AssetsFolder, progress: @Sendable (Double) -> Void) throws -> ConversionOutput {
        let zip = try ZipReader(url)
        let slides = zip.entries
            .filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !slides.isEmpty else { throw BindrError.conversionFailed("no slides were found in this file.") }

        var parts: [String] = []
        var savedMedia: [String: String] = [:]
        for (i, entry) in slides.enumerated() {
            try Task.checkCancellation()
            let number = i + 1
            var block = ["<!-- p.\(number) -->"]
            let doc = try XMLDocument(data: zip.read(entry))
            let rels = relationships(zip, for: entry)

            var title: String?
            var body: [String] = []
            for shape in (try? doc.nodes(forXPath: "//*[local-name()='sp']")) ?? [] {
                let type = (try? shape.nodes(forXPath: ".//*[local-name()='ph']/@type"))?.first?.stringValue
                let paragraphs = paragraphLines(shape)
                guard !paragraphs.isEmpty else { continue }
                if title == nil, type == "title" || type == "ctrTitle" {
                    title = paragraphs.map(\.text).joined(separator: " ")
                    continue
                }
                let isSubtitle = type == "subTitle"
                for p in paragraphs {
                    if isSubtitle || p.level == nil && paragraphs.count == 1 {
                        body.append(TextLayout.escape(p.text))
                    } else {
                        body.append(String(repeating: "  ", count: p.level ?? 0) + "- " + p.text)
                    }
                }
            }
            block.append("## " + (title ?? "Slide \(number)"))
            if !body.isEmpty { block.append(joinLists(body)) }

            for table in (try? doc.nodes(forXPath: "//*[local-name()='tbl']")) ?? [] {
                block.append(markdownTable(table))
            }

            // Pictures on the slide (diagrams, photos) are copied next to the note.
            for blip in (try? doc.nodes(forXPath: "//*[local-name()='blip']/@*[local-name()='embed']")) ?? [] {
                guard let id = blip.stringValue, let target = rels[id], let media = resolve(target, from: entry),
                      zip.entries.contains(media) else { continue }
                let link: String
                if let existing = savedMedia[media] {
                    link = existing
                } else {
                    guard let data = try? zip.read(media), data.count >= 8_000 else { continue } // skip icons
                    let name = "s\(String(format: "%03d", number))-" + (media as NSString).lastPathComponent
                    try FileManager.default.createDirectory(at: assets.url, withIntermediateDirectories: true)
                    try data.write(to: assets.url.appending(path: name))
                    link = assets.link(name)
                    savedMedia[media] = link
                }
                block.append("![Slide \(number) picture](\(link))")
            }

            if let notesTarget = rels.values.first(where: { $0.contains("notesSlide") }),
               let notesEntry = resolve(notesTarget, from: entry),
               let notesDoc = try? XMLDocument(data: zip.read(notesEntry)) {
                var notes: [String] = []
                for shape in (try? notesDoc.nodes(forXPath: "//*[local-name()='sp']")) ?? [] {
                    let type = (try? shape.nodes(forXPath: ".//*[local-name()='ph']/@type"))?.first?.stringValue
                    guard type == "body" else { continue }
                    notes += paragraphLines(shape).map(\.text)
                }
                if !notes.isEmpty {
                    block.append("**Speaker notes:**\n\n" + notes.map { "> " + $0 }.joined(separator: "\n>\n"))
                }
            }
            parts.append(block.joined(separator: "\n\n"))
            progress(Double(number) / Double(slides.count))
        }
        return ConversionOutput(body: parts.joined(separator: "\n\n") + "\n", type: "slides", pages: slides.count)
    }

    struct Line { var text: String; var level: Int? }

    static func paragraphLines(_ shape: XMLNode) -> [Line] {
        let paragraphs = (try? shape.nodes(forXPath: ".//*[local-name()='txBody']/*[local-name()='p']")) ?? []
        return paragraphs.compactMap { p in
            let runs = (try? p.nodes(forXPath: ".//*[local-name()='t']")) ?? []
            let text = runs.compactMap(\.stringValue).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let lvl = (try? p.nodes(forXPath: "./*[local-name()='pPr']/@lvl"))?.first?.stringValue.flatMap { Int($0) }
            return Line(text: text, level: lvl)
        }
    }

    /// Consecutive list items stay in one block so they render as one list.
    static func joinLists(_ lines: [String]) -> String {
        var out: [String] = []
        for line in lines {
            let isItem = line.trimmingCharacters(in: .whitespaces).hasPrefix("- ")
            if isItem, let last = out.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("- ") || last.contains("\n- ") {
                out[out.count - 1] += "\n" + line
            } else {
                out.append(line)
            }
        }
        return out.joined(separator: "\n\n")
    }

    static func markdownTable(_ table: XMLNode) -> String {
        let rows = (try? table.nodes(forXPath: "./*[local-name()='tr']")) ?? []
        var lines: [String] = []
        for (i, row) in rows.enumerated() {
            let cells = ((try? row.nodes(forXPath: "./*[local-name()='tc']")) ?? []).map { cell in
                ((try? cell.nodes(forXPath: ".//*[local-name()='t']")) ?? [])
                    .compactMap(\.stringValue).joined(separator: " ")
                    .replacingOccurrences(of: "|", with: "\\|")
            }
            lines.append("| " + cells.joined(separator: " | ") + " |")
            if i == 0 { lines.append("|" + String(repeating: "---|", count: max(cells.count, 1))) }
        }
        return lines.joined(separator: "\n")
    }

    /// `rId3` → `../media/image2.png` for one slide.
    static func relationships(_ zip: ZipReader, for entry: String) -> [String: String] {
        let dir = (entry as NSString).deletingLastPathComponent
        let name = (entry as NSString).lastPathComponent
        let relsEntry = "\(dir)/_rels/\(name).rels"
        guard let data = try? zip.read(relsEntry), let doc = try? XMLDocument(data: data) else { return [:] }
        var map: [String: String] = [:]
        for node in (try? doc.nodes(forXPath: "//*[local-name()='Relationship']")) ?? [] {
            guard let el = node as? XMLElement, let id = el.attribute(forName: "Id")?.stringValue,
                  let target = el.attribute(forName: "Target")?.stringValue,
                  el.attribute(forName: "TargetMode")?.stringValue != "External" else { continue }
            map[id] = target
        }
        return map
    }

    static func resolve(_ target: String, from entry: String) -> String? {
        if target.hasPrefix("/") { return String(target.dropFirst()) }
        var parts = (entry as NSString).deletingLastPathComponent.split(separator: "/").map(String.init)
        for piece in target.split(separator: "/") {
            if piece == ".." { guard !parts.isEmpty else { return nil }; parts.removeLast() }
            else if piece != "." { parts.append(String(piece)) }
        }
        return parts.joined(separator: "/")
    }
}

/// Reads zip entries with the system's `unzip` tool (always present on macOS).
struct ZipReader {
    let url: URL
    let entries: [String]

    init(_ url: URL) throws {
        self.url = url
        let listing = try Self.run(["-Z1", url.path])
        entries = String(decoding: listing, as: UTF8.self).split(separator: "\n").map(String.init)
        guard !entries.isEmpty else { throw BindrError.conversionFailed("the file isn't a valid Office document.") }
    }

    func read(_ entry: String) throws -> Data {
        // unzip treats [ ] * ? as wildcards; escape them so names match literally.
        var escaped = ""
        for ch in entry { if "[]*?".contains(ch) { escaped.append("\\") }; escaped.append(ch) }
        return try Self.run(["-p", url.path, escaped])
    }

    private static func run(_ args: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 || !data.isEmpty else {
            throw BindrError.conversionFailed("the file couldn't be unpacked.")
        }
        return data
    }
}
