import DesignSystem
import SwiftUI

/// The AI summary card's ratings: one row of short badges, or two per row with full titles.
extension AISummaryCardView {
    /// Merge verdict, risk, slop and what to remember in one row with short titles; the reasons in the tooltips
    /// and, on a click, below.
    func compactBadges(show: @escaping (Section) -> Void) -> some View {
        HStack(spacing: 5) { badgeList(show: show) }
            .fixedSize()
            .environment(\.verdictChipIsCompact, true)
    }

    /// The ratings below the card's title row when the column is too narrow for one row: short titles in one row
    /// where they fit, else two per row with full titles.
    func badges(show: @escaping (Section) -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            compactBadges(show: show)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                badgeList(show: show)
            }
        }
    }

    @ViewBuilder fileprivate func badgeList(show: @escaping (Section) -> Void) -> some View {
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
    fileprivate func badge(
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

    fileprivate func tooltip(_ title: String, _ lines: [String]) -> String {
        ([title] + lines.map { "· \($0)" }).joined(separator: "\n")
    }
}

extension Takeaway {
    /// "Domain: Invoices now round VAT per invoice." in the badge's tooltip.
    fileprivate var tooltipLine: String {
        kind.map { "\($0.title): \(text)" } ?? text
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
