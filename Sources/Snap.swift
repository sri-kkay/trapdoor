import SwiftUI
import AppKit
import ApplicationServices

/// What macOS lets Notchlux control. Since 27.3 the user can allow one app at a time instead of the whole Mac.
enum Control {
    static var perApp: Bool { if #available(macOS 27.3, *) { true } else { false } }
    /// What System Settings calls this permission.
    static var name: String { perApp ? "App Protection Override" : "Accessibility" }
    /// nil asks about the whole Mac.
    static func allowed(_ app: String?, ask: Bool = false) -> Bool {
        var o: [String: Any] = ["AXTrustedCheckOptionPrompt": ask]
        if perApp { o["AXTrustedCheckOptionTargetBundleIdentifier"] = app ?? "*" }   // spelled out, so older Xcodes can build this too
        return AXIsProcessTrustedWithOptions(o as CFDictionary)
    }
    @MainActor static func settings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
}

enum SnapSpot: String, Codable, CaseIterable, Identifiable {
    case left, fill, right, topLeft, topRight, bottomLeft, bottomRight, centre, top, bottom, leftThird, midThird, rightThird, leftTwo, rightTwo
    var id: String { rawValue }
    var title: String {
        switch self {
        case .left: "Left half"; case .right: "Right half"; case .fill: "Fill the screen"; case .top: "Top half"; case .bottom: "Bottom half"; case .centre: "Center"
        case .topLeft: "Top left"; case .topRight: "Top right"; case .bottomLeft: "Bottom left"; case .bottomRight: "Bottom right"
        case .leftThird: "Left third"; case .midThird: "Middle third"; case .rightThird: "Right third"; case .leftTwo: "Left two thirds"; case .rightTwo: "Right two thirds"
        }
    }
    /// Share of the screen, measured from the top left.
    var unit: CGRect {
        let t = 1.0 / 3
        return switch self {
        case .left: CGRect(x: 0, y: 0, width: 0.5, height: 1); case .right: CGRect(x: 0.5, y: 0, width: 0.5, height: 1); case .fill: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .top: CGRect(x: 0, y: 0, width: 1, height: 0.5); case .bottom: CGRect(x: 0, y: 0.5, width: 1, height: 0.5); case .centre: CGRect(x: 0.17, y: 0.1, width: 0.66, height: 0.8)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5); case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5); case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: CGRect(x: 0, y: 0, width: t, height: 1); case .midThird: CGRect(x: t, y: 0, width: t, height: 1); case .rightThird: CGRect(x: 2 * t, y: 0, width: t, height: 1)
        case .leftTwo: CGRect(x: 0, y: 0, width: 2 * t, height: 1); case .rightTwo: CGRect(x: t, y: 0, width: 2 * t, height: 1)
        }
    }
    /// The same gap between two windows as between a window and the screen edge.
    func frame(in area: CGRect, gap: CGFloat) -> CGRect {
        let a = area.insetBy(dx: gap / 2, dy: gap / 2), u = unit
        return CGRect(x: a.minX + a.width * u.minX, y: a.minY + a.height * u.minY, width: a.width * u.width, height: a.height * u.height).insetBy(dx: gap / 2, dy: gap / 2).integral
    }
}

