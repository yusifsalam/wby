import SwiftUI

struct SettingsView: View {
    @AppStorage("dynamicEffectsEnabled") private var dynamicEffectsEnabled = true
    @AppStorage(MapRampStyle.storageKey) private var mapRamp: MapRampStyle = .smooth
    @State private var showingPurgeConfirmation = false
    @State private var cachePurged = false
    #if os(macOS)
    @AppStorage("showsMenuBarExtra") private var showsMenuBarExtra = true
    #else
    var notifications: PushNotifications?
    var notificationPlaces: [NotificationPlace] = []
    #endif

    var body: some View {
        Form {
            #if os(iOS)
            if let notifications {
                Section {
                    NavigationLink("Notifications") {
                        NotificationSettingsView(places: notificationPlaces, push: notifications)
                    }
                } footer: {
                    Text("Warnings, rain, aurora, and a daily summary for the places you choose.")
                }
            }
            #endif

            #if os(macOS)
            Section {
                Toggle("Show in Menu Bar", isOn: $showsMenuBarExtra)
            } footer: {
                Text("Keeps the temperature at your location in the menu bar.")
            }
            #endif

            Section {
                Toggle("Dynamic Background Effects", isOn: $dynamicEffectsEnabled)
            } footer: {
                Text("Shows rain, snow, and other animated weather effects in the background.")
            }

            Section {
                Picker("Map Colors", selection: $mapRamp) {
                    ForEach(MapRampStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
            } header: {
                Text("Map weather overlay")
            } footer: {
                Text("Stepped colors band temperature every 2 °C and match the radar classes FMI uses for rain.")
            }

            Section {
                Button(role: .destructive) {
                    showingPurgeConfirmation = true
                } label: {
                    Text(cachePurged ? "Cache Cleared" : "Clear Cache")
                }
                .disabled(cachePurged)
                .confirmationDialog("Clear all cached weather data?", isPresented: $showingPurgeConfirmation, titleVisibility: .visible) {
                    Button("Clear Cache", role: .destructive) {
                        URLCache.shared.removeAllCachedResponses()
                        cachePurged = true
                    }
                }
            } footer: {
                Text("Removes cached weather and climate data. Fresh data will be fetched on next load.")
            }

            Section("Credits") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weather Data")
                    Text("Observations, forecasts, radar, warnings, and climate normals from the Finnish Meteorological Institute (FMI) open data, licensed under CC BY 4.0.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Aurora Forecasts")
                    Text("Next-hour aurora (OVATION model) and the 3-day Kp forecast from the NOAA Space Weather Prediction Center (SWPC).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Moon Imagery")
                    Text("Surface brightness from the Clementine 750 nm global mosaic (NASA, U.S. Department of Defense, USGS Astrogeology Science Center). Relief from Lunar Reconnaissance Orbiter LOLA elevation data (NASA Goddard Space Flight Center).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Settings")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
