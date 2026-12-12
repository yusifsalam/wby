import SwiftUI

nonisolated enum WeatherTile: Hashable {
    case warnings
    case hourly
    case conditions
    case daily
    case feelsLike
    case uvIndex
    case wind
    case sunrise
    case precipitation
    case precipitationMap
    case visibility
    case humidity
    case airQuality
    case moon
    case aurora
    case normals
}

nonisolated private struct WeatherTileKey: LayoutValueKey {
    static let defaultValue: WeatherTile? = nil
}

extension View {
    func weatherTile(_ tile: WeatherTile) -> some View {
        layoutValue(key: WeatherTileKey.self, value: tile)
    }
}

/// The square-tile grid of the Mac weather page: six columns on wide
/// windows, four on medium ones, and the stacked iOS column below that.
nonisolated struct TileMetrics: Equatable {
    static let pagePadding: CGFloat = 20
    static let maxPageWidth: CGFloat = 1320
    private static let minimumUnit: CGFloat = 168
    private static let maximumUnit: CGFloat = 200

    private static let gap: CGFloat = 14

    let columns: Int
    let unit: CGFloat

    var spacing: CGFloat { Self.gap }

    init?(contentWidth: CGFloat) {
        for columns in [6, 4] {
            let unit = ((contentWidth - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
            if unit >= Self.minimumUnit {
                self.columns = columns
                self.unit = min(unit, Self.maximumUnit)
                return
            }
        }
        return nil
    }

    var row: CGFloat { max(unit, 184) }
    var leadRow: CGFloat { max(unit, 196) }

    func width(_ span: Int) -> CGFloat {
        unit * CGFloat(span) + spacing * CGFloat(span - 1)
    }

    func height(_ rows: Int) -> CGFloat {
        row * CGFloat(rows) + spacing * CGFloat(rows - 1)
    }

    func x(_ column: Int) -> CGFloat {
        (unit + spacing) * CGFloat(column)
    }
}

/// Places the weather cards for the width it is given, so one set of cards
/// keeps its identity and state across the three arrangements.
nonisolated struct WeatherTileLayout: Layout {
    private static let tiledTopInset: CGFloat = 12
    private static let stackedSpacing: CGFloat = 8
    private static let stackedPairSpacing: CGFloat = 12
    private static let stackedRows: [[WeatherTile]] = [
        [.warnings],
        [.hourly],
        [.conditions],
        [.daily],
        [.feelsLike, .precipitation],
        [.wind],
        [.sunrise, .uvIndex],
        [.precipitationMap],
        [.visibility, .humidity],
        [.airQuality],
        [.moon],
        [.aurora],
        [.normals],
    ]

    private nonisolated struct Arrangement {
        var frames: [WeatherTile: CGRect] = [:]
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: arrangement(width: width, tiles: tiles(subviews)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let tiles = tiles(subviews)
        let arrangement = arrangement(width: bounds.width, tiles: tiles)
        for (tile, subview) in tiles {
            guard let frame = arrangement.frames[tile] else { continue }
            subview.place(
                at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                anchor: .center,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func tiles(_ subviews: Subviews) -> [WeatherTile: LayoutSubview] {
        var tiles: [WeatherTile: LayoutSubview] = [:]
        for subview in subviews {
            if let tile = subview[WeatherTileKey.self] {
                tiles[tile] = subview
            }
        }
        return tiles
    }

    private func arrangement(width: CGFloat, tiles: [WeatherTile: LayoutSubview]) -> Arrangement {
        guard let metrics = TileMetrics(contentWidth: width) else {
            return stacked(width: width, tiles: tiles)
        }
        return metrics.columns >= 6
            ? wide(metrics, width: width, tiles: tiles)
            : medium(metrics, width: width, tiles: tiles)
    }

    private func wide(_ m: TileMetrics, width: CGFloat, tiles: [WeatherTile: LayoutSubview]) -> Arrangement {
        let left = ((width - m.width(6)) / 2).rounded(.down)
        var result = Arrangement()
        var y = Self.tiledTopInset
        let extras = Extras(tiles)
        let pairs: [Slot] = [
            .pair(.sunrise, .precipitation), .pair(.feelsLike, .uvIndex), .pair(.visibility, .humidity),
        ]
        var leadTile = WeatherTile.wind
        var first: [Slot]
        var second: [Slot]
        if tiles[.warnings] == nil {
            first = pairs + extras.first
            second = [.tile(.precipitationMap, rows: 2)] + extras.second
        } else if extras.first.isEmpty {
            leadTile = .warnings
            first = [.tile(.wind, rows: 1)] + pairs + extras.first
            second = [.tile(.precipitationMap, rows: 3)] + extras.second
        } else {
            result.frames[.warnings] = CGRect(x: left, y: y, width: m.width(2), height: m.row)
            for (column, tile) in [WeatherTile.feelsLike, .sunrise, .precipitation, .uvIndex].enumerated() {
                result.frames[tile] = CGRect(x: left + m.x(2 + column), y: y, width: m.unit, height: m.row)
            }
            y += m.row + m.spacing
            first = [.pair(.visibility, .humidity)] + extras.second
            second = [.tile(.precipitationMap, rows: 2)] + extras.first
        }

        result.frames[leadTile] = CGRect(x: left, y: y, width: m.width(2), height: m.leadRow)
        result.frames[.hourly] = CGRect(x: left + m.x(2), y: y, width: m.width(4), height: m.leadRow)
        y += m.leadRow + m.spacing

        let rows = max(
            stack(first, in: &result, x: left, y: y, metrics: m),
            stack(second, in: &result, x: left + m.x(4), y: y, metrics: m)
        )
        result.frames[.daily] = CGRect(x: left + m.x(2), y: y, width: m.width(2), height: m.height(rows))
        y += m.height(rows) + m.spacing

        placeFooter(in: &result, at: y, left: left, span: 3, metrics: m, tiles: tiles)
        return result
    }

    private func medium(_ m: TileMetrics, width: CGFloat, tiles: [WeatherTile: LayoutSubview]) -> Arrangement {
        let left = ((width - m.width(4)) / 2).rounded(.down)
        var result = Arrangement()
        var y = Self.tiledTopInset
        let extras = Extras(tiles)
        let warningsTile = tiles[.warnings] != nil && !extras.first.isEmpty
        var side: [Slot]
        var under: [Slot]
        var beside: [Slot]
        if warningsTile {
            result.frames[.warnings] = CGRect(x: left, y: y, width: m.width(2), height: m.row)
            result.frames[.feelsLike] = CGRect(x: left + m.x(2), y: y, width: m.unit, height: m.row)
            result.frames[.precipitation] = CGRect(x: left + m.x(3), y: y, width: m.unit, height: m.row)
            y += m.row + m.spacing
            side = [.tile(.wind, rows: 1), .pair(.sunrise, .uvIndex), .pair(.visibility, .humidity)]
            let large = (extras.first + extras.second)
                .filter { if case .tile(.moon, _) = $0 { false } else { true } }
            if large.count > 1 {
                under = [.tile(.precipitationMap, rows: 3), .tile(.moon, rows: 1)]
                beside = large
            } else {
                under = [.tile(.precipitationMap, rows: 3)]
                beside = large + [.tile(.moon, rows: 1)]
            }
        } else {
            placeFullWidthWarnings(in: &result, at: &y, left: left, metrics: m, tiles: tiles)
            side = [.tile(.wind, rows: 1), .pair(.feelsLike, .precipitation), .pair(.sunrise, .uvIndex)]
            under = [.tile(.precipitationMap, rows: 2)] + extras.first
            beside = [.pair(.visibility, .humidity)] + extras.second
        }

        result.frames[.hourly] = CGRect(x: left, y: y, width: m.width(4), height: m.leadRow)
        y += m.leadRow + m.spacing

        result.frames[.daily] = CGRect(x: left, y: y, width: m.width(2), height: m.height(3))
        stack(side, in: &result, x: left + m.x(2), y: y, metrics: m)
        y += m.height(3) + m.spacing

        let rows = max(
            stack(under, in: &result, x: left, y: y, metrics: m),
            stack(beside, in: &result, x: left + m.x(2), y: y, metrics: m)
        )
        y += m.height(rows) + m.spacing

        placeFooter(in: &result, at: y, left: left, span: 2, metrics: m, tiles: tiles)
        return result
    }

    /// A two-column-wide slot in a column of the grid: two square tiles
    /// side by side, or one tile spanning both.
    private nonisolated enum Slot {
        case pair(WeatherTile, WeatherTile)
        case tile(WeatherTile, rows: Int)

        var rows: Int {
            switch self {
            case .pair: 1
            case .tile(_, let rows): rows
            }
        }
    }

    /// The two-column tiles that fill the space under a block's two
    /// columns: the moon and, when they have data, aurora and air quality.
    /// The second list is one row longer than the first.
    private nonisolated struct Extras {
        var first: [Slot] = []
        var second: [Slot] = []

        init(_ tiles: [WeatherTile: LayoutSubview]) {
            switch (tiles[.aurora] != nil, tiles[.airQuality] != nil) {
            case (false, false):
                second = [.tile(.moon, rows: 1)]
            case (true, false):
                first = [.tile(.moon, rows: 1)]
                second = [.tile(.aurora, rows: 2)]
            case (false, true):
                first = [.tile(.moon, rows: 1)]
                second = [.tile(.airQuality, rows: 2)]
            case (true, true):
                first = [.tile(.airQuality, rows: 2)]
                second = [.tile(.aurora, rows: 2), .tile(.moon, rows: 1)]
            }
        }
    }

    @discardableResult
    private func stack(
        _ column: [Slot],
        in result: inout Arrangement,
        x: CGFloat,
        y: CGFloat,
        metrics m: TileMetrics
    ) -> Int {
        var row = 0
        for slot in column {
            let top = y + (m.row + m.spacing) * CGFloat(row)
            switch slot {
            case .pair(let leading, let trailing):
                result.frames[leading] = CGRect(x: x, y: top, width: m.unit, height: m.row)
                result.frames[trailing] = CGRect(x: x + m.x(1), y: top, width: m.unit, height: m.row)
            case .tile(let tile, let rows):
                result.frames[tile] = CGRect(x: x, y: top, width: m.width(2), height: m.height(rows))
            }
            row += slot.rows
        }
        return row
    }

    private func placeFullWidthWarnings(
        in result: inout Arrangement,
        at y: inout CGFloat,
        left: CGFloat,
        metrics m: TileMetrics,
        tiles: [WeatherTile: LayoutSubview]
    ) {
        guard let tile = tiles[.warnings] else { return }
        let width = m.width(m.columns)
        let height = tile.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        result.frames[.warnings] = CGRect(x: left, y: y, width: width, height: height)
        y += height + m.spacing
    }

    private func placeFooter(
        in result: inout Arrangement,
        at y: CGFloat,
        left: CGFloat,
        span: Int,
        metrics m: TileMetrics,
        tiles: [WeatherTile: LayoutSubview]
    ) {
        let width = m.width(span)
        let height = [WeatherTile.normals, .conditions]
            .compactMap { tiles[$0]?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
            .max() ?? 0
        result.frames[.normals] = CGRect(x: left, y: y, width: width, height: height)
        result.frames[.conditions] = CGRect(x: left + m.x(span), y: y, width: width, height: height)
        result.height = y + height
    }

    private func stacked(width: CGFloat, tiles: [WeatherTile: LayoutSubview]) -> Arrangement {
        var result = Arrangement()
        var y: CGFloat = 0
        for row in Self.stackedRows {
            let present = row.filter { tiles[$0] != nil }
            guard !present.isEmpty else { continue }
            let gaps = Self.stackedPairSpacing * CGFloat(present.count - 1)
            let tileWidth = max(0, (width - gaps) / CGFloat(present.count))
            let rowHeight = present
                .compactMap { tiles[$0]?.sizeThatFits(ProposedViewSize(width: tileWidth, height: nil)).height }
                .max() ?? 0
            for (index, tile) in present.enumerated() {
                result.frames[tile] = CGRect(
                    x: (tileWidth + Self.stackedPairSpacing) * CGFloat(index),
                    y: y,
                    width: tileWidth,
                    height: rowHeight
                )
            }
            y += rowHeight + Self.stackedSpacing
        }
        result.height = max(0, y - Self.stackedSpacing)
        return result
    }
}
