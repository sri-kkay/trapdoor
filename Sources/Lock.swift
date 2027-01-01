import SwiftUI
import AppKit

/// Widgets on the macOS lock screen. Apps have no official way to draw there, so this puts one window in a system layer above it.
@MainActor final class LockScreen: ObservableObject {
    static let shared = LockScreen()
    private var panel: NSPanel?, space: Int32 = 0, hide: Task<Void, Never>?
    private(set) var locked = false
    @Published private(set) var previewing = false
    private var clicks: [Any] = []
    private static let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(lib, n).map { unsafeBitCast($0, to: t) } }

    func start() {
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in MainActor.assumeIsolated { LockScreen.shared.changed(true) } }
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in MainActor.assumeIsolated { LockScreen.shared.changed(false) } }
    }
    private func changed(_ on: Bool) { locked = on; on && Prefs.shared.s.lockOn ? show() : close(); NotchController.shared.lock(on && Prefs.shared.s.lockNotch) }
    /// Shows the widgets over the desktop, to arrange them without locking. A second call, or a click outside them, ends it early.
    func preview() {
        if previewing { close(); return }
        show(); guard panel != nil else { return }
        previewing = true
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in MainActor.assumeIsolated { LockScreen.shared.end() } }) { clicks.append(m) }
        // In Trapdoor's own windows the click finishes first, so the Stop button does not start it again.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp], handler: { e in
            MainActor.assumeIsolated { if e.window !== LockScreen.shared.panel { let p = LockScreen.shared.panel; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if LockScreen.shared.panel === p { LockScreen.shared.end() } } } }
            return e
        }) { clicks.append(m) }
        hide = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { end() } }
    }
    private func end() { if previewing, !locked { close() } }

    private func show() {
        close()
        let s = Prefs.shared.s, screen = NSScreen.main ?? NSScreen.screens[0], f = screen.frame
        guard s.lockMusic || !(s.lockBars.isEmpty && s.lockLeft.isEmpty && s.lockRight.isEmpty) else { return }
        Music.shared.sync(); Agenda.shared.load()
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .screenSaver; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]; p.appearance = NSAppearance(named: .darkAqua); p.title = "Trapdoor Lock Screen"
        let h = NSHostingView(rootView: LockView(screen: f.size).environmentObject(Prefs.shared).environmentObject(NotchModel.shared)); h.sizingOptions = []; p.contentView = h
        // Stops above the password area, so the field underneath always stays clickable.
        let top = f.height * s.lockTop, tall = LockView.floor(f.size) - top
        p.setFrame(NSRect(x: f.minX + 20, y: f.maxY - top - tall, width: f.width - 40, height: tall), display: true)
        p.orderFrontRegardless(); panel = p
        raise(p)
    }
    private func close() { hide?.cancel(); clicks.forEach(NSEvent.removeMonitor); clicks = []; if previewing { previewing = false }; panel?.orderOut(nil); panel?.close(); panel = nil }
    /// Moves a window into the layer above the lock screen.
    func raise(_ p: NSPanel) {
        typealias C = @convention(c) () -> Int32; typealias Make = @convention(c) (Int32, Int32, Int32) -> Int32; typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
        typealias Show = @convention(c) (Int32, CFArray) -> Int32; typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
        guard let c = Self.f("SLSMainConnectionID", C.self)?(), let make = Self.f("SLSSpaceCreate", Make.self), let level = Self.f("SLSSpaceSetAbsoluteLevel", Level.self),
              let show = Self.f("SLSShowSpaces", Show.self), let add = Self.f("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { return }
        if space == 0 { space = make(c, 1, 0); _ = level(c, space, 400); _ = show(c, [space] as CFArray) }   // 400 is the layer lock screen notifications use
        _ = add(c, space, [p.windowNumber] as CFArray, 7)
    }
}

