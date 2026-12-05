import Foundation

enum NowcastTimeline {
    private static let wetRefreshInterval: TimeInterval = 15 * 60
    private static let dryRefreshInterval: TimeInterval = 30 * 60
    private static let entryStep: TimeInterval = 5 * 60
    private static let entrySpan: TimeInterval = 45 * 60

    static func laterDates(after date: Date, nowcast: PrecipitationNowcast) -> [Date] {
        let lastEntry = nowcast.origin.addingTimeInterval(entrySpan)
        let dates = stride(from: entryStep, through: entrySpan, by: entryStep)
            .map { date.addingTimeInterval($0) }
            .filter { $0 <= lastEntry }
        guard let end = nowcast.end, end > dates.last ?? date else { return dates }
        return dates + [end]
    }

    static func refreshDate(after date: Date, isWet: Bool) -> Date {
        date.addingTimeInterval(isWet ? wetRefreshInterval : dryRefreshInterval)
    }
}
