import SwiftUI
import IOKit.ps
import IOKit.pwr_mgt
import EventKit

// MARK: Battery

@MainActor final class Battery: ObservableObject {
    static let shared = Battery()
    @Published private(set) var level = 100
    @Published private(set) var charging = false
    @Published private(set) var plugged = false
    @Published private(set) var minutes: Int?
    private var warned = false, ready = false

    func start() {
        read()
        let src = IOPSNotificationCreateRunLoopSource({ _ in DispatchQueue.main.async { MainActor.assumeIsolated { Battery.shared.read() } } }, nil)?.takeRetainedValue()
        if let src { CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode) }
    }
    private func read() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef], let one = list.first,
              let d = IOPSGetPowerSourceDescription(blob, one)?.takeUnretainedValue() as? [String: Any] else { return }
        let was = plugged
        level = d[kIOPSCurrentCapacityKey] as? Int ?? 100
        charging = d[kIOPSIsChargingKey] as? Bool ?? false
        plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let m = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
        minutes = m > 0 ? m : nil
        let s = Prefs.shared.s
        if ready, s.peekBattery {
            if plugged != was { NotchModel.shared.show(Peek(icon: plugged ? "bolt.fill" : "battery.75percent", tint: plugged ? .green : .white, text: plugged ? "Charging" : "On battery", trailing: "\(level)%")) }
            else if !plugged, level <= s.lowBattery, !warned { warned = true; NotchModel.shared.show(Peek(icon: "battery.25percent", tint: .red, text: "Battery is low. Plug in soon.", trailing: "\(level)%"), seconds: 5) }
        }
        if level > s.lowBattery || plugged { warned = false }
        ready = true
        Caffeine.shared.review()
    }
    #if TESTING
    func pose() { level = 82; minutes = 372; plugged = false; charging = false }
    #endif
    var time: String? { minutes.map { $0 >= 60 ? "\($0 / 60)h" + ($0 % 60 >= 10 ? " \($0 % 60)m" : "") : "\($0)m" } }
    var tint: Color { level <= Prefs.shared.s.lowBattery && !plugged ? .red : charging || plugged ? Color(red: 0.36, green: 0.8, blue: 0.4) : .white }
}

// MARK: Caffeinate

/// What closing the lid does while Caffeinate is on.
enum LidMode: String, Codable, CaseIterable {
    case sleep, plugged, battery, always
    var title: String { switch self { case .sleep: "No, sleep as usual"; case .plugged: "Only while plugged in"; case .battery: "Until the battery gets low"; case .always: "Always" } }
    func holds(level: Int, plugged: Bool, limit: Int) -> Bool {
        switch self { case .sleep: false; case .plugged: plugged; case .battery: plugged || level > limit; case .always: true }
    }
}

/// macOS's own switch for "closing the lid sleeps the Mac". It needs no password, but it outlives the app, so a crash is tidied up at the next launch.
@MainActor enum Lid {
    private static let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
    private(set) static var held: Bool {
        get { UserDefaults.standard.bool(forKey: "lidHeld") }
        set { if newValue != held { UserDefaults.standard.set(newValue, forKey: "lidHeld") } }
    }
    static func hold(_ on: Bool) {
        guard on || held else { return }
        var v: UInt64 = on ? 1 : 0
        guard IOConnectCallScalarMethod(port, UInt32(kPMSetClamshellSleepState), &v, 1, nil, nil) == kIOReturnSuccess else { return }
        held = on
        if !on { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if !held, closed, !otherScreen { IOPMSleepSystem(port) } } }   // the lid is already down, so closing it can no longer do this
    }
    private static var closed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain")); defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
    }
    private static var otherScreen: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n); return ids.prefix(Int(n)).contains { CGDisplayIsBuiltin($0) == 0 }
    }
}

