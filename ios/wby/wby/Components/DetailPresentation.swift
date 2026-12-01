import SwiftUI

extension View {
    /// A card's detail: a sheet on iOS, a popover anchored to the card on macOS.
    func detailPresentation<Content: View>(
        isPresented: Binding<Bool>,
        title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        coversWeatherBackground(isPresented.wrappedValue)
            .sheet(isPresented: isPresented) {
                NavigationStack { content() }
            }
        #else
        detailPopover(isPresented: isPresented, title: title, systemImage: systemImage, content: content)
        #endif
    }

    /// The macOS half of `detailPresentation`, for details iOS presents elsewhere.
    @ViewBuilder
    func detailPopover<Content: View>(
        isPresented: Binding<Bool>,
        title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(macOS)
        popover(isPresented: isPresented) {
            DetailPopover(title: title, systemImage: systemImage, content: content)
        }
        .transformPreference(DetailPopoverPresentedKey.self) { $0 = $0 || isPresented.wrappedValue }
        #else
        self
        #endif
    }
}

#if os(macOS)
/// Read by the page so it can stop scrolling while a card's popover is open.
nonisolated struct DetailPopoverPresentedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct DetailPopover<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .padding(.top, 14)
                .padding(.bottom, 2)
            content()
        }
        .scrollIndicators(.never)
        .environment(\.isScrollEnabled, true)
        .frame(width: 400, height: 680)
    }
}
#endif
