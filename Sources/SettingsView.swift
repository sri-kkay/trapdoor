import SwiftUI
import AVFoundation
import EventKit
import UniformTypeIdentifiers

enum Pane: String, CaseIterable, Identifiable {
    case general, appearance, motion, widgets, buttons, live, lock, music, weather, projects, focus, shelf, snap, voice, assistant, power, permissions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: "General"; case .appearance: "Appearance"; case .motion: "Animation"; case .widgets: "Home Widgets"; case .buttons: "Notch Buttons"; case .live: "Live Activities"; case .lock: "Lock Screen"
        case .music: "Music"; case .weather: "Weather"; case .projects: "To-dos"; case .focus: "Focus"; case .shelf: "Shelf and Clipboard"; case .snap: "Window Snapping"; case .voice: "Voice Notes"; case .assistant: "Assistant"; case .power: "Battery and Caffeinate"; case .permissions: "Permissions"
        }
    }
    var icon: String {
        switch self {
        case .general: "gearshape.fill"; case .appearance: "paintpalette.fill"; case .motion: "bolt.horizontal.fill"; case .widgets: "square.grid.2x2.fill"; case .buttons: "button.programmable"; case .live: "waveform"; case .lock: "lock.fill"
        case .music: "music.note"; case .weather: "cloud.sun.fill"; case .projects: "checklist"; case .focus: "moon.fill"; case .shelf: "tray.fill"; case .snap: "rectangle.split.2x1.fill"; case .voice: "mic.fill"; case .assistant: "sparkle"; case .power: "battery.100percent.bolt"; case .permissions: "hand.raised.fill"
        }
    }
    var tint: Color {
        switch self {
        case .general: .gray; case .appearance: .indigo; case .motion: .pink; case .widgets: .blue; case .buttons: .teal; case .live: .green; case .lock: .gray; case .music: .red
        case .weather: .cyan; case .projects: .mint; case .focus: .purple; case .shelf: .brown; case .snap: .blue; case .voice: .pink; case .assistant: Color(red: 0.6, green: 0.4, blue: 1); case .power: .green; case .permissions: .blue
        }
    }
    var words: String {
        switch self {
        case .general: "hover click open delay haptic swipe login menu bar reset"; case .appearance: "glass black frosted gradient colour color accent theme corner radius shadow size width height rest"
        case .motion: "bounce spring blur speed feel"; case .widgets: "home album lyrics order compact tall dividers"; case .buttons: "icons order left right"; case .live: "waveform bars peek closed battery track volume brightness airpods headphones meeting join calendar zoom"; case .lock: "widgets locked weather music battery lyrics cards bars message countdown clock record"
        case .music: "spotify apple lyrics cover glow"; case .weather: "city fahrenheit celsius"; case .projects: "todo tasks steps lists projects obsidian vault notes neuralux claude code chats hide needs refresh"; case .focus: "dnd do not disturb block apps websites presets strict"
        case .shelf: "files drag copy history password"; case .snap: "windows tile half third corner gap resize move"; case .voice: "microphone dictate talk speech record notes"; case .assistant: "api key ai provider claude chatgpt openai gemini google grok mistral deepseek openrouter ollama local model screenshot effort"; case .power: "awake sleep low battery lid closed clamshell"; case .permissions: "allow privacy access"
        }
    }
    static let groups: [(String, [Pane])] = [("General", [.general, .permissions]), ("Notch", [.appearance, .motion, .widgets, .buttons, .live, .lock]), ("Widgets & Content", [.music, .weather, .projects, .focus, .shelf, .snap, .voice, .assistant, .power])]
}

@MainActor final class SettingsState: ObservableObject { static let shared = SettingsState(); @Published var pane = Pane.general }

@MainActor enum SettingsWindow {
    private static var window: NSWindow?
    private static let closer = Closer()
    final class Closer: NSObject, NSWindowDelegate { func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) } }
    static func show(_ p: Pane? = nil) {
        if let p { SettingsState.shared.pane = p }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Trapdoor Settings"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .darkAqua)
            w.minSize = NSSize(width: 780, height: 520); w.contentView = NSHostingView(rootView: SettingsView().environmentObject(Prefs.shared)); w.center(); w.delegate = closer
            window = w
        }
        NotchModel.shared.close()
        NSApp.setActivationPolicy(.regular); NSApp.activate(); window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: Pieces

