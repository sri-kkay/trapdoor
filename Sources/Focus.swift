import SwiftUI
import AppKit

/// A focus session: Do Not Disturb on, distracting apps closed, distracting sites sent to a blocked page.
@MainActor final class Focus: ObservableObject {
    static let shared = Focus()
    static let onName = "Notchlux Focus On", offName = "Notchlux Focus Off"
    @Published private(set) var end: Date?
    @Published private(set) var total = 0.0
    @Published private(set) var left = 0.0
    @Published private(set) var dndReady = false
    private var timer: Timer?, checking = false, lastNote = Date.distantPast, setDND = false
    var active: Bool { end != nil }
    var progress: Double { total > 0 ? 1 - left / total : 0 }
    var clock: String { let t = Int(left.rounded(.up)); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }

    func launch() {
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { note in
                let a = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { if let a { Focus.shared.stop(a) } }
            }
        }
        checkShortcuts()
        let d = UserDefaults.standard   // carry on after a restart
        if let e = d.object(forKey: "focusEnd") as? Date, e > Date() { total = d.double(forKey: "focusTotal"); setDND = d.bool(forKey: "focusDND"); begin(e) }
        else if d.object(forKey: "focusEnd") != nil { setDND = d.bool(forKey: "focusDND"); finish(done: false) }
    }
    #if TESTING
    func pose(_ on: Bool) { total = 3600; left = 1471; end = on ? Date(timeIntervalSinceNow: 1471) : nil; dndReady = true }   // looks busy, blocks nothing
    #endif
    func start(_ minutes: Int) {
        guard minutes > 0, !active else { return }
        total = Double(minutes) * 60; Prefs.shared.s.lastMinutes = minutes
        begin(Date(timeIntervalSinceNow: total)); tap(.levelChange)
        if Prefs.shared.s.dnd, dndReady { setDND = true; Self.shortcut(Self.onName) }
        UserDefaults.standard.set(end, forKey: "focusEnd"); UserDefaults.standard.set(total, forKey: "focusTotal"); UserDefaults.standard.set(setDND, forKey: "focusDND")
        for a in NSWorkspace.shared.runningApplications { stop(a) }
        NotchModel.shared.show(Peek(icon: "moon.fill", tint: Prefs.shared.accent, text: "Focus is on"))
    }
    private func begin(_ e: Date) {
        end = e; left = e.timeIntervalSinceNow
        timer?.invalidate(); timer = .init(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { Focus.shared.tick() } }
        RunLoop.main.add(timer!, forMode: .common)
    }
    func add(_ minutes: Int) { guard let e = end else { return }; total += Double(minutes) * 60; begin(e.addingTimeInterval(Double(minutes) * 60)); UserDefaults.standard.set(end, forKey: "focusEnd"); UserDefaults.standard.set(total, forKey: "focusTotal"); tap() }
    func stopEarly() { if !Prefs.shared.s.strict { finish(done: false) } }
    private func finish(done: Bool) {
        timer?.invalidate(); timer = nil; end = nil; left = 0
        for k in ["focusEnd", "focusTotal", "focusDND"] { UserDefaults.standard.removeObject(forKey: k) }
        if setDND { setDND = false; Self.shortcut(Self.offName) }
        if done { NSSound(named: "Glass")?.play(); NotchModel.shared.show(Peek(icon: "checkmark.circle.fill", tint: .green, text: "Focus finished. Nice work."), seconds: 6) }
    }
    private func tick() {
        guard let e = end else { return }
        left = max(0, e.timeIntervalSinceNow)
        if left <= 0 { finish(done: true); return }
        checkTab()
    }

    // MARK: Apps
    nonisolated static func matches(_ id: String?, _ name: String?, _ list: [BlockedApp]) -> BlockedApp? {
        list.first { b in b.id == id || (name.map { $0.caseInsensitiveCompare(b.name) == .orderedSame } ?? false) }   // by name too: web apps like Snapchat have made-up ids
    }
    private func stop(_ a: NSRunningApplication) {
        guard active, a.activationPolicy == .regular, a != .current, let b = Self.matches(a.bundleIdentifier, a.localizedName, Prefs.shared.s.apps) else { return }
        if Prefs.shared.s.blockAction == .quit { a.terminate() } else { a.hide() }
        blocked(b.name)
    }
    private func blocked(_ what: String) {
        guard lastNote.timeIntervalSinceNow < -3 else { return }
        lastNote = Date(); tap(.levelChange)
        NotchModel.shared.show(Peek(icon: "hand.raised.fill", tint: .alert, text: "\(what) is blocked until you finish", trailing: clock), seconds: 3)
    }

    // MARK: Websites
    /// Browsers that can be scripted. Firefox cannot.
    nonisolated static let chromium = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium"]
    nonisolated static func site(_ url: String, _ list: [String]) -> String? {
        guard let h = URL(string: url)?.host()?.lowercased() else { return nil }
        return list.first { s in let s = s.lowercased(); return !s.isEmpty && (h == s || h.hasSuffix("." + s)) }
    }
    private func checkTab() {
        guard !checking, !Prefs.shared.s.sites.isEmpty, let a = NSWorkspace.shared.frontmostApplication, let id = a.bundleIdentifier else { return }
        let safari = id == "com.apple.Safari"
        guard safari || Self.chromium.contains(id) else { return }
        let tab = safari ? "URL of current tab of front window" : "URL of active tab of front window"
        checking = true
        Task {
            defer { checking = false }
            guard let u = await Script.run("tell application id \"\(id)\" to return \(tab)").text, active, let s = Self.site(u, Prefs.shared.s.sites),
                  let page = Bundle.main.url(forResource: "blocked", withExtension: "html") else { return }
            _ = await Script.run("tell application id \"\(id)\" to set \(tab) to \"\(page.absoluteString)\"")
            blocked(s)
        }
    }

    // MARK: Do Not Disturb. Apps cannot switch it directly, so two small shortcuts do it.
    func checkShortcuts() {
        Task.detached {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["list"]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let names = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
            await MainActor.run { Focus.shared.dndReady = names.contains(Focus.onName) && names.contains(Focus.offName) }
        }
    }
    static func install() { for n in [onName, offName] { if let u = Bundle.main.url(forResource: n, withExtension: "shortcut") { NSWorkspace.shared.open(u) } } }
    private static func shortcut(_ name: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["run", name]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try? p.run()
    }
}
