import Foundation
import BindrCore

/// Photos, screenshots and scans: keep the picture and add the text Vision finds in it.
enum ImageConverter {
    static func convert(_ url: URL, assets: AssetsFolder) throws -> ConversionOutput {
        guard let image = ImageTools.load(url) else { throw BindrError.conversionFailed("the image couldn't be opened.") }
        let file = "image.jpg"
        try ImageTools.saveJPEG(image, to: assets.url.appending(path: file), width: 1600, quality: 0.75)
        var body = "![\(url.deletingPathExtension().lastPathComponent)](\(assets.link(file)))\n"
        let lines = (try? OCR.recognizeLines(image)) ?? []
        if lines.isEmpty {
            body += "\n_No text was found in this image. Look at the picture itself._\n"
        } else {
            body += "\n**Text found in this image (OCR):**\n\n" + TextLayout.paragraphs(lines).joined(separator: "\n\n") + "\n"
        }
        return ConversionOutput(body: body, type: "image", pages: 1, ocrPages: [1])
    }
}