struct Card<C: View>: View {
    var title: String, note: String? = nil
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 14, weight: .semibold)).padding(.bottom, note == nil ? 8 : 2)
            if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8) }
            content
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color(white: 0.145), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.07)))
    }
}
struct Row<C: View>: View {
    var title: String, note: String? = nil
    @ViewBuilder var control: C
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 13, weight: .medium)); if let note { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
            Spacer(minLength: 8); control
        }.padding(.vertical, 8).frame(minHeight: 42)
    }
}
struct Switch: View { var title: String, note: String? = nil; @Binding var on: Bool; var body: some View { Row(title: title, note: note) { Toggle(title, isOn: $on).labelsHidden().toggleStyle(.switch) } } }
struct Slide: View {
    var title: String; @Binding var v: Double; var range: ClosedRange<Double>, step = 0.01, show: (Double) -> String = { String(format: "%.2f", $0) }
    var body: some View { Row(title: title) { HStack(spacing: 12) { Slider(value: Binding(get: { v }, set: { v = ($0 / step).rounded() * step }), in: range).frame(width: 220).accessibilityLabel(title); Text(show(v)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing) } } }
}
struct Pick<T: Hashable>: View {
    var title: String, note: String? = nil; @Binding var v: T; var all: [(T, String)]
    var body: some View { Row(title: title, note: note) { Picker(title, selection: $v) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize() } }
}
struct Swatch: View { var title: String; @Binding var v: RGB; var body: some View { Row(title: title) { ColorPicker(title, selection: Binding(get: { v.color }, set: { v = RGB($0) }), supportsOpacity: false).labelsHidden() } } }
private func px(_ v: Double) -> String { "\(Int(v.rounded())) pt" }

/// Turn items on or off and drag them into order.
struct Order<T: CaseIterable & Identifiable & Hashable>: View {
    @Binding var on: [T]; var hidden: [T] = [], name: (T) -> String, icon: (T) -> String
    var body: some View {
        let off = T.allCases.filter { !on.contains($0) && !hidden.contains($0) }
        List {
            ForEach(on) { line($0, true) }.onMove { on.move(fromOffsets: $0, toOffset: $1) }
            ForEach(off) { line($0, false) }
        }.listStyle(.plain).scrollContentBackground(.hidden).scrollDisabled(true).frame(height: CGFloat(on.count + off.count) * 38 + 8).padding(.horizontal, -8)
    }
    private func line(_ t: T, _ active: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(.tertiary).opacity(active ? 1 : 0)
            Image(systemName: icon(t)).frame(width: 20).foregroundStyle(active ? .primary : .secondary); Text(name(t)).font(.system(size: 13, weight: .medium)).foregroundStyle(active ? .primary : .secondary); Spacer()
            Toggle(name(t), isOn: Binding(get: { active }, set: { v in withAnimation { if v { on.append(t) } else { on.removeAll { $0 == t } } } })).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.frame(height: 30).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

// MARK: Window

struct SettingsView: View {
    @ObservedObject var state = SettingsState.shared
    @EnvironmentObject var prefs: Prefs
    @State private var find = ""
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Search settings", text: $find).textFieldStyle(.plain) }.font(.system(size: 13)).padding(.horizontal, 11).frame(height: 32).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Pane.groups, id: \.0) { g in
                            let hits = g.1.filter { find.isEmpty || ($0.title + " " + $0.words).localizedCaseInsensitiveContains(find) }
                            if !hits.isEmpty { Text(g.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 3).padding(.leading, 8) }
                            ForEach(hits) { p in
                                Button { state.pane = p } label: {
                                    HStack(spacing: 11) { Image(systemName: p.icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).frame(width: 23, height: 23).background(p.tint.gradient, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)); Text(p.title).font(.system(size: 13, weight: .medium)); Spacer() }
                                        .padding(.horizontal, 8).frame(height: 36).background(.white.opacity(state.pane == p ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.scrollIndicators(.never)
                Button { NSApp.terminate(nil) } label: { HStack(spacing: 11) { Image(systemName: "power").foregroundStyle(.red); Text("Quit Trapdoor"); Spacer() }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle()) }.buttonStyle(.plain)
            }.padding(.horizontal, 12).padding(.top, 46).padding(.bottom, 10).frame(width: 236).background(Color(white: 0.155))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { Text(state.pane.title).font(.system(size: 26, weight: .bold)).padding(.bottom, 4); pane }.padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }.id(state.pane)
        }.background(Color(white: 0.11)).ignoresSafeArea().tint(prefs.accent).preferredColorScheme(.dark)
    }

