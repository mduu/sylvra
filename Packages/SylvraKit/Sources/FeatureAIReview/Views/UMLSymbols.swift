import DesignSystem
import SwiftUI

/// UML's provided interface (pure): a ball on a stick, the stick to the left.
struct InterfaceSymbol: View {
    var color: Color = SylvraColor.brandPrimary
    var lineWidth: CGFloat = 1.5

    var body: some View {
        Canvas { context, size in
            let radius = min(size.height, size.width) * 0.3
            let center = CGPoint(x: size.width - radius - lineWidth, y: size.height / 2)
            var stick = Path()
            stick.move(to: CGPoint(x: lineWidth, y: center.y))
            stick.addLine(to: CGPoint(x: center.x - radius, y: center.y))
            context.stroke(stick, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            let ball = Path(
                ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ball, with: .color(color), lineWidth: lineWidth)
        }
        .accessibilityHidden(true)
    }
}

extension FlowDiagram.Kind {
    var title: String {
        switch self {
        case .control: String(localized: "Logic")
        case .data: String(localized: "Data flow")
        case .interface: String(localized: "Interface")
        }
    }

    var help: String {
        switch self {
        case .control: String(localized: "What calls what, in which order")
        case .data: String(localized: "Where data comes from, how it is transformed, where it goes")
        case .interface: String(localized: "Who provides an interface and who requires it (UML ball and socket)")
        }
    }
}

/// What a diagram shows (pure): logic, data flow or interface, each with its own symbol.
struct DiagramKindChip: View {
    let kind: FlowDiagram.Kind
    var isSmall = false

    var body: some View {
        HStack(spacing: 4) {
            switch kind {
            case .control: Image(systemName: "arrow.triangle.branch")
            case .data: Image(systemName: "arrow.right.doc.on.clipboard")
            case .interface:
                InterfaceSymbol(color: SylvraColor.brandPrimary, lineWidth: 1.2).frame(width: 14, height: 10)
            }
            Text(kind.title)
        }
        .font((isSmall ? Font.caption2 : .caption).weight(.semibold))
        .foregroundStyle(SylvraColor.brandPrimary)
        .padding(.horizontal, isSmall ? 6 : 8)
        .padding(.vertical, isSmall ? 1 : 3)
        .background(SylvraColor.brandPrimary.opacity(0.1), in: Capsule())
        .overlay(Capsule().strokeBorder(SylvraColor.brandPrimary.opacity(0.3), lineWidth: 0.75))
        .help(kind.help)
    }
}

/// A label on an edge or message (pure): a small pill in the color of its change.
struct EdgeLabelPill: View {
    let text: String
    let change: ElementChange
    /// Both sides at once: removed labels are struck through.
    var strikesRemoved = true
    var maxWidth: CGFloat = 140

    var body: some View {
        let tint = change == .unchanged ? Color.secondary : change.tint
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .strikethrough(change == .removed && strikesRemoved)
            .lineLimit(1)
            .frame(maxWidth: maxWidth)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background {
                Capsule().fill(SylvraColor.surfaceElevated)
                Capsule().fill(tint.opacity(change == .unchanged ? 0.04 : 0.12))
            }
            .overlay(Capsule().strokeBorder(tint.opacity(change == .unchanged ? 0.2 : 0.4), lineWidth: 0.75))
    }
}

/// An interface as a UML classifier box (pure): «interface», its name, and its members with what changed.
struct InterfaceBoxView: View {
    let name: String
    let change: ElementChange
    var members: [ContractChange.Member] = []
    var isBreaking = false
    var maxMembers = 4
    /// The header with «interface» and the name; off where the name already stands next to the ball.
    var showsName = true

    var body: some View {
        let tint = change == .unchanged ? SylvraColor.brandPrimary : change.tint
        VStack(alignment: .leading, spacing: 0) {
            if showsName {
                VStack(spacing: 0) {
                    Text(verbatim: "«interface»").font(.caption2).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text(name).font(.caption.monospaced().weight(.semibold)).lineLimit(1)
                        if isBreaking { BreakingBadge() }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            if !members.isEmpty {
                if showsName { Rectangle().fill(tint.opacity(0.4)).frame(height: 0.75) }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(members.prefix(maxMembers)) { member in
                        HStack(spacing: 4) {
                            Text(verbatim: member.change.symbol ?? "·")
                                .font(.caption2.monospaced().weight(.bold))
                                .foregroundStyle(member.change.tint)
                            Text(member.after ?? member.before ?? member.name)
                                .font(.caption2.monospaced())
                                .strikethrough(member.change == .removed)
                                .foregroundStyle(member.change == .removed ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    if members.count > maxMembers {
                        Text("\(members.count - maxMembers) more").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 4).fill(SylvraColor.surfaceElevated)
            RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.06))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(isBreaking ? SylvraColor.statusCritical : tint.opacity(0.7), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
    }
}

#Preview("UML") {
    VStack(spacing: 16) {
        InterfaceSymbol().frame(width: 40, height: 20)
        HStack {
            ForEach(FlowDiagram.Kind.allCases, id: \.self) { DiagramKindChip(kind: $0) }
        }
        EdgeLabelPill(text: "[InvoiceItem]", change: .added)
        InterfaceBoxView(
            name: "InvoiceExporting", change: .changed, members: ChangeVisuals.preview.contracts[0].members,
            isBreaking: true
        )
        .frame(width: 280)
    }
    .padding()
}
