#!/usr/bin/env swift
// Render an emoji through CoreText to a square PNG with a transparent background. Unlike Pillow
// without libraqm, CoreText shapes multi-codepoint sequences such as keycaps (1️⃣), flags, ZWJ
// sequences and skin tones into the single glyph macOS shows.
//
// With --tile or --tiles, draw look-alikes of Apple's blue keycap tiles (ℹ️ 1️⃣ 🔟) for any text
// instead, using constants fitted to Apple's own bitmaps by fit/fit.py.
import AppKit

let usage = """
usage: render-emoji.swift EMOJI OUT_PNG [--size 160] [--margin 0]
       render-emoji.swift --tile TEXT OUT_PNG [--size 160]
       render-emoji.swift --tiles CHARS OUT_DIR [--size 160] [--prefix letter-]
"""
var positional: [String] = [], opts: [String: String] = [:]
var argv = CommandLine.arguments.dropFirst().makeIterator()
while let a = argv.next() {
  if a.hasPrefix("--") {
    guard let v = argv.next() else { print(usage); exit(1) }
    opts[String(a.dropFirst(2))] = v
  } else {
    positional.append(a)
  }
}
enum Mode { case emoji, tile, tiles }
let mode: Mode = opts["tiles"] != nil ? .tiles : opts["tile"] != nil ? .tile : .emoji
let known: Set<String> = switch mode {
  case .emoji: ["size", "margin"]
  case .tile: ["tile", "size"]
  case .tiles: ["tiles", "size", "prefix"]
}
guard positional.count == (mode == .emoji ? 2 : 1), Set(opts.keys).isSubset(of: known) else { print(usage); exit(1) }
func num(_ key: String, _ d: Int) -> Int {
  guard let s = opts[key] else { return d }
  guard let v = Int(s), v >= 0 else { print("--\(key): not a whole number: \(s)"); exit(1) }
  return v
}
let size = num("size", 160), margin = num("margin", 0)
guard size > 0 else { print("--size must be positive"); exit(1) }

func canvas(_ n: Int) -> NSBitmapImageRep {
  NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}
func drawing(into rep: NSBitmapImageRep, _ body: () -> Void) {
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  body()
  NSGraphicsContext.restoreGraphicsState()
}
func save(_ rep: NSBitmapImageRep, _ path: String) {
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

// MARK: - Emoji mode

func renderEmoji(_ emoji: String, to path: String) {
  // Draw on a roomy scratch canvas, then crop to what was drawn.
  let text = NSAttributedString(string: emoji, attributes: [.font: NSFont(name: "Apple Color Emoji", size: CGFloat(size))!])
  let big = Int((max(text.size().width, text.size().height) * 1.5).rounded(.up)) + 2 * size
  let scratch = canvas(big)
  drawing(into: scratch) { text.draw(at: NSPoint(x: size, y: size)) }

  var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
  for y in 0..<big { for x in 0..<big where scratch.colorAt(x: x, y: y)!.alphaComponent > 0 {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
  } }
  guard maxX >= 0 else { print("nothing was drawn for \(emoji)"); exit(1) }

  // Center the drawn content on a square canvas at the same scale.
  let bw = maxX - minX + 1, bh = maxY - minY + 1
  let side = max(bw, bh) + 2 * margin
  let out = canvas(side)
  let src = NSImage(size: NSSize(width: big, height: big)); src.addRepresentation(scratch)
  let dx = CGFloat(side - bw) / 2 - CGFloat(minX)
  let dy = CGFloat(side - bh) / 2 - CGFloat(big - 1 - maxY)
  drawing(into: out) { src.draw(in: NSRect(x: dx, y: dy, width: CGFloat(big), height: CGFloat(big))) }
  save(out, path)
  print("canvas \(side)x\(side), content \(bw)x\(bh)")
}

// MARK: - Tile mode
// Measurements are in tile units: the tile is 160 units wide (Apple's largest bitmap size) and
// fills the whole image. Keep these in sync with the model in fit/fit.py, which prints them.

let SS = 4                                    // supersampling factor
let U = 160.0
// Tile, fitted to the ℹ️ and keycap background
let radius = 34.2                             // outer corner radius
let faceTop = [133.8, 172.4, 207.2], faceBot = [92.1, 118.4, 142.9]   // body gradient, y=0 and y=160
let faceGamma = 1.21
let edgeTop = [72.1, 92.7, 112.3], edgeBot = [78.0, 101.2, 121.1]     // rim colour, top and bottom
let rimWidth = 11.0, rimPower = 0.587         // rim shading falloff
let glossInset = 8.1                          // top gloss panel, inset from top, left and right
let glossColor = [255.0, 253.6, 248.4]
let glossAlpha = 0.652, glossLength = 36.4, glossPower = 1.142, glossSoft = 1.26
// Glyph, fitted to the 0️⃣-9️⃣ digits: SF Pro, white, sized by cap height on a shared baseline
let fontPath = "/System/Library/Fonts/SFNS.ttf"
let fontAxes: [String: Double] = ["wght": 684, "wdth": 100, "opsz": 96]
let capHeight = 80.3, baseline = 119.1

func sdfRoundedRect(_ px: Double, _ py: Double, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ r: Double) -> Double {
  let qx = abs(px - (x0 + x1) / 2) - ((x1 - x0) / 2 - r)
  let qy = abs(py - (y0 + y1) / 2) - ((y1 - y0) / 2 - r)
  return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r
}
func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(max(v, lo), hi) }

