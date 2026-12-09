import DesignSystem
import SwiftUI

/// An interface flow drawn like a UML component diagram (pure): who requires an interface on the left, who
/// provides it on the right, and between them the interface as a ball (provided) in a socket (required), with its
/// name and, when its contract changed, its members in a «interface» box. Before and after blend like the flows.
struct InterfaceDiagramView: View {
    let flow: FlowDiagram
    var blend: Double?
    var isCompact = false
    /// The changed contract an interface stands for (same name), to show its members.
    var contract: (String) -> ContractChange? = { _ in nil }
    var open: (CodeLocationText) -> Void = { _ in }

    struct Metrics {
        let nodeWidth: CGFloat
        let nodeHeight: CGFloat
        let gap: CGFloat
        let rowGap: CGFloat
        let padding: CGFloat
        let ball: CGFloat

        static let regular = Metrics(nodeWidth: 190, nodeHeight: 58, gap: 170, rowGap: 22, padding: 26, ball: 10)
        static let compact = Metrics(nodeWidth: 120, nodeHeight: 30, gap: 60, rowGap: 10, padding: 8, ball: 5)
    }

    /// Where everything goes: one band per interface, its consumers left, providers right.
    struct Layout {
        var interfaces: [String: CGPoint] = [:]
        var nodes: [String: CGPoint] = [:]
        var boxes: [String: CGFloat] = [:]
        /// Where each interface's members box starts: below its parts, so no line runs through it.
        var boxTops: [String: CGFloat] = [:]
        var size: CGSize = .zero
    }

    private var metrics: Metrics { isCompact ? .compact : .regular }

    static func size(of flow: FlowDiagram, isCompact: Bool) -> CGSize {
        InterfaceDiagramView(flow: flow, isCompact: isCompact).layout().size
    }

    func layout() -> Layout {
        var layout = Layout()
        let interfaces = flow.nodes.filter { $0.kind == .interface }
        let consumerX = metrics.padding + metrics.nodeWidth / 2
        let ballX = metrics.padding + metrics.nodeWidth + metrics.gap
        let providerX = ballX + metrics.gap + metrics.nodeWidth / 2
        let rowHeight = metrics.nodeHeight + metrics.rowGap
        var top = metrics.padding + (isCompact ? 0 : 30)
        for interface in interfaces {
            func parts(_ relation: FlowDiagram.Relation) -> [String] {
                flow.edges.filter { $0.to == interface.id && $0.relation == relation }.map(\.from)
                    .filter { layout.nodes[$0] == nil }
            }
            let consumers = Self.unique(parts(.requires))
            let providers = Self.unique(parts(.provides))
            let count = CGFloat(max(consumers.count, providers.count, 1))
            let nodesHeight = count * rowHeight - metrics.rowGap
            let memberCount = isCompact ? 0 : min(contract(interface.label)?.members.count ?? 0, 4)
            let box: CGFloat = memberCount > 0 ? 44 + CGFloat(memberCount) * 16 : 0
            let ballY = top + nodesHeight / 2
            layout.interfaces[interface.id] = CGPoint(x: ballX, y: ballY)
            layout.boxes[interface.id] = box
            layout.boxTops[interface.id] = max(ballY + metrics.ball * 2 + 6, top + nodesHeight + 14)
            for (index, id) in consumers.enumerated() {
                let offset = (count - CGFloat(consumers.count)) * rowHeight / 2
                layout.nodes[id] = CGPoint(
                    x: consumerX, y: top + offset + CGFloat(index) * rowHeight + metrics.nodeHeight / 2)
            }
            for (index, id) in providers.enumerated() {
                let offset = (count - CGFloat(providers.count)) * rowHeight / 2
                layout.nodes[id] = CGPoint(
                    x: providerX, y: top + offset + CGFloat(index) * rowHeight + metrics.nodeHeight / 2)
            }
            top = max(top + nodesHeight, (layout.boxTops[interface.id] ?? 0) + box) + metrics.rowGap * 2
        }
        layout.size = CGSize(
            width: providerX + metrics.nodeWidth / 2 + metrics.padding,
            height: top - metrics.rowGap * 2 + metrics.padding)
        return layout
    }

