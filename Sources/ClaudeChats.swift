import Foundation

// Reads the Claude Code chats on this Mac to show what each one is waiting for. Off until you turn it on in Settings, To-dos.
// It only ever reads, and nothing it finds leaves this Mac.

struct Chat: Identifiable, Equatable {
    var id: String, title: String, last: Date
    var recap = "", next = "", ask = "", nextURL: URL? = nil, link: URL? = nil
}

final class ClaudeChats: @unchecked Sendable {
    typealias JSON = [String: Any]
    struct Said: Equatable { var recap = "", next = "", ask = "", url: URL? }
    private let fm = FileManager.default, home: String, recent = 14.0 * 86400
    private var cache: [String: (Date, Said)] = [:], folders: [String: String] = [:]
    init(home: String = NSHomeDirectory()) { self.home = home }

    private func ls(_ p: String) -> [String] { (try? fm.contentsOfDirectory(atPath: p)) ?? [] }
    private func json(_ p: String) -> JSON? { fm.contents(atPath: p).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? JSON } }
    private func modified(_ p: String) -> Date? { (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date }

    /// Chats from the last two weeks, grouped by the folder they work in, newest first.
    func collect() -> [Project] {
        let since = Date(timeIntervalSinceNow: -recent)
        var logs: [String: String] = [:]
        for d in ls(home + "/.claude/projects") { for f in ls(home + "/.claude/projects/" + d) where f.hasSuffix(".jsonl") { logs[String(f.dropLast(6))] = home + "/.claude/projects/\(d)/\(f)" } }
        var groups: [String: Project] = [:], known = Set<String>()
        func put(_ c: Chat, _ cwd: String) {
            let scratch = cwd.isEmpty || cwd == home || cwd.contains("/scratch-workspaces/"), key = scratch ? c.id : cwd   // a chat without a folder stands alone
            groups[key, default: Project(id: key, name: scratch ? c.title : (cwd as NSString).lastPathComponent)].chats.append(c)
        }
        // Chats in the Claude desktop app
        let app = home + "/Library/Application Support/Claude/claude-code-sessions"
        for a in ls(app) { for b in ls(app + "/" + a) { for f in ls(app + "/\(a)/\(b)") where f.hasPrefix("local_") && f.hasSuffix(".json") {
            guard let s = json(app + "/\(a)/\(b)/\(f)"), let id = s["sessionId"] as? String else { continue }
            let cwd = s["cwd"] as? String ?? "", log = s["cliSessionId"] as? String
            if let log { known.insert(log) }
            let c = Chat(id: id, title: s["title"] as? String ?? "Untitled chat", last: Date(timeIntervalSince1970: (s["lastActivityAt"] as? Double ?? 0) / 1000))
            guard s["isArchived"] as? Bool != true, s["scheduledTaskId"] == nil, c.last > since else { continue }
            put(filled(c, log.flatMap { logs[$0] }, URL(string: "claude://claude.ai/epitaxy/\(id)")), cwd)
        } } }
        // Chats in a terminal: the newest one in each folder
        var newest: [String: (String, String, Date)] = [:]
        for (id, path) in logs where !known.contains(id) {
            guard let m = modified(path), m > since, let cwd = folder(path), groups[cwd] == nil, cwd.hasPrefix(home + "/"), !cwd.contains("/Library/"), fm.fileExists(atPath: cwd), (newest[cwd]?.2 ?? .distantPast) < m else { continue }
            newest[cwd] = (id, path, m)
        }
        for (cwd, n) in newest { put(filled(Chat(id: n.0, title: (cwd as NSString).lastPathComponent, last: n.2), n.1, URL(fileURLWithPath: cwd)), cwd) }
        return groups.values.map { var p = $0; p.chats.sort { $0.last > $1.last }; return p }.sorted { $0.last > $1.last }
    }
    private func filled(_ c: Chat, _ log: String?, _ link: URL?) -> Chat {
        var c = c; c.link = link
        if let log { let s = said(log); c.recap = s.recap; c.next = s.next; c.ask = s.ask; c.nextURL = s.url }
        return c
    }
    private func folder(_ path: String) -> String? {
        if let f = folders[path] { return f }
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        for l in ((try? h.read(upToCount: 60_000)) ?? Data()).split(separator: 10) { if let c = ((try? JSONSerialization.jsonObject(with: Data(l))) as? JSON)?["cwd"] as? String { folders[path] = c; return c } }
        return nil
    }
    private func said(_ path: String) -> Said {
        guard let m = modified(path) else { return Said() }
        if let c = cache[path], c.0 == m { return c.1 }
        var out = Said()
        if let d = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) { out = Self.read(d.suffix(2 << 20)) }   // the end is enough for the last answer
        cache[path] = (m, out); return out
    }

    /// The last answer in a chat log, unless the person has replied since.
    static func read(_ log: Data) -> Said {
        var out = Said(), answer = ""
        for l in log.split(separator: 10) {
            guard let r = (try? JSONSerialization.jsonObject(with: Data(l))) as? JSON, r["isSidechain"] as? Bool != true, r["isMeta"] as? Bool != true, r["isApiErrorMessage"] as? Bool != true else { continue }
            let content = (r["message"] as? JSON)?["content"], parts = content as? [JSON] ?? []
            switch r["type"] as? String {
            case "assistant":
                for b in parts where (b["name"] as? String)?.hasSuffix("wrap_up") == true { let i = b["input"] as? JSON; out.recap = i?["recap"] as? String ?? ""; out.ask = i?["ask"] as? String ?? "" }
                let t = parts.compactMap { $0["text"] as? String }.joined(separator: "\n"); if !t.isEmpty { answer = t }
            case "user":
                let t = content as? String ?? parts.first?["text"] as? String ?? ""
                if parts.first?["type"] as? String != "tool_result", !t.isEmpty, !t.hasPrefix("<") { out = Said(); answer = "" }
            default: break
            }
        }
        if out.recap.isEmpty { out.recap = brief(plain(answer)) }
        (out.next, out.url) = next(in: answer)
        return out
    }
    /// The last line that starts with "Next:", with the first link in it.
    static func next(in t: String) -> (String, URL?) {
        let head = #"^[\s*]*(Next|Next steps?|Do this now)\b[^:]{0,40}:[\s*]*"#
        guard let l = t.split(separator: "\n").last(where: { $0.range(of: head, options: .regularExpression) != nil }) else { return ("", nil) }
        let s = String(l).replacingOccurrences(of: head, with: "", options: .regularExpression), text = brief(plain(s))
        return text.lowercased().hasPrefix("nothing") ? ("", nil) : (text, s.firstMatch(of: #/https?:\/\/[^\s)\]>"'`*]+/#).flatMap { URL(string: $0.output.trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))) })
    }
    /// Without Markdown.
    static func plain(_ t: String) -> String {
        t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression).replacingOccurrences(of: #"(?m)^#+ "#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    }
    /// One or two sentences; the chat has the rest.
    static func brief(_ s: String) -> String {
        var short = ""
        s.enumerateSubstrings(in: s.startIndex..., options: .bySentences) { x, _, _, stop in if short.isEmpty || short.count + (x?.count ?? 0) < 130 { short += x ?? "" } else { stop = true } }
        short = short.trimmingCharacters(in: .whitespacesAndNewlines)
        return short.prefix(1).uppercased() + short.dropFirst()
    }
}
