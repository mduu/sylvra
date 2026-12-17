import DesignSystem
import SwiftUI
import SylvraCore

/// The AI review's summary and reading order (container), placed by the app above the PR tabs so it stays
/// visible while reviewing (only its ratings while the tab content is scrolled). Hidden until a review has a
/// summary. Marked with the AI accent.
public struct AISummaryPanel: View {
    private let model: AIReviewModel
    private let pullRequestID: PullRequestID?
    private let openFile: (String) -> Void
    /// Goes to a line of a file (a sign of slop's place).
    private let openLine: (String, Int) -> Void
    /// A line below the summary from another slice (the follow-ups), wired by the app.
    private let footer: AnyView?
    @AppStorage("aiSummaryExpanded") private var isExpanded = false
    @AppStorage("aiReadingOrderExpanded") private var showsReadingOrder = false

    public init(
        model: AIReviewModel, pullRequestID: PullRequestID?, footer: AnyView? = nil,
        openLine: @escaping (String, Int) -> Void, openFile: @escaping (String) -> Void
    ) {
        self.openLine = openLine
        self.footer = footer
        self.model = model
        self.pullRequestID = pullRequestID
        self.openFile = openFile
    }

    public var body: some View {
        if let id = pullRequestID, let result = model.results[id], !result.summary.isEmpty {
            AISummaryCardView(
                summary: result.summary, risk: result.risk, mergeability: result.mergeability, slop: result.slop,
                knowledge: result.knowledge, pullRequestDescription: result.pullRequestDescription,
                readingOrder: result.readingOrder, isExpanded: $isExpanded, showsReadingOrder: $showsReadingOrder,
                openFile: openFile, openLine: openLine, pullRequest: AIReviewClipboard.pullRequestLine(id),
                copyFindings: copyFindings(for: result, id: id), core: result.focus?.summary,
                visuals: AnyView(
                    ChangeVisualsPanel(model: model, pullRequestID: id) { path, line in openLine(path, line) }),
                footer: footer)
        }
    }

    /// Sending the findings back is offered when the review advises against reviewing in depth first.
    private func copyFindings(for result: ReviewResult, id: PullRequestID) -> (() -> String)? {
        let worthSendingBack =
            result.slop.map { $0.level != .none } == true || result.mergeability?.level == .notMergeable
        let findings = model.visibleFindings(for: id)
        guard worthSendingBack, !findings.isEmpty || !result.overall.isEmpty else { return nil }
        return {
            AIReviewClipboard.findings(
                findings, overall: result.overall, pullRequest: AIReviewClipboard.pullRequestLine(id))
        }
    }
}

/// Summary text (collapsed to a few lines) and the reading order on demand (pure).
struct AISummaryCardView: View {
    let summary: String
    var risk: RiskAssessment?
    var mergeability: MergeabilityAssessment?
    var slop: SlopAssessment?
    var knowledge: KnowledgeAssessment?
    var pullRequestDescription: DescriptionAssessment?
    let readingOrder: [ReadingStep]
    @Binding var isExpanded: Bool
    @Binding var showsReadingOrder: Bool
    var openFile: (String) -> Void = { _ in }
    var openLine: (String, Int) -> Void = { _, _ in }
    /// Which pull request, for the copied text.
    var pullRequest: String?
    /// Copies the findings to send back to the author; `nil` hides it.
    var copyFindings: (() -> String)?
    /// What the change is at its core, in a sentence (the AI review's focus).
    var core: String?
    /// The change's pictures in small (always visible).
    var visuals: AnyView?
    /// A line below the summary (always visible).
    var footer: AnyView?
    @State private var contentHeight: CGFloat = 60
    /// Which edges of the scrolling text have more beyond them (and fade).
    @State private var hiddenEdges = ScrollFade.Edges()
    /// The rating whose reasons show while the card is collapsed.
    @State private var openSection: Section?
    /// The PR column's header is condensed: only the ratings row.
    @Environment(\.isHeaderCondensed) private var isCondensed
    @Environment(\.expandHeader) private var expandHeader

