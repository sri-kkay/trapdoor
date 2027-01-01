import SwiftUI
import AppKit

enum Page: String, CaseIterable { case home, projects, focus, shelf, clipboard, notes, assistant }

struct Peek: Equatable { var icon: String, tint: Color, text: String, trailing = "", level: Double? = nil }

/// Takes over the notch for a moment, whatever else it shows.
enum Special { case snap, voice }

/// What the notch is doing right now.
@MainActor final class NotchModel: ObservableObject {
    static let shared = NotchModel()
    @Published private(set) var isOpen = false
    @Published private(set) var page = Page.home
    @Published private(set) var forward = true
    @Published private(set) var peek: Peek?
    @Published private(set) var special: Special?
    @Published var pinned = false
    @Published var locked = false   // the notch is on the lock screen, where anyone can reach it
    /// Nothing private shows on the lock screen unless you allow it. Copied text never does, because it can hold passwords.
    nonisolated static func widgets(_ s: Settings, locked: Bool) -> [WidgetKind] {
        guard locked else { return s.widgets }
        let hidden: Set<WidgetKind> = s.lockNotchAll ? [.clipboard] : [.clipboard, .projects, .calendar, .notes], left = s.widgets.filter { !hidden.contains($0) }
        return left.isEmpty ? [.player] : left
    }
    var widgets: [WidgetKind] { Self.widgets(Prefs.shared.s, locked: locked) }
    var meetings: Bool { !locked || Prefs.shared.s.lockNotchAll }
    @Published var dragging = false
    @Published var hole = CGSize(width: 179, height: 32)   // the camera housing
    @Published var maxWidth: CGFloat = 1400
    private var peekTask: Task<Void, Never>?

    var closedKind: (music: Bool, focus: Bool, meeting: Bool) {
        let s = Prefs.shared.s, m = Music.shared
        return (s.liveMusic && m.track != nil && (m.playing || s.keepPaused), s.liveFocus && Focus.shared.active, meetings && Agenda.shared.soon != nil)
    }
    var size: CGSize {
        let s = Prefs.shared.s
        if special == .snap { return CGSize(width: min(maxWidth, max(340, Snap.width(s.snapSpots.count))), height: Snap.size) }
        if special == .voice { return CGSize(width: 480, height: 126) }
        guard isOpen else {
            let k = closedKind, busy = k.music || k.focus || k.meeting || peek != nil
            let w = hole.width + (busy ? s.restExtra + (k.focus || k.meeting ? 34 : 0) : 0)
            if peek?.level != nil { return CGSize(width: max(w, 290), height: s.restHeight + 34) }
            return peek == nil ? CGSize(width: w, height: busy ? s.restHeight : hole.height) : CGSize(width: max(w, 254), height: s.restHeight + 22)
        }
        let want: CGSize = switch page {
        case .home:
            CGSize(width: max(600, widgets.reduce(0) { $0 + $1.width(s) } + CGFloat(max(0, widgets.count - 1)) * 26 + 56), height: (s.homeSize == .tall ? max(248, s.coverSize + 120) : 152) + (Agenda.shared.soon == nil || !meetings ? 0 : 44))
        case .projects: CGSize(width: 680, height: 410)
        case .focus: CGSize(width: 560, height: 262)
        case .shelf: CGSize(width: 690, height: 190)
        case .clipboard: CGSize(width: 690, height: 330)
        case .notes: CGSize(width: 560, height: 250)
        case .assistant: CGSize(width: 640, height: Assistant.shared.turns.isEmpty ? 196 : 430)
        }
        return CGSize(width: min(want.width, maxWidth), height: want.height)
    }