    @ViewBuilder private var pane: some View {
        switch state.pane {
        case .general: GeneralPane(); case .appearance: AppearancePane(); case .motion: MotionPane(); case .widgets: WidgetsPane(); case .buttons: ButtonsPane(); case .live: LivePane(); case .lock: LockPane()
        case .music: MusicPane(); case .weather: WeatherPane(); case .projects: ProjectsPane(); case .focus: FocusPane(); case .shelf: StashPane(); case .snap: SnapPane(); case .voice: VoicePane(); case .assistant: AssistantPane(); case .power: PowerPane(); case .permissions: PermissionsPane()
        }
    }
}

struct GeneralPane: View {
    @EnvironmentObject var p: Prefs
    @State private var rival: NSRunningApplication?
    @State private var sure = false
    private let rivals = ["theboringteam.boringnotch", "lo.cafe.NotchNook"]
    var body: some View {
        if let rival {
            let name = rival.localizedName ?? "Another notch app"
            Card(title: "\(name) is running too", note: "Both apps draw on the notch, so they overlap. Quit \(name) to use Trapdoor alone.") { Button("Quit \(name)") { rival.terminate(); Task { try? await Task.sleep(for: .seconds(1)); look() } } }
        }
        Card(title: "Opening") {
            Pick(title: "Open the notch on", v: $p.s.openOn, all: OpenOn.allCases.map { ($0, $0.rawValue) })
            if p.s.openOn == .hover { Slide(title: "Hover delay", v: $p.s.hoverDelay, range: 0...1, step: 0.05) { String(format: "%.2fs", $0) } }
            Slide(title: "Close delay", v: $p.s.closeDelay, range: 0...1.5, step: 0.05) { String(format: "%.2fs", $0) }
            Slide(title: "Stay open after a click", v: $p.s.clickHold, range: 0...6, step: 0.5) { String(format: "%.1fs", $0) }
            Switch(title: "Reopen on the last page", note: "Off: it always opens on Home.", on: $p.s.rememberPage)
        }.onAppear(perform: look)
        Card(title: "Gestures") {
            Switch(title: "Swipe to switch pages", note: "Two fingers, left or right, on the open notch.", on: $p.s.swipePages)
            Switch(title: "Swipe the resting notch to change songs", on: $p.s.swipeSkips)
            Switch(title: "Haptic feedback", on: $p.s.haptics)
        }
        Card(title: "System") {
            Switch(title: "Start at login", on: Binding(get: { p.atLogin }, set: { p.atLogin = $0 }))
            Switch(title: "Show a menu bar icon", on: $p.s.menuBarIcon)
            Row(title: "Reset every setting", note: "Your API key, shelf and notes stay.") { Button("Reset") { sure = true }.confirmationDialog("Reset every setting to its default?", isPresented: $sure) { Button("Reset settings", role: .destructive) { p.reset() } } }
        }
        Card(title: "Licenses", note: "Trapdoor is free and open source under the MIT License, with no warranty.") {
            Row(title: "Trapdoor", note: "Copyright 2026 sri-kkay") { Button("Read the license") { if let u = Bundle.main.url(forResource: "LICENSE", withExtension: "txt") { NSWorkspace.shared.open(u) } } }
            Row(title: "Weather data by Open-Meteo.com", note: "CC BY 4.0. Trapdoor rounds the numbers and adds its own icons.") { HStack { Link("Website", destination: URL(string: "https://open-meteo.com/")!); Link("License", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!) } }
            Row(title: "Lyrics from LRCLIB", note: "Lyrics belong to their own copyright holders.") { Link("Website", destination: URL(string: "https://lrclib.net")!) }
        }
    }
    private func look() { rival = rivals.lazy.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first }
}

