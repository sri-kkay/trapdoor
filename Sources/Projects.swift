import SwiftUI

// Your to-dos, and if you turn them on, tasks from your Obsidian notes and the next steps from your Claude Code chats. Everything stays on this Mac.

/// A list you made, a note or area in Obsidian (steps, and the note's path), or a project found in Claude Code.
struct Project: Identifiable, Equatable { var id: String, name: String, mine = false, chats: [Chat] = [], steps: [Todo]? = nil, note: String? = nil; var last: Date { chats.map(\.last).max() ?? .distantPast } }

extension Todo { var label: String { time.isEmpty ? "" : Vault.when(time) } }

@MainActor final class Projects: ObservableObject {
    static let shared = Projects()
    @Published private(set) var mine = Lists() { didSet { if mine != oldValue { save() } } }
    @Published private(set) var found: [Project] = []
    @Published private(set) var busy = false
    @Published private(set) var notes: [Project] = []   // from Obsidian
    @Published private(set) var vaultGone = false
    @Published private var ticked = Set(UserDefaults.standard.stringArray(forKey: "ticked") ?? [])
    private let reader = ClaudeChats(), vault = Vault()
    private var reading = false, edits = 0, seen = Date.distantPast
    private var timer: Timer?, taken = Date.distantPast, ready = false
    private var file: URL { App.folder.appendingPathComponent("todos.json") }

    func start() {
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode(Lists.self, from: d) { mine = l }
            else { try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("unreadable")) }   // never lose what someone typed
        }
        ready = true; refresh(); readVault()
        timer = .scheduledTimer(withTimeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { Projects.shared.refreshIfOld(vault: 300) } }
    }
    private func save() {
        guard ready, let d = try? JSONEncoder().encode(mine) else { return }
        try? d.write(to: file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    func refreshIfOld(vault age: Double = 10) {
        if seen.timeIntervalSinceNow < -age { readVault() }
        if taken.timeIntervalSinceNow < -Double(Prefs.shared.s.projectMinutes) * 60 { refresh() }
    }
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

    /// Notes are only opened when the person has connected a vault.
    func readVault() {
        #if TESTING
        if Shots.on { return }
        #endif
        let s = Prefs.shared.s
        guard !s.vault.isEmpty else { notes = []; vaultGone = false; return }
        guard !reading else { return }
        reading = true; seen = Date()
        let v = vault, before = edits, skip = s.vaultSkip.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " /")) }.filter { !$0.isEmpty }
        Task {
            let got = await Task.detached(priority: .utility) { () -> [Project]? in
                guard (try? FileManager.default.contentsOfDirectory(atPath: s.vault)) != nil else { return nil }
                return Vault.lists(v.read(s.vault, skip: skip), by: s.vaultGroup)
            }.value
            reading = false
            let p = Prefs.shared.s
            guard edits == before, p.vault == s.vault, p.vaultGroup == s.vaultGroup, p.vaultSkip == s.vaultSkip else { return readVault() }   // something changed while reading
            vaultGone = got == nil; if notes != got ?? [] { withAnimation(Prefs.shared.page) { notes = got ?? [] } }
        }
    }

    var projects: [Project] { mine.lists.map { Project(id: $0.id, name: $0.name, mine: true) } + notes + found.filter { !Prefs.shared.s.hiddenProjects.contains($0.id) } }
    func steps(_ p: Project) -> [Todo] {
        if p.mine { return mine.items.filter { $0.project == p.id } }
        if let s = p.steps { return s }
        return p.chats.filter { !$0.next.isEmpty }.map { Todo(id: "\($0.id)|\($0.next.prefix(80))", project: p.id, name: p.name, text: $0.next, link: $0.nextURL ?? $0.link) }.filter { !ticked.contains($0.id) }
    }
    /// What is due comes first, then one next step from each list in turn.
    var next: [Todo] {
        let today = Vault.today(), due = notes.flatMap { $0.steps ?? [] }.filter { !$0.time.isEmpty && $0.time <= today }.sorted { $0.time < $1.time }, first = Set(due.map(\.id))
        let all = projects.map { steps($0).filter { !first.contains($0.id) } }, depth = all.map(\.count).max() ?? 0
        return due + (0..<depth).flatMap { i in all.compactMap { $0.indices.contains(i) ? $0[i] : nil } }
    }
    /// Questions Claude asked that nobody has answered yet.
    var needs: [Todo] {
        guard Prefs.shared.s.showNeeds else { return [] }
        return projects.flatMap { p in p.chats.filter { !$0.ask.isEmpty }.map { Todo(id: "\($0.id)|ask|\($0.ask.prefix(80))", project: p.id, name: $0.title, text: $0.ask, link: $0.link) } }.filter { !ticked.contains($0.id) }
    }
    /// False when the note could not be written to.
    func add(_ text: String, toNote path: String) -> Bool { edits += 1; let ok = Vault.add(text, to: path); readVault(); tap(); return ok }
    func add(_ text: String, to list: String) { withAnimation(Prefs.shared.page) { mine.add(text, to: list) }; tap() }
    func make(_ name: String) -> String? { mine.make(name) }
    func drop(_ list: String) { withAnimation(Prefs.shared.page) { mine.drop(list) } }
    /// False when the task could not be ticked, for example because the note was just changed.
    @discardableResult func tick(_ id: String) -> Bool {
        if id.hasPrefix("obs" + Vault.cut) {
            edits += 1; let ok = Vault.tick(id)
            if ok { for i in notes.indices { notes[i].steps?.removeAll { $0.id == id } }; notes.removeAll { $0.steps?.isEmpty == true }; tap() }
            readVault(); return ok
        }
        if mine.items.contains(where: { $0.id == id }) { mine.items.removeAll { $0.id == id } }
        else { ticked.insert(id); UserDefaults.standard.set(Array(ticked.suffix(500)), forKey: "ticked") }
        tap(); return true
    }
    #if TESTING
    func demo() {
        ready = false; mine = Lists()   // nothing made up is ever saved
        mine.items = ["Book the dentist", "Reply to Maya about Saturday", "Renew library books"].map { Todo(project: Lists.first, name: "My to-dos", text: $0) }
        for (n, t) in [("Portfolio site", ["Pick 6 photos for the gallery", "Write the About page"])] { if let l = mine.make(n) { t.forEach { mine.add($0, to: l) } } }
        let soon = Vault.today(Date(timeIntervalSinceNow: 86400))
        notes = [Project(id: "obs|demo", name: "Biology", steps: [Todo(id: "obs|a", project: "obs|demo", name: "Biology", text: "Read chapter 12", time: soon), Todo(id: "obs|b", project: "obs|demo", name: "Biology", text: "Finish the lab write-up"), Todo(id: "obs|c", project: "obs|demo", name: "Biology", text: "Review flashcards", repeats: true)], note: "demo")]
        found = [Project(id: "demo", name: "Recipe app", chats: [Chat(id: "demo", title: "Recipe app", last: Date(), recap: "Search now finds recipes by ingredient. All 24 tests pass.", next: "Open the app and search for basil", ask: "Should saved recipes sync to your phone?")])]
    }
    #endif
}