@MainActor final class Caffeine: ObservableObject {
    static let shared = Caffeine()
    @Published private(set) var on = false
    private var ids: [IOPMAssertionID] = [], timer: Timer?, watch: Timer?
    func toggle() { on ? stop() : start() }
    func start() {
        guard !on else { return }
        let s = Prefs.shared.s
        for kind in [kIOPMAssertPreventUserIdleSystemSleep] + (s.caffeineDisplay ? [kIOPMAssertPreventUserIdleDisplaySleep] : []) {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(kind as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Trapdoor is keeping this Mac awake" as CFString, &id) == kIOReturnSuccess { ids.append(id) }
        }
        on = !ids.isEmpty; guard on else { return }
        review()
        watch = .scheduledTimer(withTimeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { Caffeine.shared.review() } }   // macOS can flip the lid switch back by itself
        if s.caffeineMinutes > 0 { timer = .scheduledTimer(withTimeInterval: Double(s.caffeineMinutes) * 60, repeats: false) { _ in MainActor.assumeIsolated { Caffeine.shared.stop() } } }
        tap(); if s.peekCaffeine { NotchModel.shared.show(Peek(icon: "cup.and.saucer.fill", tint: Prefs.shared.accent, text: Lid.held ? "Staying awake, lid closed too" : "Staying awake", trailing: "On")) }
    }
    func stop() {
        guard on else { return }
        ids.forEach { IOPMAssertionRelease($0) }; ids = []; timer?.invalidate(); watch?.invalidate(); on = false; review()
        tap(); if Prefs.shared.s.peekCaffeine { NotchModel.shared.show(Peek(icon: "cup.and.saucer", tint: .white, text: "Sleep is back to normal", trailing: "Off")) }
    }
    /// Holds or lets go of the lid, whenever Caffeinate, the battery or the setting changes.
    func review() {
        let s = Prefs.shared.s, b = Battery.shared
        Lid.hold(on && s.lidMode.holds(level: b.level, plugged: b.plugged, limit: s.lidLimit))
    }
}

// MARK: Weather (open-meteo.com: free, no account)

struct Hour: Identifiable, Equatable { var id: Date, temp: Int, code: Int, day: Bool }
@MainActor final class Weather: ObservableObject {
    static let shared = Weather()
    @Published private(set) var temp: Int?
    @Published private(set) var code = 0
    @Published private(set) var day = true
    @Published private(set) var high = 0
    @Published private(set) var low = 0
    @Published private(set) var wind = 0
    @Published private(set) var rain = 0
    @Published private(set) var humidity = 0
    @Published private(set) var feels = 0
    @Published private(set) var uv = 0
    @Published private(set) var sun: [Date] = []   // rise and set, today then tomorrow
    @Published private(set) var hours: [Hour] = []
    @Published private(set) var failed = false
    private var timer: Timer?
    #if TESTING
    func pose() {
        temp = 72; code = 1; day = true; high = 76; low = 61; wind = 6; rain = 5; humidity = 48; feels = 73; uv = 5
        let h = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
        hours = [(74, 0), (76, 0), (75, 1), (72, 2), (69, 3)].enumerated().map { Hour(id: h.addingTimeInterval(Double($0) * 3600), temp: $1.0, code: $1.1, day: true) }
    }
    #endif
    func start() { load(); timer = .scheduledTimer(withTimeInterval: 900, repeats: true) { _ in MainActor.assumeIsolated { Weather.shared.load() } } }
    func load() { Task { await fetch() } }
    private func fetch() async {
        let s = Prefs.shared.s
        let q = "latitude=\(s.lat)&longitude=\(s.lon)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day&hourly=temperature_2m,weather_code,is_day,precipitation_probability&daily=temperature_2m_max,temperature_2m_min,uv_index_max,sunrise,sunset&forecast_days=2&timeformat=unixtime&timezone=auto"
            + (s.fahrenheit ? "&temperature_unit=fahrenheit&wind_speed_unit=mph" : "")
        guard let u = URL(string: "https://api.open-meteo.com/v1/forecast?" + q), let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let c = j["current"] as? [String: Any], let h = j["hourly"] as? [String: Any], let dd = j["daily"] as? [String: Any] else { failed = temp == nil; return }
        func n(_ x: Any?) -> Int { Int(((x as? NSNumber)?.doubleValue ?? 0).rounded()) }
        temp = n(c["temperature_2m"]); code = n(c["weather_code"]); day = n(c["is_day"]) == 1; wind = n(c["wind_speed_10m"]); humidity = n(c["relative_humidity_2m"])
        high = n((dd["temperature_2m_max"] as? [Any])?.first); low = n((dd["temperature_2m_min"] as? [Any])?.first)
        feels = n(c["apparent_temperature"]); uv = n((dd["uv_index_max"] as? [Any])?.first)
        sun = ((dd["sunrise"] as? [NSNumber] ?? []) + (dd["sunset"] as? [NSNumber] ?? [])).map { Date(timeIntervalSince1970: $0.doubleValue) }.sorted()
        let t = h["time"] as? [NSNumber] ?? [], temps = h["temperature_2m"] as? [Any] ?? [], codes = h["weather_code"] as? [Any] ?? [], days = h["is_day"] as? [Any] ?? [], pops = h["precipitation_probability"] as? [Any] ?? []
        let from = t.firstIndex { $0.doubleValue > Date().timeIntervalSince1970 } ?? 0
        rain = pops.indices.contains(max(0, from - 1)) ? n(pops[max(0, from - 1)]) : 0
        hours = (from..<min(from + 5, t.count)).filter { temps.indices.contains($0) && codes.indices.contains($0) && days.indices.contains($0) }.map { Hour(id: Date(timeIntervalSince1970: t[$0].doubleValue), temp: n(temps[$0]), code: n(codes[$0]), day: n(days[$0]) == 1) }
        failed = false
    }
    nonisolated static func icon(_ c: Int, _ day: Bool) -> String {
        switch c {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"; case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"; case 3: "cloud.fill"; case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"; case 61...67, 80...82: "cloud.rain.fill"; case 71...77, 85, 86: "cloud.snow.fill"; case 95...99: "cloud.bolt.rain.fill"; default: "cloud.fill"
        }
    }
    nonisolated static func words(_ c: Int) -> String {
        switch c {
        case 0: "Clear"; case 1: "Mostly clear"; case 2: "Partly cloudy"; case 3: "Cloudy"; case 45, 48: "Fog"; case 51...57: "Drizzle"
        case 61...67: "Rain"; case 71...77, 85, 86: "Snow"; case 80...82: "Showers"; case 95...99: "Thunderstorm"; default: "Cloudy"
        }
    }
    struct Place: Identifiable { var id: String { name }; var name: String, lat: Double, lon: Double }
    static func search(_ q: String) async -> [Place] {
        guard var u = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        u.queryItems = [.init(name: "name", value: q), .init(name: "count", value: "6")]
        guard let url = u.url, let (d, _) = try? await URLSession.shared.data(from: url), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return (j["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let n = r["name"] as? String, let a = r["latitude"] as? Double, let o = r["longitude"] as? Double else { return nil }
            return Place(name: [n, r["admin1"] as? String ?? r["country"] as? String].compactMap { $0 }.joined(separator: ", "), lat: a, lon: o)
        }
    }
}

// MARK: Calendar

@MainActor final class Agenda: ObservableObject {
    static let shared = Agenda()
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var soon: Meeting?      // the call to show in the notch
    @Published private(set) var soonIn = ""
    private var calls: [Meeting] = [], hidden: Set<String> = [], warned: Set<String> = [], timer: Timer?, loaded = Date.distantPast
    private let store = EKEventStore()
    func start() {
        load()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Agenda.shared.load() } }
        timer = .scheduledTimer(withTimeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { Agenda.shared.tick() } }
    }
    nonisolated static func meeting(_ e: EKEvent) -> Meeting? {
        guard !e.isAllDay, e.status != .canceled, e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined, let u = Meeting.link(in: [e.url?.absoluteString, e.location, e.notes]) else { return nil }
        return Meeting(id: (e.eventIdentifier ?? "") + "\(e.startDate.timeIntervalSince1970)", title: e.title ?? "Meeting", start: e.startDate, end: e.endDate, link: u)
    }
    private func tick() {
        if loaded.timeIntervalSinceNow < -300 { load() }
        let now = Date(), s = Prefs.shared.s
        let m = s.liveMeetings ? calls.first { !hidden.contains($0.id) && $0.isSoon(now, s.meetingLead) } : nil
        if soonIn != m?.countdown(now) ?? "" { withAnimation(Prefs.shared.peek) { soonIn = m?.countdown(now) ?? "" } }
        if soon != m { soon = m }
        if let m, m.start.timeIntervalSince(now) <= 60, warned.insert(m.id).inserted { NotchModel.shared.show(Peek(icon: "video.fill", tint: .green, text: m.title, trailing: soonIn), seconds: 6) }
    }
    func join(_ m: Meeting) { NSWorkspace.shared.open(m.link); hidden.insert(m.id); tick(); NotchModel.shared.pinned = false; NotchModel.shared.close() }
    func dismiss() { if let m = soon { hidden.insert(m.id); tick() } }
    #if TESTING
    func demo() { calls = [Meeting(id: "demo\(Date().timeIntervalSince1970)", title: "Design review", start: Date(timeIntervalSinceNow: 235), end: Date(timeIntervalSinceNow: 2000), link: URL(string: "https://meet.google.com/abc-defg-hij")!)]; loaded = Date(); tick() }
    #endif
    func ask() { Task { _ = try? await store.requestFullAccessToEvents(); status = EKEventStore.authorizationStatus(for: .event); load() } }
    func load() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard status == .fullAccess else { return }
        let now = Date(), end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now))!
        let all = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil)).sorted { $0.startDate < $1.startDate }
        events = Array(all.prefix(3)); calls = all.compactMap(Self.meeting); loaded = now; tick()
    }
}

// MARK: Mac stats

@MainActor final class Stats: ObservableObject {
    static let shared = Stats()
    @Published private(set) var cpu = 0.0
    @Published private(set) var memory = 0.0
    @Published private(set) var disk = 0.0
    private var last: (Double, Double)?
    func read() {
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
        if ok == KERN_SUCCESS {
            let t = info.cpu_ticks, used = Double(t.0) + Double(t.1) + Double(t.3), all = used + Double(t.2)
            if let l = last, all > l.1 { cpu = (used - l.0) / (all - l.1) }
            last = (used, all)
        }
        var vm = vm_statistics64(), c = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let fine = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &c) } }
        if fine == KERN_SUCCESS { memory = Double(UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory) }
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]), let t = v.volumeTotalCapacity, let a = v.volumeAvailableCapacityForImportantUsage, t > 0 { disk = 1 - Double(a) / Double(t) }
    }
}
