import DesignSystem
import SwiftUI

/// How the follow-up works: a gate (filled: a tool decides) or context (outlined: a reader decides) (pure).
struct FollowUpPriorityBadge: View {
    let followUp: FollowUp

    var body: some View {
        Text(FollowUpText.label(for: followUp))
            .aiFont(.caption2, weight: .semibold)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(followUp.priority.isDeterministic ? 0.18 : 0), in: Capsule())
            .overlay {
                if !followUp.priority.isDeterministic {
                    Capsule().strokeBorder(color.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3]))
                }
            }
            .help(help)
            .accessibilityLabel(Text(verbatim: FollowUpText.label(for: followUp)))
    }

    private var color: Color {
        switch followUp.priority {
        case .gate, .proseToGate: AIAccent.colors[2]
        case .foundation: SylvraColor.accentGold
        case .context: SylvraColor.brandPrimary
        }
    }

    private var help: LocalizedStringKey {
        switch followUp.priority {
        case .gate: "A tool checks this from now on"
        case .foundation: "The repository has no agent configuration yet"
        case .proseToGate: "Written down already and broken anyway: let a tool check it"
        case .context: "No tool can check this: context for the agents"
        }
    }
}

/// What became of a follow-up, and how often its weakness showed up (pure).
struct FollowUpRecordBadge: View {
    let record: FollowUpRecord?

    var body: some View {
        if let record {
            HStack(spacing: 6) {
                if let text = stateText(record) {
                    Text(text)
                        .aiFont(.caption2, weight: .semibold)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .foregroundStyle(SylvraColor.diffAdded)
                        .background(SylvraColor.diffAdded.opacity(0.15), in: Capsule())
                }
                if record.seenIn.count > 1 {
                    Text("Seen in \(record.seenIn.count) changes")
                        .aiFont(.caption2)
                        .foregroundStyle(.secondary)
                        .help(Text(verbatim: record.seenIn.joined(separator: "\n")))
                }
            }
        }
    }

    private func stateText(_ record: FollowUpRecord) -> String? {
        switch record.state {
        case .pullRequest: record.number.map { String(localized: "PR #\($0) open") }
        case .issue: record.number.map { String(localized: "Issue #\($0)") }
        case .merged: String(localized: "Merged")
        case .proposed, .dismissed: nil
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(DemoFollowUps.followUps) { FollowUpPriorityBadge(followUp: $0) }
        FollowUpPriorityBadge(followUp: FollowUpRanker.foundation(for: RepoInventory()))
        FollowUpRecordBadge(
            record: FollowUpRecord(
                title: "", state: .pullRequest, number: 1251, seenIn: ["acme/billing#1198", "acme/billing#1234"]))
    }
    .padding()
}
