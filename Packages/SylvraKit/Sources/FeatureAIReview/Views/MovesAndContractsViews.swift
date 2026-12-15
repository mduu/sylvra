import DesignSystem
import SwiftUI

extension MoveGroup.Kind {
    var title: String {
        switch self {
        case .namespace: String(localized: "Namespace")
        case .module: String(localized: "Module")
        case .component: String(localized: "Component")
        case .type: String(localized: "Type")
        case .folder: String(localized: "Folder")
        }
    }
}

extension ContractChange.Kind {
    var title: String {
        switch self {
        case .interface: String(localized: "Interface")
        case .endpoint: String(localized: "Endpoint")
        case .schema: String(localized: "Schema")
        case .event: String(localized: "Event")
        case .database: String(localized: "Database")
        case .config: String(localized: "Configuration")
        case .other: String(localized: "Contract")
        }
    }

    var systemImage: String {
        switch self {
        case .interface: "puzzlepiece.extension"
        case .endpoint: "network"
        case .schema: "curlybraces"
        case .event: "bolt.horizontal"
        case .database: "cylinder.split.1x2"
        case .config: "slider.horizontal.3"
        case .other: "doc.plaintext"
        }
    }
}

/// Where things moved (pure): the old places on the left, the new ones on the right, a line for each move.
struct MovesMapView: View {
    let moves: [MoveGroup]
    var isCompact = false

    private var boxHeight: CGFloat { isCompact ? 24 : 32 }
    private var gap: CGFloat { isCompact ? 5 : 8 }
    private var linkWidth: CGFloat { isCompact ? 36 : 90 }

    var body: some View {
        let froms = Self.unique(moves.map(\.from))
        let tos = Self.unique(moves.map(\.to))
        let rows = max(froms.count, tos.count)
        let height = CGFloat(rows) * boxHeight + CGFloat(max(rows - 1, 0)) * gap
        HStack(spacing: 0) {
            column(froms, rows: rows, change: .removed)
            Canvas { context, size in
                for move in moves {
                    guard let from = froms.firstIndex(of: move.from), let to = tos.firstIndex(of: move.to) else {
                        continue
                    }
                    let start = CGPoint(x: 0, y: center(from, count: froms.count, rows: rows))
                    let end = CGPoint(x: size.width - 4, y: center(to, count: tos.count, rows: rows))
                    var path = Path()
                    path.move(to: start)
                    path.addCurve(
                        to: end, control1: CGPoint(x: size.width / 2, y: start.y),
                        control2: CGPoint(x: size.width / 2, y: end.y))
                    let color = SylvraColor.brandPrimary
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    var head = Path()
                    head.move(to: CGPoint(x: size.width, y: end.y))
                    head.addLine(to: CGPoint(x: size.width - 7, y: end.y - 4))
                    head.addLine(to: CGPoint(x: size.width - 7, y: end.y + 4))
                    head.closeSubpath()
                    context.fill(head, with: .color(color))
                    if !isCompact, !move.items.isEmpty {
                        let middle = CGPoint(x: size.width / 2, y: (start.y + end.y) / 2 - 7)
                        context.draw(
                            Text(verbatim: "\(move.items.count)").font(.caption2.weight(.semibold))
                                .foregroundStyle(color), at: middle)
                    }
                }
            }
            .frame(width: linkWidth)
            column(tos, rows: rows, change: .added)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moves.map { "\($0.from) → \($0.to)" }.joined(separator: ", "))
    }

    private func column(_ places: [String], rows: Int, change: ElementChange) -> some View {
        VStack(spacing: gap) {
            ForEach(places, id: \.self) { place in
                Text(place)
                    .font(isCompact ? .caption2.monospaced() : .caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: change == .removed ? .trailing : .leading)
                    .frame(height: boxHeight)
                    .background(change.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(change.tint.opacity(0.5)))
                    .help(place)
            }
        }
        .padding(.vertical, CGFloat(rows - places.count) * (boxHeight + gap) / 2)
        .frame(maxWidth: .infinity)
    }

    private func center(_ index: Int, count: Int, rows: Int) -> CGFloat {
        let offset = CGFloat(rows - count) * (boxHeight + gap) / 2
        return offset + CGFloat(index) * (boxHeight + gap) + boxHeight / 2
    }

    static func unique(_ places: [String]) -> [String] {
        var seen = Set<String>()
        return places.filter { seen.insert($0).inserted }
    }
}

