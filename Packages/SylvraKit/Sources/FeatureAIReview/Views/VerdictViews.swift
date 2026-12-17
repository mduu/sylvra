import DesignSystem
import SwiftUI

extension Mergeability {
    var title: String {
        switch self {
        case .excellent: String(localized: "Excellent")
        case .good: String(localized: "Good")
        case .acceptable: String(localized: "Acceptable")
        case .notMergeable: String(localized: "Not mergeable")
        }
    }

    var symbol: String {
        switch self {
        case .excellent: "star.fill"
        case .good: "checkmark.circle.fill"
        case .acceptable: "checkmark.circle"
        case .notMergeable: "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .excellent: .green
        case .good: .teal
        case .acceptable: .orange
        case .notMergeable: .red
        }
    }
}

extension SlopLevel {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .some: String(localized: "Some")
        case .many: String(localized: "Many")
        }
    }

    var tint: Color {
        switch self {
        case .none: .green
        case .some: .orange
        case .many: .red
        }
    }

    /// How much careful human review is worth.
    var advice: String {
        switch self {
        case .none: String(localized: "Few signs of unreviewed code: worth a careful review.")
        case .some: String(localized: "Some signs of unreviewed code: look closely at the marked places.")
        case .many:
            String(
                localized:
                    "Many signs of unreviewed code: send the findings back to the author before reviewing in depth."
            )
        }
    }
}

extension KnowledgeLevel {
    var title: String {
        switch self {
        case .notable: String(localized: "Notable")
        case .minor: String(localized: "Minor")
        case .routine: String(localized: "None")
        }
    }

    var symbol: String {
        switch self {
        case .notable: "lightbulb.fill"
        case .minor: "lightbulb"
        case .routine: "broom"
        }
    }

    var tint: Color {
        switch self {
        case .notable: SylvraColor.accentGold
        case .minor: .teal
        case .routine: .secondary
        }
    }

    /// What it means for the reader.
    var advice: String {
        switch self {
        case .notable: String(localized: "Worth remembering: domain knowledge or a fundamental technical change.")
        case .minor: String(localized: "A small detail of the domain or the technical foundation.")
        case .routine: String(localized: "Nothing to remember: no new domain knowledge, no fundamental change.")
        }
    }
}

/// "Worth knowing" capsule for the AI summary (pure).
struct KnowledgeBadge: View {
    let level: KnowledgeLevel

    var body: some View {
        VerdictChip(symbol: level.symbol, title: String(localized: "Knowledge: \(level.title)"), tint: level.tint)
    }
}

extension TakeawayKind {
    var title: String {
        switch self {
        case .domain: String(localized: "Domain")
        case .technical: String(localized: "Technical")
        }
    }

    var symbol: String {
        switch self {
        case .domain: "building.columns"
        case .technical: "gearshape.2"
        }
    }
}

