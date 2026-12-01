import SwiftUI

/// The shared frame of the per-day detail sheets: a pinned day strip over
/// horizontally swipeable day pages, each with the date, previous/next buttons,
/// and the day's content once its hours are loaded.
struct DaySheetContainer<Content: View>: View {
    let details: [DayDetail]
    let isLoadingHours: Bool
    @Binding var selection: String
    let isAvailable: (DayDetail) -> Bool
    let unavailableMessage: String
    let content: (DayDetail) -> Content

    init(
        details: [DayDetail],
        isLoadingHours: Bool,
        selection: Binding<String>,
        isAvailable: @escaping (DayDetail) -> Bool = { $0.hours.count >= 2 },
        unavailableMessage: String = "Hourly detail isn't available this far ahead.",
        @ViewBuilder content: @escaping (DayDetail) -> Content
    ) {
        self.details = details
        self.isLoadingHours = isLoadingHours
        self._selection = selection
        self.isAvailable = isAvailable
        self.unavailableMessage = unavailableMessage
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            DayStripView(details: details, selection: $selection)
                .padding([.horizontal, .top])
                .padding(.bottom, 8)
            pages
        }
    }

    @ViewBuilder
    private var pages: some View {
        #if os(iOS)
        TabView(selection: $selection) {
            ForEach(details.enumerated(), id: \.element.id) { i, detail in
                Tab(value: detail.id) {
                    page(detail, at: i)
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        if let i = details.firstIndex(where: { $0.id == selection }) {
            page(details[i], at: i)
                .id(details[i].id)
                .transition(.identity)
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.leftArrow) { step(to: i - 1) }
                .onKeyPress(.rightArrow) { step(to: i + 1) }
        }
        #endif
    }

    #if os(macOS)
    private func step(to target: Int) -> KeyPress.Result {
        guard details.indices.contains(target) else { return .ignored }
        withAnimation(.snappy) { selection = details[target].id }
        return .handled
    }
    #endif

    private func page(_ detail: DayDetail, at i: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                dateHeader(detail, at: i)
                Divider()
                if isAvailable(detail) {
                    content(detail)
                } else if isLoadingHours {
                    ProgressView("Loading hours…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    Text(unavailableMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .bottom])
            .padding(.top, 8)
        }
    }

    private func dateHeader(_ detail: DayDetail, at i: Int) -> some View {
        HStack {
            stepButton("chevron.left", label: "Previous day", target: i - 1)
            Spacer()
            Text(detail.fullDate)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
            stepButton("chevron.right", label: "Next day", target: i + 1)
        }
    }

    private func stepButton(_ systemImage: String, label: String, target: Int) -> some View {
        Button {
            guard details.indices.contains(target) else { return }
            withAnimation(.snappy) { selection = details[target].id }
        } label: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(.fill.tertiary, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!details.indices.contains(target))
        .accessibilityLabel(label)
    }
}

#Preview {
    @Previewable @State var selection = PreviewData.makeDaily()[0].date
    DaySheetContainer(
        details: DayDetail.build(
            days: PreviewData.makeDaily(),
            hours: PreviewData.makeFullDay(),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        ),
        isLoadingHours: false,
        selection: $selection
    ) { detail in
        Text(detail.conditionDescription)
    }
}
