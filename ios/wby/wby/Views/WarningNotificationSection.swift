import SwiftUI

struct WarningNotificationSection: View {
    @Binding var isOn: Bool
    @Binding var severity: WarningSeverity
    @Binding var marine: Bool

    var body: some View {
        Section {
            Toggle("Weather Warnings", isOn: $isOn)
            if isOn {
                Picker("Least Severe", selection: $severity) {
                    ForEach(WarningSeverity.allCases, id: \.self) { severity in
                        Text(severity.title).tag(severity)
                    }
                }
                Toggle("Marine Warnings", isOn: $marine)
            }
        } footer: {
            Text("Warnings from the Finnish Meteorological Institute, once when issued and again if one grows more severe. Marine warnings are those for sea areas within 10 km.")
        }
    }
}

#Preview {
    @Previewable @State var settings = PlaceNotificationSettings()
    Form {
        WarningNotificationSection(
            isOn: $settings.warnings,
            severity: $settings.warningSeverity,
            marine: $settings.marineWarnings
        )
    }
}
