import DesignSystem
import SwiftUI

/// The diff's scroll bar with an overview (pure): where lines were added, removed or changed, where the AI found
/// something (findings, signs of slop) and where comment threads are, along the whole diff. A click on a mark
/// goes to its row, elsewhere it scrolls there; dragging scrolls. The visible part is drawn over it
/// (`DiffOverviewThumb`).
struct DiffOverviewRuler: View {
    let overview: DiffOverview
    var jump: (String) -> Void = { _ in }
    /// Scrolls so the given fraction of the diff is at the middle of the view.
    var scroll: (Double) -> Void = { _ in }

    static let width: CGFloat = 14
    /// Marks stay visible in a long diff.
    private static let minimumMarkHeight: CGFloat = 2
    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                SylvraColor.codeGutter
                Rectangle().fill(.separator).frame(width: 1)
                Canvas { context, size in draw(in: &context, size: size) }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if value.translation.height.magnitude > 2 { isDragging = true }
                        if isDragging { scroll(fraction(value.location.y, height: height)) }
                    }
                    .onEnded { value in
                        defer { isDragging = false }
                        guard !isDragging else { return }
                        click(at: value.location.y, height: height)
                    }
            )
        }
        .frame(width: Self.width)
        .help(
            "Overview: changes, AI findings, signs of slop and comments in the whole diff. Click to go there, drag to scroll."
        )
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard overview.rowCount > 0 else { return }
        let rowHeight = size.height / CGFloat(overview.rowCount)
        for mark in overview.marks {
            let top = CGFloat(mark.rows.lowerBound) * rowHeight
            let height = max(CGFloat(mark.rows.count) * rowHeight, Self.minimumMarkHeight)
            let (x, width) = Self.lane(of: mark.kind)
            let rect = CGRect(x: x, y: min(top, size.height - height), width: width, height: height)
            switch mark.kind {
            case .comment:
                let dot = CGRect(x: x, y: rect.minY, width: width, height: max(height, width))
                context.fill(Path(ellipseIn: dot), with: .color(SylvraColor.brandPrimary))
            default:
                context.fill(Path(rect), with: .color(Self.color(of: mark.kind)))
            }
        }
    }

    /// Changes on the left, findings, slop and comments on the right.
    private static func lane(of kind: DiffOverview.Kind) -> (x: CGFloat, width: CGFloat) {
        switch kind {
        case .added, .removed, .changed: (3, 5)
        case .finding: (9, 3)
        case .slop: (12, 2)
        case .comment: (8.5, 4)
        }
    }

    private static func color(of kind: DiffOverview.Kind) -> Color {
        switch kind {
        case .added: SylvraColor.diffAdded
        case .removed: SylvraColor.diffRemoved
        case .changed: SylvraColor.accentGold
        case .finding: AIAccent.colors.first ?? SylvraColor.brandPrimary
        case .slop: SylvraColor.statusWarning
        case .comment: SylvraColor.brandPrimary
        }
    }

    private func fraction(_ y: CGFloat, height: CGFloat) -> Double {
        height > 0 ? min(max(Double(y / height), 0), 1) : 0
    }

    /// The mark under the pointer (within a few points, the nearest), else a plain scroll.
    private func click(at y: CGFloat, height: CGFloat) {
        guard overview.rowCount > 0, height > 0 else { return }
        let rowHeight = height / CGFloat(overview.rowCount)
        let tolerance: CGFloat = 4
        let distance: (DiffOverview.Mark) -> CGFloat = { mark in
            let top = CGFloat(mark.rows.lowerBound) * rowHeight
            let bottom = max(CGFloat(mark.rows.upperBound + 1) * rowHeight, top + Self.minimumMarkHeight)
            return y < top ? top - y : y > bottom ? y - bottom : 0
        }
        if let nearest = overview.marks.min(by: { distance($0) < distance($1) }), distance(nearest) <= tolerance {
            jump(nearest.anchor)
        } else {
            scroll(fraction(y, height: height))
        }
    }
}

#Preview {
    let file = DiffOverview.File(
        path: "A.swift",
        hunks: [
            Hunk(
                oldStart: 1, oldCount: 3, newStart: 1, newCount: 3,
                lines: (1...60).map { DiffLine(kind: .context, oldNumber: $0, newNumber: $0, text: "") }
                    + [
                        DiffLine(kind: .removed, oldNumber: 61, newNumber: nil, text: "a"),
                        DiffLine(kind: .added, oldNumber: nil, newNumber: 61, text: "b"),
                    ] + (62...140).map { DiffLine(kind: .context, oldNumber: $0, newNumber: $0, text: "") }
                    + (141...150).map { DiffLine(kind: .added, oldNumber: nil, newNumber: $0, text: "") })
        ],
        isCollapsed: false, findingLines: [61], slopLines: [100], commentedNewLines: [145])
    DiffOverviewRuler(overview: .make([file], layout: .sideBySide))
        .overlay { DiffOverviewThumb(viewport: 0.2...0.45) }
        .frame(height: 400)
        .padding()
}

/// The visible part of the diff over the overview (pure), as fractions of the diff's height.
struct DiffOverviewThumb: View {
    let viewport: ClosedRange<Double>

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let length = max((viewport.upperBound - viewport.lowerBound) * height, 12)
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.primary.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(0.2)))
                .frame(width: DiffOverviewRuler.width - 3, height: length)
                .offset(x: 2, y: min(viewport.lowerBound * height, max(height - length, 0)))
        }
        .allowsHitTesting(false)
    }
}

/// The ruler of a diff screen: the overview is built from the model (only again when what it shows changes),
/// the thumb from the scroll position.
struct DiffOverviewRulerPanel: View {
    let model: DiffScreenModel
    /// Read here only, so a scroll step redraws the thumb and nothing else.
    let scrollState: DiffScrollState
    let jump: (String) -> Void
    let scroll: (Double) -> Void

    var body: some View {
        Marks(model: model, jump: jump, scroll: scroll)
            .equatable()
            .overlay { DiffOverviewThumb(viewport: viewport) }
    }

    /// Built again only when the model changes what it shows, not on every scroll step (the closures read the
    /// screen's current state, so an earlier copy of them does the same).
    private struct Marks: View, @MainActor Equatable {
        let model: DiffScreenModel
        let jump: (String) -> Void
        let scroll: (Double) -> Void

        var body: some View { DiffOverviewRuler(overview: model.overview, jump: jump, scroll: scroll) }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }
    }

    private var viewport: ClosedRange<Double> {
        guard let geometry = scrollState.geometry, geometry.contentSize.height > 0 else { return 0...1 }
        let content = Double(geometry.contentSize.height)
        let top = min(max(Double(geometry.contentOffset.y) / content, 0), 1)
        return top...min(top + Double(geometry.containerSize.height) / content, 1)
    }
}
