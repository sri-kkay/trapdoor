import SwiftUI
import CoreImage

struct Track: Equatable { var id: String, title: String, artist: String, album: String, length: Double }
struct LyricLine: Equatable { var at: Double, text: String }

/// Runs AppleScript away from the main thread, one at a time. The first call to an app makes macOS ask the person for permission.
enum Script {
    private static let queue = DispatchQueue(label: "notchlux.script")
    static func run(_ source: String) async -> (text: String?, error: Int) {
        await withCheckedContinuation { c in
            queue.async {
                var e: NSDictionary?
                let r = NSAppleScript(source: source)?.executeAndReturnError(&e)
                c.resume(returning: (r?.stringValue, e?[NSAppleScript.errorNumber] as? Int ?? 0))
            }
        }
    }
    static func image(_ source: String) async -> NSImage? {
        await withCheckedContinuation { c in
            queue.async { var e: NSDictionary?; let d = NSAppleScript(source: source)?.executeAndReturnError(&e).data; c.resume(returning: d.flatMap { NSImage(data: $0) }) }
        }
    }
}

/// Now playing from Spotify and Apple Music, through the scripting both apps offer.
@MainActor final class Music: ObservableObject {
    static let shared = Music()
    static let spotify = "com.spotify.client", apple = "com.apple.Music"
    @Published private(set) var track: Track?
    @Published private(set) var playing = false
    @Published private(set) var art: NSImage?
    @Published private(set) var tint = Color.white
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var denied = false
    private(set) var app = Music.spotify
    private var at = 0.0, stamp = Date(), busy = false, again = false, misses = 0

