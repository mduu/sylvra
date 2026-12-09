import DesignSystem
import SwiftUI

/// Changed logic as a UML sequence diagram (pure): the participants on top with their lifelines, the messages
/// from top to bottom. Between before and after, messages slide from their old row to their new one, what was
/// removed fades out and what was added fades in; both at once (`blend` `nil`) shows every message in its own
/// row, in a band colored like the diff.
struct SequenceDiagramView: View {
    let diagram: SequenceDiagram
    var blend: Double?
    var isCompact = false
    var open: (CodeLocationText) -> Void = { _ in }

    struct Metrics {
        let column: CGFloat
        let headerWidth: CGFloat
        let headerHeight: CGFloat
        let row: CGFloat
        let padding: CGFloat
        let selfLoop: CGFloat

        static let regular = Metrics(
            column: 210, headerWidth: 180, headerHeight: 58, row: 46, padding: 22, selfLoop: 44)
        static let compact = Metrics(
            column: 120, headerWidth: 104, headerHeight: 30, row: 15, padding: 8, selfLoop: 16)
    }

    private var metrics: Metrics { isCompact ? .compact : .regular }

    static func size(of diagram: SequenceDiagram, blend: Double? = nil, isCompact: Bool) -> CGSize {
        let metrics = isCompact ? Metrics.compact : .regular
        let rows = blend == nil ? Double(diagram.messages.count) : diagram.rowCount(at: blend, rows: diagram.rows)
        return CGSize(
            width: 2 * metrics.padding + CGFloat(max(diagram.participants.count, 1)) * metrics.column,
            height: metrics.padding * 2 + metrics.headerHeight + 14 + CGFloat(max(rows, 1)) * metrics.row + 10)
    }

