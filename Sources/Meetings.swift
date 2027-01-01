import SwiftUI
import EventKit

/// A calendar event with a video call in it.
struct Meeting: Equatable, Identifiable {
    var id: String, title: String, start: Date, end: Date, link: URL
    static let hosts = ["zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com", "whereby.com", "gotomeeting.com", "meet.goto.com", "chime.aws", "app.slack.com"]
    /// Invites are written by other people, so only secure links to known call services count.
    static func link(in texts: [String?]) -> URL? {
        for t in texts.compactMap({ $0 }) {
            for m in t.replacingOccurrences(of: "&amp;", with: "&").matches(of: #/https:\/\/[^\s<>"'\)\]]+/#) {
                guard let u = URL(string: String(m.output)), let h = u.host()?.lowercased(), u.user() == nil, hosts.contains(where: { h == $0 || h.hasSuffix("." + $0) }), u.path().count > 1 else { continue }
                return u
            }
        }
        return nil
    }
    /// "4m" before it starts, "Now" after.
    func countdown(_ now: Date) -> String { let m = Int((start.timeIntervalSince(now) / 60).rounded(.up)); return m <= 0 ? "Now" : "\(m)m" }
    func isSoon(_ now: Date, _ lead: Int) -> Bool { now >= start.addingTimeInterval(-Double(lead) * 60) && now < min(end, start.addingTimeInterval(600)) }
}

struct MeetingBar: View {
    @ObservedObject var a = Agenda.shared
    var body: some View {
        if let m = a.soon {
            HStack(spacing: 10) {
                Image(systemName: "video.fill").font(.system(size: 13)).foregroundStyle(.green)
                Text(m.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(a.soonIn == "Now" ? "Started" : "in \(a.soonIn)").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 8)
                Button { a.dismiss() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).frame(width: 24, height: 24) }.buttonStyle(Press()).accessibilityLabel("Hide this meeting")
                Button { a.join(m) } label: { Text("Join").font(.system(size: 12.5, weight: .bold)).padding(.horizontal, 16).frame(height: 26).background(.green.opacity(0.85), in: Capsule()) }.buttonStyle(Press())
            }.padding(.leading, 14).padding(.trailing, 5).frame(height: 36).background(.white.opacity(0.09), in: Capsule())
        }
    }
}
