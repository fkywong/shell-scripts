#!/usr/bin/env swift
// Render an emoji through CoreText to a square PNG with a transparent background. Unlike Pillow
// without libraqm, CoreText shapes multi-codepoint sequences such as keycaps (1️⃣), flags, ZWJ
// sequences and skin tones into the single glyph macOS shows.
import AppKit

let usage = "usage: render-emoji.swift EMOJI OUT_PNG [--size 160] [--margin 0]"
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
let known: Set = ["size", "margin"]
guard positional.count == 2, Set(opts.keys).isSubset(of: known) else { print(usage); exit(1) }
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

// Draw on a roomy scratch canvas, then crop to what was drawn.
let text = NSAttributedString(string: positional[0], attributes: [.font: NSFont(name: "Apple Color Emoji", size: CGFloat(size))!])
let big = Int((max(text.size().width, text.size().height) * 1.5).rounded(.up)) + 2 * size
let scratch = canvas(big)
drawing(into: scratch) { text.draw(at: NSPoint(x: size, y: size)) }

var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
for y in 0..<big { for x in 0..<big where scratch.colorAt(x: x, y: y)!.alphaComponent > 0 {
  minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
} }
guard maxX >= 0 else { print("nothing was drawn for \(positional[0])"); exit(1) }

// Center the drawn content on a square canvas at the same scale.
let bw = maxX - minX + 1, bh = maxY - minY + 1
let side = max(bw, bh) + 2 * margin
let out = canvas(side)
let src = NSImage(size: NSSize(width: big, height: big)); src.addRepresentation(scratch)
let dx = CGFloat(side - bw) / 2 - CGFloat(minX)
let dy = CGFloat(side - bh) / 2 - CGFloat(big - 1 - maxY)
drawing(into: out) { src.draw(in: NSRect(x: dx, y: dy, width: CGFloat(big), height: CGFloat(big))) }
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: positional[1]))
print("canvas \(side)x\(side), content \(bw)x\(bh)")
