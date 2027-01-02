import SwiftUI

/// The opened notch: a row of buttons level with the camera housing, then the current page.
struct OpenNotch: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let s = prefs.s
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if model.page == .home { ForEach(s.left.filter { !model.locked || $0 == .battery }) { NotchButtonView(kind: $0) } }
                else {
                    Button { model.go(.home) } label: { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).frame(width: 26, height: 26).background(.white.opacity(0.1), in: Circle()).overlay(Circle().stroke(.white.opacity(0.12))) }
                        .buttonStyle(Press()).accessibilityLabel("Back")
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).padding(.leading, 4)
                }
                Spacer(minLength: model.hole.width + 12)
                ForEach(s.right.filter { !model.locked || $0 == .battery }) { NotchButtonView(kind: $0) }
            }
            .padding(.horizontal, 10).frame(height: 33)
            ZStack {
                switch model.page {
                case .home: HomePage(); case .projects: ProjectsPage(); case .focus: FocusPage(); case .shelf: ShelfPage()
                case .clipboard: ClipboardPage(); case .notes: NotesPage(); case .assistant: AssistantPage()
                }
            }
            .id(model.page)
            .transition(.asymmetric(insertion: .melt(14, x: model.forward ? 50 : -50), removal: .melt(14, x: model.forward ? -50 : 50)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 16)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { list in
            guard !model.locked else { return false }
            // The drag itself holds the real file paths. The providers are only a fallback.
            let direct = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            if direct.isEmpty { for p in list { _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in Shelf.shared.add([u]) } } } } }
            else { Shelf.shared.add(direct) }
            model.dragging = false
            model.go(.shelf)
            return true
        }
    }
    private var title: String { switch model.page { case .home: ""; case .projects: "To-dos"; case .focus: "Focus"; case .shelf: "Shelf"; case .clipboard: "Clipboard"; case .notes: "Notes"; case .assistant: "Assistant" } }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed ? 0.88 : 1).opacity(configuration.isPressed ? 0.7 : 1).animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed) }
}
struct Lift: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View { content.scaleEffect(over ? 1.1 : 1).animation(.spring(response: 0.3, dampingFraction: 0.55), value: over).onHover { over = $0 } }
}
struct Chip: View {
    var text: String, on = false, tint: Color? = nil
    @EnvironmentObject var prefs: Prefs
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)).monospacedDigit().padding(.horizontal, 10).frame(height: 26).background(on ? (tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(prefs.blend)) : AnyShapeStyle(.white.opacity(0.12)), in: Capsule()) }
}

struct NotchButtonView: View {
    var kind: NotchButton
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var battery = Battery.shared
    @ObservedObject var caffeine = Caffeine.shared
    @ObservedObject var shelf = Shelf.shared
    @ObservedObject var projects = Projects.shared
    var body: some View {
        if kind == .battery {
            HStack(spacing: 5) {
                if prefs.s.batteryTime, let t = battery.time { Text(t).font(.system(size: 11.5, weight: .semibold)) }
                BatteryPill(height: 14)
            }.padding(.horizontal, 5).accessibilityElement().accessibilityLabel("Battery \(battery.level) percent")
        } else {
            Button(action: act) {
                Image(systemName: symbol).font(.system(size: 13.5, weight: .medium)).foregroundStyle(tint).frame(width: 30, height: 28)
                    .overlay(alignment: .topTrailing) { if badge > 0 { Text("\(min(badge, 99))").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.black.opacity(0.85)).padding(.horizontal, 3.5).frame(height: 12).background(prefs.blend, in: Capsule()).offset(x: -1, y: 1) } }
            }.buttonStyle(Press()).modifier(Lift()).help(kind.title).accessibilityLabel(kind.title)
        }
    }
    private var badge: Int { kind == .shelf ? shelf.items.count : 0 }
    private var symbol: String { switch kind { case .caffeine where caffeine.on: "cup.and.saucer.fill"; case .pin where model.pinned: "pin.fill"; default: kind.icon } }
    private var tint: AnyShapeStyle {
        switch kind { case .assistant: AnyShapeStyle(Color(red: 0.68, green: 0.45, blue: 1)); case .caffeine where caffeine.on, .pin where model.pinned, .focus where Focus.shared.active: AnyShapeStyle(prefs.blend); default: AnyShapeStyle(.white.opacity(0.85)) }
    }
    private func act() {
        switch kind {
        case .settings: SettingsWindow.show(); case .shelf: model.go(.shelf); case .clipboard: model.go(.clipboard); case .projects: model.go(.projects); case .focus: model.go(.focus)
        case .notes: model.go(.notes); case .assistant: model.go(.assistant); case .caffeine: caffeine.toggle(); case .pin: model.pinned.toggle(); tap(); case .battery: break
        }
    }
}

