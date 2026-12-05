import Foundation

/// Next-hour rain rate at one place from `/v1/precipitation/nowcast`: the
/// newest observed radar frame followed by 5-min nowcast frames.
nonisolated struct PrecipitationNowcast: Codable, Sendable {
    nonisolated struct Step: Codable, Sendable {
        let time: Date
        let rate: Double?
    }

    let origin: Date
    let coverage: Bool
    let steps: [Step]

    var end: Date? { steps.map(\.time).max() }

    func isExpired(at date: Date) -> Bool {
        guard let end else { return true }
        return date >= end
    }
}
