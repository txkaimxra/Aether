import SwiftUI

struct LivePingChartView: View {
    let history: [Int]
    let accent: Color

    var body: some View {
        Canvas { context, size in
            let values = history.isEmpty ? [0] : history
            let maxValue = max(values.max() ?? 1, 1)
            let minValue = min(values.min() ?? 0, maxValue - 1)
            let span = max(CGFloat(maxValue - minValue), 1)
            let step = values.count > 1 ? size.width / CGFloat(values.count - 1) : size.width

            var path = Path()
            for (index, value) in values.enumerated() {
                let x = CGFloat(index) * step
                let normalized = CGFloat(value - minValue) / span
                let y = size.height - (normalized * (size.height - 4)) - 2
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }

            context.stroke(
                path,
                with: .color(accent.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(height: 36)
        .accessibilityLabel(L10n.livePingChart)
    }
}
