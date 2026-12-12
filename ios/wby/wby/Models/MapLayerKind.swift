import Foundation

enum MapLayerKind: String, CaseIterable {
    case temperature
    case precipitation
    case precipitation24h = "precipitation12h"
    case aurora
    case airQuality
    case warnings

    static let storageKey = "weatherMap.layerKind"

    var displayName: String {
        switch self {
        case .temperature: return "Temperature"
        case .precipitation: return "Precipitation 1h"
        case .precipitation24h: return "Precipitation 24h"
        case .aurora: return "Aurora"
        case .airQuality: return "Air Quality"
        case .warnings: return "Warnings"
        }
    }

    var symbolName: String {
        switch self {
        case .temperature: return "thermometer.medium"
        case .precipitation: return "cloud.heavyrain.fill"
        case .precipitation24h: return "cloud.sun.rain.fill"
        case .aurora: return "sparkles"
        case .airQuality: return "aqi.medium"
        case .warnings: return "exclamationmark.triangle.fill"
        }
    }

    /// Whether the layer renders grid frames keyed by time, as opposed to the
    /// temperature sample/overlay paths and the warning polygons.
    var usesGridFrames: Bool {
        self != .temperature && self != .warnings
    }

    /// Whether the layer has more than one frame to scrub through.
    var hasTimeline: Bool {
        scrubberPastSteps + scrubberFutureSteps > 0
    }

    /// How many timeline steps before "now" the scrubber covers.
    var scrubberPastSteps: Int {
        switch self {
        case .temperature: return 6
        case .precipitation: return 12
        case .precipitation24h: return 0
        case .aurora: return 0
        case .airQuality: return 12
        case .warnings: return 0
        }
    }

    /// How many timeline steps after "now" the scrubber covers.
    var scrubberFutureSteps: Int {
        switch self {
        case .temperature: return 48
        case .precipitation: return 12
        case .precipitation24h: return 24
        case .aurora: return 0
        case .airQuality: return 72
        case .warnings: return 120
        }
    }

    /// Length of one scrubber step in seconds.
    var scrubberStepSeconds: TimeInterval {
        switch self {
        case .temperature: return 3600
        case .precipitation: return 300
        case .precipitation24h: return 3600
        case .aurora: return 300
        case .airQuality: return 3600
        case .warnings: return 3600
        }
    }

    static func load(defaults: UserDefaults = .standard) -> MapLayerKind {
        if let raw = defaults.string(forKey: storageKey),
           let kind = MapLayerKind(rawValue: raw) {
            return kind
        }
        return .temperature
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}
