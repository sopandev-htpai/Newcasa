import SwiftUI

/// Interactive crop rectangle drawn over the fitted image.
/// `crop` is normalised (0…1) with top-left origin, relative to the image.
struct CropOverlayView: View {
    let canvasSize: CGSize
    let fitRect: CGRect          // frame of the fitted image in canvas coordinates
    @Binding var crop: CGRect
    var aspect: CGFloat? = nil   // fixed width/height ratio in normalised space; nil = free

    private let minSide: CGFloat = 0.05
    private let handleSize: CGFloat = 14
    @State private var dragStart: CGRect?

    private enum Corner: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    private var viewRect: CGRect {
        CGRect(
            x: fitRect.minX + crop.minX * fitRect.width,
            y: fitRect.minY + crop.minY * fitRect.height,
            width: crop.width * fitRect.width,
            height: crop.height * fitRect.height
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Dim everything outside the crop
            Path { p in
                p.addRect(CGRect(origin: .zero, size: canvasSize))
                p.addRect(viewRect)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // Rule-of-thirds grid
            Path { p in
                for i in 1...2 {
                    let x = viewRect.minX + viewRect.width * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: viewRect.minY))
                    p.addLine(to: CGPoint(x: x, y: viewRect.maxY))
                    let y = viewRect.minY + viewRect.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: viewRect.minX, y: y))
                    p.addLine(to: CGPoint(x: viewRect.maxX, y: y))
                }
            }
            .stroke(Color.white.opacity(0.4), lineWidth: 0.5)
            .allowsHitTesting(false)

            // Border
            Path { p in p.addRect(viewRect) }
                .stroke(Color.white, lineWidth: 1.5)
                .allowsHitTesting(false)

            // Move area (drag inside the rect)
            Color.clear
                .contentShape(Rectangle())
                .frame(width: max(viewRect.width, 1), height: max(viewRect.height, 1))
                .position(x: viewRect.midX, y: viewRect.midY)
                .gesture(moveGesture)

            // Corner handles
            ForEach(Array(Corner.allCases.enumerated()), id: \.offset) { _, corner in
                Circle()
                    .fill(.white)
                    .frame(width: handleSize, height: handleSize)
                    .shadow(radius: 2)
                    .position(position(of: corner))
                    .gesture(resizeGesture(corner))
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }

    // MARK: - Gestures

    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { v in
                if dragStart == nil { dragStart = crop }
                guard let s = dragStart else { return }
                let dx = v.translation.width / fitRect.width
                let dy = v.translation.height / fitRect.height
                var c = s
                c.origin.x = min(max(0, s.minX + dx), 1 - s.width)
                c.origin.y = min(max(0, s.minY + dy), 1 - s.height)
                crop = c
            }
            .onEnded { _ in dragStart = nil }
    }

    private func resizeGesture(_ corner: Corner) -> some Gesture {
        DragGesture()
            .onChanged { v in
                if dragStart == nil { dragStart = crop }
                guard let s = dragStart else { return }
                let dx = v.translation.width / fitRect.width
                let dy = v.translation.height / fitRect.height

                if let aspect {
                    crop = constrainedResize(start: s, corner: corner, dx: dx, aspect: aspect)
                    return
                }

                var minX = s.minX, maxX = s.maxX, minY = s.minY, maxY = s.maxY
                switch corner {
                case .topLeft:
                    minX = min(max(0, s.minX + dx), s.maxX - minSide)
                    minY = min(max(0, s.minY + dy), s.maxY - minSide)
                case .topRight:
                    maxX = max(min(1, s.maxX + dx), s.minX + minSide)
                    minY = min(max(0, s.minY + dy), s.maxY - minSide)
                case .bottomLeft:
                    minX = min(max(0, s.minX + dx), s.maxX - minSide)
                    maxY = max(min(1, s.maxY + dy), s.minY + minSide)
                case .bottomRight:
                    maxX = max(min(1, s.maxX + dx), s.minX + minSide)
                    maxY = max(min(1, s.maxY + dy), s.minY + minSide)
                }
                crop = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            }
            .onEnded { _ in dragStart = nil }
    }

    /// Fixed-ratio resize: the dragged corner drives the width, the height
    /// follows, and the opposite corner stays anchored.
    private func constrainedResize(start s: CGRect, corner: Corner, dx: CGFloat, aspect: CGFloat) -> CGRect {
        let isLeft = (corner == .topLeft || corner == .bottomLeft)
        let isTop  = (corner == .topLeft || corner == .topRight)

        let availW = isLeft ? s.maxX : 1 - s.minX
        let availH = isTop  ? s.maxY : 1 - s.minY
        let maxW = min(availW, availH * aspect)
        let minW = max(minSide, minSide * aspect)

        var w = isLeft ? s.width - dx : s.width + dx
        w = min(max(minW, w), maxW)
        let h = w / aspect

        let minX = isLeft ? s.maxX - w : s.minX
        let minY = isTop  ? s.maxY - h : s.minY
        return CGRect(x: minX, y: minY, width: w, height: h)
    }

    private func position(of corner: Corner) -> CGPoint {
        switch corner {
        case .topLeft:     return CGPoint(x: viewRect.minX, y: viewRect.minY)
        case .topRight:    return CGPoint(x: viewRect.maxX, y: viewRect.minY)
        case .bottomLeft:  return CGPoint(x: viewRect.minX, y: viewRect.maxY)
        case .bottomRight: return CGPoint(x: viewRect.maxX, y: viewRect.maxY)
        }
    }
}
