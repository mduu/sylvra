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
                // Short figures ("14 → 0") stand large beside the finding; long ones (sentences) below it, wrapping
                // within the column instead of widening it.
                if isShort {
                    HStack(alignment: .center, spacing: 12) {
                        finding
                        figures.fixedSize()
                    }
                } else {
                    finding
                    longFigures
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

    /// Both figures fit on one line next to the finding.
    private var isShort: Bool { Self.fitsInline(check) }

    /// Figures short enough to stand large on one line ("14 matches" → "0 matches"); longer ones would widen
    /// the column, so they wrap below the finding.
    static func fitsInline(_ check: StageVerification.Check) -> Bool {
        (check.before ?? "").count + (check.after ?? "").count <= 28
    }

    private var finding: some View {
        Text(check.finding)
            .font(.caption)
            .foregroundStyle(.primary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var longFigures: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Text("Before").font(.caption2).foregroundStyle(.secondary)
                Text(check.before ?? "").foregroundStyle(.secondary)
            }
            GridRow {
                Text("Since").font(.caption2).foregroundStyle(.secondary)
                Text(check.after ?? "").foregroundStyle(tint)
            }
        }
        .font(.callout.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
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
    let long = StageVerification.Check(
        title: "No engagement rows written", outcome: .ok, finding: "The switch is off since the deployment.",
        before: "Switch true; 5 UserEngagedHandler, 5 POST to BigQuery",
        after: "Switch false; 2 UserEngagedHandler, 0 POST to BigQuery", isEffect: true)
    VStack {
        MeasuredEffectView(check: check) {}
        MeasuredEffectView(check: long) {}
    }
    .frame(width: 360)
    .padding()
}
