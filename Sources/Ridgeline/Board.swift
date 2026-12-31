import RidgelineCore
import SwiftUI

/// What matters most, along the bottom of the lock screen clock.
struct AwayView: View {
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var notices: Notices
    var body: some View {
        let next = Prefs.on("lockNext") && !model.coming.isEmpty, hours = Prefs.on("lockHours") && (model.podium?.goal ?? 0) > 0, weather = Prefs.on("lockWeather") && model.weather?.highs.isEmpty == false
        VStack(spacing: 46) {
            HStack(spacing: 34) {
                if Prefs.on("lockNext"), let next = model.coming.first {
                    TimelineView(.periodic(from: .now, by: 20)) { time in
                        let minutes = max(Int(next.date.timeIntervalSince(time.date) / 60), 0)
                        part(Text(minutes < 100 ? "\(minutes)" : next.date.formatted(date: .omitted, time: .shortened)).font(.system(size: minutes < 100 ? 46 : 26, weight: .ultraLight)), next.title, minutes < 100 ? "min until it starts" + (next.place.map { ", \($0)" } ?? "") : next.place ?? "Your next event")
                    }
                }
                if Prefs.on("lockHours"), let p = model.podium, p.goal > 0 { if next { divider }; part(ring(p.hours / p.goal, p.hours.formatted(.number.precision(.fractionLength(0...1))), warm), "Debate hours", "of \(p.goal.formatted()) this week") }
                if Prefs.on("lockWeather"), let high = model.weather?.highs.first {
                    if next || hours { divider }
                    part(Text("\(Int((model.celsius ? (high - 32) / 1.8 : high).rounded()))°").font(.system(size: 46, weight: .ultraLight)), model.outfit?.pieces.first?.name ?? "Feels like", model.outfit.map { $0.tomorrow ? "Tomorrow's outfit" : "Today's outfit" } ?? "at the warmest today")
                }
                if Prefs.on("lockBattery"), let now = Battery.now {
                    if next || hours || weather { divider }
                    part(ring(Double(now.percent) / 100, "\(now.percent)", Color(nsColor: NSColor(hex: now.percent > 20 ? "#7fd6ae" : "#ff9a62"))), "Battery", now.plugged ? (now.percent >= 100 ? "Full" : "Charging") : Battery.minutesLeft.map { $0 >= 90 ? "About \(Int((Double($0) / 60).rounded())) hours left" : "About \($0) minutes left" } ?? "On battery")
                }
            }
            HStack(spacing: 14) {
                let new = notices.from("com.apple.MobileSMS").count
                if Prefs.on("lockNews"), new > 0 { Label("\(new) \(new == 1 ? "message" : "messages")", systemImage: "message") }
                if Prefs.on("lockNews"), let track = media.track { Label(track.artist.isEmpty ? track.title : "\(track.title), \(track.artist)", systemImage: track.playing ? "waveform" : "pause.circle").lineLimit(1) }
            }
            .foregroundStyle(quiet).frame(height: 20)
        }
        .font(.system(size: 15)).foregroundStyle(bright).shadow(color: .black.opacity(0.7), radius: 6).padding(.bottom, 84).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).environment(\.colorScheme, .dark)
    }
    private var divider: some View { Rectangle().fill(bright.opacity(0.28)).frame(width: 1, height: 52) }
    private func part<V: View>(_ sign: V, _ name: String, _ note: String) -> some View {
        HStack(spacing: 16) { sign; VStack(alignment: .leading, spacing: 3) { Text(name).fontWeight(.semibold); Text(note).foregroundStyle(quiet) }.lineLimit(1) }.frame(maxWidth: 270).fixedSize(horizontal: true, vertical: false)
    }
    private func ring(_ part: Double, _ words: String, _ tint: Color) -> some View {
        Text(words).font(.system(size: 17, weight: .medium)).monospacedDigit().frame(width: 54, height: 54).overlay { Circle().stroke(bright.opacity(0.22), lineWidth: 2.5); Circle().trim(from: 0, to: min(max(part, 0.001), 1)).stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
    }
}
