import DesignSystem
import SwiftUI

/// A diagram in the large view (pure): fitted to the space at first, then zoomed (pinch, ⌘+ / ⌘−, the buttons) and
/// panned (scrolling, or dragging the canvas) — for diagrams with many boxes.
struct ZoomableDiagramView: View {
    let diagram: ChangeDiagram
    var blend: Double?
    var contract: (String) -> ContractChange? = { _ in nil }
    var open: (CodeLocationText) -> Void = { _ in }

    /// `nil`: fitted to the space (follows the window's size).
    @State private var zoom: CGFloat?
    @State private var position = ScrollPosition()
    @State private var offset = CGPoint.zero
    @State private var viewport = CGSize.zero
    @State private var pinchStart: CGFloat?
    @State private var dragStart: CGPoint?

    static let zoomRange: ClosedRange<CGFloat> = 0.15...3
    /// Fitting never enlarges a small diagram beyond this.
    private static let largestFit: CGFloat = 1.3
    private static let step: CGFloat = 1.25

    var body: some View {
        let size = ChangeDiagramView.size(of: diagram, isCompact: false)
        GeometryReader { geometry in
            let fit = Self.fit(size, in: geometry.size)
            let scale = zoom ?? fit
            ScrollView([.horizontal, .vertical]) {
                ChangeDiagramView(diagram: diagram, blend: blend, isCompact: false, contract: contract, open: open)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
                    // Smaller than the space: centered.
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                    .contentShape(Rectangle())
                    .gesture(pan)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGPoint.self, of: { $0.contentOffset }, action: { offset = $1 })
            .simultaneousGesture(pinch(scale: scale))
            .overlay(alignment: .bottomTrailing) {
                ZoomControls(
                    scale: scale, isFitted: zoom == nil,
                    zoomIn: { setZoom(scale * Self.step, from: scale, around: center) },
                    zoomOut: { setZoom(scale / Self.step, from: scale, around: center) },
                    fit: { withAnimation(.snappy) { zoom = nil } }
                )
                .padding(10)
            }
            .onAppear { viewport = geometry.size }
            .onChange(of: geometry.size) { viewport = $1 }
        }
    }

    private var center: CGPoint { CGPoint(x: viewport.width / 2, y: viewport.height / 2) }

    static func fit(_ size: CGSize, in space: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0, space.width > 0, space.height > 0 else { return 1 }
        let fit = min(space.width / size.width, space.height / size.height, largestFit)
        return min(max(fit, zoomRange.lowerBound), zoomRange.upperBound)
    }

    /// The scroll offset that keeps the diagram's point under `anchor` (in the visible area) there at the new scale.
    /// A diagram smaller than the space is centered: its margin is taken out before and added back after.
    static func offset(
        keeping anchor: CGPoint, from offset: CGPoint, zoom: (from: CGFloat, to: CGFloat), size: CGSize,
        viewport: CGSize
    ) -> CGPoint {
        let (scale, new) = zoom
        func axis(_ offset: CGFloat, _ anchor: CGFloat, _ length: CGFloat, _ visible: CGFloat) -> CGFloat {
            let margin = { (scale: CGFloat) in max((visible - length * scale) / 2, 0) }
            let point = (offset + anchor - margin(scale)) / scale
            return max(point * new + margin(new) - anchor, 0)
        }
        return CGPoint(
            x: axis(offset.x, anchor.x, size.width, viewport.width),
            y: axis(offset.y, anchor.y, size.height, viewport.height))
    }

    private func setZoom(_ target: CGFloat, from scale: CGFloat, around anchor: CGPoint) {
        let new = min(max(target, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        guard new != scale else { return }
        let size = ChangeDiagramView.size(of: diagram, isCompact: false)
        let next = Self.offset(keeping: anchor, from: offset, zoom: (scale, new), size: size, viewport: viewport)
        zoom = new
        position.scrollTo(point: next)
    }

    private func pinch(scale: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? scale
                pinchStart = start
                setZoom(start * value.magnification, from: scale, around: value.startLocation)
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// Dragging the canvas moves it, like a hand tool (global coordinates: the content moves while dragging).
    private var pan: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                let start = dragStart ?? offset
                dragStart = start
                position.scrollTo(
                    point: CGPoint(
                        x: max(start.x - value.translation.width, 0), y: max(start.y - value.translation.height, 0)))
            }
            .onEnded { _ in dragStart = nil }
    }
}

/// Zoom out, the scale (a click fits the diagram again), zoom in (pure).
struct ZoomControls: View {
    let scale: CGFloat
    let isFitted: Bool
    let zoomIn: () -> Void
    let zoomOut: () -> Void
    let fit: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: zoomOut) { Image(systemName: "minus.magnifyingglass") }
                .keyboardShortcut("-", modifiers: .command)
                .help("Zoom Out (⌘−)")
                .disabled(scale <= ZoomableDiagramView.zoomRange.lowerBound)
            Button(action: fit) {
                Text(isFitted ? String(localized: "Fit") : "\(Int((scale * 100).rounded())) %")
                    .monospacedDigit()
                    .frame(minWidth: 44)
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            .help("Fit to Window (⌥⌘0)")
            .disabled(isFitted)
            Button(action: zoomIn) { Image(systemName: "plus.magnifyingglass") }
                .keyboardShortcut("+", modifiers: .command)
                .help("Zoom In (⌘+)")
                .disabled(scale >= ZoomableDiagramView.zoomRange.upperBound)
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(SylvraColor.codeHairline))
    }
}

#Preview("Zoomable") {
    if let diagram = ChangeVisuals.preview.diagrams.first {
        ZoomableDiagramView(diagram: diagram)
            .frame(width: 700, height: 420)
    }
}

#Preview("Zoom controls") {
    ZoomControls(scale: 1.56, isFitted: false, zoomIn: {}, zoomOut: {}, fit: {})
        .padding()
}
