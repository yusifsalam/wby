import SwiftUI

struct AuroraNotificationSection: View {
    @Binding var isOn: Bool
    @Binding var level: AuroraLevel

    var body: some View {
        Section {
            Toggle("Aurora", isOn: $isOn)
            if isOn {
                Picker("Lowest Chance", selection: $level) {
                    ForEach(AuroraLevel.notifiable, id: \.self) { level in
                        Text(level.title).tag(level)
                    }
                }
            }
        } footer: {
            Text("When the chance right now is high enough under a dark and clear enough sky, once a night at most.")
        }
    }
}

#Preview {
    @Previewable @State var settings = PlaceNotificationSettings()
    Form {
        AuroraNotificationSection(isOn: $settings.aurora, level: $settings.auroraLevel)
    }
}
