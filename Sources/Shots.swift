#if TESTING
import SwiftUI
import ScreenCaptureKit

/// Takes the README pictures with made-up content: Trapdoor --shots <folder>. Only in test builds (./build.sh --fast).
/// It starts none of the parts that watch your Mac, so nothing of yours can end up in a picture.
@MainActor enum Shots {
    private(set) static var on = false   // keeps your real song and chats out of the pictures
    static func run(_ dir: String) {
        on = true
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        Task { await all(dir); exit(0) }
    }
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func window(_ title: String) -> Int { NSApp.windows.first { $0.title == title }?.windowNumber ?? 0 }
    private static func snap(_ name: String, _ dir: String, _ title: String = "Trapdoor Notch") {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l\(window(title))", "\(dir)/\(name).png"]; try? p.run(); p.waitUntilExit(); print(name)
    }
    private static func all(_ dir: String) async {
        let m = NotchModel.shared, p = Prefs.shared
        p.s = Settings(); p.s.haptics = false; p.s.autoShot = false; p.s.city = "Lisbon"; p.s.theme = .glacier; p.s.fahrenheit = true
        Battery.shared.pose(); Projects.shared.demo(); Clipboard.shared.pose(); Focus.shared.pose(false); Music.shared.pose(cover())
        NotchController.shared.start(); Weather.shared.pose(); await wait(1.5)
        if CommandLine.arguments.contains("--lock") {   // the lock screen notch, tried over the desktop
            p.s.lockNotch = true; p.s.widgets = [.projects, .album, .weather, .clipboard]; let n = NotchController.shared
            n.lock(true); await wait(1); snap("lock-closed", dir); m.pinned = true; m.open(.clipboard); await wait(1.5); snap("lock-open", dir); m.go(.projects); print("stays on home:", m.page == .home)
            p.s.lockNotchAll = true; await wait(1); snap("lock-open-all", dir); n.lock(false); await wait(1); print("closed after unlocking:", !m.isOpen); m.pinned = true; m.open(.projects); await wait(1.5); snap("unlocked", dir); return
        }
        if CommandLine.arguments.contains("--snap") { Snap.shared.pose(.left); m.take(.snap); await wait(1); snap("snap", dir); return }
        m.pinned = true
        snap("closed", dir)
        if CommandLine.arguments.contains("--film") { await film(dir); return }
        m.open(.home); await wait(1.6); snap("home", dir)
        for t in [Theme.berry, .lagoon, .album] { p.s.theme = t; await wait(0.6); snap("home-\(t)", dir) }
        p.s.theme = .glacier
        p.s.homeSize = .compact; await wait(1); snap("home-compact", dir); p.s.homeSize = .tall
        m.go(.projects); await wait(1.2); snap("todos", dir)
        m.go(.focus); await wait(1.2); snap("focus-pick", dir)
        Focus.shared.pose(true); await wait(1); snap("focus", dir); Focus.shared.pose(false)
        m.go(.clipboard); await wait(1.2); snap("clipboard", dir)
        Assistant.shared.pose(); m.go(.assistant); await wait(1.4); snap("assistant", dir)
        m.pinned = false; m.close(); await wait(1)
        m.show(Peek(icon: "speaker.wave.2.fill", tint: .white, text: "Volume", trailing: "62%", level: 0.62), seconds: 3); await wait(0.9); snap("volume", dir); await wait(3)
        m.show(Peek(icon: "sun.max.fill", tint: .white, text: "Brightness", trailing: "70%", level: 0.7), seconds: 3); await wait(0.9); snap("brightness", dir); await wait(3)
        Snap.shared.pose(.left); m.take(.snap); await wait(1); snap("snap", dir); m.release(.snap); await wait(0.8)
        Voice.shared.pose(true); m.take(.voice); await wait(1); snap("voice", dir); m.release(.voice); Voice.shared.pose(false)
        for x in [Pane.general, .appearance, .widgets, .lock] { SettingsWindow.show(x); await wait(1.4); snap("settings-\(x)", dir, "Trapdoor Settings") }
    }

