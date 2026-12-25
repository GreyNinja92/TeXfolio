// Renders the TeXgalley app icon at every macOS size into an asset catalog.
// Usage: swift Tools/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
//
// The TeX logo's dropped "E", set in white on a blue tile.
import AppKit

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func withState(_ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

func glyphPath(_ character: Character, font: NSFont) -> CGPath? {
    var chars = Array(String(character).utf16)
    var glyphs = [CGGlyph](repeating: 0, count: chars.count)
    CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, chars.count)
    return CTFontCreatePathForGlyph(font as CTFont, glyphs[0], nil)
}

func advance(_ character: Character, font: NSFont) -> CGFloat {
    var chars = Array(String(character).utf16)
    var glyphs = [CGGlyph](repeating: 0, count: chars.count)
    CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, chars.count)
    return CGFloat(CTFontGetAdvancesForGlyphs(font as CTFont, .horizontal, glyphs, nil, 1))
}

/// "TeX" with Knuth's proportions: the E dropped by half an ex and tucked in on both sides.
func texLogo(size: CGFloat, center: CGPoint) -> NSBezierPath {
    let font = NSFont(name: "Baskerville-SemiBold", size: size) ?? NSFont(name: "TimesNewRomanPS-BoldMT", size: size) ?? .boldSystemFont(ofSize: size)
    let path = CGMutablePath()
    var x: CGFloat = 0
    let layout: [(Character, kernBefore: CGFloat, drop: CGFloat)] = [("T", 0, 0), ("E", -0.20, 0.215), ("X", -0.135, 0)]
    for (ch, kern, drop) in layout {
        x += kern * size
        if let g = glyphPath(ch, font: font) {
            path.addPath(g, transform: CGAffineTransform(translationX: x, y: -drop * size))
        }
        x += advance(ch, font: font)
    }
    let b = path.boundingBoxOfPath
    var t = CGAffineTransform(translationX: center.x - b.midX, y: center.y - b.midY)
    return NSBezierPath(cgPath: path.copy(using: &t) ?? path)
}

func render(px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(px) / 1024
    let t = NSAffineTransform()
    t.scale(by: scale)
    t.concat()

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    withState {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.28)
        s.shadowBlurRadius = 26 * scale
        s.shadowOffset = NSSize(width: 0, height: -12 * scale)
        s.set()
        color(0x1F49CC).setFill()
        tile.fill()
    }
    withState {
        tile.addClip()
        NSGradient(colors: [color(0x5A9BFF), color(0x2F66EA), color(0x1B3FB8)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
            .draw(in: body, angle: -90)
        // A soft sheen from the top-left, as if lit glass.
        NSGradient(colors: [color(0xFFFFFF, 0.30), color(0xFFFFFF, 0)])!
            .draw(fromCenter: NSPoint(x: 330, y: 860), radius: 0, toCenter: NSPoint(x: 330, y: 860), radius: 620, options: [])
    }
    withState {
        // A hairline inner edge keeps the tile crisp on light backgrounds.
        let edge = NSBezierPath(roundedRect: body.insetBy(dx: 3, dy: 3), xRadius: 182, yRadius: 182)
        edge.lineWidth = 6
        color(0xFFFFFF, 0.16).setStroke()
        edge.stroke()
    }
    // Small sizes get a heavier, larger logo so it survives.
    let logo = texLogo(size: px <= 32 ? 410 : 370, center: CGPoint(x: 512, y: 512))
    withState {
        let s = NSShadow()
        s.shadowColor = color(0x0B1F6B, 0.45)
        s.shadowBlurRadius = 18 * scale
        s.shadowOffset = NSSize(width: 0, height: -8 * scale)
        s.set()
        NSColor.white.setFill()
        logo.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.appiconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var images: [[String: String]] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try render(px: base * scale).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(base)x\(base)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) images to \(out.path)")
