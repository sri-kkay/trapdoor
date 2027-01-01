import SwiftUI

// MARK: Focus

/// A drum you spin with the trackpad, a mouse wheel or a drag, like the iPhone timer.
struct Wheel: View {
    @Binding var value: Int
    var count: Int, unit: String
    @State private var pos = 0.0
    @State private var start: Double?
    @State private var settle: Task<Void, Never>?
    private let row: CGFloat = 30
    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    let d = Double(i) - pos, a = d * 24
                    Text("\(i)").font(.system(size: 24, weight: .semibold)).monospacedDigit()
                        .rotation3DEffect(.degrees(-a), axis: (1, 0, 0), perspective: 0.5)
                        .offset(y: sin(a * .pi / 180) * 74).opacity(abs(a) < 88 ? pow(cos(a * .pi / 180), 2.2) : 0)
                }
            }
            .frame(width: 50, height: 146).clipped().contentShape(Rectangle())
            .background(Scroll { dy, ended in if ended { snap(0) } else { move(pos - dy / row) ; snap(0.14) } })
            .gesture(DragGesture(minimumDistance: 1).onChanged { g in if start == nil { start = pos }; settle?.cancel(); move(start! - g.translation.height / row) }
                .onEnded { g in let to = (start ?? pos) - g.predictedEndTranslation.height / row; start = nil; land(to) })
            Text(unit).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
        }
        .onAppear { pos = Double(value) }
        .onChange(of: value) { _, v in if Int(pos.rounded()) != v { withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) { pos = Double(v) } } }
        .accessibilityElement().accessibilityLabel(unit).accessibilityValue("\(value)").accessibilityAdjustableAction { land(Double(value) + ($0 == .increment ? 1 : -1)) }
    }
    private func move(_ p: Double) { pos = min(Double(count - 1) + 0.4, max(-0.4, p)); let v = min(count - 1, max(0, Int(pos.rounded()))); if v != value { value = v; tap() } }
    private func land(_ p: Double) { let v = min(count - 1, max(0, Int(p.rounded()))); withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { pos = Double(v) }; value = v; tap() }
    private func snap(_ after: Double) { settle?.cancel(); settle = Task { try? await Task.sleep(for: .seconds(after)); if !Task.isCancelled { land(pos) } } }
}

struct Scroll: NSViewRepresentable {
    var act: (CGFloat, Bool) -> Void
    final class V: NSView {
        var act: ((CGFloat, Bool) -> Void)?
        override func scrollWheel(with e: NSEvent) { let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 15; if abs(d) > 0 { act?(d, false) } }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.act = act; return v }
    func updateNSView(_ v: V, context: Context) { v.act = act }
}

struct FocusPage: View {
    @ObservedObject var f = Focus.shared
    @EnvironmentObject var prefs: Prefs
    @State private var h = 0
    @State private var m = 30
    var body: some View {
        let s = prefs.s, all = h * 60 + m
        HStack(spacing: 30) {
            if f.active {
                FocusRing(size: 168)
                VStack(alignment: .leading, spacing: 14) {
                    what
                    HStack(spacing: 8) {
                        Button { f.add(5) } label: { Chip(text: "5 more minutes") }.buttonStyle(Press())
                        if !s.strict { Button { f.stopEarly() } label: { Chip(text: "End now", on: true, tint: .red.opacity(0.75)) }.buttonStyle(Press()) }
                    }
                    if s.strict { Text("Strict mode is on, so this runs to the end.").font(.system(size: 11)).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 4) { Wheel(value: $h, count: 13, unit: "hr"); Wheel(value: $m, count: 60, unit: "min") }
                    .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.09)).frame(height: 34).padding(.horizontal, -10) }
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 6) { ForEach(Array(s.presets.prefix(5)), id: \.self) { p in Button { h = p / 60; m = p % 60; tap() } label: { Chip(text: short(p), on: all == p) }.buttonStyle(Press()) } }
                    what
                    Button { f.start(all) } label: { HStack(spacing: 7) { Image(systemName: "play.fill").font(.system(size: 11)); Text(all > 0 ? "Start \(short(all))" : "Pick a time") }.font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity).frame(height: 34).foregroundStyle(.black.opacity(0.85)).background(prefs.blend, in: Capsule()) }
                        .buttonStyle(Press()).disabled(all == 0).opacity(all == 0 ? 0.4 : 1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { h = s.lastMinutes / 60; m = s.lastMinutes % 60; f.checkShortcuts() }
    }
    private var what: some View {
        let s = prefs.s
        return VStack(alignment: .leading, spacing: 7) {
            line("app.dashed", s.apps.isEmpty ? "No apps blocked" : s.apps.prefix(3).map(\.name).joined(separator: ", ") + (s.apps.count > 3 ? " and \(s.apps.count - 3) more" : ""), true)
            line("globe", "\(s.sites.count) websites blocked", true)
            if s.dnd {
                if f.dndReady { line("moon.fill", "Do Not Disturb turns on", true) }
                else { Button { Focus.install() } label: { line("moon", "Set up Do Not Disturb: add two shortcuts", false) }.buttonStyle(Press()) }
            }
        }
    }
    private func line(_ i: String, _ t: String, _ ok: Bool) -> some View { HStack(spacing: 8) { Image(systemName: i).font(.system(size: 11)).frame(width: 15); Text(t).font(.system(size: 12, weight: .medium)).lineLimit(1) }.foregroundStyle(ok ? AnyShapeStyle(.white.opacity(0.75)) : AnyShapeStyle(prefs.accent)) }
}

