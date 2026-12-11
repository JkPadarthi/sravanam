import AppKit
import CoreText

// The app icon, drawn natively: the same శ్ర ligature and gold the site uses,
// in Tiro Telugu — which ships with macOS and is the font the web client loads.
// Rendered here rather than shipped as a binary so the icon has a source.

let side = 1024
guard
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
  let ctx = NSGraphicsContext(bitmapImageRep: rep)
else {
  fatalError("could not create the bitmap context")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx

let full = NSRect(x: 0, y: 0, width: side, height: side)

// Deep fir, lit from above — the app's own #0E1715 family.
NSGradient(colors: [
  NSColor(srgbRed: 0.165, green: 0.227, blue: 0.204, alpha: 1),
  NSColor(srgbRed: 0.055, green: 0.090, blue: 0.082, alpha: 1),
])?.draw(in: full, relativeCenterPosition: NSPoint(x: 0, y: 0.42))

// A warm bloom behind the glyph, so the icon reads gold even at 16 px.
NSColor(srgbRed: 0.957, green: 0.702, blue: 0.239, alpha: 0.16).setFill()
NSBezierPath(ovalIn: full.insetBy(dx: 190, dy: 190)).fill()

// Tiro Telugu is the site's own Telugu face.
var font = NSFont(name: "TiroTelugu-Regular", size: 430)
if font == nil {
  font = NSFontManager.shared.font(withFamily: "Tiro Telugu", traits: [], weight: 5, size: 430)
}
guard let glyphFont = font else { fatalError("Tiro Telugu not found on this Mac") }

let gold = NSColor(srgbRed: 0.957, green: 0.702, blue: 0.239, alpha: 1)
let shadow = NSShadow()
shadow.shadowColor = NSColor(srgbRed: 0.957, green: 0.702, blue: 0.239, alpha: 0.45)
shadow.shadowBlurRadius = 60
shadow.shadowOffset = .zero

let attrs: [NSAttributedString.Key: Any] = [
  .font: glyphFont,
  .foregroundColor: gold,
  .shadow: shadow,
]
let glyph = NSAttributedString(string: "శ్ర", attributes: attrs)
let bounds = glyph.size()
// Optically centred: Telugu glyphs carry weight low, so lift it slightly.
glyph.draw(at: NSPoint(
  x: (CGFloat(side) - bounds.width) / 2,
  y: (CGFloat(side) - bounds.height) / 2 + 10))

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
  fatalError("could not encode the PNG")
}
let out = URL(fileURLWithPath: "icon_1024.png")
try png.write(to: out)
print("wrote \(out.path) — \(side)×\(side)")
