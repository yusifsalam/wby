import SwiftUI

struct SummaryNotificationSection: View {
    @Binding var isOn: Bool
    @Binding var time: Date

    var body: some View {
        Section {
            Toggle("Daily Summary", isOn: $isOn)
            if isOn {
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, PlaceNotificationSettings.summaryTimeZone)
            }
        } footer: {
            Text("The day's forecast every morning, or whenever you choose, in Finnish time.")
        }
    }
}

#Preview {
    @Previewable @State var settings = PlaceNotificationSettings()
    Form {
        SummaryNotificationSection(isOn: $settings.dailySummary, time: $settings.summaryTime)
    }
}
