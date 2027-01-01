import Foundation

/// One thing to do and tick off.
struct Todo: Identifiable, Codable, Hashable { var id = UUID().uuidString, project: String, name: String, text: String, context = "", link: URL? = nil, time = "", repeats: Bool? = nil }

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
