import SwiftUI

/// Live 64-bin RGB + Luminance camera viewfinder histogram overlay.
struct HistogramOverlayView: View {
    let data: HistogramData

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                // Quarter-EV vertical grid lines matching Canon G7X live view histogram
                for tick in 1..<4 {
                    let x = size.width * CGFloat(tick) / 4.0
                    var grid = Path()
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: 0.75)
                }

                drawChannel(data.red, in: &context, size: size, color: Color(red: 0.96, green: 0.28, blue: 0.32))
                drawChannel(data.green, in: &context, size: size, color: Color(red: 0.24, green: 0.88, blue: 0.48))
                drawChannel(data.blue, in: &context, size: size, color: Color(red: 0.28, green: 0.62, blue: 0.98))
                drawChannel(data.luminance, in: &context, size: size, color: Color.white.opacity(0.85), fillOpacity: 0.14)
            }

            Text("RGB / Y")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
        }
        .frame(width: 132, height: 58)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                )
        )
        .accessibilityLabel("Live RGB and luminance histogram")
    }

    private func drawChannel(
        _ bins: [Double],
        in context: inout GraphicsContext,
        size: CGSize,
        color: Color,
        fillOpacity: Double = 0.22
    ) {
        guard bins.count > 1 else { return }
        let stepX = size.width / CGFloat(bins.count - 1)
        let insetH = size.height - 4

        var fillPath = Path()
        var strokePath = Path()
        fillPath.move(to: CGPoint(x: 0, y: size.height))

        for (index, val) in bins.enumerated() {
            let x = CGFloat(index) * stepX
            let y = size.height - CGFloat(min(max(val, 0), 1)) * insetH
            if index == 0 {
                strokePath.move(to: CGPoint(x: x, y: y))
            } else {
                strokePath.addLine(to: CGPoint(x: x, y: y))
            }
            fillPath.addLine(to: CGPoint(x: x, y: y))
        }

        fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
        fillPath.closeSubpath()

        context.fill(fillPath, with: .color(color.opacity(fillOpacity)))
        context.stroke(strokePath, with: .color(color.opacity(0.9)), lineWidth: 1.15)
    }
}
