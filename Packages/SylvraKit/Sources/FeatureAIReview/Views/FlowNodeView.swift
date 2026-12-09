import DesignSystem
import SwiftUI

extension FlowDiagram.NodeKind {
    var title: String {
        switch self {
        case .entry: String(localized: "Entry")
        case .component: String(localized: "Component")
        case .function: String(localized: "Function")
        case .data: String(localized: "Data")
        case .store: String(localized: "Store")
        case .external: String(localized: "External")
        case .interface: String(localized: "Interface")
        }
    }
}

extension ElementChange {
    /// The pill on a changed node.
    var badge: String? {
        switch self {
        case .added: String(localized: "New")
        case .removed: String(localized: "Removed")
        case .changed: String(localized: "Changed")
        case .unchanged: nil
        }
    }
}

/// One part of a flow (pure): a card with its kind as an icon tile, its name and kind, and a pill saying what
/// changed. Added parts glow, removed ones are dashed, the flow's entry carries the brand gradient.
struct FlowNodeView: View {
    let node: FlowDiagram.Node
    var isCompact = false
    /// Both sides at once: removed parts are struck through.
    var showsBothSides = true
    @State private var isHovered = false

    private var tint: Color { node.change == .unchanged ? SylvraColor.brandPrimary : node.change.tint }
    private var radius: CGFloat { isCompact ? 7 : 11 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        HStack(spacing: isCompact ? 5 : 9) {
            iconTile
            VStack(alignment: .leading, spacing: 1) {
                Text(node.label)
                    .font(isCompact ? .caption2.weight(.semibold) : .callout.weight(.semibold))
                    .lineLimit(isCompact ? 1 : 2)
                    .minimumScaleFactor(0.8)
                    .strikethrough(node.change == .removed && showsBothSides)
                    .foregroundStyle(node.change == .removed ? .secondary : .primary)
                if !isCompact {
                    Text(node.kind.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isCompact ? 5 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                shape.fill(SylvraColor.surfaceElevated)
                shape.fill(
                    LinearGradient(
                        colors: [tint.opacity(node.change == .unchanged ? 0.07 : 0.16), tint.opacity(0.03)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .overlay {
            shape.strokeBorder(
                tint.opacity(node.change == .unchanged ? 0.28 : 0.85),
                style: StrokeStyle(
                    lineWidth: node.change == .unchanged ? 1 : 1.5, dash: node.change == .removed ? [5, 4] : []))
        }
        .overlay(alignment: .topTrailing) {
            if !isCompact, let badge = node.change.badge {
                Text(badge)
                    .font(.system(size: 9, weight: .bold))
                    .textCase(.uppercase)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(node.change.tint.gradient, in: Capsule())
                    .offset(x: 6, y: -8)
            }
        }
        .shadow(color: shadowColor, radius: isHovered ? 10 : 6, y: isHovered ? 3 : 2)
        .scaleEffect(isHovered ? 1.03 : 1)
        .animation(.snappy(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 && !isCompact }
        .contentShape(shape)
    }

    /// New parts glow in green; the others float a little.
    private var shadowColor: Color {
        switch node.change {
        case .added: SylvraColor.diffAdded.opacity(isCompact ? 0.2 : 0.35)
        case .removed: .clear
        case .changed: SylvraColor.statusWarning.opacity(0.18)
        case .unchanged: .black.opacity(0.08)
        }
    }

    private var iconTile: some View {
        let size: CGFloat = isCompact ? 16 : 28
        let shape = RoundedRectangle(cornerRadius: isCompact ? 4 : 7, style: .continuous)
        let isEntry = node.kind == .entry
        return Group {
            if node.kind == .interface {
                InterfaceSymbol(color: tint, lineWidth: isCompact ? 1 : 1.5).padding(isCompact ? 2 : 4)
            } else {
                Image(systemName: node.kind.systemImage)
                    .font(.system(size: isCompact ? 8 : 13, weight: .semibold))
                    .foregroundStyle(isEntry ? .white : tint)
            }
        }
        .frame(width: size, height: size)
        .background {
            if isEntry {
                shape.fill(
                    LinearGradient(
                        colors: [SylvraColor.brandPrimary, SylvraColor.brandPrimary.mix(with: .blue, by: 0.35)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                shape.fill(tint.opacity(0.14))
            }
        }
    }
}

/// The diagram's ground (pure): the code surface with a faint dot grid, like a canvas to draw on.
struct FlowCanvasBackground: View {
    var spacing: CGFloat = 18

    var body: some View {
        Canvas { context, size in
            let dot = Path(ellipseIn: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8))
            var y = spacing / 2
            while y < size.height {
                var x = spacing / 2
                while x < size.width {
                    context.fill(dot.offsetBy(dx: x, dy: y), with: .color(SylvraColor.codeHairline))
                    x += spacing
                }
                y += spacing
            }
        }
        .background(SylvraColor.codeSurface)
    }
}

#Preview("Nodes") {
    VStack(spacing: 18) {
        ForEach(FlowDiagram.preview.nodes) { node in
            FlowNodeView(node: node).frame(width: 190, height: 58)
        }
        FlowNodeView(node: FlowDiagram.preview.nodes[3], isCompact: true).frame(width: 130, height: 38)
    }
    .padding(24)
    .background(FlowCanvasBackground())
}