/// Everything that can be a small bar on the lock screen.
enum LockItem: String, Codable, CaseIterable, Identifiable {
    case weather, battery, calendar, focus, feels, highLow, rain, wind, uv, sun, moon, airpods, meeting, steps, nextStep, worldClock, countdown, message, year, cpu, memory, disk, awake
    var id: String { rawValue }
    var title: String {
        switch self {
        case .weather: "Weather"; case .battery: "Battery"; case .calendar: "Next event"; case .focus: "Focus time left (during a session)"; case .feels: "Feels like"; case .highLow: "High and low"; case .rain: "Chance of rain"
        case .wind: "Wind"; case .uv: "UV index"; case .sun: "Sunrise and sunset"; case .moon: "Moon phase"; case .airpods: "AirPods battery (when connected)"; case .meeting: "Next call (when it is close)"; case .steps: "Number of next steps"
        case .nextStep: "Your top next step"; case .worldClock: "World clock"; case .countdown: "Countdown to a date"; case .message: "Your own message"; case .year: "Year progress"; case .cpu: "CPU"; case .memory: "Memory"; case .disk: "Storage used"; case .awake: "Caffeinate (when on)"
        }
    }
    var icon: String {
        switch self {
        case .weather: "cloud.sun.fill"; case .battery: "battery.75percent"; case .calendar: "calendar"; case .focus: "moon.fill"; case .feels: "thermometer.medium"; case .highLow: "arrow.up.arrow.down"; case .rain: "umbrella.fill"
        case .wind: "wind"; case .uv: "sun.max.trianglebadge.exclamationmark"; case .sun: "sunset.fill"; case .moon: "moonphase.waxing.crescent"; case .airpods: "airpodspro"; case .meeting: "video.fill"; case .steps: "checklist"
        case .nextStep: "arrow.right.circle.fill"; case .worldClock: "globe"; case .countdown: "hourglass"; case .message: "text.bubble.fill"; case .year: "chart.pie.fill"; case .cpu: "cpu"; case .memory: "memorychip"; case .disk: "internaldrive"; case .awake: "cup.and.saucer.fill"
        }
    }
    /// 0 new, 2 first quarter, 4 full, 6 last quarter.
    static func moonPhase(_ d: Date) -> Int { let month = 29.530588853 * 86400, a = d.timeIntervalSince1970 - 947_182_440; return Int(((a / month - (a / month).rounded(.down)) * 8).rounded()) % 8 }
    static let moons = [("moonphase.new.moon", "New moon"), ("moonphase.waxing.crescent", "Waxing crescent"), ("moonphase.first.quarter", "First quarter"), ("moonphase.waxing.gibbous", "Waxing gibbous"), ("moonphase.full.moon", "Full moon"), ("moonphase.waning.gibbous", "Waning gibbous"), ("moonphase.last.quarter", "Last quarter"), ("moonphase.waning.crescent", "Waning crescent")]
    static func days(to d: Date, from n: Date) -> Int { let c = Calendar.current; return c.dateComponents([.day], from: c.startOfDay(for: n), to: c.startOfDay(for: d)).day ?? 0 }
}

