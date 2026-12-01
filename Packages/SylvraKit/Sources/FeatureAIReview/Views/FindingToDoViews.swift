import DesignSystem
import SwiftUI

/// How a finding is checked off (pure): *Dismiss* (not worth acting on) and *Done* (handled), the primary action;
/// a done finding shows that it is done and offers *Reopen*.
struct FindingSettleButtons: View {
    let actions: FindingActions

    var body: some View {
        HStack(spacing: 8) {
            Button("Dismiss", systemImage: "xmark", action: actions.dismiss)
                .buttonStyle(.bordered)
                .help("Not worth acting on: leaves the list and the diff")
            if actions.isDone {
                Label("Done", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SylvraColor.userAccentStart)
                if let reopen = actions.reopen {
                    Button("Reopen", systemImage: "arrow.uturn.backward", action: reopen)
                        .buttonStyle(.bordered)
                        .help("Back on the to-do list")
                }
            } else {
                Button("Done", systemImage: "checkmark", action: actions.done)
                    .buttonStyle(.borderedProminent)
                    .tint(SylvraColor.brandPrimary)
                    .help("Handled (looked at, commented on, fixed): check it off")
            }
        }
    }
}

/// A done finding as one quiet line: in the list and below its lines in the diff (pure). A click opens it again.
public struct DoneFindingLine: View {
    let finding: ReviewFinding
    let open: () -> Void

    public init(finding: ReviewFinding, open: @escaping () -> Void) {
        self.finding = finding
        self.open = open
    }

    public var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(SylvraColor.userAccentStart)
                Circle().fill(finding.severity.color).frame(width: 6, height: 6)
                Text(finding.title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.tertiary)
            }
            .aiFont(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .opacity(0.7)
        .help("Done — click to open it again")
    }
}

/// A dismissed finding, below the list (pure).
struct DismissedFindingRow: View {
    let finding: ReviewFinding
    let reopen: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "xmark.circle").foregroundStyle(.secondary).help("Dismissed")
            Text(finding.title)
                .aiFont(.callout)
                .strikethrough()
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Reopen", systemImage: "arrow.uturn.backward", action: reopen)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Back on the to-do list")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }
}

/// The review says another round would hardly find more than small points (pure): good or excellent, and no
/// critical or major finding left to do. Marked with the AI accent — it is the AI's verdict.
struct ReadyToMergeView: View {
    /// Findings still to do (minor points and nits).
    let openFindings: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(AIAccent.border)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ready to merge").aiFont(.callout, weight: .semibold)
                Text(
                    openFindings == 0
                        ? "Nothing left to do. Another AI review would mostly find more small points."
                        : "Only small points left. Another AI review would mostly find more of them."
                )
                .aiFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aiOutline(cornerRadius: 10)
    }
}

#Preview("Ready to merge") {
    VStack(spacing: 12) {
        ReadyToMergeView(openFindings: 0)
        ReadyToMergeView(openFindings: 3)
    }
    .padding()
    .frame(width: 340)
}