struct AppearancePane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Background") {
            Pick(title: "Style", note: "Glass edge is black that turns to glass at the bottom.", v: $p.s.look, all: Look.allCases.map { ($0, $0.rawValue) })
            if p.s.look == .fade { Slide(title: "Edge glass", v: $p.s.fade, range: 0...1) }
            if p.s.look == .glass || p.s.look == .frosted { Slide(title: "Darkness", v: $p.s.darkness, range: 0...1) }
            if p.s.look == .gradient { Swatch(title: "Bottom colour", v: $p.s.gradientA); Swatch(title: "Middle colour", v: $p.s.gradientB) }
        }
        Card(title: "Colour theme", note: "Used for buttons, bars, badges and countdowns. Album cover changes with every song.") {
            LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(Theme.allCases) { t in
                    Button { withAnimation(.easeInOut(duration: 0.25)) { p.s.theme = t } } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(swatch(t)).frame(height: 34)
                            Text(t.rawValue).font(.system(size: 11.5, weight: .medium))
                        }.padding(8).background(.white.opacity(p.s.theme == t ? 0.13 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(p.s.theme == t ? 0.5 : 0), lineWidth: 1.5)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(p.s.theme == t ? .isSelected : [])
                }
            }.padding(.vertical, 6)
            if p.s.theme == .custom { Swatch(title: "First colour", v: $p.s.customA); Swatch(title: "Second colour", v: $p.s.customB) }
        }
        Card(title: "Open shape") {
            Slide(title: "Bottom corners", v: $p.s.openRadius, range: 8...60, step: 1, show: px); Slide(title: "Top flare", v: $p.s.flare, range: 0...50, step: 1, show: px); Slide(title: "Shadow", v: $p.s.shadow, range: 0...40, step: 1, show: px)
        }
        Card(title: "Resting size", note: "How big the closed notch is while music or a countdown shows.") {
            Slide(title: "Extra width", v: $p.s.restExtra, range: 50...180, step: 1, show: px); Slide(title: "Height", v: $p.s.restHeight, range: 28...44, step: 0.5) { String(format: "%.1f pt", $0) }; Slide(title: "Corners", v: $p.s.restRadius, range: 4...18, step: 0.5) { String(format: "%.1f pt", $0) }
            Row(title: "Back to the default size") { Button("Restore") { let d = Settings(); p.s.restExtra = d.restExtra; p.s.restHeight = d.restHeight; p.s.restRadius = d.restRadius } }
        }
    }
}

extension AppearancePane {
    func swatch(_ t: Theme) -> LinearGradient {
        let c: [Color] = t == .album ? [Color(red: 1, green: 0.45, blue: 0.6), Color(red: 0.55, green: 0.5, blue: 1), Color(red: 0.35, green: 0.9, blue: 0.8)] : t == .custom ? [p.s.customA.color, p.s.customB.color] : [t.pair.0.color, t.pair.1.color]
        return LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct MotionPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Feel") {
            Pick(title: "Preset", v: $p.s.feel, all: Feel.allCases.map { ($0, $0.rawValue) })
            Slide(title: "Content blur", v: $p.s.blur, range: 0...50, step: 1, show: px)
            Row(title: "Try it") { Button("Play") { NotchModel.shared.close(); Task { try? await Task.sleep(for: .seconds(0.4)); NotchModel.shared.pinned = true; NotchModel.shared.open(.home); try? await Task.sleep(for: .seconds(1.6)); NotchModel.shared.pinned = false; NotchModel.shared.close() } } }
        }
        if p.s.feel == .custom {
            Card(title: "Custom springs", note: "Lower damping bounces more. Lower response is faster.") {
                Slide(title: "Open response", v: $p.s.openResponse, range: 0.15...1); Slide(title: "Open damping", v: $p.s.openDamping, range: 0.35...1); Slide(title: "Close response", v: $p.s.closeResponse, range: 0.15...1); Slide(title: "Close damping", v: $p.s.closeDamping, range: 0.35...1)
            }
        }
    }
}

