import SwiftUI

/// Moonrise and moonset on one local day, earliest first.
struct MoonRiseSetRows: View {
    let day: Date
    let latitude: Double
    let longitude: Double
    let timeZone: TimeZone

    var body: some View {
        let events = Moon.events(onDayOf: day, latitude: latitude, longitude: longitude, timeZone: timeZone)
        let rise = events.first { $0.kind == .rise }
        let set = events.first { $0.kind == .set }
        let rows = [("Moonrise", rise?.time), ("Moonset", set?.time)]
            .sorted { ($0.1 ?? .distantFuture) < ($1.1 ?? .distantFuture) }
        VStack(spacing: 0) {
            InfoRow(label: rows[0].0, value: text(rows[0].1))
            InfoRowDivider()
            InfoRow(label: rows[1].0, value: text(rows[1].1))
        }
    }

    private func text(_ time: Date?) -> String {
        time.map { MoonFormat.time($0, timeZone: timeZone) } ?? "None"
    }
}