/// Notices a window being dragged to the notch, offers places for it, and moves it there.
/// All positions here are measured from the top left of the main screen, like the window list and Accessibility do.
@MainActor final class Snap: ObservableObject {
    static let shared = Snap()
    struct Held { var id: CGWindowID, pid: pid_t, frame: CGRect }
    @Published private(set) var over: SnapSpot?
    private var held: Held?, moving = false, sent = false, ghost: NSPanel?
    private var model: NotchModel { .shared }
    private var screen: NSScreen { NotchController.shared.screen }
    static let tile = CGSize(width: 62, height: 42), space: CGFloat = 10, size: CGFloat = 122
    static func width(_ n: Int) -> CGFloat { CGFloat(n) * (tile.width + space) - space + 52 }

    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }
    #if TESTING
    static var fake: CGPoint?
    #endif
    private static var pointer: CGPoint {
        #if TESTING
        if let fake { return fake }
        #endif
        let p = NSEvent.mouseLocation; return CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y) }
    /// Which place the pointer is over. dx is from the middle of the notch, dy from the top of the screen.
    /// The top 30 points are left alone, because macOS has its own tiling there.
    nonisolated static func hit(dx: CGFloat, dy: CGFloat, count: Int) -> Int? {
        guard count > 0, dy >= 30, dy <= 122 else { return nil }
        let step = 72.0, i = Int(((dx + CGFloat(count) * step / 2) / step).rounded(.down))
        return (0..<count).contains(i) ? i : nil
    }
    private static func list(_ o: CGWindowListOption, _ id: CGWindowID) -> [(id: CGWindowID, pid: pid_t, layer: Int, frame: CGRect)] {
        (CGWindowListCopyWindowInfo(o, id) as? [[String: Any]] ?? []).compactMap { w in
            guard let n = w[kCGWindowNumber as String] as? CGWindowID, let p = w[kCGWindowOwnerPID as String] as? pid_t, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return (n, p, w[kCGWindowLayer as String] as? Int ?? 0, r)
        }
    }

    func down() {
        held = nil; moving = false
        guard Prefs.shared.s.snapOn else { return }
        let p = Self.pointer
        if let w = Self.list([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID).first(where: { $0.layer == 0 && $0.pid != getpid() && $0.frame.contains(p) }) { held = Held(id: w.id, pid: w.pid, frame: w.frame) }
    }
    func drag() {
        guard let h = held else { return }
        let p = Self.pointer, f = Self.flip(screen.frame), dx = p.x - f.midX, dy = p.y - f.minY, spots = Prefs.shared.s.snapSpots
        if model.special == .snap {
            if dy > Self.size + 60 || abs(dx) > Self.width(spots.count) / 2 + 60 { hide(); return }
            let now = Self.hit(dx: dx, dy: dy, count: spots.count).map { spots[$0] }
            if now != over { over = now; if now != nil { tap() }; aim(now) }
            return
        }
        guard !spots.isEmpty, model.special == nil, abs(dx) < 170, (0...76).contains(dy) else { return }
        if !moving {   // a window that moved without changing size is being dragged, not resized or scrolled
            guard let now = Self.list(.optionIncludingWindow, h.id).first?.frame else { return }
            moving = abs(now.width - h.frame.width) < 2 && abs(now.height - h.frame.height) < 2 && hypot(now.minX - h.frame.minX, now.minY - h.frame.minY) > 12
        }
        if moving { model.take(.snap) }
    }
    func up() {
        defer { held = nil; moving = false }
        guard model.special == .snap else { return }
        let spot = over; hide(); NotchController.shared.quiet()
        if let spot, let h = held, let now = Self.list(.optionIncludingWindow, h.id).first { put(Held(id: h.id, pid: h.pid, frame: now.frame), spot) }
    }
    private func hide() {
        #if TESTING
        if Shots.on { return }   // your own clicks do not end a picture
        #endif
        over = nil; aim(nil); model.release(.snap)
    }
    private func target(_ s: SnapSpot) -> CGRect { s.frame(in: Self.flip(screen.visibleFrame), gap: Prefs.shared.s.snapGap) }

    /// A see-through outline of where the window will land.
    private func aim(_ s: SnapSpot?) {
        guard let s else { let g = ghost; ghost = nil; NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; g?.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { g?.close() } }); return }
        let f = Self.flip(target(s))
        if let g = ghost { NSAnimationContext.runAnimationGroup { $0.duration = 0.18; g.animator().setFrame(f, display: true) }; return }
        let g = NSPanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        g.isOpaque = false; g.backgroundColor = .clear; g.hasShadow = false; g.ignoresMouseEvents = true; g.level = .floating; g.isReleasedWhenClosed = false; g.hidesOnDeactivate = false; g.title = "Notchlux Snap"
        g.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let h = NSHostingView(rootView: Ghost().environmentObject(Prefs.shared)); h.sizingOptions = []; g.contentView = h
        g.alphaValue = 0; g.orderFrontRegardless(); ghost = g
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; g.animator().alphaValue = 1 }
    }

    func put(_ h: Held, _ spot: SnapSpot) {
        let app = NSRunningApplication(processIdentifier: h.pid), name = app?.localizedName ?? "this app", to = target(spot)
        guard Control.allowed(app?.bundleIdentifier) else {
            // macOS only asks about single apps once Notchlux itself is on that page, so the first time it has to be added by hand.
            let listed = AXIsProcessTrusted(); _ = Control.allowed(app?.bundleIdentifier, ask: true)
            if !listed, !sent { sent = true; Control.settings() }
            model.show(Peek(icon: "hand.raised.fill", tint: Prefs.shared.accent, text: listed ? "Allow moving \(name), then retry" : "Add Notchlux in System Settings first"), seconds: 5); return
        }
        Task.detached {
            try? await Task.sleep(for: .seconds(0.12))   // the app finishes its own drag first
            let ok = Self.move(h.pid, h.frame, to, spot)
            await MainActor.run { if ok { tap(.levelChange) } else { NotchModel.shared.show(Peek(icon: "macwindow", tint: Prefs.shared.accent, text: "\(name) did not let its window move"), seconds: 4) } }
        }
    }
    private nonisolated static func frame(_ w: AXUIElement) -> CGRect? {
        var a: CFTypeRef?, b: CFTypeRef?, p = CGPoint.zero, z = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &a) == .success, AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &b) == .success, let a, let b,
              AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &z) else { return nil }
        return CGRect(origin: p, size: z)
    }
    private nonisolated static func move(_ pid: pid_t, _ from: CGRect, _ to: CGRect, _ spot: SnapSpot) -> Bool {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 2)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success, let all = v as? [AXUIElement] else { return false }
        func off(_ r: CGRect) -> CGFloat { abs(r.minX - from.minX) + abs(r.minY - from.minY) + abs(r.width - from.width) + abs(r.height - from.height) }
        guard let w = all.compactMap({ w in frame(w).map { (w, off($0)) } }).min(by: { $0.1 < $1.1 }), w.1 < 60 else { return false }
        func place(_ p: CGPoint) -> Bool { var p = p; return AXUIElementSetAttributeValue(w.0, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!) == .success }
        func size(_ z: CGSize) { var z = z; AXUIElementSetAttributeValue(w.0, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &z)!) }
        size(to.size)   // smaller first, so it fits where it is going, then again once it is there
        guard place(to.origin) else { return false }
        size(to.size)
        if let now = frame(w.0) { let p = settle(now.size, to, spot); if p != now.origin { _ = place(p) } }
        return true
    }
    /// Some apps refuse to get that small. They keep to the edge they were sent to instead of hanging off the screen.
    nonisolated static func settle(_ size: CGSize, _ to: CGRect, _ spot: SnapSpot) -> CGPoint {
        let u = spot.unit, left = u.minX < 0.01, right = u.maxX > 0.99, top = u.minY < 0.01, bottom = u.maxY > 0.99
        return CGPoint(x: left == right ? to.midX - size.width / 2 : right ? to.maxX - size.width : to.minX, y: top ? to.minY : bottom ? to.maxY - size.height : to.midY - size.height / 2)
    }
    #if TESTING
    func pose(_ x: SnapSpot) { over = x }
    #endif
    #if TESTING
    /// notchlux://demo/snap-<place> moves the front window of the test app. notchlux://demo/snapdrag drags it there.
    func demo(_ x: String) {
        if x == "snapdrag" {   // the test window moves itself 30 points a moment after this starts
            Task {
                let f = Self.flip(screen.frame); @MainActor func to(_ dx: CGFloat, _ dy: CGFloat) { Self.fake = CGPoint(x: f.midX + dx, y: f.minY + dy); drag() }
                Self.fake = CGPoint(x: 310, y: 366); down(); to(0, 60); print("before it moves:", model.special as Any)
                try? await Task.sleep(for: .seconds(1.5)); to(0, 60); try? await Task.sleep(for: .seconds(0.4)); to(-108, 62); try? await Task.sleep(for: .seconds(2)); up(); Self.fake = nil
            }
            return
        }
        guard let s = SnapSpot(rawValue: String(x.dropFirst(5))), let a = NSRunningApplication.runningApplications(withBundleIdentifier: "com.srikkay.snaptest").first,
              let w = Self.list([.optionOnScreenOnly], kCGNullWindowID).first(where: { $0.pid == a.processIdentifier && $0.layer == 0 }) else { return }
        put(Held(id: w.id, pid: w.pid, frame: w.frame), s)
    }
    #endif
}

