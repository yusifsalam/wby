import SwiftUI

struct RainNotificationSection: View {
    @Binding var starting: Bool
    @Binding var stopping: Bool

    var body: some View {
        Section {
            Toggle("Starting Soon", isOn: $starting)
            Toggle("Stopping Soon", isOn: $stopping)
        } header: {
            Text("Rain and Snow")
        } footer: {
            Text("From the radar forecast for the next hour, about half an hour ahead.")
        }
    }
}

#Preview {
    @Previewable @State var settings = PlaceNotificationSettings()
    Form {
        RainNotificationSection(starting: $settings.rainStarting, stopping: $settings.rainStopping)
    }
}
