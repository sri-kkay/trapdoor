import SwiftUI
import AppKit
import ApplicationServices

/// Catches the volume and brightness keys so macOS does not draw its own pop-up, and makes the change itself.
/// macOS only hands these keys over to apps allowed to override system protections for the whole Mac. This asks for the special keys only, never typing.
@MainActor final class MediaKeys: ObservableObject {
    static let shared = MediaKeys()
    @Published private(set) var allowed = Control.allowed(nil)
    private var tap: CFMachPort?, source: CFRunLoopSource?, timer: Timer?

    enum Key: Int { case louder = 0, quieter = 1, brighter = 2, dimmer = 3, mute = 7 }
    /// The key inside a system event, and whether it went down. Play, skip and everything else give nil.
    nonisolated static func decode(subtype: Int, data: Int) -> (key: Key, down: Bool)? {
        guard subtype == 8, let k = Key(rawValue: (data & 0xFFFF0000) >> 16) else { return nil }
        let state = (data & 0xFF00) >> 8
        return state == 0xA ? (k, true) : state == 0xB ? (k, false) : nil
    }
    /// One press is a sixteenth, like macOS. With Shift and Option it is a quarter of that.
    nonisolated static func step(_ v: Double, up: Bool, fine: Bool) -> Double { let n = fine ? 64.0 : 16.0; return min(1, max(0, ((v * n).rounded() + (up ? 1 : -1)) / n)) }

    func start() {
        update()
        timer = .scheduledTimer(withTimeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { MediaKeys.shared.update() } }
    }
    func ask() { _ = Control.allowed(nil, ask: true); Control.settings() }
    func update() {
        let ok = Control.allowed(nil); if ok != allowed { allowed = ok }
        let want = ok && Prefs.shared.s.replaceHUD
        if want, tap == nil { listen() } else if !want, tap != nil { stop() }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
    }
    private func listen() {
        let systemDefined: CGEventMask = 1 << 14
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: systemDefined, callback: { _, type, event, _ in
            MainActor.assumeIsolated { MediaKeys.shared.handle(type, event) } ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return }
        tap = t; source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes); CGEvent.tapEnable(tap: t, enable: true)
    }
    private func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
    }
    /// True when Trapdoor made the change, so macOS should not see the key. Anything it cannot change is left to macOS.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return false }
        guard let e = NSEvent(cgEvent: event), let (key, down) = Self.decode(subtype: Int(e.subtype.rawValue), data: e.data1) else { return false }
        let fine = e.modifierFlags.contains([.shift, .option])
        if e.modifierFlags.contains(.option), !fine { return false }   // Option with these keys opens System Settings
        switch key {
        case .louder, .quieter: return Levels.shared.canSet && (!down || Levels.shared.nudge(up: key == .louder, fine: fine))
        case .mute: return Levels.shared.canMute && (!down || Levels.shared.toggleMute())
        case .brighter, .dimmer: return Brightness.canSet && (!down || Brightness.nudge(up: key == .brighter, fine: fine))
        }
    }
}

/// Volume and brightness in the notch. Volume is a row of sound bars that lights up; brightness is a glowing strip with a turning sun.
struct LevelView: View {
    var peek: Peek, level: Double
    @EnvironmentObject var prefs: Prefs
    private var sound: Bool { peek.text == "Volume" }
    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Group {
                    if sound { Image(systemName: peek.icon == "speaker.slash.fill" ? peek.icon : "speaker.wave.3.fill", variableValue: level).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                    else { Image(systemName: "sun.max.fill").font(.system(size: 11 + 6 * level, weight: .semibold)).rotationEffect(.degrees(level * 180)) }
                }.foregroundStyle(prefs.blend).frame(width: 26, height: 22)
                Spacer()
                Text(peek.trailing).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: level))
            }.frame(height: 30)
            if sound { bars } else { strip }
        }
        .padding(.leading, 13).padding(.trailing, 16)
        .animation(.spring(response: 0.28, dampingFraction: 0.62), value: level)
        .accessibilityElement().accessibilityLabel(peek.text).accessibilityValue(peek.trailing)
    }
    private static let count = 32
    private var bars: some View {
        let lit = level * Double(Self.count)
        return ZStack {
            row { _ in AnyShapeStyle(.white.opacity(0.16)) }
            // One gradient behind all the bars, so the colour runs across the whole row.
            prefs.blend.mask { row { AnyShapeStyle(.white.opacity(min(1, max(0, lit - Double($0))))) } }.shadow(color: prefs.accent.opacity(0.7), radius: 5)
        }.frame(height: 20)
    }
    private func row(_ style: @escaping (Int) -> AnyShapeStyle) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<Self.count, id: \.self) { i in
                let x = Double(i) / Double(Self.count - 1), h = 5 + 13 * (0.25 + 0.75 * x) * (0.62 + 0.38 * abs(sin(Double(i) * 1.15)))
                Capsule().fill(style(i)).frame(width: 3.5, height: h * (Double(i) < level * Double(Self.count) ? 1 : 0.6)).frame(maxWidth: .infinity)
            }
        }
    }
    private var strip: some View {
        GeometryReader { g in
            let w = max(12, g.size.width * level)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(prefs.blend).frame(width: w).shadow(color: prefs.accent.opacity(0.25 + 0.6 * level), radius: 3 + 7 * level)
                Circle().fill(.white).frame(width: 8, height: 8).offset(x: w - 10)
            }
        }.frame(height: 12).padding(.vertical, 4)
    }
}