    func take(_ x: Special) { guard special == nil else { return }; peekTask?.cancel(); withAnimation(Prefs.shared.open) { peek = nil; special = x } }
    func release(_ x: Special) { guard special == x else { return }; withAnimation(Prefs.shared.close) { special = nil } }
    func open(_ p: Page? = nil) {
        guard special == nil else { return }
        let target = locked ? .home : p ?? (Prefs.shared.s.rememberPage ? page : .home)
        if isOpen { if target != page { go(target) }; return }
        peekTask?.cancel(); tap(.levelChange)
        page = target
        withAnimation(Prefs.shared.open) { peek = nil; isOpen = true }
        entered(target); Music.shared.sync(); Projects.shared.refreshIfOld(); Pods.shared.refreshIfOld()
    }
    func close() {
        guard isOpen else { return }
        withAnimation(Prefs.shared.close) { isOpen = false }
        NotchController.shared.resignKey()
    }
    func go(_ p: Page) {
        guard !locked, p != page || !isOpen else { return }
        let all = Page.allCases
        forward = all.firstIndex(of: p)! > all.firstIndex(of: page)!
        tap(); NotchController.shared.hold()
        withAnimation(Prefs.shared.page) { page = p }
        entered(p)
    }
    private func entered(_ p: Page) {
        if p == .assistant { Assistant.shared.entered() }
        if p == .assistant || p == .notes || p == .clipboard || p == .projects { NotchController.shared.becomeKey() }
    }
    /// A short message under the resting notch.
    func show(_ p: Peek, seconds: Double? = nil) {
        guard !isOpen, special == nil, meetings || p.icon != "video.fill" else { return }
        peekTask?.cancel()
        withAnimation(Prefs.shared.peek) { peek = p }
        peekTask = Task { try? await Task.sleep(for: .seconds(seconds ?? Prefs.shared.s.peekSeconds)); if !Task.isCancelled { withAnimation(Prefs.shared.peek) { self.peek = nil } } }
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { Task { @MainActor in NotchModel.shared.close() } }
}

/// Owns the window over the camera housing and decides when the pointer opens or closes it.
@MainActor final class NotchController {
    static let shared = NotchController()
    private var panel: NotchPanel!, watch: Timer?, monitors: [Any] = []
    private var hoverSince: Date?, leftSince: Date?, dragCount = NSPasteboard(name: .drag).changeCount, swipe: CGFloat = 0, swiped = false, holdUntil = Date.distantPast, still = false, press: Task<Void, Never>?
    private var model: NotchModel { .shared }
    private(set) var screen: NSScreen = .main ?? NSScreen.screens[0]
    private let depth: CGFloat = 560

    /// The lock screen's layer is separate from the desktop, so locking and unlocking each give the notch a new window.
    func lock(_ on: Bool) {
        guard on != model.locked else { return }
        if model.special == .voice { Voice.shared.stop() }
        press?.cancel(); watch?.invalidate(); watch = nil; hoverSince = nil; leftSince = nil; model.dragging = false
        model.pinned = false; model.close(); model.locked = on
        let old = panel
        make(); if on { panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1); LockScreen.shared.raise(panel) }
        old?.orderOut(nil); old?.close()
        moved()
    }