/// What to remember about the change, with a copy button for notes or a changelog (pure).
struct KnowledgeTakeawaysView: View {
    let knowledge: KnowledgeAssessment

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Label("What to remember", systemImage: knowledge.level.symbol)
                    .aiFont(.caption, weight: .semibold)
                    .foregroundStyle(knowledge.level.tint)
                CopyButton("Copy what to remember") {
                    knowledge.takeaways.map { "- \($0.line)" }.joined(separator: "\n")
                }
            }
            ForEach(groups, id: \.kind) { group in
                VStack(alignment: .leading, spacing: 2) {
                    if let kind = group.kind {
                        Label(kind.title, systemImage: kind.symbol)
                            .aiFont(.caption2, weight: .semibold)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(group.takeaways, id: \.self) { takeaway in
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(verbatim: "•").foregroundStyle(.secondary)
                            Text(takeaway.text)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .aiFont(.caption)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    /// Domain first, then technical, then untagged takeaways of older reviews — each under its own heading.
    private var groups: [(kind: TakeawayKind?, takeaways: [Takeaway])] {
        let kinds: [TakeawayKind?] = TakeawayKind.allCases + [nil]
        return kinds.compactMap { kind in
            let takeaways = knowledge.takeaways.filter { $0.kind == kind }
            return takeaways.isEmpty ? nil : (kind, takeaways)
        }
    }
}

/// One rating of the AI summary as a capsule as wide as it is given (pure): symbol and title, the title cut
/// only when there is really no room.
struct VerdictChip: View {
    let symbol: String
    let title: String
    let tint: Color
    /// The title in the compact row (`nil`: the symbol alone); the full title stays for VoiceOver.
    var compactTitle: String?
    @Environment(\.verdictChipOpensDetails) private var opensDetails
    @Environment(\.verdictChipIsCompact) private var isCompact

    var body: some View {
        HStack(spacing: isCompact ? 4 : 5) {
            Image(systemName: symbol)
            if let shown = isCompact ? compactTitle : title {
                Text(shown).lineLimit(1).truncationMode(.tail)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .aiFont(.caption2, weight: .bold)
        .foregroundStyle(tint)
        .padding(.leading, isCompact ? 7 : 8)
        .padding(.trailing, opensDetails && !isCompact ? 15 : isCompact ? 7 : 8)
        .padding(.vertical, 3)
        .frame(maxWidth: isCompact ? nil : .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            if opensDetails && !isCompact {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .heavy)).foregroundStyle(.secondary)
                    .padding(.trailing, 7)
            }
        }
        .background(tint.opacity(0.15), in: Capsule())
        .contentShape(Capsule())
    }
}

extension EnvironmentValues {
    /// The chip is a button that shows its reasons: it ends in a chevron.
    @Entry var verdictChipOpensDetails = false
    /// Short titles (the level, or the symbol alone), as wide as they are: all four ratings in one row.
    @Entry var verdictChipIsCompact = false
}

/// "Good" capsule with the merge verdict for the AI summary (pure).
struct MergeabilityBadge: View {
    let level: Mergeability

    var body: some View {
        VerdictChip(
            symbol: level.symbol, title: String(localized: "Overall: \(level.title)"), tint: level.tint,
            compactTitle: level.title)
    }
}

/// "Slop: Some" capsule for the AI summary (pure).
struct SlopBadge: View {
    let level: SlopLevel

    var body: some View {
        VerdictChip(
            symbol: "scribble.variable", title: String(localized: "Slop: \(level.title)"), tint: level.tint,
            compactTitle: level.title)
    }
}

/// The slop signs with their places, the review advice and, when worth it, copying the findings to send back
/// (pure).
struct SlopSignsView: View {
    let slop: SlopAssessment
    var openLocation: (CodeLocationText) -> Void = { _ in }
    /// Copies the findings to send back; `nil` hides the button.
    var copyFindings: (() -> String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(slop.level.advice).aiFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(slop.signs, id: \.self) { sign in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "· \(sign.title)").aiFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                    if !sign.rationale.isEmpty {
                        Text(sign.rationale).aiFont(.caption).foregroundStyle(.secondary).padding(.leading, 8)
                    }
                    // One place per row: long file names stay on one line instead of wrapping inside the link.
                    ForEach(sign.evidence, id: \.self) { location in
                        SlopPlaceLink(location: location) { openLocation(location) }
                            .padding(.leading, 8)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let copyFindings {
                Button {
                    Clipboard.copy(copyFindings())
                } label: {
                    Label("Copy findings to send back", systemImage: "arrowshape.turn.up.backward")
                }
                .buttonStyle(.link)
                .aiFont(.caption)
                .padding(.top, 2)
                .help("All findings as Markdown, for the author or their coding agent")
            }
        }
    }
}

/// A sign of slop's place (pure): clearly a link — an arrow, the brand color, underlined on hover.
private struct SlopPlaceLink: View {
    let location: CodeLocationText
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.right.circle.fill").imageScale(.small)
                Text(location.description)
                    .underline(isHovered)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(SylvraColor.brandPrimary)
        .aiFont(.caption, weight: .medium)
        .pointerStyle(.link)
        .onHover { isHovered = $0 }
        .help("Show in the diff — marked below the line, with a comment to start from")
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        HStack {
            ForEach(Mergeability.allCases, id: \.self) { MergeabilityBadge(level: $0) }
        }
        HStack {
            ForEach(SlopLevel.allCases, id: \.self) { SlopBadge(level: $0) }
        }
        SlopSignsView(
            slop: SlopAssessment(
                level: .many,
                signs: [
                    SlopSign(
                        title: "Comments restate the code", rationale: "Every line of the export has a comment.",
                        evidence: [CodeLocationText(path: "Sources/Export.swift", startLine: 12, endLine: 30)]),
                    SlopSign(title: "Tests assert nothing", rationale: "Mocks return what the test expects."),
                ]),
            copyFindings: { "" })
        HStack {
            ForEach(KnowledgeLevel.allCases, id: \.self) { KnowledgeBadge(level: $0) }
        }
        KnowledgeTakeawaysView(
            knowledge: KnowledgeAssessment(
                level: .notable,
                takeaways: [
                    Takeaway("Invoices now round VAT per invoice, not per line.", kind: .domain),
                    Takeaway("Exports run in a background queue instead of the request.", kind: .technical),
                ]))
    }
    .padding()
    .frame(width: 380)
}

/// How well the pull request's description matches the change, one quiet line below the badges (pure): shown
/// when it doesn't match, and when the card is expanded.
struct DescriptionFitLine: View {
    let assessment: DescriptionAssessment
    var isExpanded = false

    private var title: String {
        switch assessment.fit {
        case .matches: String(localized: "Description matches the change")
        case .incomplete: String(localized: "Description is incomplete")
        case .outdated: String(localized: "Description is outdated or contradicts the diff")
        case .missing: String(localized: "No description")
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: assessment.fit == .matches ? "doc.text" : "doc.text.magnifyingglass")
                .foregroundStyle(
                    assessment.fit == .matches ? AnyShapeStyle(.secondary) : AnyShapeStyle(SylvraColor.statusWarning))
            Text("\(Text(title).fontWeight(.semibold))\(assessment.reason.isEmpty ? "" : " — " + assessment.reason)")
                .lineLimit(isExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: isExpanded)
        }
        .aiFont(.caption)
        .foregroundStyle(.secondary)
        .help("The author's description, checked against the diff — a thin one doesn't lower the rating")
    }
}

#Preview("Description") {
    VStack(alignment: .leading, spacing: 8) {
        DescriptionFitLine(
            assessment: DescriptionAssessment(
                fit: .outdated, reason: "Says totals round once; the diff rounds per line item."))
        DescriptionFitLine(assessment: DescriptionAssessment(fit: .missing, reason: "Empty."))
        DescriptionFitLine(assessment: DescriptionAssessment(fit: .matches, reason: "Covers export and rounding."))
    }
    .frame(width: 340)
    .padding()
}