struct BatteryPill: View {
    @ObservedObject var b = Battery.shared
    var height: CGFloat
    var body: some View {
        let w = height * 2
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.32).fill(.white.opacity(0.25))
                RoundedRectangle(cornerRadius: height * 0.32).fill(b.tint).frame(width: max(height * 0.5, w * CGFloat(b.level) / 100))
                HStack(spacing: 0) { if b.plugged { Image(systemName: "bolt.fill").font(.system(size: height * 0.5)) }; Text("\(b.level)").font(.system(size: height * 0.66, weight: .bold)) }.foregroundStyle(.black.opacity(0.85)).frame(maxWidth: .infinity)
            }.frame(width: w, height: height)
            Capsule().fill(.white.opacity(0.4)).frame(width: 1.5, height: height * 0.35)
        }
    }
}

// MARK: Home

struct HomePage: View {
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var model: NotchModel
    var body: some View {
        let s = prefs.s
        VStack(spacing: 8) {
        if model.meetings { MeetingBar().allowsHitTesting(!model.locked) }
        HStack(spacing: 0) {
            if s.widgets.isEmpty { Text("Add widgets in Settings").foregroundStyle(.secondary) }
            ForEach(Array(model.widgets.enumerated()), id: \.element) { i, w in
                if i > 0 { Group { if s.dividers { Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 12) } else { Color.clear } }.frame(width: 26) }
                WidgetView(kind: w, tall: s.homeSize == .tall).frame(width: w.width(s)).frame(maxHeight: .infinity)
                    .allowsHitTesting(!model.locked || w == .album || w == .player)   // when locked, only the music buttons work
            }
        }
        }
    }
}

struct WidgetView: View {
    var kind: WidgetKind, tall: Bool
    var body: some View {
        switch kind {
        case .projects: ProjectsWidget(rows: tall ? 4 : 2); case .album: if tall { AlbumWidget() } else { PlayerWidget() }; case .player: PlayerWidget(); case .weather: WeatherWidget(tall: tall)
        case .calendar: CalendarWidget(tall: tall); case .focus: FocusWidget(tall: tall); case .battery: BatteryWidget(); case .stats: StatsWidget(); case .notes: NotesWidget(); case .clipboard: ClipsWidget(rows: tall ? 5 : 3)
        }
    }
}

/// A large square cover in the middle with the lyric underneath.
struct AlbumWidget: View {
    @ObservedObject var music = Music.shared
    @EnvironmentObject var prefs: Prefs
    @State private var over = false
    var body: some View {
        let s = prefs.s
        VStack(spacing: 6) {
            ZStack {
                if s.coverGlow, let a = music.art { Image(nsImage: a).resizable().frame(width: s.coverSize, height: s.coverSize).blur(radius: 22).opacity(music.playing ? 0.55 : 0.2) }
                Cover(size: s.coverSize, radius: s.coverRadius).scaleEffect(music.playing ? 1 : 0.94).onTapGesture(count: 2) { music.reveal() }
                if over, music.track != nil {
                    RoundedRectangle(cornerRadius: s.coverRadius, style: .continuous).fill(.black.opacity(0.45)).frame(width: s.coverSize, height: s.coverSize).onTapGesture(count: 2) { music.reveal() }   // behind the buttons: around them, it held up their bounce
                    VStack(spacing: 10) { Controls(size: 17); Scrubber().frame(width: s.coverSize - 26) }.transition(.opacity)
                }
            }
            .frame(width: s.coverSize, height: s.coverSize)
            .onHover { h in withAnimation(.easeOut(duration: 0.18)) { over = h } }
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: music.playing)
            if let t = music.track {
                VStack(spacing: 1) {
                    Text(t.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 0.4)) { c in
                        let l = music.lyric(c.date)
                        Text(l.map { $0.isEmpty ? "♪" : $0 } ?? t.artist).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(2).multilineTextAlignment(.center)
                            .id(l).transition(.melt(5)).animation(.easeInOut(duration: 0.3), value: l)
                    }.frame(height: 27, alignment: .top)
                }
            } else { Text(music.denied ? "Allow Trapdoor to control your music app in Privacy, Automation" : "Play something in Spotify or Apple Music").font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
    }
}