    /// A made-up record sleeve: a low sun over water.
    private static func cover() -> NSImage {
        let n = 600.0, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        func c(_ r: Double, _ g: Double, _ b: Double) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        NSGradient(colors: [c(1, 0.66, 0.4), c(0.95, 0.36, 0.42), c(0.35, 0.16, 0.42)])!.draw(in: NSRect(x: 0, y: n * 0.38, width: n, height: n * 0.62), angle: 90)
        c(1, 0.9, 0.68).setFill(); NSBezierPath(ovalIn: NSRect(x: n * 0.3, y: n * 0.28, width: n * 0.4, height: n * 0.4)).fill()
        NSGradient(colors: [c(0.1, 0.07, 0.2), c(0.5, 0.2, 0.4)])!.draw(in: NSRect(x: 0, y: 0, width: n, height: n * 0.38), angle: 90)
        for i in 0..<9 { let w = n * (0.4 - Double(i) * 0.036), y = n * (0.35 - Double(i) * 0.037); c(1, 0.72, 0.5).withAlphaComponent(0.85 - Double(i) * 0.08).setFill(); NSBezierPath(roundedRect: NSRect(x: (n - w) / 2 + sin(Double(i) * 2) * 14, y: y, width: w, height: 7), xRadius: 3.5, yRadius: 3.5).fill() }
        NSGraphicsContext.restoreGraphicsState()
        let i = NSImage(size: NSSize(width: 600, height: 600)); i.addRepresentation(r); return i
    }

    /// The same content moving, saved as numbered pictures.
    final class Film: NSObject, SCStreamOutput {
        let dir: String, ci = CIContext(); var n = 0, times: [Double] = []
        init(_ d: String) { dir = d }
        func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
            guard let px = b.imageBuffer else { return }
            let i = CIImage(cvPixelBuffer: px); n += 1; times.append(b.presentationTimeStamp.seconds)
            try? ci.writePNGRepresentation(of: i, to: URL(fileURLWithPath: String(format: "%@/f%04d.png", dir, n)), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
    }
    private static func film(_ dir: String) async {
        let m = NotchModel.shared, id = window("Trapdoor Notch")
        guard let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), let w = c.windows.first(where: { Int($0.windowID) == id }) else { print("no window"); return }
        let g = SCStreamConfiguration(), out = Film(dir)
        g.width = Int(w.frame.width); g.height = Int(w.frame.height); g.pixelFormat = kCVPixelFormatType_32BGRA; g.backgroundColor = .clear; g.shouldBeOpaque = false; g.showsCursor = false; g.minimumFrameInterval = CMTime(value: 1, timescale: 30); g.queueDepth = 8
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: g, delegate: nil)
        do { try s.addStreamOutput(out, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film")); try await s.startCapture() } catch { print("film failed", error); return }
        await wait(1.2); m.open(.home); await wait(2.6); m.go(.projects); await wait(1.8); m.go(.focus); await wait(0.9); Focus.shared.pose(true); await wait(1.5); m.go(.clipboard); await wait(1.6)
        Focus.shared.pose(false); m.pinned = false; m.close(); await wait(1)
        m.show(Peek(icon: "speaker.wave.2.fill", tint: .white, text: "Volume", trailing: "40%", level: 0.4), seconds: 4)
        for v in [0.46, 0.52, 0.58, 0.65, 0.71] { await wait(0.22); m.show(Peek(icon: "speaker.wave.2.fill", tint: .white, text: "Volume", trailing: "\(Int(v * 100))%", level: v), seconds: 1.2) }
        await wait(2.4); try? await s.stopCapture()
        try? out.times.map { String($0 - out.times[0]) }.joined(separator: "\n").write(toFile: dir + "/times.txt", atomically: true, encoding: .utf8); print("frames", out.n)
    }
}
#endif