    var body: some View {
        let rows = diagram.rows
        // The frame keeps the largest height, so the view doesn't jump while the rows move.
        let size = CGSize(
            width: Self.size(of: diagram, isCompact: isCompact).width,
            height: Self.size(of: diagram, isCompact: isCompact).height)
        let lifelineEnd = top + CGFloat(diagram.rowCount(at: blend, rows: rows)) * metrics.row + 10
        ZStack(alignment: .topLeading) {
            // Bands behind the changed messages, like changed lines in the diff.
            ForEach(Array(diagram.messages.enumerated()), id: \.offset) { index, message in
                if message.change != .unchanged {
                    Rectangle()
                        .fill(message.change.tint.opacity(isCompact ? 0.12 : 0.08))
                        .frame(width: size.width - metrics.padding, height: metrics.row - 4)
                        .position(x: size.width / 2, y: y(of: index, rows: rows))
                        .opacity(FlowDiagram.visibility(of: message.change, at: blend))
                }
            }
            ForEach(diagram.participants) { participant in
                if let x = x(of: participant.id) {
                    Lifeline()
                        .stroke(
                            Color.secondary.opacity(0.4),
                            style: StrokeStyle(lineWidth: isCompact ? 0.75 : 1, dash: [4, 4])
                        )
                        .frame(width: 1, height: max(lifelineEnd - headerBottom, 0))
                        .position(x: x, y: (headerBottom + lifelineEnd) / 2)
                        .opacity(FlowDiagram.visibility(of: participant.change, at: blend))
                }
            }
            ForEach(Array(diagram.messages.enumerated()), id: \.offset) { index, message in
                messageView(message, index: index, rows: rows)
            }
            ForEach(diagram.participants) { participant in
                if let x = x(of: participant.id) {
                    header(participant)
                        .frame(width: metrics.headerWidth, height: metrics.headerHeight)
                        .position(x: x, y: metrics.padding + metrics.headerHeight / 2)
                        .opacity(FlowDiagram.visibility(of: participant.change, at: blend))
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(diagram.title)
    }

    // MARK: Parts

    @ViewBuilder
    private func header(_ participant: SequenceDiagram.Participant) -> some View {
        let node = FlowDiagram.Node(
            id: participant.id, label: participant.label, kind: participant.kind, change: participant.change,
            location: participant.location)
        let card = FlowNodeView(node: node, isCompact: isCompact, showsBothSides: blend == nil)
        if let location = participant.location, !isCompact {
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

    @ViewBuilder
    private func messageView(_ message: SequenceDiagram.Message, index: Int, rows: SequenceDiagram.Rows) -> some View {
        if let fromX = x(of: message.from), let toX = x(of: message.to) {
            let isSelf = message.isSelfCall
            let left = isSelf ? fromX : min(fromX, toX)
            let width = isSelf ? metrics.selfLoop : abs(toX - fromX)
            let arrow = MessageArrowView(
                kind: message.kind, change: message.change, isSelfCall: isSelf, pointsLeft: toX < fromX,
                isCompact: isCompact)
            let label = EdgeLabelPill(
                text: message.label, change: message.change, strikesRemoved: blend == nil,
                maxWidth: max(width - 12, 90))
            let content = ZStack(alignment: .top) {
                arrow.frame(width: width, height: metrics.row)
                if !isCompact {
                    label.offset(x: isSelf ? width / 2 + 40 : 0, y: isSelf ? 2 : 1)
                }
            }
            .frame(width: width, height: metrics.row)
            .help(tooltip(message))
            Group {
                if let location = message.location, !isCompact {
                    Button {
                        open(location)
                    } label: {
                        content.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    content
                }
            }
            .position(x: left + width / 2, y: y(of: index, rows: rows))
            .opacity(FlowDiagram.visibility(of: message.change, at: blend))
            .allowsHitTesting(FlowDiagram.visibility(of: message.change, at: blend) > 0.5)
        }
    }

    private func tooltip(_ message: SequenceDiagram.Message) -> String {
        var lines = ["\(message.label) · \(message.change.title)"]
        if let detail = message.detail { lines.append(detail) }
        if let location = message.location { lines.append(String(localized: "Click to show \(location.description)")) }
        return lines.joined(separator: "\n")
    }

    // MARK: Geometry

    private var headerBottom: CGFloat { metrics.padding + metrics.headerHeight }
    private var top: CGFloat { headerBottom + 14 }

    private func x(of id: String) -> CGFloat? {
        guard let index = diagram.participants.firstIndex(where: { $0.id == id }) else { return nil }
        return metrics.padding + (CGFloat(index) + 0.5) * metrics.column
    }

    private func y(of index: Int, rows: SequenceDiagram.Rows) -> CGFloat {
        top + (CGFloat(diagram.row(of: index, at: blend, rows: rows)) + 0.5) * metrics.row
    }
}

/// A lifeline: a vertical line through the middle (pure shape).
struct Lifeline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// One message's arrow in UML notation (pure): a call solid with a filled head, a reply dashed with an open
/// head, an asynchronous message solid with an open head; a call to itself loops back to its lifeline.
struct MessageArrowView: View {
    let kind: SequenceDiagram.MessageKind
    let change: ElementChange
    var isSelfCall = false
    var pointsLeft = false
    var isCompact = false

    var body: some View {
        Canvas { context, size in
            let color = change == .unchanged ? Color.primary.opacity(0.55) : change.tint
            let width: CGFloat = isCompact ? 1 : (change == .unchanged ? 1.3 : 1.8)
            let lineY = isCompact ? size.height / 2 : size.height * 0.68
            var line = Path()
            let end: CGPoint
            let direction: CGFloat
            if isSelfCall {
                let drop: CGFloat = isCompact ? 5 : 12
                line.move(to: CGPoint(x: 1, y: lineY - drop / 2))
                line.addLine(to: CGPoint(x: size.width - 2, y: lineY - drop / 2))
                line.addLine(to: CGPoint(x: size.width - 2, y: lineY + drop / 2))
                end = CGPoint(x: 3, y: lineY + drop / 2)
                line.addLine(to: end)
                direction = -1
            } else {
                let start = CGPoint(x: pointsLeft ? size.width - 2 : 2, y: lineY)
                end = CGPoint(x: pointsLeft ? 2 : size.width - 2, y: lineY)
                line.move(to: start)
                line.addLine(to: end)
                direction = pointsLeft ? -1 : 1
            }
            context.stroke(
                line, with: .color(color),
                style: StrokeStyle(
                    lineWidth: width, lineCap: .round, lineJoin: .round, dash: kind == .reply ? [5, 4] : []))
            let length: CGFloat = isCompact ? 4 : 9
            let spread: CGFloat = isCompact ? 2.5 : 4.5
            var head = Path()
            head.move(to: CGPoint(x: end.x - direction * length, y: end.y - spread))
            head.addLine(to: end)
            head.addLine(to: CGPoint(x: end.x - direction * length, y: end.y + spread))
            if kind == .call {
                head.closeSubpath()
                context.fill(head, with: .color(color))
            } else {
                context.stroke(head, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

extension SequenceDiagram {
    /// The export logic of the previews: the encoder is now picked by format, totals are rounded per line.
    static let preview = SequenceDiagram(
        title: "Export an invoice",
        summary: "The service asks ExportFormat for an encoder instead of always encoding JSON.",
        participants: [
            .init(id: "api", label: "ExportController", kind: .entry),
            .init(id: "service", label: "InvoiceService", change: .changed),
            .init(id: "format", label: "ExportFormat", kind: .function, change: .added),
            .init(id: "encoder", label: "Encoder", kind: .function),
        ],
        messages: [
            .init(from: "api", to: "service", label: "export(format)", change: .changed, detail: "takes the format"),
            .init(from: "service", to: "service", label: "total(for:)"),
            .init(from: "service", to: "encoder", label: "JSONEncoder().encode", change: .removed),
            .init(from: "service", to: "format", label: "encoder(for:)", change: .added),
            .init(from: "format", to: "service", label: "encoder", kind: .reply, change: .added),
            .init(from: "service", to: "encoder", label: "encode(invoice)", change: .added),
            .init(from: "service", to: "api", label: "Data", kind: .reply),
        ])
}

#Preview("Sequence") {
    @Previewable @State var blend: Double?
    VStack(alignment: .leading) {
        BeforeAfterControl(blend: $blend)
        SequenceDiagramView(diagram: .preview, blend: blend)
        SequenceDiagramView(diagram: .preview, isCompact: true)
    }
    .padding()
    .background(FlowCanvasBackground())
}
