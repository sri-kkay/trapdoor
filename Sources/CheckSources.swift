import Foundation

/// Checks for the places to-dos come from besides your own lists.
extension Check {
    static func sources(_ ok: (String, Bool) -> Void) {
        let said = #"{"type":"user","message":{"content":"hi"}}"# + "\n" + #"{"type":"assistant","message":{"content":[{"type":"text","text":"Done. It works.\n\n**Next:** open [the page](https://example.com/p)."}]}}"#
        let heard = ClaudeChats.read(Data(said.utf8))
        ok("Claude Code: the next step and its link are read", heard.next == "Open the page." && heard.url?.absoluteString == "https://example.com/p" && heard.recap.hasPrefix("Done."))
        ok("Claude Code: a reply clears the old step", ClaudeChats.read(Data((said + "\n" + #"{"type":"user","message":{"content":"ok"}}"#).utf8)) == ClaudeChats.Said())
        ok("Claude Code is not read unless turned on", !Settings().readClaude)
        let md = "---\narea: \"[[Health]]\"\n---\n# Plan\r\n- [ ] Book [[People/Sam|Sam]] **now** 📅 2026-01-05 ⏫\r\n- [x] Done\n```\n- [ ] in code\n```\n  * [ ] Same\n  * [ ] Same\n- [ ] Water plants 🔁 every week 📅 2026-01-03\n- [ ]\nééé\n1. [ ] Last [due:: 2026-02-01] #task ^id1"
        let v = Vault.parse(Data(md.utf8))
        ok("Obsidian: tasks are read without Markdown, code blocks are skipped", v.area == "Health" && v.tasks.map(\.text) == ["Book Sam now", "Same", "Same", "Water plants", "Last"] && v.tasks.map(\.due) == ["2026-01-05", nil, nil, "2026-01-03", "2026-02-01"] && v.tasks.map(\.repeats) == [false, false, false, true, false])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trapdoor-check-\(UUID().uuidString)"), file = dir.appendingPathComponent("10 Work/A | b.md"), plain = dir.appendingPathComponent("Templates/T.md")
        for f in [file, plain] { try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data(md.utf8).write(to: f) }
        defer { try? FileManager.default.removeItem(at: dir) }
        let notes = Vault().read(dir.path, skip: ["Templates"]), list = Vault.lists(notes, by: .note).first
        ok("Obsidian: folders can be left out, tasks with a date come first", notes.count == 1 && list?.steps?.first?.text == "Water plants" && Vault.lists(notes, by: .area).first?.name == "Health")
        let same = list?.steps?.last { $0.text == "Same" }, ticked = same.map { Vault.tick($0.id) } ?? false, left = (try? Data(contentsOf: file)) ?? Data()
        ok("Obsidian: ticking changes one character and only the right task", ticked && left == Data(md.replacing("  * [ ] Same\n  * [ ] Same", with: "  * [ ] Same\n  * [x] Same").utf8))
        ok("Obsidian: a task that is gone or repeats is never ticked", !(same.map { Vault.tick($0.id) } ?? true) && !(list?.steps?.first.map { Vault.tick($0.id) } ?? true) && (try? Data(contentsOf: file)) == left)
        ok("Obsidian: a new task goes on its own line at the end", Vault.add(" New\none ", to: file.path) && (try? Data(contentsOf: file)) == left + Data("\n- [ ] New one\n".utf8) && !Vault.add(" ", to: file.path))
        ok("Obsidian is not read unless connected", Settings().vault.isEmpty)
    }
}
