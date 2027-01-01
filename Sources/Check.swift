import Foundation
import AppKit

/// Small checks of the rules that matter most. Run with: Trapdoor --check
enum Check {
    static func run() -> Bool {
        var bad = 0
        func ok(_ n: String, _ c: Bool) { print(c ? "pass" : "FAIL", n); if !c { bad += 1 } }
        let apps = Settings().apps, sites = Settings().sites
        ok("Snapchat web app is blocked by name", Focus.matches("com.google.Chrome.app.abc", "Snapchat", apps)?.name == "Snapchat")
        ok("Roblox is blocked by id", Focus.matches("com.roblox.RobloxPlayer", "RobloxPlayer", apps) != nil)
        ok("Messages is not blocked unless you add it", Focus.matches("com.apple.MobileSMS", "Messages", apps) == nil)
        ok("Finder is not blocked", Focus.matches("com.apple.finder", "Finder", apps) == nil)
        ok("subdomain is blocked", Focus.site("https://www.roblox.com/home", sites) == "roblox.com")
        ok("lookalike is not blocked", Focus.site("https://notroblox.com/", sites) == nil)
        ok("x.com does not block netflix-like hosts", Focus.site("https://vox.com/", sites) == nil)
        ok("Chrome is watched while focusing", Focus.chromium.contains("com.google.Chrome"))
        let l = Music.parse("[00:12.50] Hello\n[ar:x]\n[01:02.00]\n")
        ok("lyrics parse", l == [LyricLine(at: 12.5, text: "Hello"), LyricLine(at: 62, text: "")])
        let b = Assistant.request([Turn(mine: true, text: "hi", shot: Data([1])), Turn(mine: false, text: "")], "claude-opus-5-6", "low"), m = b["messages"] as? [[String: Any]]
        ok("request drops empty turns and carries the picture first", m?.count == 1 && ((m?[0]["content"] as? [[String: Any]])?.first?["type"] as? String) == "image")
        ok("request is valid JSON", JSONSerialization.isValidJSONObject(b))
        let asked = [Turn(mine: true, text: "hi", shot: Data([1])), Turn(mine: false, text: "")], chat = AI.openai.chat(asked, AIModel(id: "m", name: "m"), "low"), lines = chat["messages"] as? [[String: Any]], blind = AI.grok.chat(asked, AIModel(id: "m", name: "m", sees: false), "low")["messages"] as? [[String: Any]]
        ok("other AIs: rules first, then the picture, never one to a text-only model", JSONSerialization.isValidJSONObject(chat) && lines?.count == 2 && lines?[0]["role"] as? String == "system" && (lines?[1]["content"] as? [[String: Any]])?.last?["type"] as? String == "image_url" && blind?[1]["content"] as? String == "hi")
        ok("other AIs: answers are read", AI.read(#"data: {"choices":[{"delta":{"content":"Hi"}}]}"#) == [.text("Hi")] && AI.read(#"data:{"choices":[{"delta":{"content":[{"type":"thinking","thinking":[]},{"type":"text","text":"Yo"}]},"finish_reason":"length"}]}"#) == [.text("Yo"), .cut] && AI.read("data: [DONE]").isEmpty && AI.read(#"data: {"error":{"message":"No"}}"#) == [.failed("No")])
        ok("other AIs: thinking is left out of the answer", AI.visible("<thi") == "" && AI.visible("<think>hm") == "" && AI.visible("<think>hm</think>\n\nYes") == "Yes" && AI.visible("a < b") == "a < b")
        ok("other AIs: errors are explained", AI.reason([["error": ["code": 400, "message": "Please pass a valid API key"]]]) == "Please pass a valid API key" && AI.gemini.trouble(400, "Please pass a valid API key").contains("not accepted") && AI.openai.trouble(429, "You exceeded your current quota").contains("out of credit") && AI.mistral.trouble(429, "").contains("Too many"))
        let list = AI.openai.models(Data(#"{"data":[{"id":"gpt-1","created":1},{"id":"gpt-2","created":2},{"id":"gpt-2-2026-01-01","created":3},{"id":"gpt-2-pro","created":3},{"id":"text-embedding-3","created":4}]}"#.utf8)), routed = AI.openrouter.models(Data(#"{"data":[{"id":"a/b","name":"A: B","architecture":{"input_modalities":["text"],"output_modalities":["text"]}},{"id":"a/b:batch"},{"id":"a/pic","architecture":{"output_modalities":["image"]}}]}"#.utf8))
        ok("other AIs: only models that chat are listed, newest first", list?.map(\.id) == ["gpt-2", "gpt-1"] && routed == [AIModel(id: "a/b", name: "A: B", sees: false)] && AI.gemini.models(Data("no".utf8)) == nil)
        ok("own address: encrypted unless it's this Mac", AI.address("localhost:1234/v1/") == "http://localhost:1234/v1" && AI.address("https://a.com/v1/chat/completions") == "https://a.com/v1" && AI.address("a.com/v1") == "https://a.com/v1" && AI.address("http://a.com/v1") == nil && AI.address("http://localhost.evil.com/v1") == nil && AI.address("") == nil && AI.address("https://u:p@a.com") == nil)
        ok("times read well", short(15) == "15m" && short(60) == "1h" && short(95) == "1h 35m")
        ok("meeting link is found in notes", Meeting.link(in: [nil, "Room 4", "Join: <a href=\"https://us02web.zoom.us/j/123?pwd=a&amp;b=c\">here</a>"])?.absoluteString == "https://us02web.zoom.us/j/123?pwd=a&b=c")
        ok("lookalike meeting links are ignored", Meeting.link(in: ["https://zoom.us.evil.com/j/1 http://zoom.us/j/1 https://zoom.us@evil.com/j/1 https://notzoom.us/j/1"]) == nil)
        let t0 = Date(), call = Meeting(id: "", title: "", start: t0.addingTimeInterval(200), end: t0.addingTimeInterval(2000), link: URL(string: "https://zoom.us/j/1")!)
        ok("meeting countdown", call.countdown(t0) == "4m" && call.countdown(t0.addingTimeInterval(201)) == "Now" && call.isSoon(t0, 5) && !call.isSoon(t0.addingTimeInterval(-600), 5) && !call.isSoon(t0.addingTimeInterval(900), 5))
        let pods = Pods.parse(Data(Pods.sample.utf8))
        ok("AirPods battery is read, connected ones only", pods.count == 1 && pods.first?.lowest == 79 && pods.first?.box == 55)
        ok("brightness drift is not a key press", Brightness.isPress(0.5, 0.5625, showing: false) && !Brightness.isPress(0.5, 0.505, showing: false))
        let mac = CGSize(width: 1470, height: 956); var big = Settings(); big.lockCover = 460
        ok("lock screen stays above the password area", abs(LockView.cover(big, mac) + 50 + 138 - (956 * (0.78 - 0.249))) < 6 && LockView.cover(big, mac) > 250)
        ok("full moon and new moon", LockItem.moonPhase(Date(timeIntervalSince1970: 1_706_205_240)) == 4 && LockItem.moonPhase(Date(timeIntervalSince1970: 1_704_974_220)) == 0)
        func art(_ c: NSColor) -> NSImage { NSImage(size: NSSize(width: 100, height: 100), flipped: false) { r in NSColor(white: 0.6, alpha: 1).setFill(); r.fill(); c.setFill(); NSRect(x: 0, y: 0, width: 100, height: 30).fill(); return true } }
        let teal = Music.mainColor(art(NSColor(srgbRed: 0.05, green: 0.4, blue: 0.45, alpha: 1))), grey = Music.mainColor(art(NSColor(white: 0.2, alpha: 1)))
        ok("lyric colour follows the cover's main colour", abs(teal.hueComponent - 0.52) < 0.04 && teal.saturationComponent > 0.35 && grey.saturationComponent < 0.05)
        ok("volume key is understood, play is not", MediaKeys.decode(subtype: 8, data: 0x0A00).map { $0.key == .louder && $0.down } == true && MediaKeys.decode(subtype: 8, data: (16 << 16) | 0x0A00) == nil)
        ok("key steps", MediaKeys.step(0.5, up: true, fine: false) == 0.5625 && MediaKeys.step(1, up: true, fine: false) == 1 && MediaKeys.step(0.01, up: false, fine: false) == 0)
        let area = CGRect(x: 0, y: 33, width: 1470, height: 860), lh = SnapSpot.left.frame(in: area, gap: 8), rh = SnapSpot.right.frame(in: area, gap: 8)
        ok("snapped halves sit side by side with one gap", abs(rh.minX - lh.maxX - 8) <= 1 && abs(lh.minX - 8) <= 1 && abs(1470 - rh.maxX - 8) <= 1 && SnapSpot.allCases.allSatisfy { area.insetBy(dx: -1, dy: -1).contains($0.frame(in: area, gap: 8)) })
        ok("pointer picks the right place", Snap.hit(dx: -280, dy: 60, count: 8) == 0 && Snap.hit(dx: 280, dy: 60, count: 8) == 7 && Snap.hit(dx: 0, dy: 10, count: 8) == nil && Snap.hit(dx: 400, dy: 60, count: 8) == nil)
        ok("a window that stays too big keeps to its edge", Snap.settle(CGSize(width: 900, height: 860), rh, .right).x == rh.maxX - 900 && Snap.settle(CGSize(width: 900, height: 860), lh, .left) == lh.origin)
        ok("voice notes go on their own line", Voice.add("b", to: "a", at: nil) == "a\nb" && Voice.add("b", to: "a\n", at: nil) == "a\nb" && Voice.add("b", to: "", at: nil) == "b")
        var l2 = Lists(); let trip = l2.make(" Trip "); l2.add("  ", to: Lists.first); l2.add("Book https://example.com/a now", to: trip ?? "")
        ok("to-dos: blanks are ignored, names are reused, links are found", l2.items.count == 1 && l2.make("trip") == trip && l2.items[0].link?.absoluteString == "https://example.com/a")
        l2.drop(Lists.first); l2.drop(trip ?? "")
        ok("to-dos: the first list stays, a deleted list takes its items", l2.lists.map(\.id) == [Lists.first] && l2.items.isEmpty)
        sources(ok)
        ok("closed lid: each choice follows the battery and the charger", LidMode.battery.holds(level: 21, plugged: false, limit: 20) && !LidMode.battery.holds(level: 20, plugged: false, limit: 20) && LidMode.battery.holds(level: 5, plugged: true, limit: 20)
            && LidMode.plugged.holds(level: 5, plugged: true, limit: 20) && !LidMode.plugged.holds(level: 100, plugged: false, limit: 20) && LidMode.always.holds(level: 1, plugged: false, limit: 20) && !LidMode.sleep.holds(level: 100, plugged: true, limit: 20))
        var shut = Settings(); shut.widgets = [.projects, .album, .clipboard, .calendar, .notes, .weather]
        ok("lock screen notch hides private widgets", NotchModel.widgets(shut, locked: true) == [.album, .weather] && NotchModel.widgets(shut, locked: false) == shut.widgets)
        shut.lockNotchAll = true
        ok("copied text never shows on the lock screen", !NotchModel.widgets(shut, locked: true).contains(.clipboard) && NotchModel.widgets(shut, locked: true).contains(.projects))
        let s = try? JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(Settings()))
        ok("settings survive saving", s == Settings())
        return bad == 0
    }
}
