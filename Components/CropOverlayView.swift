import SwiftUI

/// Interactive Rule-of-Thirds crop frame overlay allowing corner-drag resizing and interior pan within fixed or free aspect ratios.
struct CropOverlayView: View {
    @Binding var cropRect: NormalizedCropRect
    let aspectPreset: CropAspectPreset
    let transposeAspect: Bool
    let imageAspectRatio: CGFloat // width / height of the uncropped oriented image
    var onCropEnded: () -> Void

    @State private var dragStartRect: NormalizedCropRect?

    var body: some View {
        GeometryReader { geo in
            let frame = fittedRect(for: imageAspectRatio, in: geo.size)
            let boxX = frame.minX + CGFloat(cropRect.x) * frame.width
            let boxY = frame.minY + CGFloat(cropRect.y) * frame.height
            let boxW = CGFloat(cropRect.width) * frame.width
            let boxH = CGFloat(cropRect.height) * frame.height

            ZStack(alignment: .topLeading) {
                // Dimmed exterior mask outside active crop rectangle
                Path { path in
                    path.addRect(frame)
                    path.addRect(CGRect(x: boxX, y: boxY, width: boxW, height: boxH))
                }
                .fill(Color.black.opacity(0.54), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                // Active crop rectangle + Rule-of-Thirds grid + interior drag-to-pan
                ZStack {
                    Rectangle()
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.5)

                    // Rule-of-Thirds lines
                    Path { p in
                        for idx in 1...2 {
                            let fx = boxW * CGFloat(idx) / 3.0
                            p.move(to: CGPoint(x: fx, y: 0))
                            p.addLine(to: CGPoint(x: fx, y: boxH))

                            let fy = boxH * CGFloat(idx) / 3.0
                            p.move(to: CGPoint(x: 0, y: fy))
                            p.addLine(to: CGPoint(x: boxW, y: fy))
                        }
                    }
                    .stroke(Color.white.opacity(0.35), lineWidth: 0.75)
                }
                .frame(width: max(24, boxW), height: max(24, boxH))
                .contentShape(Rectangle())
                .offset(x: boxX, y: boxY)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if dragStartRect == nil { dragStartRect = cropRect }
                            guard let base = dragStartRect, frame.width > 1, frame.height > 1 else { return }
                            let dx = Double(value.translation.width / frame.width)
                            let dy = Double(value.translation.height / frame.height)
                            var updated = base
                            updated.x = min(max(base.x + dx, 0.0), 1.0 - base.width)
                            updated.y = min(max(base.y + dy, 0.0), 1.0 - base.height)
                            cropRect = updated.clamped()
                        }
                        .onEnded { _ in
                            dragStartRect = nil
                            onCropEnded()
                        }
                )

                // Four L-bracket corner handles
                cornerHandle(at: CGPoint(x: boxX, y: boxY), corner: .topLeading, frame: frame)
                cornerHandle(at: CGPoint(x: boxX + boxW, y: boxY), corner: .topTrailing, frame: frame)
                cornerHandle(at: CGPoint(x: boxX, y: boxY + boxH), corner: .bottomLeading, frame: frame)
                cornerHandle(at: CGPoint(x: boxX + boxW, y: boxY + boxH), corner: .bottomTrailing, frame: frame)
            }
        }
    }

    private enum Corner {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    private func cornerHandle(at point: CGPoint, corner: Corner, frame: CGRect) -> some View {
        Circle()
            .fill(AppTheme.amberDial)
            .frame(width: 20, height: 20)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 2))
            .shadow(color: .black.opacity(0.5), radius: 2)
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if dragStartRect == nil { dragStartRect = cropRect }
                        guard let base = dragStartRect, frame.width > 1, frame.height > 1 else { return }
                        let dx = Double(value.translation.width / frame.width)
                        let dy = Double(value.translation.height / frame.height)
                        cropRect = resizedRect(base: base, corner: corner, dx: dx, dy: dy)
                    }
                    .onEnded { _ in
                        dragStartRect = nil
                        onCropEnded()
                    }
            )
    }

    private func resizedRect(base: NormalizedCropRect, corner: Corner, dx: Double, dy: Double) -> NormalizedCropRect {
        let minSpan = 0.16
        var left = base.x
        var top = base.y
        var right = base.x + base.width
        var bottom = base.y + base.height

        switch corner {
        case .topLeading:
            left = min(max(0.0, left + dx), right - minSpan)
            top = min(max(0.0, top + dy), bottom - minSpan)
        case .topTrailing:
            right = max(min(1.0, right + dx), left + minSpan)
            top = min(max(0.0, top + dy), bottom - minSpan)
        case .bottomLeading:
            left = min(max(0.0, left + dx), right - minSpan)
            bottom = max(min(1.0, bottom + dy), top + minSpan)
        case .bottomTrailing:
            right = max(min(1.0, right + dx), left + minSpan)
            bottom = max(min(1.0, bottom + dy), top + minSpan)
        }

        var w = right - left
        var h = bottom - top

        if let rawTarget = aspectPreset.aspectRatio {
            let targetAspect = transposeAspect ? (1.0 / rawTarget) : rawTarget
            // In normalized coordinates, pixelWidth / pixelHeight = (w * imageAspect) / h = targetAspect
            let normalizedRatio = targetAspect / Double(max(0.1, imageAspectRatio))
            h = w / normalizedRatio
            if top + h > 1.0 {
                h = 1.0 - top
                w = h * normalizedRatio
            }
            if left + w > 1.0 {
                w = 1.0 - left
                h = w / normalizedRatio
            }
        }

        return NormalizedCropRect(x: left, y: top, width: w, height: h).clamped()
    }

    private func fittedRect(for aspect: CGFloat, in container: CGSize) -> CGRect {
        guard container.width > 0, container.height > 0, aspect > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let containerAspect = container.width / container.height
        if aspect > containerAspect {
            let w = container.width
            let h = w / aspect
            return CGRect(x: 0, y: (container.height - h) * 0.5, width: w, height: h)
        } else {
            let h = container.height
            let w = h * aspect
            return CGRect(x: (container.width - w) * 0.5, y: 0, width: w, height: h)
        }
    }
}