// MARK: Shelf

struct ShelfPage: View {
    @ObservedObject var shelf = Shelf.shared
    @EnvironmentObject var model: NotchModel
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(model.dragging ? 0.7 : 0.22), style: .init(lineWidth: 1.5, dash: [7, 6]))
                if shelf.items.isEmpty {
                    VStack(spacing: 6) { Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(.secondary); Text(model.dragging ? "Drop it here" : "Shelf is empty").font(.system(size: 14, weight: .semibold)); Text("Drag files here to keep them handy.").font(.system(size: 12)).foregroundStyle(.secondary) }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(shelf.items) { ShelfCell(item: $0) } }.padding(.horizontal, 14) }
                }
            }.scaleEffect(model.dragging ? 1.015 : 1).animation(.spring(response: 0.35, dampingFraction: 0.55), value: model.dragging)
            if !shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Button { shelf.share() } label: { side("square.and.arrow.up", "AirDrop") }
                    Button { shelf.clear() } label: { side("xmark", "Clear") }
                }.buttonStyle(Press())
            }
        }
    }
    private func side(_ i: String, _ t: String) -> some View { VStack(spacing: 4) { Image(systemName: i).font(.system(size: 14, weight: .medium)); Text(t).font(.system(size: 10.5, weight: .medium)) }.frame(width: 62, height: 52).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
}

struct ShelfCell: View {
    var item: ShelfItem
    @State private var over = false
    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: item.thumb).resizable().aspectRatio(contentMode: .fit).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 6))
            Text(item.url.lastPathComponent).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle).frame(width: 76)
        }
        .padding(7).background(.white.opacity(over ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) { if over { Button { Shelf.shared.remove(item) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.hierarchical) }.buttonStyle(Press()).accessibilityLabel("Remove from shelf") } }
        .onHover { over = $0 }.onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }.help(item.url.lastPathComponent)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

// MARK: Clipboard

struct ClipboardPage: View {
    @ObservedObject var c = Clipboard.shared
    @EnvironmentObject var prefs: Prefs
    @State private var find = ""
    @State private var copied: UUID?
    var body: some View {
        let list = c.clips.filter { find.isEmpty || $0.title.localizedCaseInsensitiveContains(find) }.sorted { ($0.pinned ? 0 : 1, $1.at) < ($1.pinned ? 0 : 1, $0.at) }
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 7) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Search copies", text: $find).textFieldStyle(.plain) }.font(.system(size: 13)).padding(.horizontal, 11).frame(height: 30).background(.white.opacity(0.09), in: Capsule())
                Button { c.clear() } label: { Chip(text: "Clear") }.buttonStyle(Press())
            }
            if list.isEmpty { Spacer(); Text(!prefs.s.clipOn ? "Clipboard history is off in Settings" : find.isEmpty ? "Copy something and it shows up here" : "No copies match").font(.system(size: 13)).foregroundStyle(.secondary); Spacer() }
            else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(list) { x in
                            ClipRow(clip: x, copied: copied == x.id) { c.copy(x); withAnimation { copied = x.id }; Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation { if copied == x.id { copied = nil } } } }
                        }
                    }
                }.scrollIndicators(.never)
            }
        }
    }
}

struct ClipRow: View {
    var clip: Clip, copied: Bool, act: () -> Void
    @State private var over = false
    var body: some View {
        HStack(spacing: 11) {
            Button(action: act) {
                HStack(spacing: 11) {
                    Group {
                        if let d = clip.image, let i = NSImage(data: d) { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill).frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 6)) }
                        else { Image(systemName: clip.files != nil ? "doc" : URL(string: clip.title)?.host() != nil ? "link" : "text.alignleft").foregroundStyle(.secondary) }
                    }.frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(clip.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Text([clip.from, clip.at.formatted(.relative(presentation: .named))].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if copied { Text("Copied").font(.system(size: 11, weight: .semibold)).foregroundStyle(.green) }
                }.contentShape(Rectangle())
            }.buttonStyle(Press())
            if over || clip.pinned { Button { Clipboard.shared.pin(clip) } label: { Image(systemName: clip.pinned ? "pin.fill" : "pin") }.buttonStyle(Press()).accessibilityLabel("Pin") }
            if over { Button { Clipboard.shared.remove(clip) } label: { Image(systemName: "xmark") }.buttonStyle(Press()).accessibilityLabel("Remove") }
        }
        .font(.system(size: 12)).padding(.horizontal, 9).frame(height: 42).background(.white.opacity(over ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 11, style: .continuous)).onHover { over = $0 }
    }
}

// MARK: Notes

