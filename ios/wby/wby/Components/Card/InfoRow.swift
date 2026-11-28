import SwiftUI

/// A label and a secondary value on one line, for the stacked rows of a
/// detail card.
struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.subheadline)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// The hairline between `InfoRow`s.
struct InfoRowDivider: View {
    var body: some View {
        Divider().overlay(Color.primary.opacity(0.16))
    }
}
