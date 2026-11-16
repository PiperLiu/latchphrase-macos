import AppKit

// Production raster packaging only; artwork lives in Config/IconSources.
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let catalog = output.appendingPathComponent("Assets.xcassets")
let icons = catalog.appendingPathComponent("AppIcon.appiconset")
try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
var entries: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
  let tier = points == 16 ? "small" : (points == 32 ? "medium" : "large")
  guard let image = NSImage(contentsOfFile: "Config/IconSources/\(tier).png") else {
    fatalError("Missing icon master: \(tier)")
  }
  for scale in [1, 2] {
    let pixels = points * scale
    let side = CGFloat(pixels)
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.imageInterpolation = .high
    let bounds = NSRect(x: 0, y: 0, width: side, height: side)
    let tile = bounds.insetBy(dx: side / 16, dy: side / 16)
    // AppIcon asset catalogs require authored alpha. Mask once, with a consistent optical footprint.
    NSBezierPath(roundedRect: tile, xRadius: side * 0.19, yRadius: side * 0.19).addClip()
    image.draw(in: tier == "large" ? bounds : tile, from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let filename = "icon_\(points)x\(points)@\(scale)x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: icons.appendingPathComponent(filename))
    entries.append([
      "idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": filename,
    ])
  }
}
let info: [String: Any] = ["version": 1, "author": "Latchphrase"]
try JSONSerialization.data(
  withJSONObject: ["images": entries, "info": info], options: [.prettyPrinted, .sortedKeys]
)
.write(to: icons.appendingPathComponent("Contents.json"))
try JSONSerialization.data(withJSONObject: ["info": info], options: [.prettyPrinted, .sortedKeys])
  .write(to: catalog.appendingPathComponent("Contents.json"))