    var body: some View {
        let layout = layout()
        ZStack(alignment: .topLeading) {
            ForEach(Array(flow.edges.enumerated()), id: \.offset) { _, edge in
                if let node = layout.nodes[edge.from], let ball = layout.interfaces[edge.to] {
                    Canvas { context, _ in draw(edge, from: node, ball: ball, in: &context) }
                        .opacity(FlowDiagram.visibility(of: edge.change, at: blend))
                        .allowsHitTesting(false)
                    if !isCompact, let label = edge.label {
                        EdgeLabelPill(text: label, change: edge.change, strikesRemoved: blend == nil, maxWidth: 130)
                            .position(labelPoint(edge, from: node, ball: ball))
                            .opacity(FlowDiagram.visibility(of: edge.change, at: blend))
                    }
                }
            }
            ForEach(flow.nodes.filter { $0.kind == .interface }) { interface in
                if let ball = layout.interfaces[interface.id] {
                    interfaceView(
                        interface, at: ball, box: layout.boxes[interface.id] ?? 0,
                        boxTop: layout.boxTops[interface.id] ?? ball.y)
                }
            }
            ForEach(flow.nodes.filter { $0.kind != .interface }) { node in
                if let center = layout.nodes[node.id] {
                    let visibility = FlowDiagram.visibility(of: node.change, at: blend)
                    nodeView(node)
                        .frame(width: metrics.nodeWidth, height: metrics.nodeHeight)
                        .position(center)
                        .opacity(visibility)
                        .allowsHitTesting(visibility > 0.5)
                }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(flow.title)
    }

    // MARK: Parts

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
            .help(String(localized: "Click to show \(location.description)"))
        } else {
            card
        }
    }

    /// The ball, the interface's name above it and its members below.
    @ViewBuilder
    private func interfaceView(
        _ interface: FlowDiagram.Node, at ball: CGPoint, box: CGFloat, boxTop: CGFloat
    ) -> some View {
        let tint = interface.change == .unchanged ? SylvraColor.brandPrimary : interface.change.tint
        let radius = metrics.ball
        let visibility = FlowDiagram.visibility(of: interface.change, at: blend)
        Circle()
            .fill(SylvraColor.surfaceElevated)
            .overlay(Circle().strokeBorder(tint, lineWidth: isCompact ? 1.2 : 2))
            .shadow(color: tint.opacity(0.35), radius: isCompact ? 2 : 6)
            .frame(width: radius * 2, height: radius * 2)
            .position(ball)
            .opacity(visibility)
        if !isCompact {
            let contract = contract(interface.label)
            VStack(spacing: 0) {
                Text(verbatim: "«interface»").font(.caption2).foregroundStyle(.secondary)
                Text(interface.label)
                    .font(.callout.monospaced().weight(.semibold))
                    .foregroundStyle(tint)
                    .strikethrough(interface.change == .removed && blend == nil)
            }
            .fixedSize()
            .position(x: ball.x, y: ball.y - radius - 24)
            .opacity(visibility)
            if let contract, box > 0 {
                // The members belong to the ball: a dashed line ties them to it.
                Lifeline()
                    .stroke(tint.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: 1, height: max(boxTop - ball.y - radius, 0))
                    .position(x: ball.x, y: (ball.y + radius + boxTop) / 2)
                    .opacity(visibility)
                Button {
                    if let location = contract.location ?? interface.location { open(location) }
                } label: {
                    InterfaceBoxView(
                        name: contract.name, change: interface.change, members: contract.members,
                        isBreaking: contract.isBreaking, showsName: false)
                }
                .buttonStyle(.plain)
                .frame(width: min(metrics.gap * 1.6, 260))
                .help(contract.summary)
                .position(x: ball.x, y: boxTop + box / 2)
                .opacity(visibility)
            }
        }
    }

