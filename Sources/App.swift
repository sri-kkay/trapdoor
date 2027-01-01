import SwiftUI
import Combine

enum App {
    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Me.folder)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); return u
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem?, bag: AnyCancellable?
    func applicationDidFinishLaunching(_ n: Notification) {
        #if TESTING
        if let i = CommandLine.arguments.firstIndex(of: "--shots") { Shots.run(CommandLine.arguments[i + 1]); return }
        #endif
        NSApp.mainMenu = menu()
        NotchController.shared.start(); Battery.shared.start(); Weather.shared.start(); Music.shared.start(); Clipboard.shared.start(); Focus.shared.launch(); Projects.shared.start(); Levels.shared.start(); Agenda.shared.start(); LockScreen.shared.start(); MediaKeys.shared.start()
        bag = Prefs.shared.$s.map(\.menuBarIcon).removeDuplicates().sink { [weak self] on in MainActor.assumeIsolated { self?.icon(on) } }
        if !UserDefaults.standard.bool(forKey: "seen") { UserDefaults.standard.set(true, forKey: "seen"); SettingsWindow.show(.general) }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { SettingsWindow.show(); return false }
    func applicationWillTerminate(_ n: Notification) { Caffeine.shared.stop() }
    /// trapdoor://open/<page>, trapdoor://close, trapdoor://settings/<pane>, trapdoor://focus/<minutes>, trapdoor://lockpreview. Useful from Shortcuts.
    func application(_ a: NSApplication, open urls: [URL]) {
        for u in urls where Me.schemes.contains(u.scheme ?? "") {
            let x = u.lastPathComponent
            switch u.host() {
            case "open": if let p = Page(rawValue: x) { NotchModel.shared.pinned = true; NotchModel.shared.open(p) }
            case "close": NotchModel.shared.pinned = false; NotchModel.shared.close()
            case "settings": SettingsWindow.show(Pane(rawValue: x))
            case "focus": if let m = Int(x), (1...779).contains(m) { Focus.shared.start(m) }
            case "lockpreview": LockScreen.shared.preview()
            #if TESTING
            case "demo": x == "awake" ? Caffeine.shared.toggle() : x == "pods" ? Pods.shared.demo() : x == "voice" ? Voice.shared.demo() : x.hasPrefix("snap") ? Snap.shared.demo(x) : Agenda.shared.demo()
            #endif
            default: break
            }
        }
    }
    private func icon(_ on: Bool) {
        guard on else { item.map(NSStatusBar.system.removeStatusItem); item = nil; return }
        guard item == nil else { return }
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); i.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Trapdoor")
        let m = NSMenu(); m.addItem(withTitle: "Settings", action: #selector(settings), keyEquivalent: ",").target = self; m.addItem(.separator()); m.addItem(withTitle: "Quit Trapdoor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        i.menu = m; item = i
    }
    @objc private func settings() { SettingsWindow.show() }
    private func menu() -> NSMenu {   // without an Edit menu, copy and paste do not work in text fields
        let bar = NSMenu()
        func add(_ t: String, _ items: [(String, Selector, String)]) { let i = NSMenuItem(), m = NSMenu(title: t); for x in items { m.addItem(withTitle: x.0, action: x.1, keyEquivalent: x.2) }; i.submenu = m; bar.addItem(i) }
        add("Trapdoor", [("Settings", #selector(settings), ","), ("Hide Trapdoor", #selector(NSApplication.hide(_:)), "h"), ("Quit Trapdoor", #selector(NSApplication.terminate(_:)), "q")])
        bar.items[0].submenu?.items[0].target = self
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
    }
}

@main enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check") { exit(Check.run() ? 0 : 1) }
        // Two copies would draw two notches, so the one already open wins.
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) { exit(0) }
        let a = NSApplication.shared, d = Delegate()
        a.delegate = d; a.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { a.run() }
    }
}
