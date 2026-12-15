import AppKit

for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(n) / 100
    let shape = NSBezierPath(
      roundedRect: CGRect(x: 5 * s, y: 5 * s, width: 90 * s, height: 90 * s), xRadius: 21 * s,
      yRadius: 21 * s)
    NSGradient(
      starting: NSColor(srgbRed: 1, green: 0.53, blue: 0.29, alpha: 1),
      ending: NSColor(srgbRed: 0.92, green: 0.27, blue: 0.09, alpha: 1))!.draw(
        in: shape, angle: -90)
    NSColor.white.setFill()
    for (i, h) in [18, 36, 57, 31, 43, 21].enumerated() {
      NSBezierPath(
        roundedRect: CGRect(
          x: CGFloat(19 + i * 11) * s, y: (50 - CGFloat(h) / 2) * s, width: 7 * s,
          height: CGFloat(h) * s), xRadius: 3.5 * s, yRadius: 3.5 * s
      ).fill()
    }
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(
        fileURLWithPath: ".build/AppIcon.iconset/icon_\(size)x\(size)\(scale==2 ? "@2x":"").png"))
  }
}
