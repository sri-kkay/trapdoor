import SwiftUI
import CoreAudio

// MARK: Volume, brightness and headphones

/// Shows volume and screen brightness in the resting notch when they change, and notices Bluetooth headphones connecting.
@MainActor final class Levels {
    static let shared = Levels()
    private var device = AudioObjectID(kAudioObjectUnknown), quietUntil = Date.distantPast, lastVolume = -1.0, lastMute = false
    private var wireless: Set<String> = []
    private static let virtualVolume = AudioObjectPropertySelector(0x766D7663)   // 'vmvc', the volume the keyboard keys change

    private static func at(_ s: AudioObjectPropertySelector, output: Bool = false) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: output ? kAudioDevicePropertyScopeOutput : kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
    private static func read<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ start: T) -> T? {
        var a = a, v = start, n = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &a) else { return nil }
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) } == noErr ? v : nil
    }
    private let volumeChanged: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { Levels.shared.volume() } }

    func start() {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = Self.at(kAudioHardwarePropertyDefaultOutputDevice), b = Self.at(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(sys, &a, .main) { _, _ in MainActor.assumeIsolated { Levels.shared.follow() } }
        AudioObjectAddPropertyListenerBlock(sys, &b, .main) { _, _ in MainActor.assumeIsolated { Levels.shared.headphones() } }
        follow(); wireless = Self.bluetooth()
        if !wireless.isEmpty { Pods.shared.read(wireless, announce: false) }
        Brightness.start()
    }
    /// Listens to whichever output is in use. Switching outputs changes the volume by itself, so that is not shown.
    private func follow() {
        quietUntil = Date(timeIntervalSinceNow: 1)
        var v = Self.at(Self.virtualVolume, output: true), m = Self.at(kAudioDevicePropertyMute, output: true)
        if device != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(device, &v, .main, volumeChanged); AudioObjectRemovePropertyListenerBlock(device, &m, .main, volumeChanged) }
        device = Self.read(AudioObjectID(kAudioObjectSystemObject), Self.at(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)) ?? AudioObjectID(kAudioObjectUnknown)
        guard device != kAudioObjectUnknown else { return }
        AudioObjectAddPropertyListenerBlock(device, &v, .main, volumeChanged); AudioObjectAddPropertyListenerBlock(device, &m, .main, volumeChanged)
        (lastVolume, lastMute) = now()
    }
    private func now() -> (Double, Bool) { (Double(Self.read(device, Self.at(Self.virtualVolume, output: true), Float32(0)) ?? 0), Self.read(device, Self.at(kAudioDevicePropertyMute, output: true), UInt32(0)) == 1) }
    private func volume() {
        let (v, m) = now()
        guard abs(v - lastVolume) > 0.001 || m != lastMute else { return }
        (lastVolume, lastMute) = (v, m)
        guard Prefs.shared.s.peekVolume, Date() > quietUntil else { return }
        let level = m ? 0 : v
        NotchModel.shared.show(Peek(icon: level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill", tint: .white, text: "Volume", trailing: m ? "Muted" : "\(Int((v * 100).rounded()))%", level: level), seconds: 1.5)
    }

    // MARK: Changing it, when Notchlux handles the keys
    private func settable(_ a: AudioObjectPropertyAddress) -> Bool { var a = a, yes = DarwinBoolean(false); return AudioObjectHasProperty(device, &a) && AudioObjectIsPropertySettable(device, &a, &yes) == noErr && yes.boolValue }
    private func write<T>(_ a: AudioObjectPropertyAddress, _ v: T) -> Bool { var a = a, v = v; return AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr }
    var canSet: Bool { Prefs.shared.s.peekVolume && settable(Self.at(Self.virtualVolume, output: true)) }
    var canMute: Bool { Prefs.shared.s.peekVolume && settable(Self.at(kAudioDevicePropertyMute, output: true)) }
    func nudge(up: Bool, fine: Bool) -> Bool {
        let (v, m) = now(), next = MediaKeys.step(v, up: up, fine: fine)
        if m, up, canMute { _ = write(Self.at(kAudioDevicePropertyMute, output: true), UInt32(0)) }
        guard write(Self.at(Self.virtualVolume, output: true), Float32(next)) else { return false }
        quietUntil = .distantPast; lastVolume = -1; volume()   // shown even at the top or bottom, where nothing changes
        return true
    }
    func toggleMute() -> Bool { guard write(Self.at(kAudioDevicePropertyMute, output: true), UInt32(now().1 ? 0 : 1)) else { return false }; quietUntil = .distantPast; volume(); return true }

    private static func bluetooth() -> Set<String> {
        var a = at(kAudioHardwarePropertyDevices), n = UInt32(0); let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return Set(ids.compactMap { id in
            let t = read(id, at(kAudioDevicePropertyTransportType), UInt32(0))
            guard t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE else { return nil }
            return read(id, at(kAudioObjectPropertyName), "" as CFString) as String?
        })
    }
    private func headphones() {
        let have = Self.bluetooth(), new = have.subtracting(wireless)
        wireless = have
        if !new.isEmpty { Pods.shared.read(new, announce: true) } else { Pods.shared.keep(have) }
    }
}

enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Note = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, CFString?, UnsafeRawPointer?, CFDictionary?) -> Void
    private typealias Register = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?, Note) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    @MainActor private static var last = -1.0, shown = Date.distantPast

    @MainActor static func start() {
        last = value() ?? -1
        guard last >= 0, let p = dlsym(lib, "DisplayServicesRegisterForBrightnessChangeNotifications") else { return }
        _ = unsafeBitCast(p, to: Register.self)(CGMainDisplayID(), nil) { _, _, _, _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { Brightness.changed() } } }
    }
    private static func value() -> Double? {
        guard let p = dlsym(lib, "DisplayServicesGetBrightness") else { return nil }
        var v: Float = 0
        return unsafeBitCast(p, to: Get.self)(CGMainDisplayID(), &v) == 0 ? Double(v) : nil
    }
    private typealias Put = @convention(c) (CGDirectDisplayID, Float) -> Int32
    @MainActor static var canSet: Bool { Prefs.shared.s.peekBrightness && dlsym(lib, "DisplayServicesSetBrightness") != nil && value() != nil }
    @MainActor static func nudge(up: Bool, fine: Bool) -> Bool {
        guard let v = value(), let p = dlsym(lib, "DisplayServicesSetBrightness") else { return false }
        let next = MediaKeys.step(v, up: up, fine: fine)
        guard unsafeBitCast(p, to: Put.self)(CGMainDisplayID(), Float(next)) == 0 else { return false }
        last = next; show(next); return true
    }
    /// The Mac also drifts the brightness by itself in tiny steps. Only a jump the size of a key press is shown.
    static func isPress(_ from: Double, _ to: Double, showing: Bool) -> Bool { abs(to - from) >= (showing ? 0.004 : 0.012) }
    @MainActor private static func changed() {
        guard let v = value() else { return }
        let press = isPress(last, v, showing: shown.timeIntervalSinceNow > -1.5); last = v
        guard press, Prefs.shared.s.peekBrightness else { return }
        show(v)
    }
    @MainActor private static func show(_ v: Double) {
        shown = Date()
        NotchModel.shared.show(Peek(icon: v < 0.5 ? "sun.min.fill" : "sun.max.fill", tint: Prefs.shared.accent, text: "Brightness", trailing: "\(Int((v * 100).rounded()))%", level: v), seconds: 1.5)
    }
}

