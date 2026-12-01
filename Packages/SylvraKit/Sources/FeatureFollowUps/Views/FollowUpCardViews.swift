import DesignSystem
import SwiftUI

/// One follow-up in the list (pure).
struct FollowUpRowView: View {
    let followUp: FollowUp
    var record: FollowUpRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                FollowUpPriorityBadge(followUp: followUp)
                FollowUpRecordBadge(record: record)
                Spacer(minLength: 0)
            }
            Text(followUp.title).aiFont(.callout, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            if let file = followUp.files.first {
                Text(verbatim: file).aiFont(.caption, design: .monospaced).foregroundStyle(.secondary).lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// What the user can do with a follow-up (provided by the container; `nil` hides the action).
struct FollowUpActions {
    /// *Build PR*: `nil` without write access to the repository.
    var build: (() -> Void)?
    /// *Open AI session* in Sylvra's terminal (`false`) or the external terminal app (`true`).
    var openSession: (_ external: Bool) -> Void = { _ in }
    var chat: (() -> Void)?
    /// *Create issue…* (opens the confirmation sheet).
    var createIssue: () -> Void = {}
    var dismiss: () -> Void = {}
    /// Shows a piece of evidence in the diff.
    var openLocation: (String) -> Void = { _ in }
}

/// The selected follow-up: why, the evidence it rests on, what to change, and the actions (pure).
struct FollowUpDetailView<Status: View>: View {
    let followUp: FollowUp
    var record: FollowUpRecord?
    /// `owner/name`, for the copied texts.
    var repository: String?
    var reviewedChange: String?
    var externalTerminal = "Terminal"
    /// Why *Build PR* is not offered (no write access), if so.
    var buildHint: String?
    let actions: FollowUpActions
    /// The build's progress and next step, when one is under way.
    @ViewBuilder var status: Status

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                FollowUpPriorityBadge(followUp: followUp)
                FollowUpRecordBadge(record: record)
                Spacer(minLength: 0)
                CopyButton("Copy as prompt for an agent") {
                    FollowUpText.prompt(for: followUp, repository: repository)
                }
            }
            Text(followUp.title).aiFont(.callout, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            if !followUp.rationale.isEmpty {
                Text(followUp.rationale).aiFont(.callout).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            evidence
            if !followUp.change.isEmpty {
                Text(followUp.change)
                    .aiFont(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
            Text(
                verbatim: (followUp.files + [String(localized: "Complexity: \(followUp.complexity.title)")]).joined(
                    separator: " · ")
            )
            .aiFont(.caption, design: .monospaced)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            status
            actionRows
        }
        .padding(12)
        .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(AIAccent.border, lineWidth: 1) }
        .copyMenu("Copy as prompt") { FollowUpText.prompt(for: followUp, repository: repository) }
    }

    @ViewBuilder private var evidence: some View {
        if !followUp.evidence.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(followUp.evidence, id: \.self) { item in
                    if let location = item.location {
                        Button {
                            actions.openLocation(location)
                        } label: {
                            Text(verbatim: "↳ " + FollowUpText.evidenceLine(item)).multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.link)
                        .help("Show in the diff")
                    } else {
                        Text(verbatim: "↳ " + FollowUpText.evidenceLine(item)).foregroundStyle(.secondary)
                    }
                }
            }
            .aiFont(.caption)
        }
    }

    private var actionRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let build = actions.build {
                    Button("Build PR", action: build)
                        .buttonStyle(.borderedProminent)
                        .tint(SylvraColor.brandPrimary)
                        .help("An agent session in a worktree of its own; you review, then open a draft pull request")
                }
                Menu("AI Session") {
                    Button("Open in Sylvra's Terminal") { actions.openSession(false) }
                    Button("Open in \(externalTerminal)") { actions.openSession(true) }
                }
                .fixedSize()
                .help("Talk it through with an agent in a worktree of its own; nothing changes until you say so")
                if let chat = actions.chat {
                    Button("Chat", action: chat).help("Ask the review chat about other ways to handle this")
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Menu("Copy or File") {
                    Button("Copy as Prompt") {
                        Clipboard.copy(FollowUpText.prompt(for: followUp, repository: repository))
                    }
                    Button("Copy as Issue") {
                        let issue = FollowUpText.issue(for: followUp, reviewedChange: reviewedChange)
                        Clipboard.copy("# \(issue.title)\n\n\(issue.body)\n")
                    }
                    Divider()
                    Button("Create Issue on GitHub…", action: actions.createIssue)
                }
                .fixedSize()
                Spacer(minLength: 0)
                Button("Dismiss", action: actions.dismiss).buttonStyle(.borderless)
                    .help("Don't suggest this again for this repository")
            }
            if let buildHint {
                Text(buildHint).aiFont(.caption).foregroundStyle(.secondary).fixedSize(
                    horizontal: false, vertical: true)
            }
        }
        .controlSize(.small)
    }
}

extension FollowUpComplexity {
    var title: String {
        switch self {
        case .low: String(localized: "low")
        case .medium: String(localized: "medium")
        case .high: String(localized: "high")
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 8) {
            FollowUpDetailView(
                followUp: DemoFollowUps.followUps[0],
                record: FollowUpRecord(title: "", seenIn: ["acme/billing#1198", "acme/billing#1234"]),
                repository: "acme/billing", externalTerminal: "Ghostty",
                actions: FollowUpActions(build: {}, chat: {})
            ) { EmptyView() }
            ForEach(DemoFollowUps.followUps.dropFirst()) { FollowUpRowView(followUp: $0) }
        }
        .padding()
    }
    .frame(width: 380, height: 640)
}
