import SwiftUI
import UIKit

/// Tactile camera-dial slider with center-zero detent haptics, monospaced value badge, and double-tap reset.
struct CameraSliderRow: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue: Double = 0.0
    var step: Double = 1.0
    var format: String = "%.0f"
    var unitSuffix: String = ""
    var accentColor: Color = AppTheme.amberDial
    var onEditingEnded: (() -> Void)? = nil

    @State private var lastHapticStep: Int = Int.min

    private var isModified: Bool {
        abs(value - defaultValue) > (step * 0.35)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isModified ? accentColor : AppTheme.textSecondary)
                    .frame(width: 18)

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isModified ? AppTheme.textPrimary : AppTheme.textSecondary)

                Spacer()

                Button {
                    guard isModified else { return }
                    HapticsEngine.mediumTick()
                    value = defaultValue
                    onEditingEnded?()
                } label: {
                    HStack(spacing: 4) {
                        Text(formattedValue)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(isModified ? accentColor : AppTheme.textSecondary)
                        if isModified {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(AppTheme.textMuted)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(isModified ? accentColor.opacity(0.15) : AppTheme.surfaceElevated)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reset \(title), current value \(formattedValue)")
            }

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let span = range.upperBound - range.lowerBound
                let normalized = CGFloat((value - range.lowerBound) / span)
                let zeroNormalized = CGFloat((defaultValue - range.lowerBound) / span)
                let thumbX = min(max(normalized * width, 0), width)
                let zeroX = min(max(zeroNormalized * width, 0), width)

                ZStack(alignment: .leading) {
                    // Dial scale tick marks
                    HStack(spacing: 0) {
                        ForEach(0..<21, id: \.self) { idx in
                            Rectangle()
                                .fill(idx == 10 && range.lowerBound < 0 ? Color.white.opacity(0.42) : Color.white.opacity(0.12))
                                .frame(width: 1, height: idx % 5 == 0 ? 8 : 4)
                            if idx < 20 {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 4)

                    // Base track
                    Capsule()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 4)

                    // Active fill from default/zero anchor to thumb
                    let fillStart = min(zeroX, thumbX)
                    let fillWidth = max(2, abs(thumbX - zeroX))
                    Capsule()
                        .fill(isModified ? accentColor : Color.white.opacity(0.28))
                        .frame(width: fillWidth, height: 4)
                        .offset(x: fillStart)

                    // Zero anchor dot
                    Circle()
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 5, height: 5)
                        .offset(x: zeroX - 2.5)

                    // Knurled camera thumb
                    Circle()
                        .fill(AppTheme.textPrimary)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle()
                                .strokeBorder(isModified ? accentColor : Color.black.opacity(0.35), lineWidth: 2.5)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                        .offset(x: thumbX - 10)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let fraction = min(max(Double(drag.location.x / width), 0.0), 1.0)
                            var raw = range.lowerBound + fraction * span
                            // Magnetic snap around default value
                            if abs(raw - defaultValue) < (span * 0.014) {
                                raw = defaultValue
                            } else {
                                raw = (raw / step).rounded() * step
                            }
                            let clamped = min(max(raw, range.lowerBound), range.upperBound)
                            triggerHapticIfNeeded(for: clamped)
                            value = clamped
                        }
                        .onEnded { _ in
                            lastHapticStep = Int.min
                            onEditingEnded?()
                        }
                )
                .onTapGesture(count: 2) {
                    HapticsEngine.mediumTick()
                    value = defaultValue
                    onEditingEnded?()
                }
            }
            .frame(height: 26)
        }
        .padding(.vertical, 4)
    }

    private var formattedValue: String {
        let sign = (value > 0.004 && range.lowerBound < 0) ? "+" : ""
        let cleanVal = abs(value) < 0.004 ? 0.0 : value
        return "\(sign)\(String(format: format, cleanVal))\(unitSuffix)"
    }

    private func triggerHapticIfNeeded(for newValue: Double) {
        if abs(newValue - defaultValue) < 0.001 && abs(value - defaultValue) >= 0.001 {
            HapticsEngine.mediumTick()
            return
        }
        let span = range.upperBound - range.lowerBound
        let bucketCount = 24.0
        let currentBucket = Int(((newValue - range.lowerBound) / span * bucketCount).rounded())
        if currentBucket != lastHapticStep {
            lastHapticStep = currentBucket
            HapticsEngine.selectionTick()
        }
    }
}

@MainActor
enum HapticsEngine {
    private static let selection = UISelectionFeedbackGenerator()
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)

    static func selectionTick() {
        selection.selectionChanged()
    }

    static func lightTick() {
        lightImpact.impactOccurred(intensity: 0.65)
    }

    static func mediumTick() {
        mediumImpact.impactOccurred()
    }
}