/// Battery of connected AirPods and Beats, as macOS itself reports it.
@MainActor final class Pods: ObservableObject {
    struct Set1: Equatable {
        var name: String, left: Int?, right: Int?, box: Int?, main: Int?
        var lowest: Int? { [left, right, main].compactMap { $0 }.min() }
        var icon: String { let n = name.lowercased(); return n.contains("max") ? "airpodsmax" : n.contains("pro") ? "airpodspro" : n.contains("airpod") ? "airpods" : "headphones" }
        var detail: String { [left.map { "L \($0)%" }, right.map { "R \($0)%" }, box.map { "Case \($0)%" }].compactMap { $0 }.joined(separator: "  ") }
    }
    static let shared = Pods()
    @Published private(set) var now: Set1?
    private var readAt = Date.distantPast, job: Task<Void, Never>?

    func read(_ names: Set<String>, announce: Bool) {
        job?.cancel()
        job = Task {
            for wait in [1.2, 3, 5] {   // the battery arrives a few seconds after the sound does
                try? await Task.sleep(for: .seconds(wait)); if Task.isCancelled { return }
                let found = await Self.fetch().first { names.contains($0.name) && $0.lowest != nil }
                if Task.isCancelled { return }
                guard let found else { continue }
                now = found; readAt = Date()
                if announce, Prefs.shared.s.peekPods { say(found) }
                return
            }
        }
    }
    func say(_ p: Set1) { NotchModel.shared.show(Peek(icon: p.icon, tint: .white, text: p.detail.isEmpty ? p.name : p.detail, trailing: "\(p.lowest ?? 0)%", level: nil), seconds: 4) }
    func keep(_ have: Set<String>) { if let n = now, !have.contains(n.name) { now = nil } }
    func refreshIfOld() { if let n = now, readAt.timeIntervalSinceNow < -60 { read([n.name], announce: false) } }
    #if TESTING
    func demo() { now = Self.parse(Data(Self.sample.utf8)).first; if let now { say(now) } }
    #endif
    nonisolated static let sample = #"{"SPBluetoothDataType":[{"device_connected":[{"Test AirPods Pro":{"device_batteryLevelLeft":"82%","device_batteryLevelRight":"79%","device_batteryLevelCase":"55%"}}],"device_not_connected":[{"Other":{"device_batteryLevelMain":"10%"}}]}]}"#

    private static func fetch() async -> [Set1] {
        await Task.detached {
            let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPBluetoothDataType", "-json"]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return [] }
            return parse(out.fileHandleForReading.readDataToEndOfFile())
        }.value
    }
    nonisolated static func parse(_ d: Data) -> [Set1] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let all = j["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return all.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }.compactMap { name, v in
            guard let v = v as? [String: Any] else { return nil }
            func n(_ k: String) -> Int? { (v["device_batteryLevel" + k] as? String).flatMap { Int($0.filter(\.isNumber)) } }
            return Set1(name: name, left: n("Left"), right: n("Right"), box: n("Case"), main: n("Main"))
        }
    }
}
