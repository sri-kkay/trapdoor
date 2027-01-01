import SwiftUI
import AVFoundation
import Speech

/// Hold the notch, talk, let go. Apple's speech model turns it into text on this Mac; no audio is saved or sent anywhere.
@MainActor final class Voice: ObservableObject {
    static let shared = Voice()
    @Published private(set) var on = false
    @Published private(set) var busy = false      // finishing the last words
    @Published private(set) var said = ""
    @Published private(set) var guess = ""        // words that may still change
    @Published private(set) var levels = [CGFloat](repeating: 0, count: 44)
    private(set) var held = false
    private let mic = Mic()
    private var feed: AsyncStream<AnalyzerInput>.Continuation?, analyzer: SpeechAnalyzer?, reader: Task<Void, Error>?, stopSoon = false, pausedMusic = false
    private var model: NotchModel { .shared }

    #if TESTING
    func pose(_ on: Bool) { self.on = on; held = on; said = on ? "Pick up the keys from Sam, " : ""; guess = on ? "then call about the tickets" : ""; levels = (0..<44).map { i in on ? CGFloat(abs(sin(Double(i) * 0.9) * cos(Double(i) * 0.31))) : 0 } }
    #endif
    private func say(_ t: String, _ icon: String = "mic.slash.fill") { model.close(); NotchController.shared.quiet(); model.show(Peek(icon: icon, tint: Prefs.shared.accent, text: t), seconds: 4) }

    func start(held h: Bool) {
        guard !on, !busy else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { ok in Task { @MainActor in Voice.shared.say(ok ? "Ready. Hold the notch and talk." : "Trapdoor cannot use the microphone", ok ? "mic.fill" : "mic.slash.fill") } }; return
        default: say("Allow the microphone for Trapdoor first"); NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!); return
        }
        begin(h) { [mic] format, feed in try mic.start(format, feed) { l in Task { @MainActor in Voice.shared.heard(l) } } }
    }
    private func begin(_ h: Bool, _ source: @escaping (AVAudioFormat, AsyncStream<AnalyzerInput>.Continuation) throws -> Void) {
        on = true; held = h; stopSoon = false; said = ""; guess = ""; levels = levels.map { _ in 0 }
        tap(.levelChange); model.take(.voice)
        if Prefs.shared.s.voicePause, Music.shared.playing { pausedMusic = true; Music.shared.toggle() }
        Task {
            do {
                let place = await SpeechTranscriber.supportedLocale(equivalentTo: .current) ?? Locale(identifier: "en_US")
                let t = SpeechTranscriber(locale: place, preset: .progressiveTranscription)
                if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) { guess = "Getting Apple's speech model. This happens once."; try await r.downloadAndInstall(); guess = "" }
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Mic.Trouble.none }
                let (stream, c) = AsyncStream<AnalyzerInput>.makeStream(); feed = c
                try source(format, c)
                let a = SpeechAnalyzer(modules: [t]); analyzer = a
                reader = Task { for try await r in t.results { let x = String(r.text.characters); if r.isFinal { said += x; guess = "" } else { guess = x } } }
                try await a.start(inputSequence: stream)
                if stopSoon { await finish() }
            } catch { mic.stop(); feed?.finish(); reset(); say("The microphone did not start") }
        }
        let began = Date()
        Task {   // letting go can happen outside the window, and a forgotten recording should end
            while on, !stopSoon { try? await Task.sleep(for: .seconds(0.05)); if held && NSEvent.pressedMouseButtons & 1 == 0 || Date().timeIntervalSince(began) > 600 { stop() } }
        }
    }
    func stop() {
        guard on, !stopSoon else { return }
        stopSoon = true
        if analyzer != nil { Task { await finish() } }   // otherwise it is still starting, and finishes as soon as it has
    }
    private func finish() async {
        guard on, !busy, let a = analyzer else { return }
        busy = true
        try? await Task.sleep(for: .seconds(0.25))   // the last word is often still on its way
        mic.stop(); feed?.finish()
        try? await a.finalizeAndFinishThroughEndOfInput(); _ = try? await reader?.value
        let text = (said + guess).trimmingCharacters(in: .whitespacesAndNewlines)
        reset()
        guard !text.isEmpty else { say("I did not hear any words"); return }
        let s = Prefs.shared.s, d = UserDefaults.standard
        d.set(Self.add(text, to: d.string(forKey: "note") ?? "", at: s.voiceTime ? Date() : nil), forKey: "note")
        if s.voiceCopy { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
        tap(.levelChange)
        if !(model.isOpen && model.page == .notes) { say("Saved: \(text)", "note.text") }
    }
    private func reset() {
        on = false; busy = false; analyzer = nil; feed = nil; reader = nil; stopSoon = false; model.release(.voice)
        if pausedMusic { pausedMusic = false; if !Music.shared.playing { Music.shared.toggle() } }
    }
    func heard(_ l: CGFloat) { guard on else { return }; levels.removeFirst(); levels.append(l) }

    /// Each voice note goes on its own line at the end.
    nonisolated static func add(_ t: String, to old: String, at d: Date?) -> String {
        let line = (d.map { $0.formatted(.dateTime.month(.abbreviated).day().hour().minute()) + ": " } ?? "") + t
        return old.isEmpty ? line : old + (old.hasSuffix("\n") ? "" : "\n") + line
    }
    #if TESTING
    /// Plays a sound file into the same path the microphone uses.
    func demo() {
        guard let p = UserDefaults.standard.string(forKey: "demoVoice"), let f = try? AVAudioFile(forReading: URL(fileURLWithPath: p)) else { return }
        begin(false) { format, feed in
            let c = try Mic.Converter(from: f.processingFormat, to: format, feed)
            Task {
                while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 2048), (try? f.read(into: b)) != nil, b.frameLength > 0 {
                    Voice.shared.heard(c.push(b)); try? await Task.sleep(for: .seconds(Double(b.frameLength) / f.processingFormat.sampleRate))
                }
                Voice.shared.stop()
            }
        }
    }
    #endif
}

