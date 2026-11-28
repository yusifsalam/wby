import AppKit
import SwiftUI

struct MenuBarWeatherView: View {
    let model: AppModel

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    private static let hourCount = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let location = model.menuBarLocation, let weather = model.weather(for: location) {
                summary(weather, name: model.name(for: location), isCurrentLocation: location == .gps)
                Divider()
                hourly(weather)
            } else if model.menuBarLocation == nil {
                ContentUnavailableView(
                    "No Location",
                    systemImage: "location.slash",
                    description: Text("Allow location access or add a favorite place.")
                )
            } else {
                ProgressView("Loading weather…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }

            Divider()

            HStack {
                Button("Open Weather") {
                    if let location = model.menuBarLocation {
                        model.selection = location == .gps ? .gps : model.pages.first { $0.location == location }?.id
                    }
                    openWindow(id: WindowID.main)
                    NSApp.activate()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func summary(_ weather: WeatherResponse, name: String, isCurrentLocation: Bool) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name)
                        .font(.headline)
                    if isCurrentLocation {
                        Image(systemName: "location.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(weather.current.resolvedTemperature.map { "\($0.displayText())°" } ?? "--")
                    .font(.system(size: 44, weight: .light))
                if let condition = WeatherSymbols.conditionDescription(from: weather) {
                    Text(condition)
                        .font(.subheadline)
                }
                if let high = weather.dailyForecast.first?.high, let low = weather.dailyForecast.first?.low {
                    Text("H:\(high.displayText())°  L:\(low.displayText())°")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: SmartSymbol.systemImageName(for: WeatherSymbols.primarySymbol(from: weather)))
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 40))
        }
    }

    private func hourly(_ weather: WeatherResponse) -> some View {
        let now = Date()
        let hours = weather.hourlyForecast
            .filter { $0.time > now.addingTimeInterval(-3600) }
            .prefix(Self.hourCount)
        let format = Date.FormatStyle(timeZone: weather.resolvedTimeZone).hour(.twoDigits(amPM: .omitted))
        return HStack(spacing: 0) {
            ForEach(Array(hours)) { hour in
                VStack(spacing: 6) {
                    Text(hour.time, format: format)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: SmartSymbol.systemImageName(for: hour.symbol))
                        .symbolRenderingMode(.multicolor)
                        .frame(height: 18)
                    Text(hour.temperature.map { "\($0.displayText())°" } ?? "--")
                        .font(.callout.monospacedDigit())
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
