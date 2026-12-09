import DesignSystem
import SwiftUI

extension ElementChange {
    var title: String {
        switch self {
        case .added: String(localized: "Added")
        case .removed: String(localized: "Removed")
        case .changed: String(localized: "Changed")
        case .unchanged: String(localized: "Unchanged")
        }
    }

    /// The diff's colors: green added, red removed, orange changed; context stays muted.
    var tint: Color {
        switch self {
        case .added: SylvraColor.diffAdded
        case .removed: SylvraColor.diffRemoved
        case .changed: SylvraColor.statusWarning
        case .unchanged: .secondary
        }
    }

    var symbol: String? {
        switch self {
        case .added: "+"
        case .removed: "−"
        case .changed: "~"
        case .unchanged: nil
        }
    }
}

extension FlowDiagram.NodeKind {
    var systemImage: String {
        switch self {
        case .entry: "arrow.right.circle"
        case .component: "square.stack.3d.up"
        case .function: "function"
        case .data: "doc.text"
        case .store: "cylinder"
        case .external: "globe"
        case .interface: "circle"
        }
    }
}

/// A flow laid out from left to right (pure): before, after or anywhere in between (what was removed fades out,
/// what was added fades in), or both at once with what differs colored. Nodes keep their place throughout; a
/// click on a node shows its place in the diff.
struct FlowDiagramView: View {
    let flow: FlowDiagram
    /// From before (`0`) to after (`1`); `nil`: both at once, what differs colored.
    var blend: Double?
    /// Small, without edge labels (the overview's thumbnail).
    var isCompact = false
    var open: (CodeLocationText) -> Void = { _ in }

    struct Metrics {
        let nodeWidth: CGFloat
        let nodeHeight: CGFloat
        let columnGap: CGFloat
        let rowGap: CGFloat
        let padding: CGFloat

        static let regular = Metrics(nodeWidth: 190, nodeHeight: 58, columnGap: 118, rowGap: 32, padding: 26)
        static let compact = Metrics(nodeWidth: 130, nodeHeight: 34, columnGap: 44, rowGap: 14, padding: 10)
    }

    private var metrics: Metrics { isCompact ? .compact : .regular }

    static func size(of flow: FlowDiagram, isCompact: Bool) -> CGSize {
        let layout = FlowLayout.layout(flow)
        let metrics = isCompact ? Metrics.compact : .regular
        return size(layout, metrics: metrics, hasBackEdges: hasBackEdges(flow, layout))
    }

