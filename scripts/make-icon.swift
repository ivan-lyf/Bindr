// Draws Bindr's app icon (1024×1024 PNG) with Core Graphics, so no image files live in the repo.
// Usage: swift scripts/make-icon.swift <output.png>
// build-app.sh turns the PNG into AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.displayP3)!
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// macOS icon grid: an 824 pt rounded square centred in 1024, with a soft drop shadow.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = roundedRect(body, 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.30))
ctx.addPath(bodyPath); ctx.setFillColor(color(0.16, 0.36, 0.92)); ctx.fillPath()
ctx.restoreGState()

// Background: blue to indigo, lit from the top.
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
let bg = CGGradient(colorsSpace: space, colors: [color(0.33, 0.56, 1.0), color(0.20, 0.32, 0.90), color(0.29, 0.20, 0.78)] as CFArray,
                    locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// A faint highlight across the top half.
let shine = CGGradient(colorsSpace: space, colors: [color(1, 1, 1, 0.18), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
ctx.restoreGState()

// The binder: a white cover with a darker spine, tilted slightly, casting a shadow.
ctx.saveGState()
ctx.translateBy(x: 512, y: 512)
ctx.rotate(by: -0.06)
let cover = CGRect(x: -215, y: -270, width: 430, height: 540)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: color(0.05, 0.05, 0.25, 0.45))
ctx.addPath(roundedRect(cover, 46)); ctx.setFillColor(color(0.99, 0.99, 1.0)); ctx.fillPath()
ctx.restoreGState()
// Pages peeking out on the right.
ctx.addPath(roundedRect(CGRect(x: 175, y: -246, width: 30, height: 492), 12)); ctx.setFillColor(color(0.86, 0.89, 0.97)); ctx.fillPath()
// Spine.
ctx.saveGState()
ctx.addPath(roundedRect(cover, 46)); ctx.clip()
ctx.setFillColor(color(0.87, 0.90, 0.98)); ctx.fill(CGRect(x: -215, y: -270, width: 92, height: 540))
ctx.restoreGState()
// Three binder rings across the spine.
for y in [-150.0, 0.0, 150.0] {
    let ring = CGRect(x: -238, y: CGFloat(y) - 30, width: 96, height: 60)
    ctx.setLineWidth(20)
    ctx.setStrokeColor(color(0.62, 0.68, 0.82))
    ctx.addPath(roundedRect(ring, 30)); ctx.strokePath()
    ctx.setLineWidth(10)
    ctx.setStrokeColor(color(0.93, 0.95, 1.0))
    ctx.addPath(roundedRect(ring.insetBy(dx: 2, dy: 2), 28)); ctx.strokePath()
}
// Lines of notes on the cover, the first one in the accent blue like a title.
let lines: [(CGFloat, CGFloat, CGColor)] = [
    (150, 230, color(0.20, 0.40, 0.95)), (80, 260, color(0.80, 0.84, 0.93)), (20, 230, color(0.80, 0.84, 0.93)),
    (-40, 250, color(0.80, 0.84, 0.93)), (-100, 190, color(0.80, 0.84, 0.93)),
]
for (y, w, c) in lines {
    ctx.addPath(roundedRect(CGRect(x: -95, y: y, width: w, height: 26), 13)); ctx.setFillColor(c); ctx.fillPath()
}
// A check mark: studied.
ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setLineWidth(34)
ctx.setStrokeColor(color(0.20, 0.78, 0.45))
ctx.move(to: CGPoint(x: -70, y: -195)); ctx.addLine(to: CGPoint(x: -15, y: -245)); ctx.addLine(to: CGPoint(x: 90, y: -140))
ctx.strokePath()
ctx.restoreGState()

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: out))
