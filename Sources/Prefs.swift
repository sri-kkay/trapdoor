import SwiftUI
import ServiceManagement

// Every setting in one place. Saved as JSON in this app's defaults; unknown or missing keys fall back to the defaults here.

struct RGB: Codable, Equatable {
    var r, g, b: Double
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ c: Color) { let n = NSColor(c).usingColorSpace(.sRGB) ?? .white; r = n.redComponent; g = n.greenComponent; b = n.blueComponent }
}

enum OpenOn: String, Codable, CaseIterable { case hover = "Hover", click = "Click" }
enum Look: String, Codable, CaseIterable { case fade = "Glass edge", solid = "Solid black", glass = "Liquid glass", frosted = "Frosted", gradient = "Gradient" }
enum Feel: String, Codable, CaseIterable { case springy = "Springy", bouncy = "Extra bouncy", smooth = "Smooth", custom = "Custom" }
enum HomeSize: String, Codable, CaseIterable { case tall = "Tall", compact = "Compact" }
enum BlockAction: String, Codable, CaseIterable { case quit = "Quit it", hide = "Hide it" }
enum MusicSource: String, Codable, CaseIterable { case auto = "Automatic", spotify = "Spotify", music = "Apple Music" }

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case projects, album, player, weather, calendar, focus, battery, stats, notes, clipboard
    var id: String { rawValue }
    var title: String {
        switch self {
        case .projects: "To-dos and next steps"; case .album: "Album cover with lyrics"; case .player: "Music player"
        case .weather: "Weather"; case .calendar: "Calendar"; case .focus: "Focus"; case .battery: "Battery"
        case .stats: "Mac stats"; case .notes: "Quick note"; case .clipboard: "Recent copies"
        }
    }
    var icon: String {
        switch self {
        case .projects: "checklist"; case .album: "square.stack"; case .player: "music.note"; case .weather: "cloud.sun.fill"; case .calendar: "calendar"
        case .focus: "moon.fill"; case .battery: "battery.75percent"; case .stats: "cpu"; case .notes: "note.text"; case .clipboard: "doc.on.clipboard"
        }
    }
    func width(_ s: Settings) -> CGFloat {
        switch self {
        case .projects: 290; case .album: max(170, s.coverSize + 30); case .player: 250; case .weather: 196; case .calendar: 224
        case .focus: 176; case .battery: 120; case .stats: 150; case .notes: 190; case .clipboard: 210
        }
    }
}

enum NotchButton: String, Codable, CaseIterable, Identifiable {
    case settings, shelf, clipboard, projects, focus, notes, assistant, battery, caffeine, pin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .settings: "Settings"; case .shelf: "File shelf"; case .clipboard: "Clipboard"; case .projects: "To-dos"; case .focus: "Focus"
        case .notes: "Notes"; case .assistant: "Assistant"; case .battery: "Battery"; case .caffeine: "Caffeinate"; case .pin: "Pin open"
        }
    }
    var icon: String {
        switch self {
        case .settings: "gearshape"; case .shelf: "tray"; case .clipboard: "list.clipboard"; case .projects: "checklist"; case .focus: "moon"
        case .notes: "note.text"; case .assistant: "sparkle"; case .battery: "battery.75percent"; case .caffeine: "cup.and.saucer"; case .pin: "pin"
        }
    }
}

/// Two colours that blend across buttons, bars and badges. The assistant keeps its own purple.
enum Theme: String, Codable, CaseIterable, Identifiable {
    case glacier = "Glacier", album = "Album cover", lagoon = "Lagoon", berry = "Berry", rose = "Rose", lime = "Lime", silver = "Silver", custom = "Custom"
    var id: String { rawValue }
    var pair: (RGB, RGB) {
        switch self {
        case .glacier, .album, .custom: (RGB(0.45, 0.93, 0.98), RGB(0.3, 0.52, 1)); case .lagoon: (RGB(0.42, 0.98, 0.72), RGB(0.1, 0.68, 0.86))
        case .berry: (RGB(1, 0.5, 0.76), RGB(0.56, 0.36, 1)); case .rose: (RGB(1, 0.72, 0.78), RGB(0.98, 0.33, 0.5))
        case .lime: (RGB(0.87, 1, 0.42), RGB(0.28, 0.85, 0.5)); case .silver: (RGB(1, 1, 1), RGB(0.66, 0.7, 0.78))
        }
    }
}
enum CoverShape: String, Codable, CaseIterable { case square = "Square", circle = "Circle", record = "Spinning record" }
enum BarStyle: String, Codable, CaseIterable { case dark = "Dark glass", clear = "Clear glass", tinted = "Theme colour", plain = "No background" }
enum LyricColour: String, Codable, CaseIterable { case album = "Album cover", theme = "Theme", white = "White" }

