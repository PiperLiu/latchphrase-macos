import AppKit

// Draw the actual compiled ICNS using AppKit representation selection, at 1x and 2x.
let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!
let width = 1120
let height = 760
let bitmap = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
for row in 0..<4 {
  let dark = row >= 2
  let scale = row % 2 + 1
  let y = CGFloat(height - (row + 1) * 190)
  (dark ? NSColor(calibratedWhite: 0.12, alpha: 1) : NSColor(calibratedWhite: 0.95, alpha: 1)).setFill()
  NSRect(x: 0, y: y, width: CGFloat(width), height: 190).fill()
  let color = dark ? NSColor.white : NSColor.black
  let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: color]
  "\(dark ? "Dark" : "Light") · \(scale)x".draw(at: NSPoint(x: 20, y: y + 160), withAttributes: attrs)
  var x: CGFloat = 145
  for points in [16, 32, 64, 128] {
    let pixels = points * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: points, height: points)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    icon.draw(in: NSRect(x: 0, y: 0, width: points, height: points))
    NSGraphicsContext.restoreGraphicsState()
    let preview = NSImage(size: NSSize(width: pixels, height: pixels))
    preview.addRepresentation(rep)
    let display = min(CGFloat(pixels), 144)
    preview.draw(in: NSRect(x: x, y: y + 25, width: display, height: display))
    "\(points) pt / \(pixels) px".draw(at: NSPoint(x: x, y: y + 7), withAttributes: attrs)
    x += 170
  }
  icon.draw(in: NSRect(x: 870, y: y + 20, width: 160, height: 160))
}
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: CommandLine.arguments[2]))
