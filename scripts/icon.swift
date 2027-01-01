import AppKit
let dir = CommandLine.arguments[1]
func draw(_ n: Int, _ name: String) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let s = CGFloat(n), b = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), tile = NSBezierPath(roundedRect: b, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(colors: [NSColor(srgbRed: 0.45, green: 0.93, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.3, green: 0.52, blue: 1, alpha: 1)])!.draw(in: tile, angle: -90)
    tile.addClip(); NSColor.black.setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.24, y: s * 0.56, width: s * 0.52, height: s * 0.5), xRadius: s * 0.12, yRadius: s * 0.12).fill()
    NSColor.white.setFill()
    for (i, h) in [0.07, 0.15, 0.1].enumerated() { NSBezierPath(roundedRect: NSRect(x: s * (0.43 + 0.055 * Double(i)), y: s * (0.71 - h / 2), width: s * 0.034, height: s * h), xRadius: s * 0.017, yRadius: s * 0.017).fill() }
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
}
for n in [16, 32, 128, 256, 512] { draw(n, "icon_\(n)x\(n)"); draw(n * 2, "icon_\(n)x\(n)@2x") }