struct Controls: View {
    @ObservedObject var music = Music.shared
    var size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.95) {
            Button { music.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: size * 0.82)) }.accessibilityLabel("Previous")
            Button { music.toggle() } label: { Image(systemName: music.playing ? "pause.fill" : "play.fill").font(.system(size: size * 1.25)).contentTransition(.symbolEffect(.replace)).frame(width: size * 1.5, height: size * 1.5) }.accessibilityLabel(music.playing ? "Pause" : "Play")
            Button { music.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: size * 0.82)) }.accessibilityLabel("Next")
        }.buttonStyle(Press())
    }
}

struct Scrubber: View {
    @ObservedObject var music = Music.shared
    @State private var drag: Double?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { c in
            GeometryReader { g in
                let f = drag ?? (music.track.map { $0.length > 0 ? music.position(c.date) / $0.length : 0 } ?? 0)
                ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.25)); Capsule().fill(.white).frame(width: max(4, g.size.width * f)) }
                    .frame(height: drag == nil ? 4 : 7).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag = min(1, max(0, $0.location.x / g.size.width)) }.onEnded { _ in if let d = drag { music.seek(d) }; drag = nil })
            }.frame(height: 12)
        }.accessibilityLabel("Playback position")
    }
}

struct PlayerWidget: View {
    @ObservedObject var music = Music.shared
    var body: some View {
        HStack(spacing: 14) {
            Cover(size: 96, radius: 22).shadow(color: music.tint.opacity(0.5), radius: 10).onTapGesture { music.reveal() }
            VStack(alignment: .leading, spacing: 3) {
                Text(music.track?.title ?? "Nothing playing").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(music.track?.artist ?? "Spotify or Apple Music").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0); Scrubber(); Controls(size: 15)
            }.frame(height: 96)
        }
    }
}

struct ProjectsWidget: View {
    @ObservedObject var p = Projects.shared
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var prefs: Prefs
    var rows: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { model.go(.projects) } label: {
                HStack { Text("Next steps").font(.system(size: 15, weight: .semibold)); Spacer(); if !p.needs.isEmpty { Text(p.needs.count == 1 ? "1 needs you" : "\(p.needs.count) need you").font(.system(size: 11, weight: .semibold)).foregroundStyle(prefs.blend) }; Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) }
            }.buttonStyle(Press())
            if p.next.isEmpty { Text("All clear. Click to add a to-do.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(p.next.prefix(rows)) { StepRow(step: $0, lines: 1) }
            Spacer(minLength: 0)
        }.padding(.top, 4)
    }
}

struct StepRow: View {
    var step: Todo, lines = 2, named = true
    @ObservedObject var p = Projects.shared
    @EnvironmentObject var prefs: Prefs
    @State private var done = false
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                if step.repeats == true { if let l = step.link { NSWorkspace.shared.open(l) }; return }   // Obsidian has to make the next one
                withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { done = true }
                Task { try? await Task.sleep(for: .milliseconds(450)); withAnimation(prefs.page) { if !p.tick(step.id) { done = false } } }
            } label: { Image(systemName: done ? "checkmark.circle.fill" : step.repeats == true ? "arrow.triangle.2.circlepath.circle" : "circle").font(.system(size: 14)).foregroundStyle(done ? .green : .white.opacity(0.4)) }.buttonStyle(Press()).accessibilityLabel(step.repeats == true ? "Open in Obsidian" : "Mark done").help(step.repeats == true ? "Repeats, so tick it in Obsidian" : "Mark done")
            Button { if let l = step.link { NSWorkspace.shared.open(l) } } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(step.text).font(.system(size: 12, weight: .medium)).lineLimit(lines).strikethrough(done).multilineTextAlignment(.leading)
                    if named || !step.time.isEmpty { Text([named ? step.name : "", step.label].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(Press()).help(step.text)
        }.opacity(done ? 0.5 : 1)
    }
}

