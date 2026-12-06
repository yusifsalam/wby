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
        modifier(DetailPopoverModifier(
            isPresented: isPresented,
            title: title,
            systemImage: systemImage,
            popoverContent: content
        ))
        #else
        self
        #endif
    }
}

#if os(macOS)
/// The main window's frame in global coordinates; detail popovers stay inside it.
final class DetailPopoverBounds {
    var rect: CGRect?
}

extension EnvironmentValues {
    @Entry var detailPopoverBounds: DetailPopoverBounds?
}

/// Read by the page so it can stop scrolling while a card's popover is open.
nonisolated struct DetailPopoverPresentedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private final class AnchorFrame {
    var rect: CGRect = .null
}

private struct DetailPopoverModifier<PopoverContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let title: LocalizedStringKey
    let systemImage: String
    let popoverContent: () -> PopoverContent

    @Environment(\.detailPopoverBounds) private var bounds
    @State private var anchorFrame = AnchorFrame()

    func body(content: Content) -> some View {
        let presented = isPresented
        let placement = DetailPopoverPlacement(anchor: anchorFrame.rect, bounds: bounds?.rect)
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchorFrame.rect = $0 }
            .popover(
                isPresented: $isPresented,
                attachmentAnchor: placement.attachmentAnchor,
                arrowEdge: placement.arrowEdge
            ) {
                DetailPopover(title: title, systemImage: systemImage, size: placement.size, content: popoverContent)
            }
            .transformPreference(DetailPopoverPresentedKey.self) { $0 = $0 || presented }
    }
}

/// Where a detail popover attaches to its card so that it fits inside the window.
private struct DetailPopoverPlacement {
    static let preferredSize = CGSize(width: 400, height: 680)
    static let minimumHeight: CGFloat = 360
    static let margin: CGFloat = 10
    static let arrow: CGFloat = 16

    var size = preferredSize
    var arrowEdge: Edge?
    var attachmentAnchor = PopoverAttachmentAnchor.rect(.bounds)

    init(anchor: CGRect, bounds: CGRect?) {
        guard let bounds, !anchor.isNull, !anchor.isEmpty else { return }
        let area = bounds.insetBy(dx: Self.margin, dy: Self.margin)
        let width = min(Self.preferredSize.width, area.width - Self.arrow)
        let height = min(Self.preferredSize.height, area.height)

        let right = area.maxX - anchor.maxX - Self.arrow
        let left = anchor.minX - area.minX - Self.arrow
        let below = area.maxY - anchor.maxY - Self.arrow
        let above = anchor.minY - area.minY - Self.arrow

        if right >= width || left >= width {
            let trailing = right >= width
            beside(
                anchor: anchor,
                area: area,
                trailing: trailing,
                x: trailing ? anchor.maxX : anchor.minX,
                size: CGSize(width: width, height: height)
            )
        } else if max(below, above) >= Self.minimumHeight {
            let size = CGSize(width: width, height: min(height, max(below, above)))
            let x = Self.clamp(anchor.midX, area.minX + size.width / 2, area.maxX - size.width / 2, within: anchor.minX...anchor.maxX)
            self.size = size
            arrowEdge = below >= above ? .bottom : .top
            attachmentAnchor = .rect(.rect(CGRect(x: x - anchor.minX, y: 0, width: 1, height: anchor.height)))
        } else {
            let trailing = right >= left
            let x = trailing
                ? max(anchor.minX, area.maxX - Self.arrow - width)
                : min(anchor.maxX, area.minX + Self.arrow + width)
            beside(anchor: anchor, area: area, trailing: trailing, x: x, size: CGSize(width: width, height: height))
        }
    }

    private mutating func beside(anchor: CGRect, area: CGRect, trailing: Bool, x: CGFloat, size: CGSize) {
        let y = Self.clamp(anchor.midY, area.minY + size.height / 2, area.maxY - size.height / 2, within: anchor.minY...anchor.maxY)
        self.size = size
        arrowEdge = trailing ? .trailing : .leading
        attachmentAnchor = .rect(.rect(CGRect(x: x - anchor.minX, y: y - anchor.minY, width: 1, height: 1)))
    }

    private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat, within limits: ClosedRange<CGFloat>) -> CGFloat {
        let fitted = lower <= upper ? min(max(value, lower), upper) : (lower + upper) / 2
        return min(max(fitted, limits.lowerBound), limits.upperBound)
    }
}

private struct DetailPopover<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let size: CGSize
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
        .frame(width: size.width, height: size.height)
    }
}
#endif