    func start() {
        let c = DistributedNotificationCenter.default()
        for n in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            c.addObserver(forName: .init(n), object: nil, queue: .main) { _ in MainActor.assumeIsolated { Music.shared.sync() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Music.shared.sync() } }
        sync()
    }
    #if TESTING
    func pose(_ cover: NSImage) {
        track = Track(id: "demo", title: "Harbor Lights", artist: "Paper Lanterns", album: "Low Tide", length: 214); art = cover; let c = Self.mainColor(cover); tint = Color(nsColor: c); Prefs.shared.song = c
        lyrics = (0..<60).map { LyricLine(at: Double($0) * 4, text: ["Harbor lights are coming on", "Every window turns to gold", "Hold the evening while it's ours", "Let the slow tide bring us home"][$0 % 4]) }
        at = 72; stamp = Date(); playing = true
    }
    #endif
    func position(_ now: Date = Date()) -> Double { min(track?.length ?? 0, max(0, playing ? at + now.timeIntervalSince(stamp) : at)) }
    private func running(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    func sync() {
        #if TESTING
        if Shots.on { return }
        #endif
        if busy { again = true; return }
        busy = true
        Task { await read(); busy = false; if again { again = false; sync() } }
    }
    private func read() async {
        let want = Prefs.shared.s.source
        var ids = want == .spotify ? [Self.spotify] : want == .music ? [Self.apple] : [Self.spotify, Self.apple]
        ids = ids.filter(running)
        var best: (String, [String])?, unsure = false
        for id in ids {   // the one that is playing wins; a paused one is kept only if nothing plays
            let extra = id == Self.spotify ? "(id of current track)" : "((database ID of current track) as text)"
            let r = await Script.run("""
            tell application id "\(id)"
                if player state is stopped then return ""
                set d to character id 31
                return (player state as text) & d & \(extra) & d & (name of current track) & d & (artist of current track) & d & (album of current track) & d & (duration of current track) & d & (player position)
            end tell
            """)
            denied = r.error == -1743
            if r.error != 0, !denied { unsure = true }   // between songs the app can fail to answer for a moment
            guard let p = r.text?.components(separatedBy: "\u{1F}"), p.count == 7 else { continue }
            if p[0] == "playing" { best = (id, p); break }
            if best == nil { best = (id, p) }
        }
        if best == nil, unsure, track != nil, misses < 4 { misses += 1; Task { try? await Task.sleep(for: .seconds(1)); sync() }; return }
        misses = 0
        guard let (id, p) = best else { track = nil; playing = false; art = nil; lyrics = []; return }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let t = Track(id: p[1], title: p[2], artist: p[3], album: p[4], length: id == Self.spotify ? num(p[5]) / 1000 : num(p[5]))
        app = id; at = num(p[6]); stamp = Date(); playing = p[0] == "playing"
        guard t != track else { return }
        let first = track == nil
        track = t; lyrics = []
        if Prefs.shared.s.peekTrack, playing, !first { NotchModel.shared.show(Peek(icon: "music.note", tint: .white, text: "\(t.title) · \(t.artist)")) }
        Task { await cover(t, id) }
        Task { await words(t) }
    }
    private func cover(_ t: Track, _ id: String) async {
        var img: NSImage?
        if id == Self.spotify {
            if let s = await Script.run("tell application id \"\(id)\" to return artwork url of current track").text, let u = URL(string: s), u.scheme == "https", let (d, _) = try? await URLSession.shared.data(from: u) { img = NSImage(data: d) }
        } else { img = await Script.image("tell application id \"\(id)\" to return data of artwork 1 of current track") }
        guard track == t else { return }
        art = img; let c = img.map(Self.mainColor); tint = c.map { Color(nsColor: $0) } ?? .white; withAnimation(.easeInOut(duration: 0.6)) { Prefs.shared.song = c }
    }
    /// The cover's main colour, lifted so it reads on black. An average would turn most covers grey, so the strongest hue wins.
    nonisolated static func mainColor(_ i: NSImage) -> NSColor {
        let n = 40; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }
        c.interpolationQuality = .medium; c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 24), light = 0.0
        for k in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[k]) / 255, g = Double(px[k + 1]) / 255, b = Double(px[k + 2]) / 255, hi = max(r, g, b), d = hi - min(r, g, b)
            light += hi
            guard hi > 0.12, d / hi > 0.15 else { continue }
            let h = (hi == r ? (g - b) / d + (g < b ? 6 : 0) : hi == g ? (b - r) / d + 2 : (r - g) / d + 4) / 6, at = min(23, Int(h * 24)), w = d
            bins[at].w += w; bins[at].r += r * w; bins[at].g += g * w; bins[at].b += b * w
        }
        let best = (0..<24).max { a, b in near(bins, a).w < near(bins, b).w }!, m = near(bins, best)
        guard m.w > Double(n * n) * 0.008 else { let w = max(0.85, light / Double(n * n)); return NSColor(srgbRed: w, green: w, blue: w, alpha: 1) }   // a black and white cover
        let o = NSColor(srgbRed: m.r / m.w, green: m.g / m.w, blue: m.b / m.w, alpha: 1)
        return NSColor(hue: o.hueComponent, saturation: min(0.72, max(0.38, o.saturationComponent)), brightness: max(0.9, o.brightnessComponent), alpha: 1)
    }
    private nonisolated static func near(_ b: [(w: Double, r: Double, g: Double, b: Double)], _ i: Int) -> (w: Double, r: Double, g: Double, b: Double) {
        var t = (w: 0.0, r: 0.0, g: 0.0, b: 0.0)
        for k in [(i + 23) % 24, i, (i + 1) % 24] { t.w += b[k].w; t.r += b[k].r; t.g += b[k].g; t.b += b[k].b }
        return t
    }
    /// Timed lyrics from lrclib.net, a free public library. Only the song's name, artist, album and length are sent.
    private func words(_ t: Track) async {
        guard Prefs.shared.s.lyrics, var u = URLComponents(string: "https://lrclib.net/api/get") else { return }
        u.queryItems = [.init(name: "track_name", value: t.title), .init(name: "artist_name", value: t.artist), .init(name: "album_name", value: t.album), .init(name: "duration", value: String(Int(t.length.rounded())))]
        u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = u.url, let (d, _) = try? await URLSession.shared.data(from: url), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let l = j["syncedLyrics"] as? String, track == t else { return }
        lyrics = Self.parse(l)
    }
    nonisolated static func parse(_ l: String) -> [LyricLine] {
        l.split(separator: "\n").compactMap { row in
            guard let m = row.wholeMatch(of: #/\[(\d+):(\d+(?:\.\d+)?)\]\s*(.*)/#), let a = Double(m.1), let b = Double(m.2) else { return nil }
            return LyricLine(at: a * 60 + b, text: String(m.3))
        }
    }
    func lyric(_ now: Date) -> String? { let p = position(now) + 0.2; return lyrics.last { $0.at <= p }?.text }

    private func send(_ c: String) { guard running(app) else { return }; let a = app; Task { _ = await Script.run("tell application id \"\(a)\" to \(c)"); sync() } }
    func toggle() { at = position(); stamp = Date(); playing.toggle(); tap(); send("playpause") }
    func next() { tap(); send("next track") }
    func previous() { tap(); send("previous track") }
    func seek(_ f: Double) { guard let t = track else { return }; at = f * t.length; stamp = Date(); objectWillChange.send(); send("set player position to \(Int(at))") }
    func reveal() { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { NSWorkspace.shared.openApplication(at: u, configuration: .init()) } }
}