struct WeatherWidget: View {
    @ObservedObject var w = Weather.shared
    @EnvironmentObject var prefs: Prefs
    var tall: Bool
    var body: some View {
        if let t = w.temp {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: Weather.icon(w.code, w.day)).symbolRenderingMode(.multicolor).font(.system(size: 34))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(t)°").font(.system(size: 36, weight: .bold)).contentTransition(.numericText())
                        Text(prefs.s.city.split(separator: ",").first.map(String.init) ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(Weather.words(w.code)).font(.system(size: 11)).foregroundStyle(.secondary)
                        if !tall { credit }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 5) { small("wind", "\(w.wind)"); small("drop.fill", "\(w.rain)%"); small("humidity", "\(w.humidity)%") }
                }
                if tall {
                    HStack(spacing: 0) {
                        ForEach(w.hours) { h in
                            VStack(spacing: 5) {
                                Text(h.id, format: .dateTime.hour(.defaultDigits(amPM: .narrow))).font(.system(size: 10)).foregroundStyle(.secondary)
                                Image(systemName: Weather.icon(h.code, h.day)).symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 15)
                                Text("\(h.temp)°").font(.system(size: 11.5, weight: .semibold))
                            }.frame(maxWidth: .infinity)
                        }
                    }
                    HStack(spacing: 10) { Text("High \(w.high)°, low \(w.low)°").font(.system(size: 10.5)).foregroundStyle(.secondary); credit }
                }
            }
        } else { Text(w.failed ? "Weather is offline" : "Loading weather").font(.system(size: 12)).foregroundStyle(.secondary) }
    }
    /// Open-Meteo's license (CC BY 4.0) asks for this link wherever its data shows.
    private var credit: some View { Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.system(size: 9.5)).foregroundStyle(.secondary).help("Weather data by Open-Meteo.com") }
    private func small(_ i: String, _ t: String) -> some View { HStack(spacing: 4) { Image(systemName: i).font(.system(size: 9)).foregroundStyle(.secondary); Text(t).font(.system(size: 11, weight: .semibold)) } }
}

struct CalendarWidget: View {
    @ObservedObject var a = Agenda.shared
    @EnvironmentObject var prefs: Prefs
    var tall: Bool
    var body: some View {
        let now = Date(), c = Calendar.current
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(now, format: .dateTime.month(.abbreviated)).font(.system(size: 22, weight: .bold)); Spacer()
                ForEach(-1..<4) { d in
                    let day = c.date(byAdding: .day, value: d, to: now)!
                    VStack(spacing: 2) { Text(day, format: .dateTime.weekday(.narrow)).font(.system(size: 9.5, weight: .semibold)); Text(day, format: .dateTime.day()).font(.system(size: d == 0 ? 17 : 13, weight: .bold)) }
                        .foregroundStyle(d == 0 ? prefs.accent : .white.opacity(d < 0 ? 0.35 : 0.6)).frame(width: 29)
                }
            }
            if a.status != .fullAccess { Button { a.ask() } label: { Chip(text: "Allow calendar") }.buttonStyle(Press()) }
            else if a.events.isEmpty { Text("Nothing today or tomorrow").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(a.events.prefix(tall ? 3 : 1), id: \.eventIdentifier) { e in
                HStack(spacing: 7) {
                    Circle().fill(Color(nsColor: e.calendar.color)).frame(width: 6, height: 6)
                    Text(e.title ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1); Spacer(minLength: 4)
                    Text(e.isAllDay ? "All day" : e.startDate.formatted(date: .omitted, time: .shortened)).font(.system(size: 11)).foregroundStyle(.secondary)
                    if let m = Agenda.meeting(e) { Button { a.join(m) } label: { Image(systemName: "video.fill").font(.system(size: 10)).foregroundStyle(.green).frame(width: 22, height: 18).background(.white.opacity(0.12), in: Capsule()) }.buttonStyle(Press()).help("Join the call").accessibilityLabel("Join \(m.title)") }
                }
            }
        }.onAppear { a.load() }
    }
}

func short(_ m: Int) -> String { m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }

