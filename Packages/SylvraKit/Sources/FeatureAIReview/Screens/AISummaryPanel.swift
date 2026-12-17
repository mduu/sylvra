import DesignSystem
import SwiftUI
import SylvraCore

/// The AI review's summary and reading order (container), placed by the app above the PR tabs so it stays
/// visible while reviewing. Hidden until a review has a summary. Marked with the AI accent.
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
    /// The rating whose reasons show while the card is collapsed.
    @State private var openSection: Section?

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
            HStack {
                Label("AI summary", systemImage: "sparkles")
                    .aiFont(.caption, weight: .semibold)
                    .foregroundStyle(AIAccent.border)
                Spacer()
                CopyButton("Copy for an agent", text: copyText)
                Button(isExpanded ? "Less" : "More") { withAnimation(.snappy) { isExpanded.toggle() } }
                    .buttonStyle(.link)
                    .aiFont(.caption)
            }
            if risk != nil || mergeability != nil || slop != nil || knowledge != nil {
                badges { section in show(section, proxy) }
            }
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
            // When it scrolls, text at the edges fades out instead of being cut off mid-line.
            .mask { ScrollFade(isActive: contentHeight > Self.maxExpandedHeight) }
            .frame(height: min(max(contentHeight, 1), Self.maxExpandedHeight))
            if let visuals { visuals }
            if let footer { footer }
        }
        .padding(10)
        .background(AIAccent.lineGradient(opacity: 0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(AIAccent.border.opacity(0.45)))
        .copyMenu(text: copyText)
    }

    /// The summary, what the change is at its core, the reasons shown and the reading order.
    private var scrollingContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(summary)
                .aiFont(.callout)
                .lineLimit(isExpanded ? nil : 3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let core, !core.isEmpty {
                Label(core, systemImage: "scope")
                    .aiFont(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("What the change is about at its core")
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

    /// Merge verdict, risk, slop and what to remember in one row with short titles where it fits, else two per
    /// row; the reasons in the tooltips and, on a click, below.
    private func badges(show: @escaping (Section) -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { badgeList(show: show) }
                .fixedSize()
                .environment(\.verdictChipIsCompact, true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                badgeList(show: show)
            }
        }
    }

    @ViewBuilder private func badgeList(show: @escaping (Section) -> Void) -> some View {
        Group {
            if let mergeability {
                badge(.mergeability, hasDetails: !mergeability.reasons.isEmpty, show: show) {
                    MergeabilityBadge(level: mergeability.level)
                }
                .help(tooltip("Whether it can be merged as it is", mergeability.reasons))
            }
            if let risk {
                badge(.risk, hasDetails: !risk.reasons.isEmpty, show: show) { RiskBadge(level: risk.level) }
                    .help(tooltip("How risky merging this pull request is", risk.reasons))
            }
            if let slop {
                badge(.slop, hasDetails: true, show: show) { SlopBadge(level: slop.level) }
                    .help(tooltip(slop.level.advice, slop.signs.map(\.title)))
            }
            if let knowledge {
                badge(.knowledge, hasDetails: !knowledge.takeaways.isEmpty, show: show) {
                    KnowledgeBadge(level: knowledge.level)
                }
                .help(tooltip(knowledge.level.advice, knowledge.takeaways.map(\.tooltipLine)))
            }
        }
    }

    @ViewBuilder
    private func badge(
        _ section: Section, hasDetails: Bool, show: @escaping (Section) -> Void, @ViewBuilder label: () -> some View
    ) -> some View {
        if hasDetails {
            // A chevron shows it opens something; brighter on hover.
            Button {
                show(section)
            } label: {
                label().environment(\.verdictChipOpensDetails, true)
            }
            .buttonStyle(BadgeButtonStyle())
            .pointerStyle(.link)
        } else {
            label()
        }
    }

    /// Collapsed, a click shows (or hides) that rating's reasons alone; expanded, it scrolls to them.
    private func show(_ section: Section, _ proxy: ScrollViewProxy) {
        guard isExpanded else {
            withAnimation(.snappy) { openSection = openSection == section ? nil : section }
            return
        }
        withAnimation(.snappy) { proxy.scrollTo(section, anchor: .top) }
    }

    private func tooltip(_ title: String, _ lines: [String]) -> String {
        ([title] + lines.map { "· \($0)" }).joined(separator: "\n")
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

extension Takeaway {
    /// "Domain: Invoices now round VAT per invoice." in the badge's tooltip.
    fileprivate var tooltipLine: String {
        kind.map { "\($0.title): \(text)" } ?? text
    }
}

/// Fades the top and bottom edge of a scrolling area (pure); opaque when it doesn't scroll.
private struct ScrollFade: View {
    let isActive: Bool
    private let edge: CGFloat = 10

    var body: some View {
        if isActive {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: edge)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: edge)
            }
        } else {
            Rectangle()
        }
    }
}

/// A clickable badge: brighter while hovered, dimmed while pressed.
private struct BadgeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hovering(isPressed: configuration.isPressed) { configuration.label }
    }

    private struct Hovering<Label: View>: View {
        let isPressed: Bool
        @ViewBuilder let label: () -> Label
        @State private var isHovered = false

        var body: some View {
            label()
                .brightness(isHovered ? 0.08 : 0)
                .opacity(isPressed ? 0.7 : 1)
                .onHover { isHovered = $0 }
        }
    }
}