/// A big album cover in the middle with small bars above it, the song and lyric below, and room for larger cards on both sides.
struct LockView: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var music = Music.shared
    var screen: CGSize
    /// Copied text can hold passwords, so it never shows here. The cover is already in the middle.
    static let noCards: [WidgetKind] = [.clipboard, .album]

    /// The name and password area starts here.
    static func floor(_ screen: CGSize) -> CGFloat { screen.height * 0.78 }
    static func rows(_ s: Settings) -> [[LockItem]] { let n = s.lockLeft.isEmpty && s.lockRight.isEmpty ? 6 : 4; return stride(from: 0, to: s.lockBars.count, by: n).map { Array(s.lockBars[$0..<min($0 + n, s.lockBars.count)]) } }
    private static func lyricRow(_ s: Settings) -> CGFloat { s.lockLyrics ? (s.lockLyricSize * 1.4).rounded() : 0 }
    /// The largest cover that still leaves room for everything else above the password area.
    static func maxCover(_ s: Settings, _ screen: CGSize) -> CGFloat {
        let r = CGFloat(rows(s).count), bars = r == 0 ? 0 : r * 42 + 8
        let below: CGFloat = (s.lockTitle ? 52 : 8) + (s.lockProgress ? 22 : 0) + (s.lockButtons ? 40 : 0) + (s.lockLyrics ? lyricRow(s) + 6 : 0)
        return max(120, floor(screen) - screen.height * s.lockTop - bars - below)
    }
    static func cover(_ s: Settings, _ screen: CGSize) -> CGFloat { min(max(120, s.lockCover), maxCover(s, screen)) }

    var body: some View {
        let s = prefs.s, size = Self.cover(s, screen)
        HStack(spacing: 24) {
            column(s.lockLeft).frame(maxWidth: .infinity, alignment: .trailing)
            VStack(spacing: 0) {
                if !s.lockBars.isEmpty {
                    TimelineView(.periodic(from: .now, by: 15)) { c in
                        VStack(spacing: 8) { ForEach(Self.rows(s), id: \.self) { r in HStack(spacing: 10) { ForEach(r) { LockBar(kind: $0, now: c.date) } }.frame(height: 34) } }
                    }.padding(.bottom, 16)
                }
                if s.lockMusic, let t = music.track { song(s, t, size) }
            }.fixedSize()
            column(s.lockRight).frame(maxWidth: .infinity, alignment: .leading)
        }
        // Centred, so a smaller cover shrinks in place. With nothing playing the bars stay at the top.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: s.lockMusic && music.track != nil ? .center : .top)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: s.lockCover)
        .environment(\.colorScheme, .dark).foregroundStyle(.white)
        .task(id: s.lockBars) { while !Task.isCancelled, !Set(s.lockBars).isDisjoint(with: [.cpu, .memory, .disk]) { Stats.shared.read(); try? await Task.sleep(for: .seconds(3)) } }
    }

    @ViewBuilder private func song(_ s: Settings, _ t: Track, _ size: CGFloat) -> some View {
        ZStack {
            if s.coverGlow, let a = music.art { Image(nsImage: a).resizable().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: s.lockShape == .square ? 0 : size / 2)).blur(radius: 30).padding(70).drawingGroup().padding(-70).opacity(music.playing ? 0.5 : 0.2) }   // drawn once, then reused
            art(s, size).scaleEffect(music.playing ? 1 : 0.95)
        }.frame(width: size, height: size).animation(.spring(response: 0.45, dampingFraction: 0.6), value: music.playing)
        if s.lockTitle {
            VStack(spacing: 0) {
                Text(t.title).font(.system(size: 21, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 27)
                Text(t.artist).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).frame(height: 17)
            }.modifier(Readable()).frame(width: max(size + 60, 380)).padding(.top, 8)
        } else { Color.clear.frame(height: 8) }
        if s.lockProgress {
            TimelineView(.periodic(from: .now, by: 1)) { c in
                HStack(spacing: 10) { Text(Self.clock(music.position(c.date))); Scrubber(); Text(Self.clock(t.length)) }.font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
            }.modifier(Readable()).frame(width: max(size, 240), height: 16).padding(.top, 6)
        }
        if s.lockButtons { Controls(size: 23).modifier(Readable()).frame(height: 36).padding(.top, 4) }
        if s.lockLyrics {
            TimelineView(.periodic(from: .now, by: 0.5)) { c in
                let l = music.lyric(c.date), tint = s.lockLyricColour == .album ? music.tint : s.lockLyricColour == .theme ? prefs.accent : .white
                Text(l.map { $0.isEmpty ? "♪" : $0 } ?? "").font(.system(size: s.lockLyricSize, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(tint).animation(.easeInOut(duration: 0.6), value: tint)
                    .modifier(Readable()).id(l).transition(.melt(5)).animation(.easeInOut(duration: 0.3), value: l)
            }.frame(width: max(size + 180, 480), height: Self.lyricRow(s)).padding(.top, 6)
        }
    }
    @ViewBuilder private func art(_ s: Settings, _ size: CGFloat) -> some View {
        switch s.lockShape {
        case .square: Cover(size: size, radius: s.lockCorner).shadow(color: .black.opacity(0.35), radius: 16, y: 8)
        case .circle: Cover(size: size, radius: size / 2).shadow(color: .black.opacity(0.35), radius: 16, y: 8)
        case .record:
            ZStack {
                Circle().fill(.black).padding(1).shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                if let a = music.art { Spin(image: a, turning: music.playing).frame(width: size, height: size).id(music.track?.id).transition(.opacity) } else { Cover(size: size, radius: size / 2) }
                Circle().fill(.black.opacity(0.75)).frame(width: size * 0.17); Circle().fill(.white.opacity(0.85)).frame(width: size * 0.035)
                Circle().strokeBorder(.black.opacity(0.5), lineWidth: 5)
            }
        }
    }
    private func column(_ list: [WidgetKind]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 14) {
            ForEach(list.filter { !Self.noCards.contains($0) }.prefix(2)) { k in
                WidgetView(kind: k, tall: true).frame(width: k.width(prefs.s), height: 196).padding(18)
                    .background { ZStack { Color.clear.glassEffect(.clear, in: shape); shape.fill(.black.opacity(prefs.s.lockDark)) } }.allowsHitTesting(k == .player)
            }
        }
    }
    static func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
}

