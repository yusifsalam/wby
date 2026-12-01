import SwiftUI

struct GlassCloseButton: View {
    var title: LocalizedStringKey = "Close"
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: "xmark", role: .close, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(.primary)
            #if os(macOS)
            .keyboardShortcut(.cancelAction)
            #endif
    }
}