private struct Ghost: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack { shape.fill(.black.opacity(0.28)); shape.fill(prefs.blend.opacity(0.22)); shape.strokeBorder(prefs.blend, lineWidth: 2.5) }.ignoresSafeArea()
    }
}

/// The places to drop a window, drawn as small screens.
struct SnapView: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var snap = Snap.shared
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: Snap.space) { ForEach(prefs.s.snapSpots) { tile($0) } }.padding(.top, 44)
            Text(snap.over?.title ?? "Drop the window on a place").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(snap.over == nil ? 0.55 : 0.95)).contentTransition(.opacity)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity).animation(.spring(response: 0.25, dampingFraction: 0.65), value: snap.over)
    }
    private func tile(_ s: SnapSpot) -> some View {
        let on = snap.over == s, z = Snap.tile, r = s.frame(in: CGRect(origin: .zero, size: z).insetBy(dx: 2.5, dy: 2.5), gap: 2)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(on ? 0.2 : 0.1)).overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(on ? 0.4 : 0.12)))
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? AnyShapeStyle(prefs.blend) : AnyShapeStyle(.white.opacity(0.45))).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        }.frame(width: z.width, height: z.height).scaleEffect(on ? 1.1 : 1).shadow(color: prefs.accent.opacity(on ? 0.6 : 0), radius: 8).accessibilityLabel(s.title)
    }
}

struct SnapPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Window snapping", note: "Drag a window by its title bar to just under the camera, then drop it on a place.") {
            Switch(title: "Snap windows at the notch", on: $p.s.snapOn)
            Slide(title: "Gap around windows", v: $p.s.snapGap, range: 0...30, step: 1) { "\(Int($0)) pt" }
        }
        Card(title: "Permission", note: Control.perApp ? "Notchlux can only move windows of apps you allow. It does not need control of your whole Mac for this." : "Moving windows needs the Accessibility permission, which lets an app control your whole Mac. Notchlux uses it to move the window you drop on the notch.") {
            Row(title: Control.perApp ? "Apps Notchlux can move" : "Allow Notchlux", note: Control.perApp ? "Click +, pick Notchlux, then Choose Apps, and add the apps whose windows you want to snap." : "Click +, pick Notchlux, and switch it on.") { Button("Open") { Control.settings() } }
        }
        Card(title: "Places", note: "Switch on the ones you use and drag them into order. Eight or fewer fit best.") { Order(on: $p.s.snapSpots, name: { $0.title }, icon: { _ in "rectangle.split.2x1" }) }
    }
}