/// The record. Core Animation turns it, so a spinning cover costs almost nothing. Pausing stops it where it is.
private struct Spin: NSViewRepresentable {
    var image: NSImage, turning: Bool
    final class V: NSView {
        let disc = CALayer()
        private var on = false
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.addSublayer(disc); disc.contentsGravity = .resizeAspectFill; disc.masksToBounds = true }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            disc.bounds = CGRect(origin: .zero, size: bounds.size); disc.position = CGPoint(x: bounds.midX, y: bounds.midY); disc.cornerRadius = bounds.width / 2
            CATransaction.commit()
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { let t = on; disc.removeAnimation(forKey: "spin"); on = false; turn(t) } }
        func turn(_ go: Bool) {
            if disc.animation(forKey: "spin") == nil {
                let a = CABasicAnimation(keyPath: "transform.rotation.z"); a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = 9; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                disc.speed = 1; disc.timeOffset = 0; disc.beginTime = 0; disc.add(a, forKey: "spin"); on = true
            }
            guard go != on else { return }
            on = go
            if go { let was = disc.timeOffset; disc.speed = 1; disc.timeOffset = 0; disc.beginTime = 0; disc.beginTime = disc.convertTime(CACurrentMediaTime(), from: nil) - was }
            else { let t = disc.convertTime(CACurrentMediaTime(), from: nil); disc.speed = 0; disc.timeOffset = t }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.disc.contents = image.layerContents(forContentsScale: 2); return v }
    func updateNSView(_ v: V, context: Context) { v.turn(turning) }
}

/// A soft shadow that keeps text readable on a bright wallpaper. Each piece has its own, so one changing does not redraw the rest.
private struct Readable: ViewModifier {
    var on = true
    func body(content: Content) -> some View { content.shadow(color: .black.opacity(on ? 0.4 : 0), radius: 4) }
}

