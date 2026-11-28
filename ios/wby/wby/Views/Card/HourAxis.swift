import Charts
import SwiftUI

/// "00 06 12 18" under a full-day chart whose x values are hours 0–24, each
/// label centered on its hour slot.
enum HourAxis {
    static var marks: some AxisContent {
        AxisMarks(values: [0.5, 6.5, 12.5, 18.5]) { value in
            AxisValueLabel(anchor: .top) {
                if let x = value.as(Double.self) {
                    Text(String(format: "%02d", Int(x)))
                }
            }
        }
    }
}

#Preview {
    Chart {
        RuleMark(y: .value("Base", 0))
    }
        .chartXScale(domain: 0...24)
        .chartXAxis { HourAxis.marks }
        .frame(height: 40)
        .padding()
}
