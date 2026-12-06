import SwiftUI

struct AirQualityCard: View {
    let airQuality: AirQualityResponse
    let timeZone: TimeZone

    @State private var showingDetail = false

    var body: some View {
        Button {
            showingDetail = true
        } label: {
            card.overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(16)
            }
        }
        .buttonStyle(.plain)
        .detailPresentation(isPresented: $showingDetail, title: "Air Quality", systemImage: "aqi.medium") {
            AirQualityDetailView(airQuality: airQuality, timeZone: timeZone)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Label("AIR QUALITY", systemImage: "aqi.medium")
                .font(.caption)
                .foregroundStyle(.secondary)
            headline
            AirQualityMeter(level: airQuality.current.level)
            Text(AirQualityText.summary(airQuality))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                #if os(macOS)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                #else
                .fixedSize(horizontal: false, vertical: true)
                #endif
            #if os(macOS)
            if airQuality.hourly.isEmpty {
                Spacer(minLength: 0)
            } else {
                AirQualityForecastChart(
                    hours: Array(airQuality.hourly.prefix(Self.chartHours)),
                    timeZone: timeZone,
                    marksDays: false
                )
                .frame(minHeight: 70, maxHeight: .infinity)
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .weatherCard()
    }

    #if os(macOS)
    private static let spacing: CGFloat = 8
    private static let headlineFont: Font = .title2
    private static let chartHours = 48
    #else
    private static let spacing: CGFloat = 12
    private static let headlineFont: Font = .largeTitle
    #endif

    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(airQuality.current.level.title)
                .font(Self.headlineFont)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(AirQualityText.indexText(airQuality.current.index))
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ZStack {
        Color(red: 0.05, green: 0.12, blue: 0.3).ignoresSafeArea()
        VStack {
            AirQualityCard(airQuality: .preview(), timeZone: TimeZone(identifier: "Europe/Helsinki")!)
            AirQualityCard(airQuality: .preview(measured: false), timeZone: TimeZone(identifier: "Europe/Helsinki")!)
        }
        .padding()
    }
}
