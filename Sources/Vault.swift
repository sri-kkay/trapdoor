import Foundation

// Open tasks ("- [ ] like this") from your Obsidian notes. Off until you connect a vault, and nothing leaves this Mac.

final class Vault: @unchecked Sendable {
    struct Task: Equatable { var raw: String, text: String, due: String?, repeats: Bool, box: Int, nth = 0 }   // box: where the space between [ and ] is, in bytes
    struct Note: Equatable { var path: String, name: String, folder: String, edited: Date, size: Int, area: String?, tasks: [Task] }
    private var kept: [String: Note] = [:]
    static let cut = "\u{1F}"   // between the parts of a task's id: names and tasks can hold almost anything else
    static let most = 40   // lists shown, newest first

    // MARK: Reading

    /// Every note in the vault. Only notes that changed since last time are opened again.
    func read(_ root: String, skip: [String]) -> [Note] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        let top = URL(fileURLWithPath: root).resolvingSymlinksInPath()
        guard let all = FileManager.default.enumerator(at: top, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs]) else { return [] }
        var now: [String: Note] = [:]
        for case let u as URL in all {
            let inside = u.relativePath
            if skip.contains(inside) { all.skipDescendants(); continue }
            guard u.pathExtension.lowercased() == "md", let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, v.ubiquitousItemDownloadingStatus != .notDownloaded,
                  let at = v.contentModificationDate, let size = v.fileSize, size < 2_000_000 else { continue }
            if let old = kept[u.path], old.edited == at, old.size == size { now[u.path] = old; continue }
            guard let d = try? Data(contentsOf: u) else { continue }
            let got = Self.parse(d), first = inside.contains("/") ? String(inside.prefix { $0 != "/" }) : "Notes"
            now[u.path] = Note(path: u.path, name: u.deletingPathExtension().lastPathComponent, folder: first, edited: at, size: size, area: got.area, tasks: got.tasks)
        }
        kept = now
        return Array(now.values)
    }

    static func parse(_ d: Data) -> (area: String?, tasks: [Task]) {
        var area: String?, tasks: [Task] = [], seen: [String: Int] = [:], fence: Character?, front = false, wants = false, start = d.startIndex, n = 0
        while start < d.endIndex {
            let end = d[start...].firstIndex(of: 10) ?? d.endIndex
            defer { start = end < d.endIndex ? end + 1 : end; n += 1 }
            let line = String(decoding: d[start..<end], as: UTF8.self), bare = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if n == 0, bare == "---" { front = true; continue }
            if front {
                if bare == "---" || bare == "..." { front = false }
                else if wants, bare.hasPrefix("- ") { area = place(String(bare.dropFirst(2))); wants = false }
                else if line.hasPrefix("area:") { area = place(String(bare.dropFirst(5))); wants = area == nil }
                else if !bare.isEmpty { wants = false }
                continue
            }
            if bare.hasPrefix("```") || bare.hasPrefix("~~~") { if fence == nil { fence = bare.first } else if fence == bare.first { fence = nil }; continue }
            guard fence == nil, let m = bare.firstMatch(of: #/^[\s>]*(?:[-*+]|\d+[.)])\s+\[ \]\s+(\S.*)$/#), let box = d[start..<end].range(of: Data("[ ]".utf8)) else { continue }
            let c = clean(String(m.1)); guard !c.text.isEmpty else { continue }
            let nth = seen[bare, default: 0]; seen[bare] = nth + 1
            tasks.append(Task(raw: bare, text: c.text, due: c.due, repeats: c.repeats, box: box.lowerBound - d.startIndex + 1, nth: nth))
        }
        return (area, tasks)
    }
    /// The area's name out of `"[[Health]]"`, `[Health, Work]` or plain `Health`. The first one counts, as in Neuralux.
    private static func place(_ v: String) -> String? {
        if let m = v.firstMatch(of: #/\[\[([^\]|#]+)/#) { return String(m.1).trimmingCharacters(in: .whitespaces) }
        let t = (v.split(separator: ",").first.map(String.init) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\"'[]"))
        return t.isEmpty ? nil : t
    }
    /// The words without Markdown or the marks the Tasks and Dataview plugins add, plus the due date.
    static func clean(_ s: String) -> (text: String, due: String?, repeats: Bool) {
        let due = s.firstMatch(of: #/(?:📅|🗓|📆)\u{FE0F}?\s*(\d{4}-\d{2}-\d{2})/#).map { String($0.1) } ?? s.firstMatch(of: #/[\[(]due::\s*(\d{4}-\d{2}-\d{2})[^\])]*[\])]/#).map { String($0.1) }
        var t = s
        t.replace(#/\s*(?:📅|🗓|📆|⏳|🛫|➕|✅|❌)\u{FE0F}?\s*\d{4}-\d{2}-\d{2}/#, with: "")
        t.replace(#/\s*🔁\s*[A-Za-z0-9 ,]+/#, with: "")
        t.replace(#/\s*(?:🆔|⛔)\s*[\w,-]+/#, with: "")
        t.replace(#/\s*(?:🔺|⏫|🔼|🔽|⏬)\u{FE0F}?/#, with: "")
        t.replace(#/\s*[\[(][\w-]+::[^\])]*[\])]/#, with: "")
        t.replace(#/\s+\^[\w-]+\s*$/#, with: "")
        t.replace(#/(?:^|\s)#task(?=\s|$)/#, with: "")
        t.replace(#/!?\[\[(?:[^\]|]*\|)?([^\]|]+)\]\]/#) { String($0.1) }
        t.replace(#/!?\[([^\]]+)\]\([^)]*\)/#) { String($0.1) }
        t.replace(#/\*\*|__|==|~~/#, with: "")
        return (t.trimmingCharacters(in: .whitespacesAndNewlines), due, s.contains("🔁") || s.contains("[repeat::") || s.contains("(repeat::"))
    }

    // MARK: Lists

    static func lists(_ notes: [Note], by g: VaultGroup) -> [Project] {
        let areas = Set(notes.compactMap(\.area))
        func group(_ n: Note) -> String { n.area ?? (areas.contains(n.name) ? n.name : areas.isEmpty ? n.folder.replacing(#/^\d+\s+/#, with: "") : "Core") }
        let busy = notes.filter { !$0.tasks.isEmpty }.sorted { ($0.edited, $1.path) > ($1.edited, $0.path) }
        func todos(_ n: Note, _ list: String, _ name: String) -> [Todo] {
            n.tasks.map { Todo(id: ["obs", n.path, "\($0.nth)", $0.raw].joined(separator: cut), project: list, name: name, text: $0.text, link: link(n.path), time: $0.due ?? "", repeats: $0.repeats ? true : nil) }
        }
        func sorted(_ t: [Todo]) -> [Todo] { t.enumerated().sorted { (($0.element.time.isEmpty ? "9" : $0.element.time), $0.offset) < (($1.element.time.isEmpty ? "9" : $1.element.time), $1.offset) }.map(\.element) }
        switch g {
        case .note: return busy.prefix(most).map { Project(id: "obs|\($0.path)", name: $0.name, steps: sorted(todos($0, "obs|\($0.path)", $0.name)), note: $0.path) }
        case .area:
            var order: [String] = [], all: [String: [Todo]] = [:]
            for n in busy { let a = group(n); if all[a] == nil { order.append(a) }; all[a, default: []] += todos(n, "obs-area|\(a)", n.name) }
            return order.prefix(most).map { Project(id: "obs-area|\($0)", name: $0, steps: sorted(all[$0] ?? [])) }
        }
    }
    static func link(_ path: String) -> URL? { path.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap { URL(string: "obsidian://open?path=\($0)") } }
    /// "2026-01-05" in everyday words.
    static func when(_ day: String, now: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return day }
        let c = Calendar.current, n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0
        return n < 0 ? "Overdue" : n == 0 ? "Due today" : n == 1 ? "Due tomorrow" : "Due \(d.formatted(.dateTime.month(.abbreviated).day()))"
    }
    static func today(_ now: Date = Date()) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: now); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }

    // MARK: Writing

    /// Ticks one task by changing a single character in the note: the space in "[ ]" becomes an x. False if the task has moved on since it was read.
    static func tick(_ id: String) -> Bool {
        let p = id.split(separator: Character(cut), maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard p.count == 4, p[0] == "obs", let nth = Int(p[2]), let d = try? Data(contentsOf: URL(fileURLWithPath: p[1])),
              let t = parse(d).tasks.first(where: { $0.raw == p[3] && $0.nth == nth }), !t.repeats,
              let h = try? FileHandle(forUpdating: URL(fileURLWithPath: p[1])) else { return false }
        defer { try? h.close() }
        do {
            try h.seek(toOffset: UInt64(t.box - 1)); guard try h.read(upToCount: 3) == Data("[ ]".utf8) else { return false }
            try h.seek(toOffset: UInt64(t.box)); try h.write(contentsOf: Data("x".utf8)); return true
        } catch { return false }
    }
    /// Adds a task as the note's last line. Everything already there stays as it is.
    static func add(_ text: String, to path: String) -> Bool {
        let t = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let h = try? FileHandle(forUpdating: URL(fileURLWithPath: path)) else { return false }
        defer { try? h.close() }
        do {
            let end = try h.seekToEnd(); var gap = ""
            if end > 0 { try h.seek(toOffset: end - 1); if try h.read(upToCount: 1) != Data("\n".utf8) { gap = "\n" }; try h.seekToEnd() }
            try h.write(contentsOf: Data("\(gap)- [ ] \(t)\n".utf8)); return true
        } catch { return false }
    }

    // MARK: Finding vaults

    /// The vaults Obsidian knows about, so nobody has to hunt for a folder.
    static func known() -> [String] {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/obsidian/obsidian.json")
        guard let d = try? Data(contentsOf: f), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let v = j["vaults"] as? [String: [String: Any]] else { return [] }
        return v.values.sorted { ($0["ts"] as? Double ?? 0) > ($1["ts"] as? Double ?? 0) }.compactMap { $0["path"] as? String }
    }
}