struct WidgetsPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Widgets", note: "Switch widgets on, then drag them into order. About 1,350 points fit across your screen; you are using \(Int(p.s.widgets.reduce(0) { $0 + $1.width(p.s) + 26 })).") { Order(on: $p.s.widgets, name: \.title, icon: \.icon) }
        Card(title: "Layout") { Pick(title: "Home height", note: "Compact is shorter, with the small music player.", v: $p.s.homeSize, all: HomeSize.allCases.map { ($0, $0.rawValue) }); Switch(title: "Lines between widgets", on: $p.s.dividers) }
    }
}
struct ButtonsPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Left of the camera", note: "Drag to reorder.") { Order(on: $p.s.left, hidden: p.s.right, name: \.title, icon: \.icon) }
        Card(title: "Right of the camera", note: "A button can sit on one side only. Switch it off on the other side first.") { Order(on: $p.s.right, hidden: p.s.left, name: \.title, icon: \.icon) }
    }
}
struct LivePane: View {
    @EnvironmentObject var p: Prefs
    @ObservedObject var keys = MediaKeys.shared
    @ObservedObject var a = Agenda.shared
    var body: some View {
        Card(title: "While resting") { Switch(title: "Music", note: "Cover on the left, moving bars on the right.", on: $p.s.liveMusic); Switch(title: "Keep it while paused", on: $p.s.keepPaused); Switch(title: "Focus countdown", on: $p.s.liveFocus) }
        Card(title: "Bars") { Slide(title: "Count", v: Binding(get: { Double(p.s.bars) }, set: { p.s.bars = Int($0) }), range: 2...6, step: 1) { "\(Int($0))" }; Slide(title: "Thickness", v: $p.s.barWidth, range: 2...5, step: 0.5) { String(format: "%.1f pt", $0) }; Switch(title: "Colour from the album cover", on: $p.s.barsFromCover) }
        Card(title: "Meetings", note: "Counts down to calendar events that have a Zoom, Google Meet, Teams, Webex or FaceTime link. Google Calendar works once it is added in System Settings, Internet Accounts.") {
            if a.status != .fullAccess { Row(title: "Trapdoor cannot read your calendar yet") { Button("Allow") { a.ask() } } }
            Switch(title: "Countdown with a Join button", on: $p.s.liveMeetings)
            Pick(title: "Show it", v: $p.s.meetingLead, all: [(5, "5 minutes before"), (10, "10 minutes before"), (15, "15 minutes before"), (30, "30 minutes before")])
        }
        Card(title: "Volume and brightness") {
            Switch(title: "Show volume in the notch", on: $p.s.peekVolume); Switch(title: "Show brightness in the notch", on: $p.s.peekBrightness)
            Switch(title: "Hide Apple's own pop-ups", note: "Trapdoor handles the volume and brightness keys instead of macOS.", on: $p.s.replaceHUD).onChange(of: p.s.replaceHUD) { _, _ in keys.update() }
            if p.s.replaceHUD, !keys.allowed { Row(title: "Needs your permission", note: "This needs \(Control.name), which lets an app control your whole Mac and see everything. Trapdoor only asks for the volume and brightness keys, but macOS cannot limit it to those. Without it, Apple's pop-ups show as well.") { Button("Open") { keys.ask() } } }
        }
        Card(title: "Short messages") {
            Switch(title: "AirPods battery when they connect", on: $p.s.peekPods)
            Switch(title: "New song", on: $p.s.peekTrack); Switch(title: "Charging and low battery", on: $p.s.peekBattery); Switch(title: "Caffeinate on or off", on: $p.s.peekCaffeine); Switch(title: "Something was copied", on: $p.s.peekCopy); Slide(title: "Stay for", v: $p.s.peekSeconds, range: 1...8, step: 0.5) { String(format: "%.1fs", $0) }
        }
    }
}
struct MusicPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Player", note: "Works with the Spotify and Apple Music apps. Music playing in a browser does not show.") { Pick(title: "Follow", v: $p.s.source, all: MusicSource.allCases.map { ($0, $0.rawValue) }).onChange(of: p.s.source) { _, _ in Music.shared.sync() } }
        Card(title: "Album widget") { Slide(title: "Cover size", v: $p.s.coverSize, range: 90...220, step: 2, show: px); Slide(title: "Cover corners", v: $p.s.coverRadius, range: 0...40, step: 1, show: px); Switch(title: "Glow behind the cover", on: $p.s.coverGlow); Switch(title: "Lyrics under the cover", note: "Looks songs up on lrclib.net by title, artist, album and length.", on: $p.s.lyrics) }
    }
}
struct WeatherPane: View {
    @EnvironmentObject var p: Prefs
    @State private var q = ""
    @State private var found: [Weather.Place] = []
    var body: some View {
        Card(title: "Place", note: "Weather comes from open-meteo.com. Only the place's coordinates are sent.") {
            Row(title: p.s.city) { HStack { TextField("Search a city", text: $q).textFieldStyle(.roundedBorder).frame(width: 190).onSubmit(search); Button("Search", action: search) } }
            ForEach(found) { f in Row(title: f.name) { Button("Use") { p.s.city = f.name; p.s.lat = f.lat; p.s.lon = f.lon; found = []; q = ""; Weather.shared.load() } } }
        }
        Card(title: "Units") { Switch(title: "Fahrenheit and mph", on: $p.s.fahrenheit).onChange(of: p.s.fahrenheit) { _, _ in Weather.shared.load() } }
    }
    private func search() { Task { found = await Weather.search(q) } }
}
struct FocusPane: View {
    @EnvironmentObject var p: Prefs
    @ObservedObject var f = Focus.shared
    @State private var site = ""
    @State private var preset = ""
    @State private var choosing = false
    private var locked: Bool { f.active && p.s.strict }
    var body: some View {
        Card(title: "Do Not Disturb", note: "macOS only lets Shortcuts change this, so Trapdoor uses two small shortcuts.") {
            Switch(title: "Turn on Do Not Disturb while focusing", on: $p.s.dnd)
            Row(title: f.dndReady ? "Shortcuts are installed" : "Shortcuts are not installed yet", note: f.dndReady ? nil : "Click Add Shortcut in both windows that open, then Check.") { HStack { if !f.dndReady { Button("Install") { Focus.install() } }; Button("Check") { f.checkShortcuts() } } }
        }
        Card(title: "Session") {
            Switch(title: "Strict mode", note: "No End button, and these lists lock until time is up.", on: $p.s.strict)
            Row(title: "Quick times") { HStack(spacing: 6) { ForEach(p.s.presets, id: \.self) { m in Button { p.s.presets.removeAll { $0 == m } } label: { HStack(spacing: 4) { Text(short(m)); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) } }.accessibilityLabel("Remove \(short(m))") }; TextField("min", text: $preset).textFieldStyle(.roundedBorder).frame(width: 52).onSubmit { if let m = Int(preset), (1...779).contains(m), !p.s.presets.contains(m) { p.s.presets = (p.s.presets + [m]).sorted() }; preset = "" } } }
        }.disabled(locked)
        Card(title: "Blocked apps") {
            Pick(title: "When a blocked app opens", v: $p.s.blockAction, all: BlockAction.allCases.map { ($0, $0.rawValue) })
            ForEach(p.s.apps) { a in Row(title: a.name) { Button("Remove") { p.s.apps.removeAll { $0.id == a.id } } } }
            Button("Add an app") { choosing = true }.padding(.top, 6).fileImporter(isPresented: $choosing, allowedContentTypes: [.application], allowsMultipleSelection: true) { r in
                for u in (try? r.get()) ?? [] { let n = u.deletingPathExtension().lastPathComponent, id = Bundle(url: u)?.bundleIdentifier ?? n; if !p.s.apps.contains(where: { $0.id == id }) { p.s.apps.append(BlockedApp(id: id, name: n)) } }
            }.fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
        }.disabled(locked)
        Card(title: "Blocked websites", note: "Works in Safari, Chrome, Brave, Edge, Arc, Vivaldi and Opera. Firefox cannot be controlled this way.") {
            ForEach(p.s.sites, id: \.self) { x in Row(title: x) { Button("Remove") { p.s.sites.removeAll { $0 == x } } } }
            HStack { TextField("example.com", text: $site).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit(add); Button("Add", action: add) }.padding(.top, 6)
        }.disabled(locked)
    }
    private func add() {
        var s = site.trimmingCharacters(in: .whitespaces).lowercased()
        if let h = URL(string: s.contains("://") ? s : "https://" + s)?.host() { s = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
        if s.contains("."), !p.s.sites.contains(s) { p.s.sites.append(s) }; site = ""
    }
}
struct StashPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "File shelf") { Switch(title: "Open when I drag a file to the notch", on: $p.s.shelfOnDrag) }
        Card(title: "Clipboard history") {
            Switch(title: "Remember what I copy", on: $p.s.clipOn)
            Switch(title: "Skip passwords", note: "Ignores copies that password managers mark as secret.", on: $p.s.clipSkipSecret)
            Switch(title: "Keep after a restart", note: "Saves history to a file only your account can read. Off: it is forgotten when Trapdoor quits.", on: $p.s.clipKeep).onChange(of: p.s.clipKeep) { _, _ in Clipboard.shared.save() }
            Slide(title: "Keep the last", v: Binding(get: { Double(p.s.clipLimit) }, set: { p.s.clipLimit = Int($0) }), range: 10...300, step: 10) { "\(Int($0))" }
        }
    }
}
struct AssistantPane: View {
    @EnvironmentObject var p: Prefs
    @ObservedObject var a = Assistant.shared
    @State private var key = ""
    @State private var said = ""
    @State private var address = ""
    var body: some View {
        let ai = a.ai
        if Me.ais.count > 1 {
            Card(title: "AI", note: "Choose whose AI answers you. Each one keeps its own key and model. Switching starts a new chat.") {
                Pick(title: "Provider", v: $p.s.ai, all: Me.ais.map { ($0, $0.title) })
                if ai == .other {
                    Row(title: "Address", note: "For any service or app that works with OpenAI's format, like LM Studio at localhost:1234/v1.") {
                        HStack { TextField("https://example.com/v1", text: $address).textFieldStyle(.roundedBorder).frame(width: 210).onSubmit(move); Button("Save", action: move).disabled(address.isEmpty) }
                    }
                }
                if !ai.usesKey || (!said.isEmpty && ai == .other) { Row(title: ai.usesKey ? "Status" : "No key needed", note: said.isEmpty ? nil : said) { Button("Check again", action: look).disabled(a.loading) } }
            }.onAppear { address = p.s.aiURL; look() }.onChange(of: p.s.ai) { key = ""; said = ""; address = p.s.aiURL; look() }
        }
        if ai.usesKey {
            Card(title: ai == .other ? "API key" : "\(ai.name) API key", note: ai.note) {
                Row(title: a.saved ? "A key is saved" : "No key yet", note: said.isEmpty || ai == .other ? nil : said) {
                    HStack { SecureField(ai.hint, text: $key).textFieldStyle(.roundedBorder).frame(width: 210).accessibilityLabel("API key"); Button("Save") { let k = key; key = ""; if Key.set(k, ai) { a.keyChanged(); check(k) } else { said = "The Keychain refused to save it." } }.disabled(key.isEmpty); if a.saved { Button("Remove") { said = Key.set("", ai) ? "" : "The Keychain refused to remove it."; a.keyChanged() } } }
                }
            }
        }
        Card(title: "Answers") {
            if ai == .claude { Pick(title: "Model", v: $p.s.model, all: Assistant.models) } else { ModelRow() }
            Pick(title: "Thinking", note: ai == .claude ? "More thinking is slower and costs more." : "More thinking is slower and costs more. Models without this setting ignore it.", v: $p.s.effort, all: [("low", "Quick"), ("medium", "Balanced"), ("high", "Thorough")])
            Switch(title: "Take a screenshot when it opens", note: "The picture stays on this Mac until you send a question.", on: $p.s.autoShot)
        }
    }
    private func check(_ k: String) { let ai = a.ai; said = "Checking."; Task { let t = await a.test(k); if ai == a.ai { said = t } } }
    /// Fills the model list when the page opens, if the service is set up.
    private func look() { if a.ai != .claude, a.hasKey { check(a.ai.usesKey ? Key.get(a.ai) ?? "" : "") } }
    /// A key belongs to one address, so a new address starts without it.
    private func move() {
        guard let t = AI.address(address) else { said = "Use an address that starts with https://, or one on this Mac like localhost:1234/v1."; return }
        address = t
        if t != p.s.aiURL {
            guard Key.set("", .other) else { said = "The Keychain refused to remove the old address's key, so the address stays the same."; return }
            p.s.aiModels[AI.other.rawValue] = nil; p.s.aiURL = t
        }
        look()
    }
}
/// Picks a model from the provider's own list. Some have hundreds, so it can be searched.
struct ModelRow: View {
    @EnvironmentObject var p: Prefs
    @ObservedObject var a = Assistant.shared
    @State private var open = false
    @State private var find = ""
    private var found: [AIModel] { let f = find.trimmingCharacters(in: .whitespaces); return f.isEmpty ? a.models : a.models.filter { $0.name.localizedCaseInsensitiveContains(f) || $0.id.localizedCaseInsensitiveContains(f) } }
    var body: some View {
        Row(title: "Model", note: !a.hasKey ? (a.ai == .other ? "Add an address first." : "Add your key first, then choose.") : a.loading ? "Loading the list." : a.model?.sees == false ? "This model can't read pictures, so no screenshots are taken." : nil) {
            Button { find = ""; open = true } label: { HStack(spacing: 6) { Text(a.model?.name ?? "Choose a model").lineLimit(1).truncationMode(.middle); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) }.frame(maxWidth: 260) }
                .fixedSize().disabled(!a.hasKey).accessibilityLabel("Model: \(a.model?.name ?? "none chosen")")
                .popover(isPresented: $open, arrowEdge: .bottom) { list }
        }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search, or type a model's name", text: $find).textFieldStyle(.roundedBorder).onSubmit { if let m = found.first ?? typed { pick(m) } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(found) { m in line(m, m.name == m.id ? nil : m.id) }
                    if let t = typed { line(t, "Use exactly what I typed") }
                    if found.isEmpty, typed == nil { Text(a.loading ? "Loading the list." : "No list yet. Type the model's name above.").font(.system(size: 12)).foregroundStyle(.secondary).padding(8) }
                }
            }
        }.padding(12).frame(width: 340, height: 340)
    }
    private var typed: AIModel? { let f = find.trimmingCharacters(in: .whitespaces); return f.isEmpty || a.models.contains { $0.id == f } ? nil : AIModel(id: f, name: f) }
    private func line(_ m: AIModel, _ note: String?) -> some View {
        Button { pick(m) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) { Text(m.name).font(.system(size: 12.5, weight: .medium)); if let note { Text(note).font(.system(size: 10.5)).foregroundStyle(.secondary) } }.lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if m.sees == false { Text("Text only").font(.system(size: 10.5)).foregroundStyle(.secondary) }
                if m.id == a.model?.id { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            }.padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func pick(_ m: AIModel) { p.s.aiModels[a.ai.rawValue] = m; open = false }
}
struct PowerPane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Battery") { Switch(title: "Show time left next to the battery", on: $p.s.batteryTime); Slide(title: "Low battery warning", v: Binding(get: { Double(p.s.lowBattery) }, set: { p.s.lowBattery = Int($0) }), range: 5...50, step: 5) { "\(Int($0))%" } }
        Card(title: "Caffeinate") { Pick(title: "Stay awake for", v: $p.s.caffeineMinutes, all: [(0, "Until I turn it off"), (30, "30 minutes"), (60, "1 hour"), (120, "2 hours"), (300, "5 hours")]); Switch(title: "Keep the screen on too", on: $p.s.caffeineDisplay)
            Pick(title: "Stay on with the lid closed", note: "A closed Mac that stays on gets warm. Don't put it in a bag like that.", v: $p.s.lidMode, all: LidMode.allCases.map { ($0, $0.title) })
            if p.s.lidMode == .battery { Slide(title: "Sleep again at", v: Binding(get: { Double(p.s.lidLimit) }, set: { p.s.lidLimit = Int($0) }), range: 5...80, step: 5) { "\(Int($0))%" } }
        }.onChange(of: p.s.lidMode) { Caffeine.shared.review() }.onChange(of: p.s.lidLimit) { Caffeine.shared.review() }
    }
}
struct PermissionsPane: View {
    @ObservedObject var m = Music.shared
    @State private var screen = CGPreflightScreenCaptureAccess()
    var body: some View {
        Card(title: "What Trapdoor can use", note: "Each one is optional. macOS asks the first time a feature needs it.") {
            row("Screen Recording", "For the assistant's screenshots.", screen ? "Allowed" : "Not allowed", "Privacy_ScreenCapture")
            row("Automation", "For Spotify, Apple Music and blocking websites.", m.denied ? "Music is blocked" : "Asked per app", "Privacy_Automation")
            row(Control.name, Control.perApp ? "Per app for window snapping. For the whole Mac to hide Apple's volume and brightness pop-ups." : "For window snapping, and to hide Apple's volume and brightness pop-ups.", Control.allowed(nil) ? "Whole Mac" : AXIsProcessTrusted() ? "Chosen apps" : "Not allowed", "Privacy_Accessibility")
            row("Microphone", "For voice notes, only while you hold the notch or use the microphone button.", AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "Allowed" : "Not allowed", "Privacy_Microphone")
            row("Calendar", "For the calendar widget and meetings.", EKEventStore.authorizationStatus(for: .event) == .fullAccess ? "Allowed" : "Not allowed", "Privacy_Calendars")
            row("Files and Folders", "For previews of files you put on the shelf.", "", "Privacy_FilesAndFolders")
        }
    }
    private func row(_ t: String, _ n: String, _ s: String, _ k: String) -> some View { Row(title: t, note: n) { HStack(spacing: 12) { Text(s).font(.system(size: 12)).foregroundStyle(.secondary); Button("Open") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(k)")!) } } } }
}