/// One small bar above the cover. These only show things; nothing in them can be clicked.
struct LockBar: View {
    var kind: LockItem, now: Date
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var battery = Battery.shared
    @ObservedObject var pods = Pods.shared
    @ObservedObject var weather = Weather.shared
    @ObservedObject var agenda = Agenda.shared
    @ObservedObject var focus = Focus.shared
    @ObservedObject var projects = Projects.shared
    @ObservedObject var stats = Stats.shared
    @ObservedObject var caffeine = Caffeine.shared
    var body: some View {
        let w = weather, known = w.temp != nil, s = prefs.s
        switch kind {
        case .weather: if let t = w.temp { bar { Image(systemName: Weather.icon(w.code, w.day)).symbolRenderingMode(.multicolor); Text("\(t)°"); dim(Weather.words(w.code)) } }
        case .feels: if known { line("Feels like", "\(w.feels)°") }
        case .highLow: if known { bar { Image(systemName: "arrow.up").foregroundStyle(prefs.blend); Text("\(w.high)°"); Image(systemName: "arrow.down").foregroundStyle(.white.opacity(0.6)); Text("\(w.low)°") } }
        case .rain: if known { line("Rain", "\(w.rain)%") }
        case .wind: if known { line("Wind", "\(w.wind) " + (s.fahrenheit ? "mph" : "km/h")) }
        case .uv: if known { line("UV", "\(w.uv)") }
        case .sun: if let d = w.sun.first(where: { $0 > now }) { let rise = (w.sun.firstIndex(of: d) ?? 0) % 2 == 0; bar { Image(systemName: rise ? "sunrise.fill" : "sunset.fill").symbolRenderingMode(.multicolor); Text(d, format: .dateTime.hour().minute()) } }
        case .moon: let m = LockItem.moons[LockItem.moonPhase(now)]; bar { Image(systemName: m.0).foregroundStyle(.white.opacity(0.9)); Text(m.1) }
        case .battery: bar { BatteryPill(height: 14); if let t = battery.time { Text(t) } }
        case .airpods: if let p = pods.now, let l = p.lowest { bar { Image(systemName: p.icon); Text("\(l)%"); if let b = p.box { dim("Case \(b)%") } } }
        case .calendar: bar {
            icon
            if let e = agenda.events.first { Text(cut(e.title ?? "Event")); dim(when(e.startDate, e.isAllDay)) }
            else { Text(agenda.status == .fullAccess ? "No events" : now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) }
        }
        case .meeting: if let m = agenda.soon { bar { icon; Text(cut(m.title)); dim(agenda.soonIn) } }
        case .focus: if focus.active { bar { icon; Text(focus.clock) } }
        case .steps: line(nil, "\(projects.next.count) to do")
        case .nextStep: if let t = projects.next.first { line(nil, cut(t.text, 34)) }
        case .worldClock: if let z = TimeZone(identifier: s.lockZone) { bar { icon; dim(z.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""); Text(now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: z))) } }
        case .countdown: let d = LockItem.days(to: s.countDate, from: now); if d >= 0 { bar { icon; Text(d == 0 ? "Today" : d == 1 ? "1 day" : "\(d) days"); dim(d == 0 ? cut(s.countTitle) : "to \(cut(s.countTitle))") } }
        case .message: if !s.lockMessage.isEmpty { line(nil, cut(s.lockMessage, 44)) }
        case .year: let c = Calendar.current, n = c.range(of: .day, in: .year, for: now)?.count ?? 365, d = c.ordinality(of: .day, in: .year, for: now) ?? 1; line(String(c.component(.year, from: now)), "\(d * 100 / n)%")
        case .cpu: line("CPU", percent(stats.cpu)); case .memory: line("Memory", percent(stats.memory)); case .disk: line("Storage", percent(stats.disk))
        case .awake: if caffeine.on { line(nil, "Staying awake") }
        }
    }
    private var icon: some View { Image(systemName: kind.icon).foregroundStyle(prefs.s.lockBarStyle == .tinted ? AnyShapeStyle(.white) : AnyShapeStyle(prefs.blend)) }
    private func dim(_ t: String) -> some View { Text(t).foregroundStyle(.white.opacity(0.7)) }
    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func cut(_ t: String, _ n: Int = 24) -> String { t.count > n ? t.prefix(n - 1).trimmingCharacters(in: .whitespaces) + "…" : t }
    private func line(_ label: String?, _ value: String) -> some View { bar { icon; if let label { dim(label) }; Text(value) } }
    private func when(_ d: Date, _ allDay: Bool) -> String {
        let tomorrow = Calendar.current.isDateInTomorrow(d)
        return allDay ? (tomorrow ? "Tomorrow" : "Today") : (tomorrow ? "Tomorrow " : "") + d.formatted(date: .omitted, time: .shortened)
    }
    private func bar<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        let s = prefs.s
        return HStack(spacing: 7) { c() }.font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize().padding(.horizontal, s.lockBarStyle == .plain ? 6 : 14).frame(height: 34)
            .background {
                switch s.lockBarStyle {
                case .dark: ZStack { Color.clear.glassEffect(.clear, in: Capsule()); Capsule().fill(.black.opacity(s.lockDark)) }
                case .clear: Color.clear.glassEffect(.clear, in: Capsule())
                case .tinted: ZStack { Capsule().fill(.black.opacity(0.45)); Capsule().fill(prefs.blend.opacity(0.45)) }
                case .plain: Color.clear
                }
            }.modifier(Readable(on: s.lockBarStyle == .plain || s.lockBarStyle == .clear)).allowsHitTesting(false)
    }
}

/// The lock screen drawn small, so every change shows at once.
struct LockMini: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        let z = (NSScreen.main ?? NSScreen.screens[0]).frame.size, top = z.height * p.s.lockTop, tall = LockView.floor(z) - top
        GeometryReader { g in
            let k = g.size.width / z.width
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.13, green: 0.2, blue: 0.36), Color(red: 0.36, green: 0.3, blue: 0.5), Color(red: 0.16, green: 0.2, blue: 0.3)], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 0) { Text(Date(), format: .dateTime.weekday(.wide).month(.wide).day()).font(.system(size: 24, weight: .semibold)); Text(Date(), format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()).font(.system(size: 104, weight: .semibold)) }.foregroundStyle(.white.opacity(0.75)).padding(.top, 56)
                LockView(screen: z).frame(width: z.width - 40, height: tall).padding(.top, top)
                VStack(spacing: 8) { Circle().fill(.white.opacity(0.3)).frame(width: 56, height: 56); Capsule().fill(.white.opacity(0.22)).frame(width: 190, height: 30) }.padding(.top, z.height * 0.835)
            }.frame(width: z.width, height: z.height).scaleEffect(k, anchor: .topLeading).frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }.aspectRatio(z.width / z.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).allowsHitTesting(false).accessibilityLabel("Lock screen preview")
    }
}

