import DesignSystem
import SwiftUI
import SylvraCore

/// The findings as a to-do list: how many are handled, and the dismissed ones below the list.
extension FindingsInspectorScreen {
    /// *3 of 8 handled* with a bar, once the first finding is checked off.
    @ViewBuilder func findingProgress(for id: PullRequestID) -> some View {
        let progress = model.findingProgress(for: id)
        if progress.settled > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    progress.settled == progress.total
                        ? String(localized: "All \(progress.total) findings handled")
                        : String(localized: "\(progress.settled) of \(progress.total) findings handled")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                ProgressView(value: Double(progress.settled), total: Double(max(progress.total, 1)))
                    .tint(SylvraColor.userAccentStart)
            }
            .padding(.horizontal, 2)
        }
    }

    /// Dismissed findings, collapsed below the list; each can be reopened.
    @ViewBuilder func settledFindings(for id: PullRequestID) -> some View {
        let dismissed = model.dismissedFindings(for: id)
        if !dismissed.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(dismissed) { finding in
                        DismissedFindingRow(finding: finding) {
                            withAnimation(.snappy) { model.reopen(finding) }
                        }
                    }
                }
            } label: {
                Text("Dismissed (\(dismissed.count))").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
        }
    }
}
