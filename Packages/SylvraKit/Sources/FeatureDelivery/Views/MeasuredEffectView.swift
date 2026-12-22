import DesignSystem
import SwiftUI

/// The effect the change was made for, as measured after the deployment (pure): what was measured, and the
/// figure before and after, coloured by whether the goal was reached. A click shows its evidence.
struct MeasuredEffectView: View {
    let check: StageVerification.Check
    var isSelected = false
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Measured effect").font(.caption2.weight(.heavy)).textCase(.uppercase)
                    Spacer(minLength: 4)
                    Text(goal).font(.caption.weight(.semibold))
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .foregroundStyle(tint)
                HStack(alignment: .center, spacing: 12) {
                    Text(check.finding)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    figures
                }
            }
            .padding(10)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? SylvraColor.brandPrimary : tint.opacity(0.45), lineWidth: 1.2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(check.evidence ?? check.title)
        .accessibilityLabel(Text("Measured effect: \(check.finding) \(goal)"))
    }

    private var figures: some View {
        VStack(alignment: .trailing, spacing: 1) {
            HStack(spacing: 6) {
                Text(check.before ?? "").foregroundStyle(.secondary)
                Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(check.after ?? "").foregroundStyle(tint)
            }
            .font(.title3.weight(.bold))
            .monospacedDigit()
            Text("before → since").font(.caption2).foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    private var goal: String {
        switch check.outcome {
        case .ok: String(localized: "Goal reached")
        case .problem: String(localized: "Not reached")
        case .unchecked: String(localized: "Not clear yet")
        }
    }

    private var tint: Color { check.outcome.tint }
}

#Preview {
    let check = StageVerification.Check(
        title: "Rounding error is gone", outcome: .ok,
        finding: "\"VAT total mismatch\" appeared 14 times in the hour before, not since.",
        evidence: "Datadog logs · 60 min before / 20 min after", before: "14 matches", after: "0 matches",
        isEffect: true)
    MeasuredEffectView(check: check) {}.frame(width: 360).padding()
}