/// Each move with what moved and why (pure).
struct MoveListView: View {
    let moves: [MoveGroup]
    var open: (CodeLocationText) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(moves) { move in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(move.kind.title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).background(.quaternary, in: Capsule())
                        Text(verbatim: "\(move.from) → \(move.to)").font(.callout.monospaced()).textSelection(.enabled)
                        if move.isFromGit {
                            Text("Renamed by Git").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let location = move.location {
                            Button(location.description) { open(location) }.buttonStyle(.link).font(.caption)
                        }
                    }
                    if !move.items.isEmpty {
                        Text(move.items.joined(separator: ", "))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let reason = move.reason {
                        Text(reason).aiFont(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// A changed contract (pure): its members before and after, what breaks its consumers in red.
struct ContractChangeView: View {
    let contract: ContractChange
    /// Only the header and how many members changed (the overview).
    var isCompact = false
    var open: (CodeLocationText) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if !isCompact {
                if !contract.summary.isEmpty {
                    Text(contract.summary).aiFont(.callout).fixedSize(horizontal: false, vertical: true)
                }
                if !contract.consumers.isEmpty {
                    Text("Used by: \(contract.consumers.joined(separator: ", "))")
                        .aiFont(.caption).foregroundStyle(.secondary)
                }
                if let reason = contract.reachReason {
                    Label(reason, systemImage: contract.isExternal ? "network" : "house")
                        .aiFont(.caption).foregroundStyle(.secondary)
                }
                members
            }
        }
        .padding(isCompact ? 6 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Red only where other systems break; an internal contract stays quiet.
        .background(
            (contract.breaksOtherSystems ? SylvraColor.statusCritical : SylvraColor.brandPrimary)
                .opacity(contract.isExternal ? 0.07 : 0.03),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    contract.breaksOtherSystems
                        ? SylvraColor.statusCritical.opacity(0.7) : Color.secondary.opacity(0.25))
        )
    }

    private var header: some View {
        HStack(spacing: 6) {
            // Interfaces in UML notation: the ball on its stick, «interface» above the name.
            if contract.kind == .interface {
                InterfaceSymbol(color: .secondary, lineWidth: 1.2).frame(width: 16, height: 12)
            } else {
                Image(systemName: contract.kind.systemImage).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                if contract.kind == .interface, !isCompact {
                    Text(verbatim: "«interface»").font(.caption2).foregroundStyle(.secondary)
                }
                Text(contract.name)
                    .font((isCompact ? Font.caption : .callout).monospaced().weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !isCompact, contract.kind != .interface {
                Text(contract.kind.title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if isCompact, !contract.members.isEmpty {
                Text("\(contract.members.count) changed").font(.caption2).foregroundStyle(.secondary)
            }
            if contract.isExternal { ExternalBadge() }
            if contract.isBreaking { BreakingBadge(isExternal: contract.isExternal) }
            if !isCompact, let location = contract.location {
                Button(location.description) { open(location) }.buttonStyle(.link).font(.caption)
            }
        }
        .help(isCompact ? contract.summary : "")
    }

    private var members: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 5) {
            ForEach(contract.members) { member in
                GridRow {
                    Text(verbatim: member.change.symbol ?? "·")
                        .font(.callout.monospaced().weight(.bold))
                        .foregroundStyle(member.change.tint)
                    Text(member.name).font(.callout.monospaced()).textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 2) {
                        if let before = member.before, member.change != .added {
                            Text(before)
                                .font(.caption.monospaced())
                                .strikethrough(member.change != .unchanged)
                                .foregroundStyle(SylvraColor.diffRemoved)
                        }
                        if let after = member.after, member.change != .removed {
                            Text(after).font(.caption.monospaced()).foregroundStyle(SylvraColor.diffAdded)
                        }
                    }
                    .textSelection(.enabled)
                    if member.isBreaking {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(
                                contract.isExternal ? SylvraColor.statusCritical : SylvraColor.statusWarning
                            )
                            .help("Breaks existing consumers unless they are adapted")
                    } else {
                        Color.clear.frame(width: 1, height: 1)
                    }
                }
            }
        }
    }
}

/// "Breaking": consumers break unless they are adapted.
struct BreakingBadge: View {
    /// Other systems break (red); an internal one breaks only code this repository can adapt (orange).
    var isExternal = true

    var body: some View {
        Text("Breaking")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(isExternal ? SylvraColor.statusCritical : SylvraColor.statusWarning, in: Capsule())
            .help(
                isExternal
                    ? "Other systems relying on it break unless they are adapted"
                    : "Code in this repository breaks unless it is adapted")
    }
}

/// Other systems, teams or customers rely on the contract (pure).
struct ExternalBadge: View {
    var body: some View {
        Label("External", systemImage: "network")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SylvraColor.brandPrimary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(SylvraColor.brandPrimary.opacity(0.6)))
            .help("Published: other systems, teams or customers rely on it")
    }
}

extension ChangeVisuals {
    /// The previews' and the demo's pictures.
    static let preview = ChangeVisuals(
        flows: [.preview, .interfacePreview], sequences: [.preview],
        moves: [
            MoveGroup(
                kind: .namespace, from: "Billing.Export", to: "Billing.Exports.Formats",
                items: ["JSONExporter", "ExportFormat"], reason: "One namespace per export format."),
            MoveGroup(
                kind: .folder, from: "Sources/Billing", to: "Sources/Billing/Rounding", items: ["Rounding.swift"],
                isFromGit: true),
        ],
        contracts: [
            ContractChange(
                name: "InvoiceExporting", kind: .interface,
                summary: "Exporters now receive the format and return data.",
                consumers: ["ExportController", "NightlyExportJob"],
                members: [
                    .init(
                        name: "export", change: .changed, before: "func export(_ invoices: [Invoice]) -> String",
                        after: "func export(_ invoices: [Invoice], as format: ExportFormat) throws -> Data",
                        isBreaking: true),
                    .init(name: "fileExtension", change: .added, after: "var fileExtension: String { get }"),
                ], reach: .internal, reachReason: "Only the export module uses it"),
            ContractChange(
                name: "GET /invoices/export", kind: .endpoint, summary: "New optional query parameter `format`.",
                members: [.init(name: "format", change: .added, after: "csv | json (default json)")],
                reach: .external, reachReason: "Public API, called by the customer portal"),
        ])
}

#Preview("Moves and contracts") {
    ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            MovesMapView(moves: ChangeVisuals.preview.moves)
            MoveListView(moves: ChangeVisuals.preview.moves)
            ForEach(ChangeVisuals.preview.contracts) { ContractChangeView(contract: $0) }
            ForEach(ChangeVisuals.preview.contracts) { ContractChangeView(contract: $0, isCompact: true) }
        }
        .padding()
    }
    .frame(width: 640, height: 640)
}
