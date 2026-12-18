import Foundation
import PDFKit
import BindrCore

/// PDF → Markdown with PDFKit. Pages without a text layer are rendered and read with Vision OCR.
/// Pages with large pictures are saved as JPEGs so the student's AI can look at the diagrams.
enum PDFConverter {
    /// A page with fewer visible characters than this is treated as scanned.
    static let minTextCharacters = 40
    /// Embedded pictures smaller than this (logos, icons) are ignored.
    static let minImageSide = 220

    static func convert(_ url: URL, assets: AssetsFolder, progress: @Sendable (Double) -> Void) throws -> ConversionOutput {
        guard let doc = PDFDocument(url: url) else { throw BindrError.conversionFailed("the PDF couldn't be opened.") }
        guard !doc.isLocked else { throw BindrError.conversionFailed("the PDF is password-protected.") }
        let count = doc.pageCount
        guard count > 0 else { throw BindrError.conversionFailed("the PDF has no pages.") }

        let outline = outlineHeadings(doc)
        let firstBounds = doc.page(at: 0)!.bounds(for: .mediaBox)
        let rotated = (doc.page(at: 0)!.rotation / 90) % 2 == 1
        let isSlides = rotated ? firstBounds.height > firstBounds.width : firstBounds.width > firstBounds.height

        var parts: [String] = []
        var ocrPages: [Int] = []
        for i in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { continue }
            let number = i + 1
            var block = ["<!-- p.\(number) -->"]
            let headings = outline[i] ?? []
            for h in headings {
                block.append(String(repeating: "#", count: min(h.level + 2, 4)) + " " + h.title)
            }

            let text = page.string ?? ""
            let visible = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
            if visible < minTextCharacters {
                // Scanned or image-only page: keep a picture and the OCR text.
                let file = String(format: "p%03d.jpg", number)
                if let image = render(page, width: 2000) {
                    try? ImageTools.saveJPEG(image, to: assets.url.appending(path: file))
                    block.append("![Page \(number)](\(assets.link(file)))")
                    let lines = (try? OCR.recognizeLines(image)) ?? []
                    if !lines.isEmpty {
                        block.append("**Text found on page \(number) (OCR):**")
                        block += isSlides ? TextLayout.slideBlocks(lines) : TextLayout.paragraphs(lines)
                    }
                    ocrPages.append(number)
                }
            } else {
                var lines = TextLayout.lines(text)
                if isSlides && headings.isEmpty, let titleIndex = lines.firstIndex(where: { !$0.isEmpty }),
                   looksLikeTitle(lines[titleIndex]) {
                    block.append("## " + lines[titleIndex])
                    lines.remove(at: titleIndex)
                }
                block += isSlides ? TextLayout.slideBlocks(lines) : TextLayout.paragraphs(lines)
                if hasLargeImage(page) {
                    let file = String(format: "p%03d.jpg", number)
                    if let image = render(page, width: 1200) {
                        try? ImageTools.saveJPEG(image, to: assets.url.appending(path: file))
                        block.append("![Page \(number)](\(assets.link(file)))")
                    }
                }
            }
            parts.append(block.joined(separator: "\n\n"))
            progress(Double(number) / Double(count))
        }
        return ConversionOutput(body: fixSymbolArrows(parts.joined(separator: "\n\n")) + "\n",
                                type: isSlides ? "slides" : "document",
                                pages: count, ocrPages: ocrPages)
    }

    static func looksLikeTitle(_ line: String) -> Bool {
        line.count <= 80 && line.count >= 2 && !line.hasSuffix(".") && TextLayout.bullet(line) == nil
            && line.contains(where: \.isLetter)
    }

    /// Bookmarks (the PDF's table of contents) give real section headings, grouped by page.
    /// Slides often draw arrows and check marks with the Wingdings font. PDFKit reports the letters
    /// that share those codes, so "VPNàPPN" and "üstop programs…" reach the AI. Turn them back into
    /// → and ✓, unless the text looks French (for à) or German (for ü).
    static func fixSymbolArrows(_ text: String) -> String {
        var text = text
        if text.contains("à"), !text.contains(where: { "éèêçÉÈÇ".contains($0) }) {
            text = text.replacingOccurrences(of: "à", with: "→")
        }
        if text.contains("ü"), !text.contains(where: { "äöß".contains($0) }) {
            text = text.replacingOccurrences(of: #"(?m)^(\s*)ü(?=\S)"#, with: "$1✓ ", options: .regularExpression)
        }
        return text
    }

    static func outlineHeadings(_ doc: PDFDocument) -> [Int: [(level: Int, title: String)]] {
        var result: [Int: [(level: Int, title: String)]] = [:]
        func walk(_ node: PDFOutline, level: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                if let page = child.destination?.page, let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !title.isEmpty {
                    result[doc.index(for: page), default: []].append((level, title))
                }
                if level < 2 { walk(child, level: level + 1) }
            }
        }
        if let root = doc.outlineRoot { walk(root, level: 0) }
        return result
    }

    static func render(_ page: PDFPage, width: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let rotated = (page.rotation / 90) % 2 == 1
        let w = rotated ? bounds.height : bounds.width
        let h = rotated ? bounds.width : bounds.height
        guard w > 0, h > 0 else { return nil }
        let size = NSSize(width: width, height: (width * h / w).rounded())
        let image = page.thumbnail(of: size, for: .mediaBox)
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// True if the page draws a picture larger than a logo.
    static func hasLargeImage(_ page: PDFPage) -> Bool {
        guard let ref = page.pageRef, let dict = ref.dictionary else { return false }
        var resources: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources else { return false }
        return containsLargeImage(resources, depth: 0)
    }

    private static func containsLargeImage(_ resources: CGPDFDictionaryRef, depth: Int) -> Bool {
        var xobjects: CGPDFDictionaryRef?
        guard depth < 3, CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects), let xobjects else { return false }
        final class Box: @unchecked Sendable { var found = false }
        let box = Box()
        CGPDFDictionaryApplyBlock(xobjects, { _, object, info in
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let d = CGPDFStreamGetDictionary(stream) else { return true }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(d, "Subtype", &subtype), let subtype else { return true }
            let box = Unmanaged<Box>.fromOpaque(info!).takeUnretainedValue()
            switch String(cString: subtype) {
            case "Image":
                var w: CGPDFInteger = 0, h: CGPDFInteger = 0
                CGPDFDictionaryGetInteger(d, "Width", &w)
                CGPDFDictionaryGetInteger(d, "Height", &h)
                if w >= minImageSide && h >= minImageSide { box.found = true; return false }
            case "Form":
                var res: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(d, "Resources", &res), let res, containsLargeImage(res, depth: depth + 1) {
                    box.found = true
                    return false
                }
            default: break
            }
            return true
        }, Unmanaged.passUnretained(box).toOpaque())
        return box.found
    }
}
