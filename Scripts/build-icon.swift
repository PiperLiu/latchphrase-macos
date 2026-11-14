// Rebuild: swift Scripts/build-icon.swift /private/tmp/Latchphrase.iconset
// Then: iconutil -c icns /private/tmp/Latchphrase.iconset -o Config/AppIcon.icns
// Native vector drawing; no downloaded artwork, fonts, or image generation.
import AppKit
import Foundation

let output = URL(
  fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/private/tmp/Latchphrase.iconset",
  isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func stroke(_ points: [NSPoint], width: CGFloat, color: NSColor) {
  let path = NSBezierPath()
  guard let first = points.first else { return }
  path.move(to: first)
  for point in points.dropFirst() { path.line(to: point) }
  path.lineWidth = width
  path.lineCapStyle = .round
  path.lineJoinStyle = .round
  color.setStroke()
  path.stroke()
}

func render(pixels: Int, filename: String) throws {
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else {
    fatalError("Unable to create icon bitmap")
  }
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  let graphics = context.cgContext
  graphics.setAllowsAntialiasing(true)
  graphics.setShouldAntialias(true)
  graphics.scaleBy(x: CGFloat(pixels) / 1_024, y: CGFloat(pixels) / 1_024)

  let tile = NSBezierPath(
    roundedRect: NSRect(x: 94, y: 94, width: 836, height: 836), xRadius: 188, yRadius: 188)
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = NSColor(calibratedRed: 0.015, green: 0.035, blue: 0.09, alpha: 0.28)
  shadow.shadowBlurRadius = 24
  shadow.shadowOffset = NSSize(width: 0, height: -12)
  shadow.set()
  NSColor(calibratedRed: 0.08, green: 0.17, blue: 0.31, alpha: 1).setFill()
  tile.fill()
  NSGraphicsContext.restoreGraphicsState()

  NSGradient(
    starting: NSColor(calibratedRed: 0.075, green: 0.16, blue: 0.31, alpha: 1),
    ending: NSColor(calibratedRed: 0.23, green: 0.40, blue: 0.64, alpha: 1))?
    .draw(in: tile, angle: 90)
  let rim = NSBezierPath(
    roundedRect: NSRect(x: 97, y: 97, width: 830, height: 830), xRadius: 185, yRadius: 185)
  rim.lineWidth = 3
  NSColor.white.withAlphaComponent(0.13).setStroke()
  rim.stroke()

  // Brackets contain the phrase and its latch. Every stroke survives the 32 px reduction.
  let chalk = NSColor(calibratedWhite: 0.97, alpha: 1)
  stroke(
    [NSPoint(x: 359, y: 708), NSPoint(x: 293, y: 708), NSPoint(x: 293, y: 316), NSPoint(x: 359, y: 316)],
    width: 42, color: chalk)
  stroke(
    [NSPoint(x: 665, y: 708), NSPoint(x: 731, y: 708), NSPoint(x: 731, y: 316), NSPoint(x: 665, y: 316)],
    width: 42, color: chalk)
  stroke([NSPoint(x: 425, y: 650), NSPoint(x: 600, y: 650)], width: 34, color: chalk)
  stroke(
    [NSPoint(x: 425, y: 583), NSPoint(x: 553, y: 583)], width: 34, color: chalk.withAlphaComponent(0.68))

  let shackle = NSBezierPath()
  shackle.move(to: NSPoint(x: 465, y: 421))
  shackle.line(to: NSPoint(x: 465, y: 471))
  shackle.curve(
    to: NSPoint(x: 559, y: 471), controlPoint1: NSPoint(x: 465, y: 533),
    controlPoint2: NSPoint(x: 559, y: 533))
  shackle.line(to: NSPoint(x: 559, y: 421))
  shackle.lineWidth = 25
  shackle.lineCapStyle = .round
  chalk.setStroke()
  shackle.stroke()
  let latch = NSBezierPath(
    roundedRect: NSRect(x: 433, y: 329, width: 158, height: 123), xRadius: 24, yRadius: 24)
  chalk.setFill()
  latch.fill()
  NSColor(calibratedRed: 0.13, green: 0.25, blue: 0.43, alpha: 1).setFill()
  NSBezierPath(ovalIn: NSRect(x: 499, y: 390, width: 26, height: 26)).fill()
  NSBezierPath(roundedRect: NSRect(x: 505, y: 369, width: 14, height: 30), xRadius: 5, yRadius: 5).fill()

  NSGraphicsContext.restoreGraphicsState()
  guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode icon PNG")
  }
  try png.write(to: output.appendingPathComponent(filename))
}

for size in [16, 32, 128, 256, 512] {
  try render(pixels: size, filename: "icon_\(size)x\(size).png")
  try render(pixels: size * 2, filename: "icon_\(size)x\(size)@2x.png")
}
print("Rendered \(output.path)")
