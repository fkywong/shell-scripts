#!/usr/bin/env swift
// Draw up to two overlays, each an emoji or an image, over the bottom corners of a base image, then
// center everything on a square canvas. The right overlay goes over the bottom-right corner, and the
// left one mirrors it across the base's vertical midline.
import AppKit

let usage = """
usage: compose-icon.swift BASE_IMAGE OUT_PNG [--right 🔐|EMOJI|IMAGE|none] [--left EMOJI|IMAGE]
         [--size 136] [--shift 32] [--inset 0] [--left-nudge 0] [--drop 0] [--ring FRACTION] [--margin 8]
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
let known: Set = ["right", "left", "size", "shift", "inset", "left-nudge", "drop", "ring", "margin"]
guard positional.count == 2, Set(opts.keys).isSubset(of: known) else { print(usage); exit(1) }
func num(_ key: String, _ d: Double) -> CGFloat {
  guard let s = opts[key] else { return CGFloat(d) }
  guard let v = Double(s) else { print("--\(key): not a number: \(s)"); exit(1) }
  return CGFloat(v)
}
let size = num("size", 136), shift = num("shift", 32), inset = num("inset", 0), leftNudge = num("left-nudge", 0), drop = num("drop", 0)
let ring: Double? = opts["ring"] == nil ? nil : Double(num("ring", 0))
let margin = Int(num("margin", 8))
let base = NSImage(contentsOf: URL(fileURLWithPath: positional[0]))!

enum Overlay { case emoji(String), image(String) }
func overlay(_ s: String?) -> Overlay? {
  guard let s = s, s != "none" else { return nil }
  return FileManager.default.fileExists(atPath: s) ? .image(s) : .emoji(s)
}
let right = overlay(opts["right"] ?? "🔐"), left = overlay(opts["left"])

func canvas(_ n: Int) -> NSBitmapImageRep {
  NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}
func drawing(into rep: NSBitmapImageRep, _ body: () -> Void) {
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  body()
  NSGraphicsContext.restoreGraphicsState()
}
// Bounding box (rows run top-down) of the pixels passing a test.
func bbox(_ rep: NSBitmapImageRep, _ test: (NSColor) -> Bool) -> (Int, Int, Int, Int) {
  var x0 = Int.max, y0 = Int.max, x1 = -1, y1 = -1
  for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where test(rep.colorAt(x: x, y: y)!) {
    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
  } }
  return (x0, y0, x1, y1)
}

// Lay out on a large scratch canvas: base fitted into 224x224 (224 wide for a landscape image),
// top-left of a 256 layout, with the right overlay in its lower right.
let big = 512, o: CGFloat = 128
let aspect = base.size.height / base.size.width
let w: CGFloat = aspect <= 1 ? 224 : 224 / aspect, h = w * aspect
let baseRect = NSRect(x: o + 4, y: o + 256 - h - 24, width: w, height: h)

func emojiText(_ e: String, _ pt: CGFloat) -> NSAttributedString {
  NSAttributedString(string: e, attributes: [.font: NSFont(name: "Apple Color Emoji", size: pt)!])
}
// Center of what an emoji actually draws at a point (bottom-up coords).
func inkCenter(_ t: NSAttributedString, at p: NSPoint) -> NSPoint {
  let rep = canvas(big)
  drawing(into: rep) { t.draw(at: p) }
  let (x0, y0, x1, y1) = bbox(rep) { $0.alphaComponent > 0.02 }
  return NSPoint(x: CGFloat(x0 + x1 + 1) / 2, y: CGFloat(big) - CGFloat(y0 + y1 + 1) / 2)
}
// Where an emoji's glyph box sits at the default 136pt.
func emojiOrigin(_ e: String) -> NSPoint {
  NSPoint(x: o + 256 - emojiText(e, 136).size().width + 2 + shift, y: o - 4)
}

// The right corner's anchor: the center of the right overlay as drawn at the default 136 size.
// Other sizes keep that center, so overlays grow or shrink in place. With --right none, the
// default 🔐 still sets the anchor for the left overlay.
let anchor: NSPoint = {
  switch right ?? .emoji("🔐") {
  case .emoji(let e): return inkCenter(emojiText(e, 136), at: emojiOrigin(e))
  case .image: return NSPoint(x: o + 256 - 136 + 2 + shift + 68, y: o - 4 + 68)
  }
}()
let rightCenter = NSPoint(x: anchor.x - inset, y: anchor.y - drop)
let leftCenter = NSPoint(x: 2 * baseRect.midX - anchor.x + inset + leftNudge, y: anchor.y - drop)

// An image as a size-px square, optionally cropped to a circle around its content with a white
// ring of `ring` times the content radius. Content is whatever differs from the top-left pixel.
func drawImage(_ path: String, centeredAt c: NSPoint) {
  let rect = NSRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size)
  guard let ring = ring else {
    NSImage(contentsOf: URL(fileURLWithPath: path))!.draw(in: rect)
    return
  }
  let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: path)))!
  let bg = rep.colorAt(x: 0, y: 0)!.usingColorSpace(.deviceRGB)!
  let (x0, y0, x1, y1) = bbox(rep) { c in
    let p = c.usingColorSpace(.deviceRGB)!
    if abs(p.alphaComponent - bg.alphaComponent) > 0.5 { return true }
    return p.alphaComponent > 0.5 && max(abs(p.redComponent - bg.redComponent), abs(p.greenComponent - bg.greenComponent), abs(p.blueComponent - bg.blueComponent)) > 0.5
  }
  let cx = Double(x0 + x1 + 1) / 2, cy = Double(y0 + y1 + 1) / 2
  let r = Double(max(x1 - x0, y1 - y0) + 1) / 2 * (1 + ring)
  let img = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)); img.addRepresentation(rep)
  let src = NSRect(x: cx - r, y: Double(rep.pixelsHigh) - cy - r, width: 2 * r, height: 2 * r)
  NSGraphicsContext.saveGraphicsState()
  let circle = NSBezierPath(ovalIn: rect)
  NSColor.white.setFill(); circle.fill()
  circle.addClip()
  img.draw(in: rect, from: src, operation: .sourceOver, fraction: 1)
  NSGraphicsContext.restoreGraphicsState()
}
// An emoji at `size` points, placed so its drawn center lands on c.
func drawEmoji(_ e: String, centeredAt c: NSPoint) {
  let t = emojiText(e, size), p = emojiOrigin(e)
  let ink = inkCenter(t, at: p)
  t.draw(at: NSPoint(x: p.x + c.x - ink.x, y: p.y + c.y - ink.y))
}
func draw(_ ov: Overlay?, centeredAt c: NSPoint) {
  switch ov {
  case .emoji(let e): drawEmoji(e, centeredAt: c)
  case .image(let path): drawImage(path, centeredAt: c)
  case nil: break
  }
}

let scratch = canvas(big)
drawing(into: scratch) {
  base.draw(in: baseRect)
  draw(left, centeredAt: leftCenter)
  draw(right, centeredAt: rightCenter)
}

// Bounding box of everything drawn, centered on a square canvas at the same scale.
let (minX, minY, maxX, maxY) = bbox(scratch) { $0.alphaComponent > 0.02 }
let bw = maxX - minX + 1, bh = maxY - minY + 1
let side = max(bw, bh) + 2 * margin
let out = canvas(side)
let src = NSImage(size: NSSize(width: big, height: big)); src.addRepresentation(scratch)
let dx = CGFloat(side - bw) / 2 - CGFloat(minX)
let dy = CGFloat(side - bh) / 2 - CGFloat(big - 1 - maxY)
drawing(into: out) { src.draw(in: NSRect(x: dx, y: dy, width: CGFloat(big), height: CGFloat(big))) }
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: positional[1]))
print("canvas \(side)x\(side), content \(bw)x\(bh)")
