import DesignSystem
import SwiftUI
import SylvraCore

/// The AI review's pictures of the change (container), placed by the app in the overview below the change map:
/// logic, data flows and interfaces before and after, moves and changed contracts. Hidden until a review drew any. A click opens them large.
public struct ChangeVisualsPanel: View {
    private let model: AIReviewModel
    private let pullRequestID: PullRequestID?
    private let openLocation: (_ path: String, _ line: Int) -> Void
    @State private var page: ChangeVisualsPage?

    public init(
        model: AIReviewModel, pullRequestID: PullRequestID?,
        openLocation: @escaping (_ path: String, _ line: Int) -> Void
    ) {
        self.model = model
        self.pullRequestID = pullRequestID
        self.openLocation = openLocation
    }

    public var body: some View {
        if let id = pullRequestID, let visuals = model.results[id]?.visuals, !visuals.isEmpty {
            ChangeVisualsOverview(visuals: visuals) { page = $0 }
                .onAppear {
                    guard model.openingVisualsFor == id else { return }
                    model.openingVisualsFor = nil
                    page = ChangeVisualsPage.requested(model.openingVisualsPage, in: visuals)
                }
                .sheet(item: $page) { shown in
                    ChangeVisualsSheet(visuals: visuals, page: shown) { location in
                        page = nil
                        openLocation(location.path, location.startLine)
                    }
                    // Without it the sheet takes a fixed size and its flexible frame doesn't make it resizable.
                    .presentationSizing(.fitted)
                }
        }
    }
}

/// What the large view opens on.
struct ChangeVisualsPage: Identifiable, Hashable {
    enum Tab: String, CaseIterable {
        case diagrams, moves, contracts
    }

    var tab: Tab
    /// The diagram shown first.
    var diagram = 0
    var id: String { "\(tab.rawValue)#\(diagram)" }

    /// The page asked for by name (`moves`, `contracts`) or a diagram's number (screenshots).
    static func requested(_ name: String, in visuals: ChangeVisuals) -> ChangeVisualsPage {
        if let tab = Tab(rawValue: name) { return ChangeVisualsPage(tab: tab) }
        if visuals.diagrams.isEmpty { return ChangeVisualsPage(tab: visuals.contracts.isEmpty ? .moves : .contracts) }
        return ChangeVisualsPage(tab: .diagrams, diagram: Int(name) ?? 0)
    }
}

/// The pictures in small (pure): a thumbnail per flow, the moves, the changed contracts. Marked as AI content.
struct ChangeVisualsOverview: View {
    let visuals: ChangeVisuals
    let select: (ChangeVisualsPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Change visuals", systemImage: "point.3.connected.trianglepath.dotted")
                    .aiFont(.caption, weight: .semibold)
                    .foregroundStyle(AIAccent.border)
                Spacer()
                Button("Open") { select(ChangeVisualsPage(tab: firstTab)) }
                    .buttonStyle(.link)
                    .aiFont(.caption)
            }
            ForEach(Array(visuals.diagrams.enumerated()), id: \.element.id) { index, diagram in
                card(title: diagram.title, kind: diagram.kind, subtitle: diagram.summary) {
                    FittedDiagramView(diagram: diagram, height: 104)
                        .padding(4)
                        .background { FlowCanvasBackground(spacing: 10) }
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                } action: {
                    select(ChangeVisualsPage(tab: .diagrams, diagram: index))
                }
            }
            if !visuals.moves.isEmpty {
                card(title: String(localized: "Moved (\(visuals.moves.count))"), subtitle: nil) {
                    MovesMapView(moves: Array(visuals.moves.prefix(4)), isCompact: true)
                } action: {
                    select(ChangeVisualsPage(tab: .moves))
                }
            }
            if !visuals.contracts.isEmpty {
                card(title: contractsTitle, subtitle: nil) {
                    VStack(spacing: 4) {
                        ForEach(visuals.contracts.prefix(4)) { ContractChangeView(contract: $0, isCompact: true) }
                    }
                } action: {
                    select(ChangeVisualsPage(tab: .contracts))
                }
            }
        }
        .padding(10)
        .background(AIAccent.lineGradient(opacity: 0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(AIAccent.border.opacity(0.45)))
    }

    private var contractsTitle: String {
        let external = visuals.contracts.count(where: \.isExternal)
        guard external > 0 else { return String(localized: "Contracts (\(visuals.contracts.count), internal)") }
        return String(localized: "Contracts (\(external) external, \(visuals.contracts.count - external) internal)")
    }

    private var firstTab: ChangeVisualsPage.Tab {
        visuals.diagrams.isEmpty ? (visuals.contracts.isEmpty ? .moves : .contracts) : .diagrams
    }

    private func card<Content: View>(
        title: String, kind: FlowDiagram.Kind? = nil, subtitle: String?, @ViewBuilder content: () -> Content,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title).aiFont(.caption, weight: .semibold).lineLimit(1)
                    Spacer(minLength: 4)
                    if let kind { DiagramKindChip(kind: kind, isSmall: true) }
                }
                content()
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).aiFont(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SylvraColor.surfaceElevated.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help("Open large")
    }
}