// The empty tile at S x S, premultiplied RGBA, rows top-down.
func tileBackground(_ S: Int) -> [UInt8] {
  var data = [UInt8](repeating: 0, count: S * S * 4)
  let pxPerUnit = Double(S) / U, glossR = max(radius - glossInset, 1)
  for j in 0..<S {
    let v = (Double(j) + 0.5) / Double(S) * U, yt = v / U, t = pow(yt, faceGamma)
    let face = (0..<3).map { faceTop[$0] + (faceBot[$0] - faceTop[$0]) * t }
    let edge = (0..<3).map { edgeTop[$0] + (edgeBot[$0] - edgeTop[$0]) * yt }
    let fade = pow(clamp(1 - (v - glossInset) / glossLength), glossPower)
    for i in 0..<S {
      let u = (Double(i) + 0.5) / Double(S) * U
      let d = -sdfRoundedRect(u, v, 0, 0, U, U, radius)
      let alpha = clamp(d * pxPerUnit + 0.5)
      if alpha <= 0 { continue }
      let w = pow(clamp(d / rimWidth), rimPower)
      var col = (0..<3).map { edge[$0] + (face[$0] - edge[$0]) * w }
      if fade > 0 {
        let dh = -sdfRoundedRect(u, v, glossInset, glossInset, U - glossInset, U + 50, glossR)
        let a = glossAlpha * clamp(dh / glossSoft + 0.5) * fade
        if a > 0 { col = (0..<3).map { col[$0] + (glossColor[$0] - col[$0]) * a } }
      }
      let k = (j * S + i) * 4
      for c in 0..<3 { data[k + c] = UInt8(clamp(col[c], 0, 255) * alpha + 0.5) }
      data[k + 3] = UInt8(alpha * 255 + 0.5)
    }
  }
  return data
}

func tileFont(_ S: Int) -> CTFont {
  let descs = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: fontPath) as CFURL) as! [CTFontDescriptor]
  var desc = descs[0]
  for (tag, value) in fontAxes {
    let id = tag.unicodeScalars.reduce(0) { $0 << 8 | Int($1.value) }
    desc = CTFontDescriptorCreateCopyWithVariation(desc, id as CFNumber, CGFloat(value))
  }
  // Size the font so the ink height of 'H' equals capHeight.
  let probe = CTFontCreateWithFontDescriptor(desc, 1000, nil)
  var ch: UniChar = 0x48, glyph: CGGlyph = 0
  CTFontGetGlyphsForCharacters(probe, &ch, &glyph, 1)
  let capRatio = CTFontGetBoundingRectsForGlyphs(probe, .horizontal, &glyph, nil, 1).maxY / 1000
  return CTFontCreateWithFontDescriptor(desc, CGFloat(capHeight * Double(S) / U / capRatio), nil)
}

// One tile: white text on the background, downsampled with a box filter.
func renderTile(_ text: String, background: [UInt8], font: CTFont, to path: String) {
  let S = size * SS
  var buf = background
  buf.withUnsafeMutableBytes { raw in
    let ctx = CGContext(data: raw.baseAddress, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setShouldSmoothFonts(false)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1),
    ]))
    // Centre on the advance width, as Apple does for the digits (1️⃣ sits left of centre).
    let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.textPosition = CGPoint(x: (Double(S) - advance) / 2, y: Double(S) - baseline * Double(S) / U)
    CTLineDraw(line, ctx)
  }
  let out = canvas(size)
  let px = out.bitmapData!, rowBytes = out.bytesPerRow, n = Double(SS * SS)
  for y in 0..<size { for x in 0..<size {
    var acc = [0.0, 0.0, 0.0, 0.0]
    for sy in 0..<SS { for sx in 0..<SS {
      let k = ((y * SS + sy) * S + x * SS + sx) * 4
      for c in 0..<4 { acc[c] += Double(buf[k + c]) }
    } }
    // NSBitmapImageRep stores premultiplied colour, like buf, so the average goes in unchanged.
    for c in 0..<4 { px[y * rowBytes + x * 4 + c] = UInt8(acc[c] / n + 0.5) }
  } }
  save(out, path)
}

// File name for one character of --tiles: lowercase letters and digits as is, anything else as hex.
func tileName(_ c: Character) -> String {
  let s = String(c)
  if s.unicodeScalars.count == 1, let u = s.unicodeScalars.first, u.isASCII, CharacterSet.alphanumerics.contains(u) {
    return s.lowercased()
  }
  return "u" + s.unicodeScalars.map { String(format: "%04x", $0.value) }.joined(separator: "-")
}

switch mode {
case .emoji:
  renderEmoji(positional[0], to: positional[1])
case .tile:
  renderTile(opts["tile"]!, background: tileBackground(size * SS), font: tileFont(size * SS), to: positional[0])
  print("tile \(size)x\(size)")
case .tiles:
  let dir = positional[0], prefix = opts["prefix"] ?? "letter-"
  try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  let bg = tileBackground(size * SS), font = tileFont(size * SS)
  for c in opts["tiles"]! {
    renderTile(String(c), background: bg, font: font, to: (dir as NSString).appendingPathComponent("\(prefix)\(tileName(c)).png"))
  }
  print("\(opts["tiles"]!.count) tiles \(size)x\(size) in \(dir)")
}
