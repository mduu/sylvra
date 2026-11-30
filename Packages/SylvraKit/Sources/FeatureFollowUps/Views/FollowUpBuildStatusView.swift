import DesignSystem
import SwiftUI

/// What the user can do with a build (provided by the container).
struct FollowUpBuildActions {
    var showSession: () -> Void = {}
    var reviewChanges: () -> Void = {}
    var openPullRequest: () -> Void = {}
    var discard: () -> Void = {}
    /// Prepares the worktree again after it failed.
    var tryAgain: () -> Void = {}
    /// Opens the new pull request in Sylvra.
    var showInSylvra: (FollowUpReference) -> Void = { _ in }
}

/// A build's progress — worktree, agent session, review, pull request — and its next step (pure).
struct FollowUpBuildStatusView: View {
    let build: FollowUpBuild
    let actions: FollowUpBuildActions
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(FollowUpBuild.steps.enumerated()), id: \.offset) { index, name in
                    step(name, index: index)
                }
            }
            Text(headline).aiFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = build.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .aiFont(.caption)
                    .foregroundStyle(SylvraColor.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    private func step(_ name: LocalizedStringResource, index: Int) -> some View {
        let isDone = index < build.step || build.isFinished
        let isCurrent = index == build.step && !build.isFinished
        return HStack(spacing: 3) {
            if isDone { Image(systemName: "checkmark").accessibilityHidden(true) }
            Text(name)
        }
        .aiFont(.caption2, weight: isCurrent ? .semibold : nil)
        .lineLimit(1)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(
            isDone ? AnyShapeStyle(SylvraColor.diffAdded) : AnyShapeStyle(isCurrent ? .primary : .secondary)
        )
        .overlay {
            if isCurrent { Capsule().strokeBorder(AIAccent.border, lineWidth: 1) }
        }
    }

    private var headline: String {
        switch build.phase {
        case .preparing:
            if build.error != nil { return String(localized: "The worktree could not be prepared.") }
            return String(localized: "Preparing a worktree on the default branch. Your clone is not touched.")
        case .inSession:
            if build.changedFiles.isEmpty {
                return String(localized: "The agent session is yours. Nothing is committed or pushed.")
            }
            return String(localized: "Changed files: \(build.changedFiles.count). Nothing is on GitHub yet.")
        case .publishing: return String(localized: "Pushing the branch and opening the draft pull request…")
        case .opened(let reference): return String(localized: "Draft pull request #\(reference.number) opened.")
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 6) {
            switch build.phase {
            case .preparing:
                if build.error == nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel", action: actions.discard)
                } else {
                    Button("Try Again", action: actions.tryAgain)
                    Button("Close", action: actions.discard)
                }
            case .inSession:
                if !build.changedFiles.isEmpty {
                    Button("Review Changes", action: actions.reviewChanges).buttonStyle(.borderedProminent)
                        .tint(SylvraColor.brandPrimary)
                    Button("Open Pull Request…", action: actions.openPullRequest)
                }
                Button("Show Session", action: actions.showSession)
                Spacer(minLength: 0)
                Button("Discard", role: .destructive, action: actions.discard).buttonStyle(.borderless)
                    .help("Removes the worktree and what the session changed in it")
            case .publishing:
                ProgressView().controlSize(.small)
            case .opened(let reference):
                if let url = reference.url {
                    Button("Open on GitHub") { openURL(url) }
                }
                Button("Show in Sylvra") { actions.showInSylvra(reference) }
                Spacer(minLength: 0)
                Button("Done", action: actions.discard).buttonStyle(.borderless)
            }
        }
        .controlSize(.small)
    }
}

#Preview {
    let workspace = FollowUpWorkspace(directory: URL(fileURLWithPath: "/tmp/demo"), baseSHA: "abc1234")
    VStack(spacing: 10) {
        FollowUpBuildStatusView(build: FollowUpBuild(phase: .preparing, baseBranch: "main"), actions: .init())
        FollowUpBuildStatusView(
            build: FollowUpBuild(phase: .inSession, workspace: workspace, baseBranch: "main"), actions: .init())
        FollowUpBuildStatusView(
            build: {
                var build = FollowUpBuild(phase: .inSession, workspace: workspace, baseBranch: "main")
                build.changedFiles = [".github/workflows/pr.yml"]
                return build
            }(), actions: .init())
        FollowUpBuildStatusView(
            build: FollowUpBuild(
                phase: .opened(FollowUpReference(number: 1251, url: URL(string: "https://github.com"))),
                baseBranch: "main"), actions: .init())
    }
    .padding()
    .frame(width: 380)
}