    private func make() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true; panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = "Trapdoor Notch"
        let host = NSHostingView(rootView: NotchView())
        host.sizingOptions = []   // the window never resizes; only the shape inside it does
        panel.contentView = host
        place(); panel.orderFrontRegardless()
    }

    func start() {
        make()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { NotchController.shared.place() } }

        func on(_ mask: NSEvent.EventTypeMask, _ f: @escaping @MainActor (NSEvent) -> Void) {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { e in MainActor.assumeIsolated { f(e) } }) { monitors.append(m) }
        }
        on([.mouseMoved]) { [self] _ in moved() }
        on([.leftMouseDragged]) { [self] _ in dragged(); Snap.shared.drag() }
        on([.leftMouseUp]) { [self] _ in Snap.shared.up(); dragCount = NSPasteboard(name: .drag).changeCount; model.dragging = false }
        on([.leftMouseDown]) { [self] _ in Snap.shared.down(); if model.isOpen && !model.pinned && !inside(8) { model.close() } }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .mouseMoved, .leftMouseDown, .leftMouseUp], handler: { [self] e in
            MainActor.assumeIsolated {
                if e.window !== panel { return }
                switch e.type {
                case .scrollWheel: scrolled(e)
                case .leftMouseDown where model.special == .voice: Voice.shared.stop(); return
                case .leftMouseDown: pressed(); hold(); if !model.isOpen { model.open() }
                case .leftMouseUp: hold(); dragCount = NSPasteboard(name: .drag).changeCount; model.dragging = false
                default: moved()
                }
            }
            return e
        }) { monitors.append(m) }
    }

    func place() {
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? .main ?? NSScreen.screens[0]
        let f = screen.frame
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            model.hole = CGSize(width: r.minX - l.maxX, height: screen.safeAreaInsets.top)
        } else { model.hole = CGSize(width: 180, height: 32) }
        model.maxWidth = f.width - 120
        panel.setFrame(NSRect(x: f.minX, y: f.maxY - depth, width: f.width, height: depth), display: true)
    }
    /// A click can shrink the notch away from under the pointer, so it stays open for a moment after one.
    func hold() { holdUntil = Date(timeIntervalSinceNow: Prefs.shared.s.clickHold) }
    /// No opening on hover until the pointer has left once, so a message under it can be read.
    func quiet() { still = true }
    /// Holding the middle of the notch, where there are no buttons, starts a voice note.
    private func pressed() {
        let p = NSEvent.mouseLocation, f = screen.frame
        guard !model.locked, Prefs.shared.s.voiceOn, f.maxY - p.y <= 33, abs(p.x - f.midX) <= model.hole.width / 2 else { return }
        press?.cancel()
        press = Task { try? await Task.sleep(for: .seconds(0.4)); if !Task.isCancelled, NSEvent.pressedMouseButtons & 1 == 1 { Voice.shared.start(held: true) } }
    }
    func becomeKey() { panel.makeKeyAndOrderFront(nil) }
    func resignKey() { if panel.isKeyWindow { panel.resignKey(); panel.orderFrontRegardless() } }

    private func inside(_ margin: CGFloat) -> Bool {
        let p = NSEvent.mouseLocation, z = model.size, f = screen.frame
        return abs(p.x - f.midX) <= z.width / 2 + margin && p.y >= f.maxY - z.height - margin && p.y <= f.maxY + 2
    }

    private func moved() {
        if let x = model.special { panel.ignoresMouseEvents = x == .snap; return }
        let now = Date(), into = inside(model.isOpen ? 10 : 2)
        if still { if into, !model.isOpen { panel.ignoresMouseEvents = false; return }; still = false }
        panel.ignoresMouseEvents = !(into || model.dragging)
        if into {
            leftSince = nil
            if !model.isOpen, Prefs.shared.s.openOn == .hover {
                if hoverSince == nil { hoverSince = now }
                if now.timeIntervalSince(hoverSince!) >= Prefs.shared.s.hoverDelay { model.open() }
            }
        } else {
            hoverSince = nil
            if model.isOpen, !model.pinned, !model.dragging, !holds, now >= holdUntil {
                if leftSince == nil { leftSince = now }
                if now.timeIntervalSince(leftSince!) >= Prefs.shared.s.closeDelay { model.close(); leftSince = nil }
            }
        }
        // The pointer can stop moving, so keep looking while it matters. macOS does not report it at all on the lock screen.
        if into || model.isOpen || model.locked {
            if watch == nil {
                watch = Timer(timeInterval: model.locked ? 0.1 : 0.05, repeats: true) { _ in MainActor.assumeIsolated { NotchController.shared.moved() } }
                RunLoop.main.add(watch!, forMode: .common)
            }
        } else { watch?.invalidate(); watch = nil }
    }
    /// Typing should not be cut off because the pointer drifted away. A click elsewhere or Esc still closes.
    private var holds: Bool { (model.page == .assistant || model.page == .notes || model.page == .projects) && panel.isKeyWindow }

    private func dragged() {
        guard !model.locked, Prefs.shared.s.shelfOnDrag else { return }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragCount, pb.types?.contains(.fileURL) == true else { return }
        if inside(model.isOpen ? 10 : 70) { model.dragging = true; panel.ignoresMouseEvents = false; if model.isOpen { model.go(.shelf) } else { model.open(.shelf) } }
        else if model.dragging, !inside(90) { model.dragging = false }
        moved()
    }

    private func scrolled(_ e: NSEvent) {
        if e.phase == .began { swipe = 0; swiped = false }
        guard !swiped, e.momentumPhase == [], abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else { return }
        swipe += e.scrollingDeltaX
        guard abs(swipe) > 60 else { return }
        swiped = true
        if model.isOpen {
            guard Prefs.shared.s.swipePages else { return }
            let pages = Page.allCases, i = pages.firstIndex(of: model.page)! + (swipe < 0 ? 1 : -1)
            if pages.indices.contains(i) { model.go(pages[i]) }
        } else if Prefs.shared.s.swipeSkips { swipe < 0 ? Music.shared.next() : Music.shared.previous(); tap(.levelChange) }
    }
}