final class Mic: @unchecked Sendable {
    enum Trouble: Error { case none }
    private var engine: AVAudioEngine?
    /// Changes any microphone's format into the one the speech model wants, and measures how loud it is.
    final class Converter: @unchecked Sendable {
        let c: AVAudioConverter, out: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation
        init(from: AVAudioFormat, to: AVAudioFormat, _ f: AsyncStream<AnalyzerInput>.Continuation) throws {
            guard from.sampleRate > 0, from.channelCount > 0, let x = AVAudioConverter(from: from, to: to) else { throw Trouble.none }
            x.primeMethod = .none; c = x; out = to; feed = f
        }
        func push(_ b: AVAudioPCMBuffer) -> CGFloat {
            if let o = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * out.sampleRate / b.format.sampleRate) + 64) {
                var used = false
                c.convert(to: o, error: nil) { _, s in if used { s.pointee = .noDataNow; return nil }; used = true; s.pointee = .haveData; return b }
                if o.frameLength > 0 { feed.yield(AnalyzerInput(buffer: o)) }
            }
            guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
            var sum: Float = 0; for i in 0..<Int(b.frameLength) { sum += d[i * b.stride] * d[i * b.stride] }
            return Mic.height(sqrt(sum / Float(b.frameLength)))
        }
    }
    /// Loudness as a bar height: silence at 0, a raised voice at 1.
    static func height(_ rms: Float) -> CGFloat { CGFloat(min(1, max(0, (20 * log10(max(rms, 1e-6)) + 52) / 40))) }
    func start(_ f: AVAudioFormat, _ feed: AsyncStream<AnalyzerInput>.Continuation, _ level: @escaping @Sendable (CGFloat) -> Void) throws {
        let e = AVAudioEngine(), n = e.inputNode, from = n.outputFormat(forBus: 0), c = try Converter(from: from, to: f, feed)
        n.installTap(onBus: 0, bufferSize: 2048, format: from) { b, _ in level(c.push(b)) }
        e.prepare(); try e.start(); engine = e
    }
    func stop() { engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil }
}

/// The notch while it listens: a live wave on both sides of the camera and the words underneath.
struct VoiceView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var prefs: Prefs
    @ObservedObject var v = Voice.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 7) { Image(systemName: "mic.fill").foregroundStyle(prefs.blend).symbolEffect(.pulse, isActive: v.on && !v.busy); Text(v.busy ? "Saving" : "Listening") }.font(.system(size: 12, weight: .semibold))
                Spacer(minLength: model.hole.width)
                Text(v.held ? "Let go to save" : "Click to save").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            }.padding(.horizontal, 18).frame(height: 33)
            prefs.blend.mask { HStack(spacing: 3.5) { ForEach(Array(v.levels.enumerated()), id: \.offset) { Capsule().frame(width: 4, height: 4 + 28 * $0.element) } } }
                .frame(height: 34).shadow(color: prefs.accent.opacity(0.55), radius: 6).animation(.linear(duration: 0.08), value: v.levels).padding(.top, 2)
            (Text(v.said) + Text(v.guess).foregroundStyle(.white.opacity(0.6))).font(.system(size: 14, weight: .medium)).lineLimit(2).truncationMode(.head).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 38).padding(.horizontal, 26).padding(.top, 5).animation(.easeOut(duration: 0.15), value: v.guess)
            Spacer(minLength: 0)
        }.contentShape(Rectangle()).accessibilityElement(children: .combine).accessibilityLabel("Voice note")
    }
}

struct VoicePane: View {
    @EnvironmentObject var p: Prefs
    var body: some View {
        Card(title: "Voice notes", note: "Press and hold the middle of the notch, by the camera, and talk. Let go and the words are added to Notes. Everything happens on your Mac and no audio is kept.") {
            Switch(title: "Hold the notch to talk", on: $p.s.voiceOn)
            Switch(title: "Pause music while you talk", on: $p.s.voicePause)
            Switch(title: "Add the date and time", on: $p.s.voiceTime)
            Switch(title: "Also copy the words", note: "Ready to paste somewhere else.", on: $p.s.voiceCopy)
        }
    }
}