    /// What a badge's click shows.
    enum Section: Hashable, CaseIterable { case risk, mergeability, knowledge, slop }

    static let maxExpandedHeight: CGFloat = 220

    var body: some View {
        ScrollViewReader { proxy in
            card(proxy)
        }
    }

    private func card(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            topRow(proxy)
            if !isCondensed { cardBody }
        }
        .padding(10)
        .background(AIAccent.lineGradient(opacity: 0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(AIAccent.border.opacity(0.45)))
        .copyMenu(text: copyText)
    }

    private var hasRatings: Bool { risk != nil || mergeability != nil || slop != nil || knowledge != nil }

    /// The ratings in the card's first row next to its buttons where they fit, else below them.
    private func topRow(_ proxy: ScrollViewProxy) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                sparkle
                if hasRatings {
                    compactBadges { section in show(section, proxy) }
                } else {
                    title
                }
                Spacer(minLength: 4)
                trailingButtons
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    sparkle
                    title
                    Spacer(minLength: 4)
                    trailingButtons
                }
                if hasRatings { badges { section in show(section, proxy) } }
            }
        }
    }

    private var sparkle: some View {
        Image(systemName: "sparkles").aiFont(.caption, weight: .semibold).foregroundStyle(AIAccent.border)
            .accessibilityLabel("AI summary")
    }

    private var title: some View {
        Text("AI summary").aiFont(.caption, weight: .semibold).foregroundStyle(AIAccent.border).lineLimit(1)
    }

    @ViewBuilder private var trailingButtons: some View {
        // A matching description needs no line: its symbol and the reason in the tooltip.
        if let pullRequestDescription, pullRequestDescription.fit == .matches, !isExpanded {
            Image(systemName: "doc.text")
                .aiFont(.caption)
                .foregroundStyle(.secondary)
                .help(
                    [String(localized: "Description matches the change"), pullRequestDescription.reason]
                        .filter { !$0.isEmpty }.joined(separator: " — "))
        }
        if isCondensed {
            Button("Summary", systemImage: "chevron.down") { expandHeader?() }
                .buttonStyle(.link)
                .aiFont(.caption)
                .help("Show the whole summary (scrolls to the top)")
        } else {
            CopyButton("Copy for an agent", text: copyText)
            Button(isExpanded ? "Less" : "More") { withAnimation(.snappy) { isExpanded.toggle() } }
                .buttonStyle(.link)
                .aiFont(.caption)
        }
    }

    @ViewBuilder private var cardBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let pullRequestDescription, pullRequestDescription.fit != .matches || isExpanded {
                DescriptionFitLine(assessment: pullRequestDescription, isExpanded: isExpanded)
            }
            // Expanded content scrolls inside the card (at most `maxExpandedHeight`): the card sits in the PR
            // column's pinned area, which must stay small and must not depend on the text's length.
            ScrollView {
                scrollingContent
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        contentHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: ScrollFade.Edges.self) { geometry in
                ScrollFade.Edges(
                    offset: geometry.contentOffset.y, visible: geometry.containerSize.height,
                    content: geometry.contentSize.height)
            } action: {
                hiddenEdges = $1
            }
            // When it scrolls, text at the edges fades out instead of being cut off mid-line.
            .mask { ScrollFade(edges: hiddenEdges) }
            .frame(height: min(max(contentHeight, 1), Self.maxExpandedHeight))
            if let visuals { visuals }
            if let footer { footer }
        }
    }

    /// The summary, what the change is at its core, the reasons shown and the reading order.
    private var scrollingContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(summary)
                .aiFont(.callout)
                .lineLimit(isExpanded ? nil : 2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let core, !core.isEmpty {
                Label(core, systemImage: "scope")
                    .aiFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(isExpanded ? nil : 1)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(isExpanded ? String(localized: "What the change is about at its core") : core)
            }
            if isExpanded {
                details(Section.allCases)
            } else if let openSection {
                details([openSection])
            }
            readingOrderDisclosure
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var readingOrderDisclosure: some View {
        if !readingOrder.isEmpty {
            DisclosureGroup(isExpanded: $showsReadingOrder) {
                ReadingOrderView(steps: readingOrder) { openFile($0.path) }
                    .padding(.top, 4)
            } label: {
                Text("Reading order (\(readingOrder.count) files)").aiFont(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The reasons behind the badges, each where a badge's click scrolls to.
    @ViewBuilder private func details(_ sections: [Section]) -> some View {
        if sections.contains(.risk), let risk, !risk.reasons.isEmpty {
            reasons(String(localized: "Why \(risk.level.title.lowercased()) risk"), risk.reasons)
                .id(Section.risk)
        }
        if sections.contains(.mergeability), let mergeability, !mergeability.reasons.isEmpty {
            reasons(
                String(localized: "Why \(mergeability.level.title.lowercased())"), mergeability.reasons
            )
            .id(Section.mergeability)
        }
        if sections.contains(.knowledge), let knowledge, !knowledge.takeaways.isEmpty {
            KnowledgeTakeawaysView(knowledge: knowledge).id(Section.knowledge)
        }
        if sections.contains(.slop), let slop {
            SlopSignsView(
                slop: slop, openLocation: { openLine($0.path, $0.startLine) }, copyFindings: copyFindings
            )
            .id(Section.slop)
        }
    }

    /// Collapsed, a click shows (or hides) that rating's reasons alone; expanded, it scrolls to them.
    private func show(_ section: Section, _ proxy: ScrollViewProxy) {
        // Condensed, the reasons have no room: the full header comes back with them shown (expanded, they all are).
        if isCondensed {
            if !isExpanded { openSection = section }
            expandHeader?()
            return
        }
        guard isExpanded else {
            withAnimation(.snappy) { openSection = openSection == section ? nil : section }
            return
        }
        withAnimation(.snappy) { proxy.scrollTo(section, anchor: .top) }
    }

    private func reasons(_ title: String, _ reasons: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).aiFont(.caption, weight: .semibold)
            ForEach(reasons, id: \.self) { reason in
                Text(verbatim: "· \(reason)").aiFont(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.secondary)
    }

    private func copyText() -> String {
        AIReviewClipboard.summary(
            summary, risk: risk, mergeability: mergeability, slop: slop, knowledge: knowledge,
            description: pullRequestDescription,
            readingOrder: readingOrder,
            pullRequest: pullRequest)
    }
}

#Preview {
    @Previewable @State var isExpanded = false
    @Previewable @State var showsOrder = false
    AISummaryCardView(
        summary: "Adds CSV export next to JSON and changes how invoice totals are rounded (per line instead of "
            + "once). The rounding change affects every invoice total; the export is additive.",
        risk: RiskAssessment(level: .medium, reasons: ["Invoice totals change for existing customers"]),
        mergeability: MergeabilityAssessment(level: .acceptable, reasons: ["Rounding change lacks tests"]),
        slop: SlopAssessment(
            level: .some,
            signs: [SlopSign(title: "Comments restate the code", rationale: "The exporter comments every line.")]),
        readingOrder: [ReadingStep(path: "Sources/Billing/InvoiceService.swift", reason: "Core change", isRisky: true)],
        isExpanded: $isExpanded, showsReadingOrder: $showsOrder
    )
    .padding()
    .frame(width: 360)
}

/// Fades the edges of a scrolling area that have more text beyond them (pure): at the top only once scrolled
/// down, so the first line is never dimmed.
struct ScrollFade: View {
    struct Edges: Equatable {
        var top = false
        var bottom = false
    }

    let edges: Edges
    private let edge: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [edges.top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: edge)
            Rectangle()
            LinearGradient(colors: [.black, edges.bottom ? .clear : .black], startPoint: .top, endPoint: .bottom)
                .frame(height: edge)
        }
    }
}

extension ScrollFade.Edges {
    /// Text above (scrolled down) and below (more to come) the visible part; a point of slack for rounding.
    init(offset: CGFloat, visible: CGFloat, content: CGFloat) {
        self.init(top: offset > 1, bottom: offset + visible < content - 1)
    }
}