/// The notch outline: square to the top edge, flaring outward there, round at the bottom.
struct NotchShape: Shape {
    var flare: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(flare, radius) } set { flare = newValue.first; radius = newValue.second } }
    func path(in r: CGRect) -> Path {
        let f = max(0, min(flare, r.height / 2)), b = max(0, min(radius, r.height - f, r.width / 2)), k = 0.5523
        var p = Path()
        p.move(to: CGPoint(x: r.minX - f, y: r.minY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + f), control1: CGPoint(x: r.minX - f + f * k, y: r.minY), control2: CGPoint(x: r.minX, y: r.minY + f - f * k))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + b, y: r.maxY), control1: CGPoint(x: r.minX, y: r.maxY - b + b * k), control2: CGPoint(x: r.minX + b - b * k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - b), control1: CGPoint(x: r.maxX - b + b * k, y: r.maxY), control2: CGPoint(x: r.maxX, y: r.maxY - b + b * k))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + f))
        p.addCurve(to: CGPoint(x: r.maxX + f, y: r.minY), control1: CGPoint(x: r.maxX, y: r.minY + f - f * k), control2: CGPoint(x: r.maxX + f - f * k, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active; return v }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// The body of the notch. Closed it is pure black so it blends with the camera housing.
struct NotchBackground: View {
    @EnvironmentObject var prefs: Prefs
    var shape: NotchShape, isOpen: Bool
    var body: some View {
        let s = prefs.s
        // One shape for every state. Swapping views here would make the size jump instead of spring.
        ZStack {
            if s.look == .glass || s.look == .fade { Color.clear.glassEffect(.clear, in: shape).opacity(isOpen ? 1 : 0) }
            if s.look == .frosted { Frost().clipShape(shape).opacity(isOpen ? 1 : 0) }
            shape.fill(LinearGradient(stops: stops(s), startPoint: .top, endPoint: .bottom))
            if s.look != .solid {   // light caught on the lower rim
                shape.stroke(LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: .white.opacity(0.34), location: 1)], startPoint: .top, endPoint: .bottom), lineWidth: 1).opacity(isOpen ? 1 : 0)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(isOpen ? 0.42 : 0), radius: isOpen ? s.shadow : 0, y: isOpen ? 8 : 0)
    }
    /// Always four stops, so colours blend smoothly between closed and open.
    private func stops(_ s: Settings) -> [Gradient.Stop] {
        func make(_ b: (Color, Double), _ c: (Color, Double), _ d: Color) -> [Gradient.Stop] { [.init(color: .black, location: 0), .init(color: b.0, location: b.1), .init(color: c.0, location: c.1), .init(color: d, location: 1)] }
        guard isOpen else { return make((.black, 0.4), (.black, 0.8), .black) }
        switch s.look {
        case .solid: return make((.black, 0.4), (.black, 0.8), .black)
        case .fade: return make((.black, 0.4), (.black, 0.8), .black.opacity(1 - s.fade))
        case .glass, .frosted: return make((.black.opacity(s.darkness), 0.35), (.black.opacity(s.darkness * 0.92), 0.7), .black.opacity(s.darkness * 0.85))
        case .gradient: return make((.black, 0.2), (s.gradientB.color, 0.6), s.gradientA.color)
        }
    }
}

struct BlurAway: ViewModifier {
    var on: Bool, radius: CGFloat, x: CGFloat = 0, scale: CGFloat = 0.92
    func body(content: Content) -> some View { content.blur(radius: on ? radius : 0).opacity(on ? 0 : 1).scaleEffect(on ? scale : 1, anchor: .top).offset(x: on ? x : 0) }
}
extension AnyTransition {
    static func melt(_ r: CGFloat, x: CGFloat = 0) -> AnyTransition { .modifier(active: BlurAway(on: true, radius: r, x: x), identity: BlurAway(on: false, radius: r)) }
}

struct NotchView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var music = Music.shared
    @ObservedObject var focus = Focus.shared
    @ObservedObject var assistant = Assistant.shared
    @ObservedObject var agenda = Agenda.shared
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let z = model.size, s = prefs.s
        let shape = model.special != nil ? NotchShape(flare: 20, radius: 32) : model.isOpen ? NotchShape(flare: s.flare, radius: s.openRadius) : NotchShape(flare: 7.5, radius: model.peek == nil ? s.restRadius : model.peek?.level == nil ? 20 : 26)
        ZStack(alignment: .top) {
            if model.special == .snap { SnapView().frame(width: z.width, height: z.height).transition(.melt(calm ? 0 : 12)) }
            else if model.special == .voice { VoiceView().frame(width: z.width, height: z.height).transition(.melt(calm ? 0 : 12)) }
            else if model.isOpen { OpenNotch().frame(width: z.width, height: z.height).transition(.melt(calm ? 0 : s.blur)) }
            else { ClosedNotch().frame(width: z.width, height: z.height).transition(.melt(calm ? 0 : 12)) }
        }
        .frame(width: z.width, height: z.height, alignment: .top)
        .clipShape(shape)
        .background { NotchBackground(shape: shape, isOpen: model.isOpen || model.special != nil) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(prefs.peek, value: music.track?.id == nil)
        .animation(prefs.peek, value: music.playing)
        .animation(prefs.peek, value: focus.active)
        .animation(prefs.page, value: agenda.soon)
        .animation(prefs.page, value: assistant.turns.isEmpty)
        .animation(prefs.page, value: s.widgets)
        .environmentObject(prefs).environmentObject(model)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}