struct LockPane: View {
    @EnvironmentObject var p: Prefs
    @ObservedObject var lock = LockScreen.shared
    private let screen = (NSScreen.main ?? NSScreen.screens[0]).frame.size
    var body: some View {
        let most = LockView.maxCover(p.s, screen)
        Card(title: "Lock screen", note: "Changes show here at once. Anyone near your Mac can see what you add.") {
            LockMini().padding(.vertical, 8)
            Switch(title: "Show on the lock screen", on: $p.s.lockOn)
            Row(title: "Full size preview", note: "Shows it over your desktop for 8 seconds. Click Stop, or anywhere outside it, to end it sooner.") { Button(lock.previewing ? "Stop" : "Show") { LockScreen.shared.preview() } }
            Slide(title: "Distance from the top", v: $p.s.lockTop, range: 0.1...0.45) { "\(Int($0 * 100))%" }
        }
        Card(title: "Notch", note: "Keeps the notch working while your Mac is locked: music, volume, brightness and battery, and it opens as usual. Your other pages stay closed until you unlock.") {
            Switch(title: "Use the notch on the lock screen", on: $p.s.lockNotch)
            if p.s.lockNotch { Switch(title: "Show private widgets too", note: "To-dos, calendar and notes, if they are on your Home page. Anyone near your Mac can read them. Copied text never shows.", on: $p.s.lockNotchAll) }
        }
        Card(title: "Music") {
            Switch(title: "Big album cover", on: $p.s.lockMusic)
            if p.s.lockMusic {
                Slide(title: "Cover size", v: Binding(get: { min(p.s.lockCover, most) }, set: { p.s.lockCover = $0 }), range: 120...max(130, most), step: 2) { "\(Int($0)) pt" }
                Pick(title: "Cover shape", v: $p.s.lockShape, all: CoverShape.allCases.map { ($0, $0.rawValue) })
                if p.s.lockShape == .square { Slide(title: "Cover corners", v: $p.s.lockCorner, range: 0...70, step: 1) { "\(Int($0)) pt" } }
                Switch(title: "Song title and artist", on: $p.s.lockTitle); Switch(title: "Progress bar", on: $p.s.lockProgress); Switch(title: "Back, pause and skip", on: $p.s.lockButtons)
                Switch(title: "Lyrics", on: $p.s.lockLyrics)
                if p.s.lockLyrics { Slide(title: "Lyric size", v: $p.s.lockLyricSize, range: 10...26, step: 1) { "\(Int($0)) pt" }; Pick(title: "Lyric colour", v: $p.s.lockLyricColour, all: LyricColour.allCases.map { ($0, $0.rawValue) }) }
            }
        }
        Card(title: "Small bars", note: "They sit above the cover. Switch on as many as you like, then drag them into order.") {
            Pick(title: "Style", v: $p.s.lockBarStyle, all: BarStyle.allCases.map { ($0, $0.rawValue) })
            Slide(title: "Darkness", v: $p.s.lockDark, range: 0...0.9)
            Order(on: $p.s.lockBars, name: { $0.title }, icon: { $0.icon })
        }
        if !Set(p.s.lockBars).isDisjoint(with: [.message, .worldClock, .countdown]) {
            Card(title: "Bar details") {
                if p.s.lockBars.contains(.message) { Row(title: "Your message") { TextField("Message", text: $p.s.lockMessage).textFieldStyle(.roundedBorder).frame(width: 260) } }
                if p.s.lockBars.contains(.worldClock) { Pick(title: "World clock place", v: $p.s.lockZone, all: TimeZone.knownTimeZoneIdentifiers.map { ($0, $0.replacingOccurrences(of: "_", with: " ")) }) }
                if p.s.lockBars.contains(.countdown) { Row(title: "Counting down to") { HStack { TextField("Name", text: $p.s.countTitle).textFieldStyle(.roundedBorder).frame(width: 150); DatePicker("Date", selection: $p.s.countDate, displayedComponents: .date).labelsHidden() } } }
            }
        }
        Card(title: "Cards left of the cover", note: "Larger widgets. The first two show.") { Order(on: $p.s.lockLeft, hidden: LockView.noCards + p.s.lockRight, name: { $0.title }, icon: { $0.icon }) }
        Card(title: "Cards right of the cover", note: "Larger widgets. The first two show.") { Order(on: $p.s.lockRight, hidden: LockView.noCards + p.s.lockLeft, name: { $0.title }, icon: { $0.icon }) }
    }
}