    var body: some View {
        let layout = FlowLayout.layout(flow)
        let backEdges = Self.hasBackEdges(flow, layout)
        let size = Self.size(layout, metrics: metrics, hasBackEdges: backEdges)
        ZStack(alignment: .topLeading) {
            // One layer per edge, so its opacity animates with the blend.
            ForEach(Array(flow.edges.enumerated()), id: \.offset) { _, edge in
                if let curve = curve(edge, layout) {
                    Canvas { context, _ in draw(edge, curve, in: &context) }
                        .opacity(FlowDiagram.visibility(of: edge.change, at: blend))
                        .allowsHitTesting(false)
                }
            }
            if !isCompact {
                ForEach(Array(flow.edges.enumerated()), id: \.offset) { _, edge in
                    if let label = edge.label, let curve = curve(edge, layout) {
                        edgeLabel(label, change: edge.change)
                            .position(curve.point(at: 0.5))
                            .opacity(FlowDiagram.visibility(of: edge.change, at: blend))
                    }
                }
            }
            ForEach(flow.nodes) { node in
                if let center = center(of: node.id, layout) {
                    let visibility = FlowDiagram.visibility(of: node.change, at: blend)
                    nodeView(node)
                        .frame(width: metrics.nodeWidth, height: metrics.nodeHeight)
                        .position(center)
                        .opacity(visibility)
                        .allowsHitTesting(visibility > 0.5)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(flow.title)
    }

    // MARK: Nodes

    @ViewBuilder
    private func nodeView(_ node: FlowDiagram.Node) -> some View {
        let card = FlowNodeView(node: node, isCompact: isCompact, showsBothSides: blend == nil)
        if let location = node.location, !isCompact {
            Button {
                open(location)
            } label: {
                card
            }
            .buttonStyle(.plain)
            .help(tooltip(node))
        } else {
            card.help(tooltip(node))
        }
    }

    private func tooltip(_ node: FlowDiagram.Node) -> String {
        var lines = ["\(node.label) · \(node.change.title)"]
        if let detail = node.detail { lines.append(detail) }
        if let location = node.location { lines.append(String(localized: "Click to show \(location.description)")) }
        return lines.joined(separator: "\n")
    }

    private func edgeLabel(_ text: String, change: ElementChange) -> some View {
        EdgeLabelPill(text: text, change: change, strikesRemoved: blend == nil, maxWidth: metrics.columnGap - 16)
    }

    // MARK: Geometry

    private static func size(_ layout: FlowLayout.Result, metrics: Metrics, hasBackEdges: Bool) -> CGSize {
        let columns = CGFloat(max(layout.columns, 1))
        let rows = CGFloat(max(layout.rows, 1))
        return CGSize(
            width: columns * metrics.nodeWidth + (columns - 1) * metrics.columnGap + 2 * metrics.padding,
            height: rows * metrics.nodeHeight + (rows - 1) * metrics.rowGap + 2 * metrics.padding
                + (hasBackEdges ? metrics.nodeHeight * 0.8 : 0))
    }

    /// Edges that go back or stay in their column are drawn below the nodes, so the diagram gets taller.
    private static func hasBackEdges(_ flow: FlowDiagram, _ layout: FlowLayout.Result) -> Bool {
        flow.edges.contains { edge in
            guard let from = layout.places[edge.from], let to = layout.places[edge.to] else { return false }
            return to.column <= from.column
        }
    }

    private func center(of id: String, _ layout: FlowLayout.Result) -> CGPoint? {
        guard let place = layout.places[id] else { return nil }
        return CGPoint(
            x: metrics.padding + CGFloat(place.column) * (metrics.nodeWidth + metrics.columnGap)
                + metrics.nodeWidth / 2,
            y: metrics.padding + CGFloat(place.row) * (metrics.nodeHeight + metrics.rowGap) + metrics.nodeHeight / 2)
    }

    struct Curve {
        let start: CGPoint
        let control1: CGPoint
        let control2: CGPoint
        let end: CGPoint

        func point(at time: CGFloat) -> CGPoint {
            let rest = 1 - time
            let a = rest * rest * rest
            let b = 3 * rest * rest * time
            let c = 3 * rest * time * time
            let d = time * time * time
            return CGPoint(
                x: a * start.x + b * control1.x + c * control2.x + d * end.x,
                y: a * start.y + b * control1.y + c * control2.y + d * end.y)
        }
    }

    /// Forward edges from the right side of a node to the left side of the next; edges back (or within a column)
    /// from below one node to below the other, curving under the nodes in between.
    private func curve(_ edge: FlowDiagram.Edge, _ layout: FlowLayout.Result) -> Curve? {
        guard let from = center(of: edge.from, layout), let to = center(of: edge.to, layout),
            let fromPlace = layout.places[edge.from], let toPlace = layout.places[edge.to]
        else { return nil }
        let halfWidth = metrics.nodeWidth / 2
        let halfHeight = metrics.nodeHeight / 2
        if toPlace.column > fromPlace.column {
            let start = CGPoint(x: from.x + halfWidth, y: from.y)
            let end = CGPoint(x: to.x - halfWidth, y: to.y)
            let pull = max((end.x - start.x) / 2, 20)
            return Curve(
                start: start, control1: CGPoint(x: start.x + pull, y: start.y),
                control2: CGPoint(x: end.x - pull, y: end.y), end: end)
        }
        let start = CGPoint(x: from.x, y: from.y + halfHeight)
        let end = CGPoint(x: to.x + (to.x == from.x ? 12 : 0), y: to.y + halfHeight)
        let below = max(start.y, end.y) + metrics.nodeHeight * 0.8
        return Curve(
            start: start, control1: CGPoint(x: start.x, y: below), control2: CGPoint(x: end.x, y: below), end: end)
    }

    private func draw(_ edge: FlowDiagram.Edge, _ curve: Curve, in context: inout GraphicsContext) {
        var path = Path()
        path.move(to: curve.start)
        path.addCurve(to: curve.end, control1: curve.control1, control2: curve.control2)
        let isContext = edge.change == .unchanged
        let color = isContext ? Color.secondary.opacity(0.45) : edge.change.tint
        let width: CGFloat = isCompact ? (isContext ? 0.8 : 1.2) : (isContext ? 1.25 : 2)
        // A soft halo under changed edges, so they read as the change at a glance.
        if !isContext, !isCompact, edge.change != .removed {
            context.stroke(path, with: .color(color.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
        context.stroke(
            path, with: .color(color),
            style: StrokeStyle(lineWidth: width, lineCap: .round, dash: edge.change == .removed ? [6, 5] : []))
        // Where it leaves the node: a small dot.
        let dot: CGFloat = isCompact ? 2.5 : 4
        context.fill(
            Path(ellipseIn: CGRect(x: curve.start.x - dot / 2, y: curve.start.y - dot / 2, width: dot, height: dot)),
            with: .color(color))
        // The arrowhead points along the curve's last stretch, its back slightly notched.
        let angle = atan2(curve.end.y - curve.control2.y, curve.end.x - curve.control2.x)
        let length: CGFloat = isCompact ? 5 : 9
        func point(_ distance: CGFloat, _ turn: CGFloat) -> CGPoint {
            CGPoint(x: curve.end.x - distance * cos(angle + turn), y: curve.end.y - distance * sin(angle + turn))
        }
        var head = Path()
        head.move(to: curve.end)
        head.addLine(to: point(length, -0.42))
        head.addLine(to: point(length * 0.7, 0))
        head.addLine(to: point(length, 0.42))
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }
}

/// Before ⟷ after (pure): a slider that blends the two, a button that plays the change, and *Changes* to see
/// both at once with what differs colored (`blend` `nil`).
struct BeforeAfterControl: View {
    @Binding var blend: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Button {
                let target: Double = (blend ?? 0) < 0.5 ? 1 : 0
                if blend == nil { blend = 1 - target }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.2)) { blend = target }
            } label: {
                Image(systemName: (blend ?? 0) < 0.5 ? "play.fill" : "backward.fill")
            }
            .help((blend ?? 0) < 0.5 ? "Play the change: from before to after" : "Back to before")
            Text("Before").font(.caption).foregroundStyle(SylvraColor.diffRemoved)
            Slider(value: Binding(get: { blend ?? 0.5 }, set: { blend = $0 }), in: 0...1)
                .frame(minWidth: 160, maxWidth: 260)
                .opacity(blend == nil ? 0.4 : 1)
                .help("Drag to blend from before to after")
            Text("After").font(.caption).foregroundStyle(SylvraColor.diffAdded)
            Toggle("Changes", isOn: Binding(get: { blend == nil }, set: { blend = $0 ? nil : 1 }))
                .toggleStyle(.button)
                .help("Both at once: added green, removed red, changed orange")
        }
    }
}

/// What the colors and lines mean (pure): one chip per kind of change, styled like the nodes.
struct ChangeLegendView: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach([ElementChange.added, .removed, .changed, .unchanged], id: \.self) { change in
                let tint = change == .unchanged ? Color.secondary : change.tint
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Text(change.title)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(change == .unchanged ? Color.secondary : tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(tint.opacity(0.1), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        tint.opacity(0.35), style: StrokeStyle(lineWidth: 0.75, dash: change == .removed ? [3, 2] : []))
                )
            }
        }
    }
}

