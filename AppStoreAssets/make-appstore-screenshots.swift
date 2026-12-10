import AppKit

// Renders Mac App Store screenshots: gradient background, title + subtitle on top, app window below.
// Texts for every language come from a JSON file (see 4.6.1/screenshot-texts.json).
// Usage (from the project folder):
//   swift AppStoreAssets/make-appstore-screenshots.swift AppStoreAssets/source AppStoreAssets/4.6.1/screenshot-texts.json AppStoreAssets/screenshots
// English goes to the output folder itself, every other language to a subfolder named after its locale.
// Numbering starts at 02: picture 01 is the hero, made separately.
// Afterwards flatten the alpha channel (App Store Connect rejects it):
//   for f in AppStoreAssets/screenshots/**/*.png; do magick "$f" -background black -alpha remove -alpha off "$f"; done

let canvas = CGSize(width: 2880, height: 1800)   // Mac App Store 16:10, largest size
let firstNumber = 2

func rgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// Background per scene, top and bottom color
let gradients: [String: (NSColor, NSColor)] = [
    "disk-browser": (rgb(0x0F2027), rgb(0x2C7DA0)),
    "palette-editor": (rgb(0x42275A), rgb(0x734B6D)),
    "iigs-large": (rgb(0x3A1C71), rgb(0xD76D77)),
    "apple2-hires": (rgb(0x134E5E), rgb(0x71B280)),
    "c64": (rgb(0x1E3C72), rgb(0x6A82FB)),
    "amiga": (rgb(0x8E2DE2), rgb(0x4A00E0)),
    "atari-st": (rgb(0x870000), rgb(0xF0A04B)),
    "zx-spectrum": (rgb(0x232526), rgb(0xB24592)),
    "more-systems": (rgb(0x005C97), rgb(0x363795)),
]

let args = CommandLine.arguments
let inDir = URL(fileURLWithPath: args[1])
let texts = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]
let outRoot = URL(fileURLWithPath: args[3])
let order = texts["order"] as! [String]

// One line, centered; the font shrinks until the line fits the width.
func drawLine(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, top: CGFloat, language: String) {
    let maxWidth = canvas.width - 200
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    var attributes: [NSAttributedString.Key: Any] = [:]
    var string = NSAttributedString()
    repeat {
        attributes = [.font: font, .foregroundColor: color,
                      NSAttributedString.Key(kCTLanguageAttributeName as String): language]
        string = NSAttributedString(string: text, attributes: attributes)
        if string.size().width <= maxWidth { break }
        font = NSFont.systemFont(ofSize: font.pointSize - 2, weight: weight)
    } while font.pointSize > 20
    let lineSize = string.size()
    // top = distance of the line's top from the top of the canvas at full size; keep the baseline steady
    let y = canvas.height - top - lineSize.height + (size - font.pointSize) * 0.5
    string.draw(at: CGPoint(x: (canvas.width - lineSize.width) / 2, y: y))
}

for (locale, value) in texts where locale != "order" {
    let lines = value as! [[String]]
    let outDir = locale == "en-US" ? outRoot : outRoot.appendingPathComponent(locale)
    try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let language = String(locale.prefix(2))

    for (index, file) in order.enumerated() {
        guard let window = NSImage(contentsOf: inDir.appendingPathComponent(file + ".png")),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width), pixelsHigh: Int(canvas.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            print("skipped \(file)"); continue
        }
        rep.size = canvas
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx

        let (top, bottom) = gradients[file] ?? (rgb(0x0F2027), rgb(0x2C7DA0))
        NSGradient(starting: top, ending: bottom)!.draw(in: CGRect(origin: .zero, size: canvas), angle: -70)

        drawLine(lines[index][0], size: 112, weight: .heavy, color: .white, top: 112, language: language)
        drawLine(lines[index][1], size: 54, weight: .medium, color: NSColor.white.withAlphaComponent(0.85),
                 top: 268, language: language)

        // App window (the capture includes its shadow), as large as fits below the text
        let source = window.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? window.size
        let maxHeight = canvas.height - 400 - 20
        let maxWidth = canvas.width - 160
        let scale = min(maxHeight / source.height, maxWidth / source.width)
        let size = CGSize(width: source.width * scale, height: source.height * scale)
        let rect = CGRect(x: (canvas.width - size.width) / 2, y: 20, width: size.width, height: size.height)
        ctx.imageInterpolation = .high
        window.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)

        NSGraphicsContext.restoreGraphicsState()

        let name = String(format: "%02d-%@.png", index + firstNumber, file)
        try rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(name))
    }
    print("wrote \(locale)")
}
