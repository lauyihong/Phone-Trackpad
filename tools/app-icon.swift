// Draws the iPhone app icon into iOS/Assets.xcassets/AppIcon.appiconset.
// Run from the project folder: swift tools/app-icon.swift [preview.png]
// With a path, also writes a preview sheet: the masked icon at Home Screen sizes
// on a light, a dark and a tinted Home Screen.
//
// The mark: a fingertip (the disc) carrying the Mac pointer (the arrow), inside a thin ring
// like the one the Mac app draws at the pointer. Colours follow design/tokens/tokens.json
// (light background #FFFFFF, text #1A1A1A).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Look { let background: CGColor; let ring: CGColor; let disc: CGColor; let arrow: CGColor }

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let ink: UInt32 = 0x1A1A1A
// Mostly white: white page, a pale gray disc, a faint ring and an ink arrow.
let main = Look(background: rgb(0xFFFFFF), ring: rgb(ink, 0.16), disc: rgb(0xEEF0F2), arrow: rgb(ink))
// Tinted Home Screen: grayscale; the system maps brightness to the user's tint.
let tinted = Look(background: rgb(0x000000), ring: rgb(0xFFFFFF, 0.4), disc: rgb(0xFFFFFF), arrow: rgb(0x000000))

let files: [(file: String, look: Look)] = [
    ("AppIcon.png", main),        // any appearance
    ("AppIcon-Dark.png", main),   // dark Home Screen: the same white icon, by choice
    ("AppIcon-Tinted.png", tinted),
]

/// Draws the icon into a square of side `s` at the origin, y pointing down.
func drawIcon(_ c: CGContext, _ s: CGFloat, _ look: Look) {
    c.setFillColor(look.background)
    c.fill(CGRect(x: 0, y: 0, width: s, height: s))
    let mid = CGPoint(x: s / 2, y: s / 2)
    func circle(_ r: CGFloat) -> CGRect { CGRect(x: mid.x - r, y: mid.y - r, width: 2 * r, height: 2 * r) }

    c.setStrokeColor(look.ring)
    c.setLineWidth(s * 0.028)
    c.strokeEllipse(in: circle(s * 0.405))

    c.setFillColor(look.disc)
    c.fillEllipse(in: circle(s * 0.325))

    // Classic pointer arrow, in units of its height, tip first. Placed so it looks centred in the disc.
    let h = s * 0.37
    let tip = CGPoint(x: mid.x - 0.35 * h + s * 0.025, y: mid.y - 0.55 * h)
    let shape: [(CGFloat, CGFloat)] = [(0, 0), (0, 0.98), (0.235, 0.765), (0.385, 1.10), (0.545, 1.03), (0.395, 0.70), (0.70, 0.70)]
    let arrow = CGMutablePath()
    arrow.addLines(between: shape.map { CGPoint(x: tip.x + $0.0 * h, y: tip.y + $0.1 * h) })
    arrow.closeSubpath()
    c.addPath(arrow)
    c.setFillColor(look.arrow)
    c.fillPath()
}

func context(_ w: Int, _ h: Int) -> CGContext {
    // Opaque, as app icons must be. Flipped so y points down.
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(h))
    c.scaleBy(x: 1, y: -1)
    return c
}

func write(_ c: CGContext, _ path: String) {
    guard let image = c.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("cannot write \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("cannot write \(path)") }
}

let folder = "iOS/Assets.xcassets/AppIcon.appiconset"
guard FileManager.default.fileExists(atPath: folder) else { fatalError("run from the project folder; \(folder) is missing") }
for (file, look) in files {
    let c = context(1024, 1024)
    drawIcon(c, 1024, look)
    write(c, "\(folder)/\(file)")
}

// Optional preview: rows for a light, a dark and a tinted Home Screen, icons at 180, 120 and 87 px.
// The tinted row uses an example amber tint; the real tint is the user's choice.
if CommandLine.arguments.count > 1 {
    let sizes: [CGFloat] = [180, 120, 87], pad: CGFloat = 48, rowH: CGFloat = 276
    let width = Int(pad * 4 + sizes.reduce(0, +)), height = Int(rowH * 3)
    let c = context(width, height)
    let rows: [(wall: CGColor, look: Look)] = [
        (rgb(0xE5E7EB), main),
        (rgb(0x30271F), main),
        (rgb(0x111111), Look(background: rgb(0x000000), ring: rgb(0xF5B84A, 0.4), disc: rgb(0xF5B84A), arrow: rgb(0x000000))),
    ]
    for (row, item) in rows.enumerated() {
        let y0 = rowH * CGFloat(row)
        c.setFillColor(item.wall)
        c.fill(CGRect(x: 0, y: y0, width: CGFloat(width), height: rowH))
        var x = pad
        for size in sizes {
            let frame = CGRect(x: x, y: y0 + (rowH - size) / 2, width: size, height: size)
            c.saveGState()
            // Home Screen mask: a rounded square with roughly 22.4% corner radius.
            c.addPath(CGPath(roundedRect: frame, cornerWidth: size * 0.2237, cornerHeight: size * 0.2237, transform: nil))
            c.clip()
            c.translateBy(x: frame.minX, y: frame.minY)
            drawIcon(c, size, item.look)
            c.restoreGState()
            x += size + pad
        }
    }
    write(c, CommandLine.arguments[1])
}
