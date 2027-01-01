import SwiftUI

// MARK: To-dos

struct ProjectsPage: View {
    @ObservedObject var p = Projects.shared
    @EnvironmentObject var prefs: Prefs
    @State private var pick = Lists.first
    @State private var draft = ""
    @State private var naming = false
    @State private var name = ""
    @State private var sure = false
    @FocusState private var typing: Field?
    private enum Field { case step, list }
    private static let asks = "needs-you"
    var body: some View {
        let list = p.projects
        HStack(spacing: 20) {
            ScrollView {
                VStack(spacing: 2) {
                    if !p.needs.isEmpty { side("Needs you", p.needs.count, Self.asks) }
                    ForEach(list.filter(\.mine)) { side($0.name, p.steps($0).count, $0.id) }
                    if naming { TextField("List name", text: $name).textFieldStyle(.plain).font(.system(size: 12.5, weight: .medium)).focused($typing, equals: .list).onSubmit(make).padding(.horizontal, 11).frame(height: 30).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }
                    else { Button { naming = true; typing = .list } label: { HStack(spacing: 7) { Image(systemName: "plus").font(.system(size: 10, weight: .bold)); Text("New list"); Spacer() }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 11).frame(height: 30).contentShape(Rectangle()) }.buttonStyle(Press()) }
                    section("Obsidian", list.filter { $0.steps != nil })
                    section("Claude Code", list.filter { !$0.mine && $0.steps == nil })
                }
            }.scrollIndicators(.never).frame(width: 178)
            Group { if pick == Self.asks { needs } else if let x = list.first(where: { $0.id == pick }) ?? list.first { if x.mine { own(x) } else if x.steps != nil { note(x) } else { chat(x) } } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(pick).transition(.melt(8, x: 14))
        }.onAppear { typing = .step }
    }
    @ViewBuilder private func section(_ t: String, _ l: [Project]) -> some View {
        if !l.isEmpty { Text(t).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.top, 8) }
        ForEach(l) { side($0.name, p.steps($0).count, $0.id) }
    }
    private func side(_ t: String, _ n: Int, _ id: String) -> some View {
        let on = pick == id
        return Button { tap(); sure = false; withAnimation(prefs.page) { pick = id }; typing = .step } label: {
            HStack { Text(t).font(.system(size: 12.5, weight: on ? .semibold : .medium)).lineLimit(1); Spacer(); if n > 0 { Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary) } }
                .padding(.horizontal, 11).frame(height: 30).background(.white.opacity(on ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(Press())
    }
    private func make() { if let id = p.make(name) { withAnimation(prefs.page) { pick = id } }; name = ""; naming = false; typing = .step }
    private func rows(_ s: [Todo], _ none: String, named: Bool = false) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 12) { if s.isEmpty { Text(none).font(.system(size: 12.5)).foregroundStyle(.secondary) }; ForEach(s) { StepRow(step: $0, lines: 3, named: named) } }.frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never)
    }
    private func own(_ x: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(x.name).font(.system(size: 18, weight: .bold)).lineLimit(1); Spacer()
                if x.id != Lists.first { Button { if sure || p.steps(x).isEmpty { sure = false; pick = Lists.first; p.drop(x.id) } else { withAnimation { sure = true } } } label: { if sure { Chip(text: "Delete list and its to-dos", on: true, tint: .red.opacity(0.75)) } else { Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(.secondary) } }.buttonStyle(Press()).accessibilityLabel("Delete this list") }
            }.frame(height: 26)
            rows(p.steps(x), "Nothing to do here. Add something below.")
            adder("Add a to-do") { p.add(draft, to: x.id); return true }
        }
    }
    private func adder(_ hint: String, _ add: @escaping () -> Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").foregroundStyle(prefs.blend)
            TextField(hint, text: $draft).textFieldStyle(.plain).focused($typing, equals: .step).onSubmit { if add() { draft = "" }; typing = .step }
        }.font(.system(size: 13)).padding(.horizontal, 11).frame(height: 34).background(.white.opacity(0.09), in: Capsule())
    }
    private func note(_ x: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(x.name).font(.system(size: 18, weight: .bold)).lineLimit(1); Spacer(); if let n = x.note, let l = Vault.link(n) { Button { NSWorkspace.shared.open(l) } label: { Chip(text: "Open in Obsidian") }.buttonStyle(Press()) } }.frame(height: 26)
            rows(p.steps(x), "All done here.", named: x.note == nil)
            if let n = x.note { adder("Add a to-do to this note") { p.add(draft, toNote: n) } }
        }
    }
    private func chat(_ x: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(x.name).font(.system(size: 18, weight: .bold)).lineLimit(1); Spacer(); if let l = x.chats.first?.link { Button { NSWorkspace.shared.open(l) } label: { Chip(text: l.isFileURL ? "Open folder" : "Open chat") }.buttonStyle(Press()) } }
            if let c = x.chats.first(where: { !$0.recap.isEmpty }) { Text(c.recap).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(5).fixedSize(horizontal: false, vertical: true) }
            rows(p.steps(x), "No open steps.")
        }
    }
    private var needs: some View { VStack(alignment: .leading, spacing: 12) { Text("Needs you").font(.system(size: 18, weight: .bold)); rows(p.needs, "Nothing is waiting on you.", named: true) } }
}

