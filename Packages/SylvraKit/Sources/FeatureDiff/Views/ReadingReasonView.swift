import AppKit
import DesignSystem
import SwiftUI
import SylvraCore

/// AI reading-order position and reason below a file name: a small AI-marked pill, readable at a glance, since
/// the reason says what the file does in the change (pure).
struct ReadingReasonView: View {
    let number: Int
    let step: ReadingStep

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: "\(number)")
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 17, minHeight: 17)
                .background(AIAccent.border, in: Circle())
            if step.isRisky {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(SylvraColor.accentGold)
                    .accessibilityLabel("Risky")
            }
            Text(step.reason)
                .aiFont(size: 12, weight: .medium)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.leading, 3)
        .padding(.trailing, 9)
        .padding(.vertical, 2)
        .background(AIAccent.cardBackground, in: Capsule())
        .overlay { Capsule().strokeBorder(AIAccent.outline.opacity(0.6)) }
        .padding(.top, 2)
        .help("Suggested reading order (AI): \(step.reason)")
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        ReadingReasonView(number: 1, step: ReadingStep(path: "Api/Export.swift", reason: "entry: export endpoint"))
        ReadingReasonView(
            number: 2,
            step: ReadingStep(
                path: "Billing/Invoice.swift", reason: "called by the endpoint, rounds totals", isRisky: true))
    }
    .padding()
}
