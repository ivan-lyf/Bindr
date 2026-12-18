import Foundation
import BindrCore

/// What a converter produced. The importer adds the front matter.
public struct ConversionOutput: Sendable {
    public var body: String
    /// `slides`, `document`, `image`, `text`, `spreadsheet`
    public var type: String
    public var pages: Int?
    public var ocrPages: [Int] = []

    public init(body: String, type: String, pages: Int? = nil, ocrPages: [Int] = []) {
        self.body = body
        self.type = type
        self.pages = pages
        self.ocrPages = ocrPages
    }
}

/// Where a converter may write page images. `relative` is how the note links to them.
public struct AssetsFolder: Sendable {
    public let url: URL
    public let relative: String

    public init(url: URL, relative: String) {
        self.url = url
        self.relative = relative
    }

    func link(_ file: String) -> String { "\(relative)/\(file)" }
}

/// Picks a converter by file type. Everything is local: Apple frameworks only, no AI, no network.
public enum Converter {
    public static let pdf: Set<String> = ["pdf"]
    public static let richText: Set<String> = ["docx", "doc", "rtf", "rtfd", "odt", "html", "htm"]
    public static let slides: Set<String> = ["pptx"]
    public static let images: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]
    public static let plainText: Set<String> = ["txt", "md", "markdown", "text"]

    public static var supportedExtensions: Set<String> {
        pdf.union(richText).union(slides).union(images).union(plainText)
    }

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func convert(_ source: URL, assets: AssetsFolder,
                               progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> ConversionOutput {
        let ext = source.pathExtension.lowercased()
        if pdf.contains(ext) { return try PDFConverter.convert(source, assets: assets, progress: progress) }
        if richText.contains(ext) { return try RichTextConverter.convert(source) }
        if slides.contains(ext) { return try PPTXConverter.convert(source, assets: assets, progress: progress) }
        if images.contains(ext) { return try ImageConverter.convert(source, assets: assets) }
        if plainText.contains(ext) { return try TextConverter.convert(source) }
        throw BindrError.unsupported("“.\(ext)” files")
    }
}

enum TextConverter {
    static func convert(_ url: URL) throws -> ConversionOutput {
        var encoding = String.Encoding.utf8
        let text = try String(contentsOf: url, usedEncoding: &encoding)
        let body = FrontMatter.split(text).body
        return ConversionOutput(body: body.trimmingCharacters(in: .whitespacesAndNewlines) + "\n", type: "text")
    }
}
