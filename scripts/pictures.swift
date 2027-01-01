// Puts the raw pictures from `Notchlux --shots` onto a wallpaper: pictures <raw folder> <docs folder> [<film folder> <frames folder>]
import AppKit
let a = CommandLine.arguments, raw = a[1], docs = a[2]
func rgb(_ r: Double, _ g: Double, _ b: Double, _ o: Double = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: o) }
func load(_ p: String) -> NSBitmapImageRep { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: p)))! }
func canvas(_ w: Int, _ h: Int, round: Double = 0, _ draw: (Double, Double) -> Void) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    if round > 0 { NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: h), xRadius: round, yRadius: round).addClip() }
    draw(Double(w), Double(h)); NSGraphicsContext.restoreGraphicsState(); return r
}
extension NSBitmapImageRep { func lay(_ r: NSRect) { draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil) } }
func save(_ r: NSBitmapImageRep, _ p: String) { try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p)) }
/// Hills at dusk.
func wallpaper(_ w: Double, _ h: Double) {
    NSGradient(colors: [rgb(0.98, 0.74, 0.58), rgb(0.72, 0.56, 0.78), rgb(0.3, 0.42, 0.74), rgb(0.16, 0.26, 0.55)])!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
    for (i, c) in [rgb(0.5, 0.4, 0.66), rgb(0.33, 0.29, 0.55), rgb(0.17, 0.17, 0.38)].enumerated() {
        let p = NSBezierPath(), base = h * (0.34 - Double(i) * 0.11), k = Double(i)
        p.move(to: .zero)
        for x in stride(from: 0, through: w, by: 4) { let t = x / w * 6.28; p.line(to: NSPoint(x: x, y: base + h * 0.06 * sin(t * (0.9 + k * 0.35) + k * 2.1) + h * 0.022 * sin(t * 2.7 + k))) }
        p.line(to: NSPoint(x: w, y: 0)); p.close(); c.setFill(); p.fill()
    }
}
/// The middle of a notch picture, hanging from the top edge.
func hang(_ m: NSBitmapImageRep, _ w: Double, _ h: Double, scale k: Double = 1) { let z = NSSize(width: Double(m.pixelsWide) * k, height: Double(m.pixelsHigh) * k); m.lay( NSRect(x: (w - z.width) / 2, y: h - z.height, width: z.width, height: z.height)) }
func words(_ t: String, _ size: Double, _ weight: NSFont.Weight, _ c: NSColor, _ w: Double, _ y: Double) {
    let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .kern: -size * 0.02]), z = s.size(); s.draw(at: NSPoint(x: (w - z.width) / 2, y: y))
}
if a.count > 4 {
    let w = 1160, h = 480, back = canvas(w, h) { wallpaper($0, $1) }
    let all = try! FileManager.default.contentsOfDirectory(atPath: a[3]).filter { $0.hasPrefix("f") && $0.hasSuffix(".png") }.sorted()
    DispatchQueue.concurrentPerform(iterations: all.count) { i in autoreleasepool { save(canvas(w, h) { back.lay( NSRect(x: 0, y: 0, width: $0, height: $1)); hang(load(a[3] + "/" + all[i]), $0, $1) }, a[4] + "/" + all[i]) } }
    exit(0)
}
for (n, h) in [("todos", 940), ("assistant", 940), ("focus", 760), ("focus-pick", 760), ("clipboard", 760), ("snap", 380), ("voice", 380), ("volume", 300), ("brightness", 300)] {
    save(canvas(1640, h, round: 36) { wallpaper($0, $1); hang(load("\(raw)/\(n).png"), $0, $1) }, "\(docs)/\(n).png")
}
for (n, w, h, title) in [("banner", 2560, 1120, 128.0), ("social-preview", 1280, 640, 84.0)] {
    save(canvas(w, h, round: n == "banner" ? 48 : 0) { x, y in
        wallpaper(x, y); hang(load("\(raw)/home.png"), x, y, scale: n == "banner" ? 1.08 : 0.58)
        words("Notchlux", title, .bold, .white, x, y * 0.2); words("Your MacBook's notch, put to good use", title * 0.34, .medium, rgb(1, 1, 1, 0.88), x, y * 0.12)
    }, "\(docs)/\(n).png")
}
save(canvas(2200, 1160, round: 40) { x, y in   // four colour themes
    wallpaper(x, y)
    for (i, n) in ["home-berry", "home-lagoon"].enumerated() { NSGraphicsContext.saveGraphicsState(); let top = y - Double(i) * 580; NSBezierPath(rect: NSRect(x: 0, y: top - 580, width: x, height: 580)).addClip(); let m = load("\(raw)/\(n).png"); m.lay( NSRect(x: (x - Double(m.pixelsWide)) / 2, y: top - Double(m.pixelsHigh), width: Double(m.pixelsWide), height: Double(m.pixelsHigh))); NSGraphicsContext.restoreGraphicsState() }
}, "\(docs)/themes.png")
for (n, out) in [("settings-lock", "lock-screen"), ("settings-widgets", "settings")] { let m = load("\(raw)/\(n).png"); save(canvas(m.pixelsWide, m.pixelsHigh) { x, y in m.lay( NSRect(x: 0, y: 0, width: x, height: y)) }, "\(docs)/\(out).png") }
