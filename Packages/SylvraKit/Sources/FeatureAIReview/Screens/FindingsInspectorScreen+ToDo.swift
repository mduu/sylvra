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

    /// Small points a later round found on code that hasn't changed since the previous one: collapsed, so they
    /// don't keep the list from getting done; opened when one of them is selected (e.g. clicked in the diff).
    @ViewBuilder func quietFindings(for id: PullRequestID) -> some View {
        let quiet = model.quietFindings(for: id)
        if !quiet.isEmpty {
            DisclosureGroup(
                isExpanded: Binding(
                    get: { showsQuietFindings || quiet.contains { $0.id == model.selectedFindingID } },
                    set: { isExpanded in
                        showsQuietFindings = isExpanded
                        // Folding it up also lets go of a selected finding inside, which would keep it open.
                        if !isExpanded, quiet.contains(where: { $0.id == model.selectedFindingID }) {
                            model.selectedFindingID = nil
                        }
                    })
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(quiet) { finding in findingItem(finding) }
                }
                .padding(.top, 6)
            } label: {
                Text("^[\(quiet.count) small point](inflect: true) on unchanged code")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .help(
                        "Minor points and nits this round found on code that hasn't changed since the previous "
                            + "review — they could have been reported back then.")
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