enum VaultGroup: String, Codable, CaseIterable { case note = "Note", area = "Area, like Neuralux" }
struct BlockedApp: Codable, Equatable, Identifiable, Hashable { var id: String, name: String }

struct Settings: Codable, Equatable {
    static let newYear = Calendar.current.nextDate(after: Date(), matching: DateComponents(month: 1, day: 1), matchingPolicy: .nextTime) ?? Date()
    // General
    var openOn = OpenOn.hover, hoverDelay = 0.0, closeDelay = 0.12, clickHold = 2.0
    var haptics = true, rememberPage = false, swipePages = true, swipeSkips = true, menuBarIcon = true
    // Appearance
    var look = Look.fade, darkness = 0.72, fade = 0.55
    var gradientA = RGB(0.16, 0.22, 0.62), gradientB = RGB(0, 0, 0), theme = Theme.glacier, customA = RGB(0.45, 0.93, 0.98), customB = RGB(0.3, 0.52, 1)
    var openRadius = 40.0, flare = 36.0, shadow = 18.0
    var restExtra = 71.0, restHeight = 32.5, restRadius = 10.5
    // Motion
    var feel = Feel.springy, openResponse = 0.45, openDamping = 0.68, closeResponse = 0.3, closeDamping = 0.98, blur = 30.0
    // Buttons and widgets
    var left: [NotchButton] = [.settings, .shelf, .clipboard, .projects, .focus, .notes, .assistant]
    var right: [NotchButton] = [.battery, .caffeine, .pin]
    var widgets: [WidgetKind] = [.projects, .album, .weather, .focus]
    var homeSize = HomeSize.tall, dividers = false
    // Live activities
    var liveMusic = true, liveFocus = true, peekTrack = true, peekBattery = true, peekCaffeine = true, peekCopy = false, peekSeconds = 2.5
    var replaceHUD = true, peekVolume = true, peekBrightness = true, peekPods = true, liveMeetings = true, meetingLead = 10
    // Lock screen
    var lockNotch = false, lockNotchAll = false
    var lockOn = true, lockMusic = true, lockLyrics = true, lockCover = 340.0, lockBars: [LockItem] = [.weather, .battery, .calendar], lockTop = 0.249, lockDark = 0.45
    var lockLeft: [WidgetKind] = [], lockRight: [WidgetKind] = [], lockTitle = true, lockProgress = true, lockButtons = true
    var lockShape = CoverShape.square, lockCorner = 26.0, lockLyricSize = 13.0, lockLyricColour = LyricColour.album, lockBarStyle = BarStyle.dark
    var lockMessage = "Back in a minute", lockZone = "Europe/London", countTitle = "New Year", countDate = Settings.newYear
    var bars = 3, barWidth = 4.0, barsFromCover = true
    // Music
    var source = MusicSource.auto, lyrics = true, coverSize = 126.0, coverRadius = 16.0, coverGlow = true, keepPaused = true
    // Weather
    var city = "New York, New York", lat = 40.7143, lon = -74.006, fahrenheit = Locale.current.measurementSystem == .us
    // Focus
    var presets = [15, 30, 60, 120, 180], lastMinutes = 30, dnd = true, strict = false, blockAction = BlockAction.quit
    var apps: [BlockedApp] = [
        .init(id: "com.toyopagroup.picaboo", name: "Snapchat"),
        .init(id: "com.roblox.RobloxPlayer", name: "Roblox"), .init(id: "com.hnc.Discord", name: "Discord"),
        .init(id: "com.valvesoftware.steam", name: "Steam"),
        .init(id: "com.apple.games", name: "Games"),
    ]
    var sites = ["snapchat.com", "roblox.com", "instagram.com", "tiktok.com", "x.com", "twitter.com", "reddit.com", "discord.com", "facebook.com", "netflix.com", "twitch.tv"]
    // Shelf and clipboard
    var shelfOnDrag = true, clipOn = true, clipLimit = 60, clipKeep = false, clipSkipSecret = true
    // Window snapping and voice notes
    var snapOn = true, snapGap = 8.0, snapSpots: [SnapSpot] = [.left, .fill, .right, .topLeft, .topRight, .bottomLeft, .bottomRight, .centre]
    var voiceOn = true, voicePause = true, voiceTime = false, voiceCopy = false
    // Projects
    var readClaude = false, hiddenProjects: [String] = [], projectMinutes = 10, showNeeds = true
    var vault = "", vaultGroup = VaultGroup.note, vaultSkip = "Templates"   // Obsidian; empty means not connected
    // Assistant
    var ai = AI.claude, model = "claude-opus-5-6", effort = "low", autoShot = true
    var aiModels: [String: AIModel] = [:], aiURL = ""   // the model picked for each other service, and the address for your own
    // Battery and caffeinate
    var batteryTime = true, lowBattery = 20, caffeineMinutes = 0, caffeineDisplay = true, lidMode = LidMode.sleep, lidLimit = 20
}

