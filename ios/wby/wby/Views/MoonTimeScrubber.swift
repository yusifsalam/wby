import SwiftUI

/// A horizontally scrolling ruler of hours, two-hour ticks with a tall tick at
/// midnight and the weekday under noon. The hour under the center marker is
/// the selection.
struct MoonTimeScrubber: View {
    let start: Date
    let hourCount: Int
    let timeZone: TimeZone
    @Binding var hour: Int

    @State private var position = ScrollPosition()
    @State private var leadingInset: CGFloat?
    @State private var offset: CGFloat = 0

    private static let hourWidth: CGFloat = 3
    private static let height: CGFloat = 46

    private struct Metrics: Equatable {
        var offset: CGFloat
        var inset: CGFloat
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    var body: some View {
        let calendar = calendar
        GeometryReader { geo in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<hourCount, id: \.self) { index in
                        tick(start.addingTimeInterval(Double(index) * 3600), calendar: calendar)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition($position)
            .contentMargins(.horizontal, geo.size.width / 2, for: .scrollContent)
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(offset: geometry.contentOffset.x, inset: geometry.contentInsets.leading)
            } action: { _, metrics in
                track(metrics)
            }
            .onChange(of: hour) { _, newHour in
                guard let leadingInset, newHour != selectedHour(offset, inset: leadingInset) else { return }
                withAnimation(.snappy) { scroll(to: newHour) }
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.18),
                        .init(color: .black, location: 0.82),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .overlay(alignment: .top) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.tint)
                    .offset(y: -4)
            }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hour = min(hour + 6, hourCount - 1)
            case .decrement: hour = max(hour - 6, 0)
            @unknown default: break
            }
        }
    }

    /// Positions the ruler on `hour` once the side margins are known (and
    /// again if they change), then follows the user's scrolling.
    private func track(_ metrics: Metrics) {
        guard metrics.inset > 0 else { return }
        offset = metrics.offset
        guard metrics.inset == leadingInset else {
            leadingInset = metrics.inset
            scroll(to: hour)
            return
        }
        let current = selectedHour(metrics.offset, inset: metrics.inset)
        if current != hour { hour = current }
    }

    private func selectedHour(_ offset: CGFloat, inset: CGFloat) -> Int {
        let index = Int(((offset + inset) / Self.hourWidth).rounded())
        return min(max(index, 0), hourCount - 1)
    }

    private func scroll(to hour: Int) {
        position.scrollTo(x: CGFloat(hour) * Self.hourWidth)
    }

    private func tick(_ date: Date, calendar: Calendar) -> some View {
        let localHour = calendar.component(.hour, from: date)
        let isMidnight = localHour == 0
        let showsTick = localHour.isMultiple(of: 2)
        return ZStack(alignment: .topLeading) {
            if showsTick {
                Rectangle()
                    .fill(.primary.opacity(isMidnight ? 0.55 : 0.22))
                    .frame(width: isMidnight ? 1.5 : 1, height: isMidnight ? 22 : 12)
                    .offset(y: isMidnight ? 4 : 9)
            }
            if localHour == 12 {
                let today = calendar.isDateInToday(date)
                Text(today ? "TODAY" : Self.weekday(date, timeZone: timeZone))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .fixedSize()
                    .frame(width: 0)
                    .offset(y: 30)
            }
        }
        .frame(width: Self.hourWidth, height: Self.height, alignment: .topLeading)
    }

    private static func weekday(_ date: Date, timeZone: TimeZone) -> String {
        weekdayFormatter.timeZone = timeZone
        return weekdayFormatter.string(from: date).uppercased()
    }

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE"
        return f
    }()
}

#Preview {
    @Previewable @State var hour = 24 * 7 + 11
    let timeZone = TimeZone(identifier: "Europe/Helsinki")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let start = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: .now))!
    return VStack {
        MoonTimeScrubber(start: start, hourCount: 24 * 30, timeZone: timeZone, hour: $hour)
        Text("Hour \(hour)")
    }
    .padding()
}