struct NotesPage: View {
    @EnvironmentObject var prefs: Prefs
    @AppStorage("note") private var note = ""
    @FocusState private var on: Bool
    var body: some View {
        TextEditor(text: $note).font(.system(size: 14)).scrollContentBackground(.hidden).scrollIndicators(.never).focused($on).padding(12).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .topLeading) { if note.isEmpty { Text("Write anything. It saves by itself. Or click the microphone and talk.").font(.system(size: 14)).foregroundStyle(.tertiary).padding(.horizontal, 17).padding(.vertical, 12).allowsHitTesting(false) } }
            .overlay(alignment: .bottomTrailing) { Button { Voice.shared.start(held: false) } label: { Image(systemName: "mic.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.black.opacity(0.85)).frame(width: 34, height: 34).background(prefs.blend, in: Circle()) }.buttonStyle(Press()).modifier(Lift()).padding(10).help("Voice note").accessibilityLabel("Voice note") }
            .onAppear { on = true }
    }
}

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
                    if list.contains(where: { !$0.mine }) { Text("Claude Code").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.top, 8) }
                    ForEach(list.filter { !$0.mine }) { side($0.name, p.steps($0).count, $0.id) }
                }
            }.scrollIndicators(.never).frame(width: 178)
            Group { if pick == Self.asks { needs } else if let x = list.first(where: { $0.id == pick }) ?? list.first { if x.mine { own(x) } else { chat(x) } } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(pick).transition(.melt(8, x: 14))
        }.onAppear { typing = .step }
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
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(prefs.blend)
                TextField("Add a to-do", text: $draft).textFieldStyle(.plain).focused($typing, equals: .step).onSubmit { p.add(draft, to: x.id); draft = ""; typing = .step }
            }.font(.system(size: 13)).padding(.horizontal, 11).frame(height: 34).background(.white.opacity(0.09), in: Capsule())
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

// MARK: Assistant

struct AssistantPage: View {
    @ObservedObject var a = Assistant.shared
    @EnvironmentObject var prefs: Prefs
    @FocusState private var on: Bool
    private let purple = Color(red: 0.68, green: 0.45, blue: 1)
    var body: some View {
        if !a.hasKey { VStack(spacing: 10) { message("key.fill", "Add your Claude API key", "It is kept in your Mac's Keychain."); Button { SettingsWindow.show(.assistant) } label: { Chip(text: "Open settings", on: true, tint: purple) }.buttonStyle(Press()) } }
        else {
            VStack(spacing: 10) {
                if !a.turns.isEmpty { chat }
                if let p = a.problem { Text(p).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.alert).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
                if a.turns.isEmpty { Spacer(minLength: 0) }
                HStack(alignment: .bottom, spacing: 10) {
                    if let s = a.shot {
                        Image(nsImage: s).resizable().aspectRatio(contentMode: .fill).frame(width: a.turns.isEmpty ? 104 : 54, height: a.turns.isEmpty ? 66 : 36).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(.white.opacity(0.2)))
                            .overlay(alignment: .topTrailing) { Button { withAnimation { a.drop() } } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7)) }.buttonStyle(Press()).offset(x: 5, y: -5).accessibilityLabel("Remove screenshot") }.transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField(a.shot == nil ? "Ask anything" : "Ask about your screen", text: $a.draft, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(.system(size: 14)).focused($on).onSubmit { a.ask(); on = true }.padding(.vertical, 9)
                        if !a.turns.isEmpty { Button { a.clear() } label: { Image(systemName: "square.and.pencil").font(.system(size: 14)).frame(width: 26, height: 34) }.buttonStyle(Press()).help("Start over").accessibilityLabel("Start over") }
                        Button { a.capture() } label: { Image(systemName: "camera.viewfinder").font(.system(size: 15)).frame(width: 26, height: 34) }.buttonStyle(Press()).help("Take a new screenshot").accessibilityLabel("Take a new screenshot")
                        Button { a.busy ? a.stop() : a.ask() } label: { Image(systemName: a.busy ? "stop.fill" : "arrow.up").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26).background(purple, in: Circle()) }.buttonStyle(Press()).padding(.bottom, 4).accessibilityLabel(a.busy ? "Stop" : "Send")
                    }.padding(.leading, 15).padding(.trailing, 6).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }.onAppear { on = true }
        }
    }
    private func message(_ i: String, _ t: String, _ d: String) -> some View { VStack(spacing: 5) { Image(systemName: i).font(.system(size: 20)).foregroundStyle(purple); Text(t).font(.system(size: 14, weight: .semibold)); Text(d).font(.system(size: 12)).foregroundStyle(.secondary) } }
    private var chat: some View {
        ScrollViewReader { r in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(a.turns) { t in
                        if t.mine { Text(t.text).font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 7).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).frame(maxWidth: .infinity, alignment: .trailing) }
                        else if t.text.isEmpty { Image(systemName: "sparkle").foregroundStyle(purple).symbolEffect(.breathe).frame(height: 18) }
                        else { Text((try? AttributedString(markdown: t.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t.text)).font(.system(size: 13.5)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
            }.scrollIndicators(.never).onChange(of: a.turns.last?.text) { _, _ in r.scrollTo("end") }
        }
    }
}