    // MARK: Drawing

    /// A provider's line ends in the ball (it realizes the interface); a consumer's ends in a socket around the
    /// ball (it requires it), as in UML.
    private func draw(_ edge: FlowDiagram.Edge, from node: CGPoint, ball: CGPoint, in context: inout GraphicsContext) {
        let color = edge.change == .unchanged ? Color.secondary.opacity(0.6) : edge.change.tint
        let width: CGFloat = isCompact ? 1 : (edge.change == .unchanged ? 1.4 : 2)
        let style = StrokeStyle(lineWidth: width, lineCap: .round, dash: edge.change == .removed ? [6, 5] : [])
        let radius = metrics.ball
        let socket = radius + (isCompact ? 3 : 6)
        let isProvider = edge.relation == .provides
        let start = CGPoint(x: node.x + (isProvider ? -1 : 1) * metrics.nodeWidth / 2, y: node.y)
        let end = CGPoint(x: ball.x + (isProvider ? radius : -socket), y: ball.y)
        var path = Path()
        path.move(to: start)
        let pull = abs(end.x - start.x) / 2
        path.addCurve(
            to: end, control1: CGPoint(x: start.x + (isProvider ? -pull : pull), y: start.y),
            control2: CGPoint(x: end.x + (isProvider ? pull : -pull), y: end.y))
        if edge.change != .unchanged, edge.change != .removed, !isCompact {
            context.stroke(path, with: .color(color.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
        context.stroke(path, with: .color(color), style: style)
        if !isProvider {
            // The socket: a half circle open to the right, around the ball.
            var arc = Path()
            arc.addArc(
                center: ball, radius: socket, startAngle: .degrees(100), endAngle: .degrees(260), clockwise: false)
            context.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: width + 0.4, lineCap: .round))
        }
    }

    private func labelPoint(_ edge: FlowDiagram.Edge, from node: CGPoint, ball: CGPoint) -> CGPoint {
        let isProvider = edge.relation == .provides
        let start = node.x + (isProvider ? -1 : 1) * metrics.nodeWidth / 2
        return CGPoint(x: (start + ball.x) / 2, y: (node.y + ball.y) / 2 - 12)
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
}

extension FlowDiagram {
    /// The exporters behind one interface (previews and demo): CSV is new, the service now requires it.
    static let interfacePreview = FlowDiagram(
        title: "Export encoders", kind: .interface,
        summary:
            "InvoiceService no longer encodes JSON itself; it requires InvoiceExporting, which two encoders provide.",
        nodes: [
            Node(id: "service", label: "InvoiceService", change: .changed),
            Node(id: "job", label: "NightlyExportJob"),
            Node(id: "exporting", label: "InvoiceExporting", kind: .interface, change: .changed),
            Node(id: "json", label: "JSONExporter", kind: .function),
            Node(id: "csv", label: "CSVExporter", kind: .function, change: .added),
        ],
        edges: [
            Edge(from: "service", to: "exporting", label: "export(_:as:)", change: .added, relation: .requires),
            Edge(from: "job", to: "exporting", relation: .requires),
            Edge(from: "json", to: "exporting", relation: .provides),
            Edge(from: "csv", to: "exporting", change: .added, relation: .provides),
        ])
}

#Preview("Interface") {
    @Previewable @State var blend: Double?
    VStack(alignment: .leading) {
        BeforeAfterControl(blend: $blend)
        InterfaceDiagramView(flow: .interfacePreview, blend: blend) { ChangeVisuals.preview.contract(named: $0) }
        InterfaceDiagramView(flow: .interfacePreview, isCompact: true)
    }
    .padding()
    .background(FlowCanvasBackground())
}