/// The pictures large (pure): the diagrams blending from before to after (or both at once); moves; contracts.
struct ChangeVisualsSheet: View {
    let visuals: ChangeVisuals
    let open: (CodeLocationText) -> Void
    @State private var tab: ChangeVisualsPage.Tab
    @State private var diagramIndex: Int
    /// Before (`0`) to after (`1`); `nil`: both at once. Opens on both: what differs, at a glance.
    @State private var blend: Double?
    /// Opens on internal contracts only when there are no external ones.
    @State private var showsInternalContracts: Bool
    @Environment(\.dismiss) private var dismiss

    init(visuals: ChangeVisuals, page: ChangeVisualsPage, open: @escaping (CodeLocationText) -> Void) {
        self.visuals = visuals
        self.open = open
        _tab = State(initialValue: page.tab)
        _diagramIndex = State(initialValue: min(page.diagram, max(visuals.diagrams.count - 1, 0)))
        _showsInternalContracts = State(initialValue: !visuals.contracts.contains(where: \.isExternal))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Show", selection: $tab) {
                    ForEach(tabs, id: \.self) { tab in Text(title(of: tab)).tag(tab) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Label("Drawn by the AI review", systemImage: "sparkles")
                    .aiFont(.caption)
                    .foregroundStyle(AIAccent.border)
            }
            Divider()
            switch tab {
            case .diagrams: diagrams
            case .moves: moves
            case .contracts: contracts
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        // Resizable: a diagram with many boxes gets the room the reviewer gives it.
        .frame(
            minWidth: 820, idealWidth: 1180, maxWidth: .infinity, minHeight: 560, idealHeight: 820,
            maxHeight: .infinity)
    }

    private var tabs: [ChangeVisualsPage.Tab] {
        ChangeVisualsPage.Tab.allCases.filter { tab in
            switch tab {
            case .diagrams: !visuals.diagrams.isEmpty
            case .moves: !visuals.moves.isEmpty
            case .contracts: !visuals.contracts.isEmpty
            }
        }
    }

    private func title(of tab: ChangeVisualsPage.Tab) -> String {
        switch tab {
        case .diagrams: String(localized: "Diagrams (\(visuals.diagrams.count))")
        case .moves: String(localized: "Moves (\(visuals.moves.count))")
        case .contracts: String(localized: "Contracts (\(visuals.contracts.count))")
        }
    }

    @ViewBuilder private var diagrams: some View {
        let diagrams = visuals.diagrams
        if diagrams.indices.contains(diagramIndex) {
            let diagram = diagrams[diagramIndex]
            HStack(spacing: 8) {
                if diagrams.count > 1 {
                    Picker("Diagram", selection: $diagramIndex) {
                        ForEach(Array(diagrams.enumerated()), id: \.offset) { index, diagram in
                            Text(verbatim: "\(diagram.title) · \(diagram.kind.title)").tag(index)
                        }
                    }
                    .fixedSize()
                } else {
                    Text(diagram.title).aiFont(.headline)
                }
                DiagramKindChip(kind: diagram.kind)
                Spacer()
                BeforeAfterControl(blend: $blend)
            }
            if !diagram.summary.isEmpty {
                Text(diagram.summary).aiFont(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ChangeLegendView()
            ZoomableDiagramView(diagram: diagram, blend: blend, contract: visuals.contract(named:), open: open)
                .padding(4)
                .background { FlowCanvasBackground() }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(SylvraColor.codeHairline))
                .id(diagram.id)
        }
    }

    private var moves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Before").font(.caption.weight(.semibold)).foregroundStyle(SylvraColor.diffRemoved)
                    Spacer()
                    Text("After").font(.caption.weight(.semibold)).foregroundStyle(SylvraColor.diffAdded)
                }
                MovesMapView(moves: visuals.moves)
                Divider()
                MoveListView(moves: visuals.moves, open: open)
            }
            .padding(.trailing, 8)
        }
    }

    /// External contracts first; internal ones folded below, they affect only this repository.
    private var contracts: some View {
        let external = visuals.contracts.filter(\.isExternal)
        let internals = visuals.contracts.filter { !$0.isExternal }
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(external) { ContractChangeView(contract: $0, open: open) }
                if !internals.isEmpty {
                    DisclosureGroup(isExpanded: $showsInternalContracts) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(internals) { ContractChangeView(contract: $0, open: open) }
                        }
                        .padding(.top, 6)
                    } label: {
                        Text("Internal (\(internals.count)) · only this repository relies on them")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.trailing, 8)
        }
    }
}

#Preview("Overview") {
    ChangeVisualsOverview(visuals: .preview) { _ in }
        .padding()
        .frame(width: 340)
}

#Preview("Large") {
    ChangeVisualsSheet(visuals: .preview, page: ChangeVisualsPage(tab: .diagrams)) { _ in }
}