struct FocusWidget: View {
    @ObservedObject var f = Focus.shared
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var model: NotchModel
    var tall: Bool
    var body: some View {
        VStack(spacing: 11) {
            if f.active { Button { model.go(.focus) } label: { FocusRing(size: tall ? 132 : 92) }.buttonStyle(Press()) }
            else {
                Button { model.go(.focus) } label: { HStack { Image(systemName: "moon.fill").foregroundStyle(prefs.blend); Text("Focus").fontWeight(.semibold); Spacer(); Image(systemName: "slider.horizontal.3").font(.system(size: 11)).foregroundStyle(.secondary) }.font(.system(size: 15)) }.buttonStyle(Press())
                LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 7), count: 3), spacing: 7) {
                    ForEach(Array(prefs.s.presets.prefix(tall ? 9 : 6)), id: \.self) { m in
                        Button { f.start(m) } label: { Text(short(m)).font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).frame(height: 28).foregroundStyle(prefs.accent).background(prefs.blend.opacity(0.16), in: Capsule()).overlay(Capsule().strokeBorder(prefs.blend.opacity(0.55))) }.buttonStyle(Press()).accessibilityLabel("Focus for \(short(m))")
                    }
                }
                if tall { Text("Blocks \(prefs.s.apps.count) apps and \(prefs.s.sites.count) sites").font(.system(size: 10.5)).foregroundStyle(.secondary) }
            }
        }
    }
}

struct FocusRing: View {
    @ObservedObject var f = Focus.shared
    @EnvironmentObject var prefs: Prefs
    var size: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: size * 0.06)
            Circle().trim(from: 0, to: 1 - f.progress).stroke(prefs.blend, style: .init(lineWidth: size * 0.06, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 1), value: f.progress)
            VStack(spacing: 1) {
                Text(f.clock).font(.system(size: size * 0.2, weight: .bold)).monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.default, value: f.clock)
                if let e = f.end, size > 100 { Text("until \(e.formatted(date: .omitted, time: .shortened))").font(.system(size: 10.5)).foregroundStyle(.secondary) }
            }
        }.frame(width: size, height: size).padding(4)
    }
}

struct BatteryWidget: View {
    @ObservedObject var b = Battery.shared
    @ObservedObject var pods = Pods.shared
    var body: some View { VStack(spacing: 9) { Text("\(b.level)%").font(.system(size: 30, weight: .bold)); BatteryPill(height: 20); Text(b.plugged ? (b.charging ? b.time.map { "Full in \($0)" } ?? "Charging" : "Plugged in") : b.time.map { "\($0) left" } ?? "On battery").font(.system(size: 11)).foregroundStyle(.secondary); if let p = pods.now, let l = p.lowest { HStack(spacing: 5) { Image(systemName: p.icon); Text("\(l)%").fontWeight(.semibold) }.font(.system(size: 13)).padding(.top, 4).help(p.name + "  " + p.detail) } } }
}

struct StatsWidget: View {
    @ObservedObject var s = Stats.shared
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(spacing: 11) { row("CPU", s.cpu); row("Memory", s.memory); row("Disk", s.disk) }
            .task { while !Task.isCancelled { s.read(); try? await Task.sleep(for: .seconds(2)) } }
    }
    private func row(_ n: String, _ v: Double) -> some View {
        VStack(spacing: 4) {
            HStack { Text(n).foregroundStyle(.secondary); Spacer(); Text(v, format: .percent.precision(.fractionLength(0))).monospacedDigit() }.font(.system(size: 11.5, weight: .semibold))
            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.12)); Capsule().fill(v > 0.9 ? AnyShapeStyle(Color.alert) : AnyShapeStyle(prefs.blend)).frame(width: g.size.width * min(1, max(0, v))) } }.frame(height: 5).animation(.easeOut, value: v)
        }
    }
}

struct NotesWidget: View {
    @AppStorage("note") private var note = ""
    @EnvironmentObject var model: NotchModel
    var body: some View { Button { model.go(.notes) } label: { VStack(alignment: .leading, spacing: 6) { Text("Note").font(.system(size: 15, weight: .semibold)); Text(note.isEmpty ? "Click to write something down" : note).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading); Spacer(minLength: 0) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(Rectangle()) }.buttonStyle(Press()).padding(.top, 4) }
}

struct ClipsWidget: View {
    @ObservedObject var c = Clipboard.shared
    @EnvironmentObject var model: NotchModel
    var rows: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { model.go(.clipboard) } label: { Text("Recent copies").font(.system(size: 15, weight: .semibold)) }.buttonStyle(Press())
            if c.clips.isEmpty { Text("Nothing copied yet").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(c.clips.prefix(rows)) { x in Button { c.copy(x) } label: { Text(x.title).font(.system(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(Press()).help("Copy again") }
            Spacer(minLength: 0)
        }.padding(.top, 4)
    }
}