// MARK: Settings

struct ProjectsPane: View {
    @EnvironmentObject var p: Prefs
    @State private var vaults: [String] = []
    @State private var choosing = false
    private func name(_ v: String) -> String { URL(fileURLWithPath: v).lastPathComponent }
    @ObservedObject var x = Projects.shared
    var body: some View {
        Card(title: "Your lists", note: "Add to-dos and lists from the To-dos page in the notch. They are saved on this Mac only.") {
            Row(title: "Open the To-dos page") { Button("Open") { NotchModel.shared.open(.projects) } }
        }
        Card(title: "Obsidian", note: "Shows the open tasks in your notes, the lines that start with - [ ]. Ticking one here ticks it in the note. Nothing leaves this Mac.") {
            if p.s.vault.isEmpty {
                ForEach(vaults, id: \.self) { v in Row(title: name(v), note: (v as NSString).abbreviatingWithTildeInPath) { Button("Connect") { p.s.vault = v } } }
                Row(title: vaults.isEmpty ? "Connect a vault" : "Another vault") { Button("Choose folder") { choosing = true } }
            } else {
                let n = x.notes.reduce(0) { $0 + ($1.steps?.count ?? 0) }
                Row(title: name(p.s.vault), note: x.vaultGone ? "Trapdoor can't open this folder. It may have moved, or macOS may be blocking it in System Settings, Privacy & Security, Files & Folders." : n == 0 ? "No open tasks found." : "\(n) open \(n == 1 ? "task" : "tasks")") { Button("Disconnect") { p.s.vault = "" } }
                Pick(title: "Make a list for each", note: "Area uses the area property in your notes, or the top folder if you don't have one. Neuralux, the 3D brain for Obsidian, groups notes the same way.", v: $p.s.vaultGroup, all: VaultGroup.allCases.map { ($0, $0.rawValue) })
                Row(title: "Folders to leave out", note: "Separate them with commas.") { TextField("None", text: $p.s.vaultSkip).textFieldStyle(.roundedBorder).frame(width: 190) }
                Text("Shows the \(Vault.most) most recently edited lists.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .onAppear { vaults = Vault.known() }
        .onChange(of: [p.s.vault, p.s.vaultGroup.rawValue, p.s.vaultSkip]) { _, _ in x.readVault() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { p.s.vault = u.path } }
        Card(title: "Claude Code", note: "For people who use Claude Code. Shows the last recap, the next step and unanswered questions from each project you worked on in the past two weeks. Trapdoor only reads those chats, and nothing leaves this Mac.") {
            Switch(title: "Show my Claude Code projects", on: $p.s.readClaude).onChange(of: p.s.readClaude) { _, _ in x.refresh() }
            if p.s.readClaude {
                Switch(title: "Show what needs you", on: $p.s.showNeeds)
                Pick(title: "Refresh every", v: $p.s.projectMinutes, all: [5, 10, 20, 60].map { ($0, "\($0) minutes") })
                Row(title: "Refresh now") { Button(x.busy ? "Reading" : "Refresh") { x.refresh() }.disabled(x.busy) }
            }
        }
        if p.s.readClaude, !x.found.isEmpty {
            Card(title: "Projects to show") { ForEach(x.found) { k in Switch(title: k.name, on: Binding(get: { !p.s.hiddenProjects.contains(k.id) }, set: { v in if v { p.s.hiddenProjects.removeAll { $0 == k.id } } else { p.s.hiddenProjects.append(k.id) } })) } }
        }
    }
}
