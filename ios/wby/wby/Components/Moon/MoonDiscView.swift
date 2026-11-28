import SwiftUI

struct MoonDiscView: View {
    let phase: Double
    var orientation: Moon.Orientation?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(ShaderLibrary.wby_moon(
                .boundingRect,
                .float(phase),
                .float(orientation?.sunAngle ?? (phase < 0.5 ? -.pi / 2 : .pi / 2)),
                .float(orientation?.rotation ?? 0),
                .float(displayScale),
                .image(Image("MoonMap"))
            ))
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

#Preview {
    let phases: [(String, Double)] = [
        ("Waxing crescent", 0.12),
        ("First quarter", 0.25),
        ("Waxing gibbous", 0.38),
        ("Full", 0.5),
        ("Waning gibbous", 0.62),
        ("Last quarter", 0.75),
        ("Waning crescent", 0.88),
        ("New", 0.0),
    ]
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 24) {
            ForEach(phases, id: \.1) { name, phase in
                VStack {
                    MoonDiscView(phase: phase)
                        .frame(width: 120, height: 120)
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding()
    }
    .background(Color(red: 0.05, green: 0.11, blue: 0.30))
}
