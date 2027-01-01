import SwiftUI

/// The resting notch: cover on the left, moving bars on the right, a short message underneath when something happens.
struct ClosedNotch: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var music = Music.shared
    @ObservedObject var focus = Focus.shared
    @ObservedObject var agenda = Agenda.shared
    var body: some View {
        let k = model.closedKind, s = prefs.s
        Group { if let p = model.peek, let v = p.level { LevelView(peek: p, level: v).transition(.melt(8)) } else {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Group {
                    if let p = model.peek, !(k.music && p.icon == "music.note") { Image(systemName: p.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.tint) }
                    else if k.music { Cover(size: 20, radius: 5) }
                    else if k.meeting { Image(systemName: "video.fill").font(.system(size: 12)).foregroundStyle(.green) }
                    else if k.focus { Image(systemName: "moon.fill").font(.system(size: 13)).foregroundStyle(prefs.blend) }
                }.padding(.leading, 9)
                Spacer(minLength: 0)
                Group {
                    if let p = model.peek, !p.trailing.isEmpty { Text(p.trailing).font(.system(size: 11, weight: .semibold)).monospacedDigit() }
                    else if k.meeting { Text(agenda.soonIn).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(.green).contentTransition(.numericText(countsDown: true)) }
                    else if k.focus { Text(focus.clock).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(prefs.accent).contentTransition(.numericText(countsDown: true)) }
                    else if k.music { Bars(playing: music.playing, color: s.barsFromCover ? music.tint : .white, count: s.bars, width: s.barWidth).frame(width: CGFloat(s.bars) * (s.barWidth + 3) - 3, height: 16) }
                }.padding(.trailing, 7)
            }.frame(height: s.restHeight)
            if let p = model.peek {
                Text(p.text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).padding(.horizontal, 16).padding(.top, -1).transition(.melt(8))
            }
            Spacer(minLength: 0)
        }.transition(.melt(8))
        } }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityLabel("Notch").accessibilityAddTraits(.isButton)
    }
}

struct Cover: View {
    @ObservedObject var music = Music.shared
    var size: CGFloat, radius: CGFloat
    var body: some View {
        ZStack {
            if let a = music.art { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill).id(music.track?.id).transition(.opacity) }
            else { Color.white.opacity(0.1); Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.5)) }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: music.art)
    }
}

/// Moving bars drawn by Core Animation, so they cost almost nothing while music plays.
struct Bars: NSViewRepresentable {
    var playing: Bool, color: Color, count: Int, width: Double
    final class V: NSView {
        var bars: [CALayer] = [], key = ""
        override func layout() { super.layout(); key = ""; needsDisplay = true }
        func set(_ playing: Bool, _ color: NSColor, _ count: Int, _ width: CGFloat) {
            wantsLayer = true
            let k = "\(playing)\(count)\(width)\(bounds.size)"
            if bars.count != count { bars.forEach { $0.removeFromSuperlayer() }; bars = (0..<count).map { _ in let l = CALayer(); layer?.addSublayer(l); return l } }
            CATransaction.begin(); CATransaction.setAnimationDuration(0.4)
            for (i, b) in bars.enumerated() {
                b.backgroundColor = color.cgColor
                guard k != key else { continue }
                b.cornerRadius = width / 2
                b.position = CGPoint(x: width / 2 + CGFloat(i) * (width + 3), y: bounds.midY)
                b.bounds = CGRect(x: 0, y: 0, width: width, height: width)
                b.removeAnimation(forKey: "h")
                if playing {
                    let a = CAKeyframeAnimation(keyPath: "bounds.size.height"), h = max(width, bounds.height)
                    let steps: [CGFloat] = [0.35, 0.9, 0.5, 1, 0.3, 0.75, 0.45]
                    a.values = (0..<8).map { max(width, h * steps[($0 * 3 + i * 2) % 7]) }; a.values![7] = a.values![0]
                    a.duration = 1.9 + Double(i) * 0.23; a.repeatCount = .infinity; a.calculationMode = .cubic; a.isRemovedOnCompletion = false
                    b.add(a, forKey: "h")
                }
            }
            CATransaction.commit(); key = k
        }
    }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) { v.layoutSubtreeIfNeeded(); let c = NSColor(color); DispatchQueue.main.async { v.set(playing, c, count, width) } }
}
