import WidgetKit

struct RainEntry: TimelineEntry {
    let weatherEntry: WeatherEntry
    let nowcast: PrecipitationNowcast?

    var date: Date { weatherEntry.date }

    var problem: WidgetProblem? {
        switch weatherEntry.problem {
        case .locationUnavailable, .locationRemoved: weatherEntry.problem
        default: nowcast == nil ? .radarUnavailable : nil
        }
    }

    var kind: PrecipitationKind {
        .from(symbolCode: weatherEntry.currentHour?.symbol, temperature: weatherEntry.temperature)
    }

    var summary: NowcastSummary? {
        nowcast.map { NowcastSummary(nowcast: $0, at: date, kind: kind) }
    }

    var isWetWithinHour: Bool {
        nowcast?.steps.contains { ($0.rate ?? 0) >= NowcastSummary.wetThreshold } ?? false
    }

    func at(_ date: Date) -> RainEntry {
        RainEntry(weatherEntry: weatherEntry.at(date), nowcast: nowcast)
    }
}

extension RainEntry {
    static let sample: RainEntry = {
        let now = Date()
        let origin = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 300).rounded(.down) * 300)
        let rates: [Double] = [0, 0, 0, 0.2, 0.6, 1.4, 2.8, 4.1, 3.2, 1.8, 0.9, 0.4, 0.1, 0]
        let steps = rates.enumerated().map { index, rate in
            PrecipitationNowcast.Step(time: origin.addingTimeInterval(Double(index) * 300), rate: rate)
        }
        return RainEntry(
            weatherEntry: .sample,
            nowcast: PrecipitationNowcast(origin: origin, coverage: true, steps: steps)
        )
    }()
}
