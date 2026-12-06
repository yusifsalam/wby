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

    private static let gap: CGFloat = 14

    let columns: Int
    let unit: CGFloat

    var spacing: CGFloat { Self.gap }

    init?(contentWidth: CGFloat) {
        for columns in [6, 4] {
            let unit = ((contentWidth - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
            if unit >= Self.minimumUnit {
                self.columns = columns
                self.unit = unit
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
        [.feelsLike, .uvIndex],
        [.wind],
        [.sunrise, .precipitation],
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
        placeWarnings(in: &result, at: &y, left: left, span: 6, metrics: m, tiles: tiles)

        result.frames[.wind] = CGRect(x: left, y: y, width: m.width(2), height: m.leadRow)
        result.frames[.hourly] = CGRect(x: left + m.x(2), y: y, width: m.width(4), height: m.leadRow)
        y += m.leadRow + m.spacing

        let extras = Extras(tiles)
        let rows = 3 + extras.underFirstRows
        let pairs: [(WeatherTile, WeatherTile)] = [
            (.sunrise, .uvIndex), (.feelsLike, .precipitation), (.visibility, .humidity),
        ]
        for (index, pair) in pairs.enumerated() {
            let rowY = y + (m.row + m.spacing) * CGFloat(index)
            result.frames[pair.0] = CGRect(x: left, y: rowY, width: m.unit, height: m.row)
            result.frames[pair.1] = CGRect(x: left + m.x(1), y: rowY, width: m.unit, height: m.row)
        }
        result.frames[.daily] = CGRect(x: left + m.x(2), y: y, width: m.width(2), height: m.height(rows))
        result.frames[.precipitationMap] = CGRect(x: left + m.x(4), y: y, width: m.width(2), height: m.height(2))
        place(extras.first, in: &result, x: left, y: y, fromRow: 3, metrics: m)
        place(extras.second, in: &result, x: left + m.x(4), y: y, fromRow: 2, metrics: m)
        y += m.height(rows) + m.spacing

        placeFooter(in: &result, at: y, left: left, span: 3, metrics: m, tiles: tiles)
        return result
    }

    private func medium(_ m: TileMetrics, width: CGFloat, tiles: [WeatherTile: LayoutSubview]) -> Arrangement {
        let left = ((width - m.width(4)) / 2).rounded(.down)
        var result = Arrangement()
        var y = Self.tiledTopInset
        placeWarnings(in: &result, at: &y, left: left, span: 4, metrics: m, tiles: tiles)

        result.frames[.hourly] = CGRect(x: left, y: y, width: m.width(4), height: m.leadRow)
        y += m.leadRow + m.spacing

        result.frames[.daily] = CGRect(x: left, y: y, width: m.width(2), height: m.height(3))
        result.frames[.wind] = CGRect(x: left + m.x(2), y: y, width: m.width(2), height: m.row)
        let second = y + m.row + m.spacing
        result.frames[.feelsLike] = CGRect(x: left + m.x(2), y: second, width: m.unit, height: m.row)
        result.frames[.uvIndex] = CGRect(x: left + m.x(3), y: second, width: m.unit, height: m.row)
        let third = second + m.row + m.spacing
        result.frames[.sunrise] = CGRect(x: left + m.x(2), y: third, width: m.unit, height: m.row)
        result.frames[.precipitation] = CGRect(x: left + m.x(3), y: third, width: m.unit, height: m.row)
        y += m.height(3) + m.spacing

        let extras = Extras(tiles)
        let rows = 2 + extras.underFirstRows
        result.frames[.precipitationMap] = CGRect(x: left, y: y, width: m.width(2), height: m.height(2))
        result.frames[.visibility] = CGRect(x: left + m.x(2), y: y, width: m.unit, height: m.row)
        result.frames[.humidity] = CGRect(x: left + m.x(3), y: y, width: m.unit, height: m.row)
        place(extras.first, in: &result, x: left, y: y, fromRow: 2, metrics: m)
        place(extras.second, in: &result, x: left + m.x(2), y: y, fromRow: 1, metrics: m)
        y += m.height(rows) + m.spacing

        placeFooter(in: &result, at: y, left: left, span: 2, metrics: m, tiles: tiles)
        return result
    }

    /// The two-column tiles that fill the space under a block's two
    /// columns: the moon and, when they have data, aurora and air quality.
    /// The second column starts one row higher than the first.
    private nonisolated struct Extras {
        var first: [(tile: WeatherTile, rows: Int)] = []
        var second: [(tile: WeatherTile, rows: Int)] = []

        var underFirstRows: Int { first.reduce(0) { $0 + $1.rows } }

        init(_ tiles: [WeatherTile: LayoutSubview]) {
            switch (tiles[.aurora] != nil, tiles[.airQuality] != nil) {
            case (false, false):
                second = [(.moon, 1)]
            case (true, false):
                first = [(.moon, 1)]
                second = [(.aurora, 2)]
            case (false, true):
                first = [(.moon, 1)]
                second = [(.airQuality, 2)]
            case (true, true):
                first = [(.airQuality, 2)]
                second = [(.aurora, 2), (.moon, 1)]
            }
        }
    }

    private func place(
        _ column: [(tile: WeatherTile, rows: Int)],
        in result: inout Arrangement,
        x: CGFloat,
        y: CGFloat,
        fromRow: Int,
        metrics m: TileMetrics
    ) {
        var row = fromRow
        for item in column {
            result.frames[item.tile] = CGRect(
                x: x,
                y: y + (m.row + m.spacing) * CGFloat(row),
                width: m.width(2),
                height: m.height(item.rows)
            )
            row += item.rows
        }
    }

    private func placeWarnings(
        in result: inout Arrangement,
        at y: inout CGFloat,
        left: CGFloat,
        span: Int,
        metrics m: TileMetrics,
        tiles: [WeatherTile: LayoutSubview]
    ) {
        guard let tile = tiles[.warnings] else { return }
        let width = m.width(span)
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
