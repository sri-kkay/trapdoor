import SwiftUI

// Your to-dos, and if you turn it on, the next steps from your Claude Code chats. Everything stays on this Mac.

/// One thing to do and tick off.
struct Todo: Identifiable, Codable, Hashable { var id = UUID().uuidString, project: String, name: String, text: String, context = "", link: URL? = nil, time = "" }
/// A list you made, or a project found in Claude Code.
struct Project: Identifiable, Equatable { var id: String, name: String, mine = false, chats: [Chat] = []; var last: Date { chats.map(\.last).max() ?? .distantPast } }

/// What you typed yourself. Saved as JSON that only your account can read.
struct Lists: Codable, Equatable {
    struct Named: Codable, Equatable { var id = UUID().uuidString, name: String }
    static let first = "mine"
    var lists = [Named(id: first, name: "My to-dos")], items: [Todo] = []
    mutating func add(_ text: String, to list: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let l = lists.first(where: { $0.id == list }) else { return }
        items.append(Todo(project: l.id, name: l.name, text: t, link: Self.link(in: t)))
    }
    /// Gives back the new list's id, or the old one when that name is taken.
    mutating func make(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        if let old = lists.first(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) { return old.id }
        let l = Named(name: n); lists.append(l); return l.id
    }
    mutating func drop(_ list: String) { guard list != Self.first else { return }; lists.removeAll { $0.id == list }; items.removeAll { $0.project == list } }
    static func link(in t: String) -> URL? { t.firstMatch(of: #/https?:\/\/[^\s<>"]+/#).flatMap { URL(string: String($0.output)) } }
}

@MainActor final class Projects: ObservableObject {
    static let shared = Projects()
    @Published private(set) var mine = Lists() { didSet { if mine != oldValue { save() } } }
    @Published private(set) var found: [Project] = []
    @Published private(set) var busy = false
    @Published private var ticked = Set(UserDefaults.standard.stringArray(forKey: "ticked") ?? [])
    private let reader = ClaudeChats()
    private var timer: Timer?, taken = Date.distantPast, ready = false
    private var file: URL { App.folder.appendingPathComponent("todos.json") }

    func start() {
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode(Lists.self, from: d) { mine = l }
            else { try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("unreadable")) }   // never lose what someone typed
        }
        ready = true; refresh()
        timer = .scheduledTimer(withTimeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { Projects.shared.refreshIfOld() } }
    }
    private func save() {
        guard ready, let d = try? JSONEncoder().encode(mine) else { return }
        try? d.write(to: file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    func refreshIfOld() { if taken.timeIntervalSinceNow < -Double(Prefs.shared.s.projectMinutes) * 60 { refresh() } }
    /// Claude Code's files are only opened when the person has turned this on.
    func refresh() {
        #if TESTING
        if Shots.on { return }
        #endif
        guard Prefs.shared.s.readClaude else { found = []; taken = .distantPast; return }
        guard !busy else { return }
        busy = true
        let r = reader
        Task {
            let got = await Task.detached(priority: .utility) { r.collect() }.value
            busy = false; taken = Date(); found = Prefs.shared.s.readClaude ? got : []
        }
    }

    var projects: [Project] { mine.lists.map { Project(id: $0.id, name: $0.name, mine: true) } + found.filter { !Prefs.shared.s.hiddenProjects.contains($0.id) } }
    func steps(_ p: Project) -> [Todo] {
        if p.mine { return mine.items.filter { $0.project == p.id } }
        return p.chats.filter { !$0.next.isEmpty }.map { Todo(id: "\($0.id)|\($0.next.prefix(80))", project: p.id, name: p.name, text: $0.next, link: $0.nextURL ?? $0.link) }.filter { !ticked.contains($0.id) }
    }
    /// One next step from each list in turn.
    var next: [Todo] {
        let all = projects.map(steps), depth = all.map(\.count).max() ?? 0
        return (0..<depth).flatMap { i in all.compactMap { $0.indices.contains(i) ? $0[i] : nil } }
    }
    /// Questions Claude asked that nobody has answered yet.
    var needs: [Todo] {
        guard Prefs.shared.s.showNeeds else { return [] }
        return projects.flatMap { p in p.chats.filter { !$0.ask.isEmpty }.map { Todo(id: "\($0.id)|ask|\($0.ask.prefix(80))", project: p.id, name: $0.title, text: $0.ask, link: $0.link) } }.filter { !ticked.contains($0.id) }
    }
    func add(_ text: String, to list: String) { withAnimation(Prefs.shared.page) { mine.add(text, to: list) }; tap() }
    func make(_ name: String) -> String? { mine.make(name) }
    func drop(_ list: String) { withAnimation(Prefs.shared.page) { mine.drop(list) } }
    func tick(_ id: String) {
        if mine.items.contains(where: { $0.id == id }) { mine.items.removeAll { $0.id == id } }
        else { ticked.insert(id); UserDefaults.standard.set(Array(ticked.suffix(500)), forKey: "ticked") }
        tap()
    }
    #if TESTING
    func demo() {
        ready = false; mine = Lists()   // nothing made up is ever saved
        mine.items = ["Book the dentist", "Reply to Maya about Saturday", "Renew library books"].map { Todo(project: Lists.first, name: "My to-dos", text: $0) }
        for (n, t) in [("Portfolio site", ["Pick 6 photos for the gallery", "Write the About page"]), ("Biology", ["Read chapter 12", "Finish the lab write-up"])] { if let l = mine.make(n) { t.forEach { mine.add($0, to: l) } } }
        found = [Project(id: "demo", name: "Recipe app", chats: [Chat(id: "demo", title: "Recipe app", last: Date(), recap: "Search now finds recipes by ingredient. All 24 tests pass.", next: "Open the app and search for basil", ask: "Should saved recipes sync to your phone?")])]
    }
    #endif
}
