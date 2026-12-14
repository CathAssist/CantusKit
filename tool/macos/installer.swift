import AppKit

let size = NSSize(width: 560, height: 306)
func color(_ rgb: Int, _ alpha: CGFloat = 1.0) -> NSColor {
  NSColor(
    srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
    blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func render(_ scale: Int) throws {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
    pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
  let sheet = NSRect(origin: .zero, size: size)
  NSGradient(starting: color(0xE5F5EC), ending: color(0xFFFDF0))!.draw(in: sheet, angle: 90)
  let label = "将 CantusKit 拖入「应用程序」" as NSString
  let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: color(0x1F2922),
  ]
  label.draw(
    at: NSPoint(x: (size.width - label.size(withAttributes: attributes).width) / 2, y: 240),
    withAttributes: attributes)
  let arrow = NSBezierPath()
  arrow.lineWidth = 4
  arrow.lineCapStyle = .round
  arrow.lineJoinStyle = .round
  arrow.move(to: NSPoint(x: 248, y: 153))
  arrow.line(to: NSPoint(x: 312, y: 153))
  arrow.move(to: NSPoint(x: 299, y: 166))
  arrow.line(to: NSPoint(x: 312, y: 153))
  arrow.line(to: NSPoint(x: 299, y: 140))
  let green = 0x6EA842
  color(green).setStroke()
  arrow.stroke()
  for i in 0...4 {
    let line = NSBezierPath()
    let y = CGFloat(i) * 7.5
    line.move(to: NSPoint(x: -10, y: 26 + y))
    line.curve(
      to: NSPoint(x: 570, y: 14 + y), controlPoint1: NSPoint(x: 182, y: -52 + y),
      controlPoint2: NSPoint(x: 408, y: 85 + y))
    line.lineWidth = 1
    color(green, 0.13).setStroke()
    line.stroke()
  }
  for (x, y) in [
    (CGFloat(53), CGFloat(32)), (CGFloat(114), CGFloat(16)), (CGFloat(428), CGFloat(35)),
    (CGFloat(497), CGFloat(49)),
  ] {
    let stem = NSBezierPath()
    stem.move(to: NSPoint(x: x + 4.4, y: y + 0.5))
    stem.line(to: NSPoint(x: x + 4.4, y: y + 23))
    stem.lineWidth = 1.3
    color(green, 0.29).setStroke()
    stem.stroke()
    let note = NSBezierPath(ovalIn: NSRect(x: -5.5, y: -3.5, width: 11, height: 7))
    var rotation = AffineTransform()
    rotation.translate(x: x, y: y)
    rotation.rotate(byDegrees: 25)
    note.transform(using: rotation)
    color(green, 0.30).setFill()
    note.fill()
  }
  NSGraphicsContext.restoreGraphicsState()
  let name = scale == 1 ? "install.png" : "install@2x.png"
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
}
try render(1)
try render(2)