extension FlowDiagram {
    /// The export flow of the previews and the demo: CSV next to JSON, rounding moved into the exporter.
    static let preview = FlowDiagram(
        title: "Invoice export", kind: .control,
        summary: "The export endpoint now picks a format; totals are rounded per line in the new CSV writer.",
        nodes: [
            Node(
                id: "endpoint", label: "GET /invoices/export", kind: .entry, change: .changed, detail: "takes ?format"),
            Node(id: "service", label: "InvoiceService", kind: .component),
            Node(id: "json", label: "JSONExporter", kind: .function),
            Node(id: "csv", label: "CSVExporter", kind: .function, change: .added),
            Node(id: "round", label: "roundTotal()", kind: .function, change: .removed),
            Node(id: "db", label: "invoices", kind: .store),
        ],
        edges: [
            Edge(from: "endpoint", to: "service", label: "export(format)", change: .changed),
            Edge(from: "service", to: "db", label: "load"),
            Edge(from: "service", to: "json", label: "JSON"),
            Edge(from: "service", to: "csv", label: "CSV", change: .added),
            Edge(from: "service", to: "round", label: "total", change: .removed),
        ])
}

#Preview("Flow") {
    @Previewable @State var blend: Double? = 0.5
    VStack(alignment: .leading) {
        BeforeAfterControl(blend: $blend)
        ChangeLegendView()
        FlowDiagramView(flow: .preview, blend: blend)
        FittedDiagramView(diagram: .flow(.preview)).frame(width: 300)
    }
    .padding()
}