@MainActor final class Prefs: ObservableObject {
    static let shared = Prefs()
    @Published var s: Settings { didSet { if s != oldValue { save() }; if s.ai != oldValue.ai || s.aiURL != oldValue.aiURL { Assistant.shared.aiChanged() } } }
    private init() {
        var out = Settings()
        let d = JSONEncoder()
        if let base = try? d.encode(out), var dict = try? JSONSerialization.jsonObject(with: base) as? [String: Any],
           let raw = UserDefaults.standard.data(forKey: "settings"), let saved = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
            for (k, v) in saved where dict[k] != nil {
                var one = dict; one[k] = v   // one bad value never resets the rest
                if let t = try? JSONSerialization.data(withJSONObject: one), (try? JSONDecoder().decode(Settings.self, from: t)) != nil { dict = one }
            }
            if let t = try? JSONSerialization.data(withJSONObject: dict), let v = try? JSONDecoder().decode(Settings.self, from: t) { out = v }
        }
        s = out
    }
    private func save() { if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: "settings") } }
    func reset() { s = Settings() }
    /// The playing song's colour, for the theme that follows it.
    @Published var song: NSColor?
    private var ends: (Color, Color) {
        if s.theme == .custom { return (s.customA.color, s.customB.color) }
        if s.theme == .album, let c = song { return (Color(nsColor: c), Color(hue: (c.hueComponent + 0.09).truncatingRemainder(dividingBy: 1), saturation: min(0.85, c.saturationComponent * 1.25), brightness: 0.88)) }
        return (s.theme.pair.0.color, s.theme.pair.1.color)
    }
    var accent: Color { ends.0 }
    var blend: LinearGradient { LinearGradient(colors: [ends.0, ends.1], startPoint: .topLeading, endPoint: .bottomTrailing) }

    var open: Animation {
        switch s.feel {
        case .springy: .spring(response: 0.43, dampingFraction: 0.57)
        case .bouncy: .spring(response: 0.5, dampingFraction: 0.45)
        case .smooth: .spring(response: 0.42, dampingFraction: 0.92)
        case .custom: .spring(response: s.openResponse, dampingFraction: s.openDamping)
        }
    }
    var close: Animation { s.feel == .custom ? .spring(response: s.closeResponse, dampingFraction: s.closeDamping) : .spring(response: 0.3, dampingFraction: 0.98) }
    var page: Animation { .spring(response: 0.5, dampingFraction: s.feel == .bouncy ? 0.7 : 0.86) }
    var peek: Animation { .spring(response: 0.42, dampingFraction: 0.8) }

    var atLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { objectWillChange.send(); if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() } }
    }
}

@MainActor func tap(_ p: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
    if Prefs.shared.s.haptics { NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now) }
}

extension Color { static let alert = Color(red: 1, green: 0.38, blue: 0.47) }
