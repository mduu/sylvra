import DesignSystem
import SwiftUI
import SylvraCore

/// Confirms merging a pull request, switching auto-merge on or off (container: acts through the model).
/// Nothing is sent to GitHub before the confirming click; a refusal is shown here.
struct MergeSheet: View {
    @Bindable var model: PullRequestScreenModel
    let detail: PullRequestDetail
    let action: MergeOptions.Action
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MergeSheetView(
            detail: detail, action: action, method: $model.mergeMethod, message: $model.mergeMessage,
            isWorking: model.isMerging,
            error: model.mergeError, confirm: { Task { await model.confirmMerge() } }, cancel: { dismiss() })
    }
}

/// The merge sheet's content (pure).
struct MergeSheetView: View {
    let detail: PullRequestDetail
    let action: MergeOptions.Action
    @Binding var method: MergeMethod
    @Binding var message: MergeCommitMessage
    var isWorking = false
    var error: String?
    let confirm: () -> Void
    let cancel: () -> Void
    /// Bypassing the rules is confirmed twice: by this checkbox and by the button.
    @State private var acknowledgesBypass = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(verbatim: "\(detail.summary.id.repository) #\(detail.summary.id.number) · \(detail.summary.title)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if action == .disableAutoMerge {
                Text("GitHub no longer merges this pull request on its own once reviews and checks are through.")
                    .fixedSize(horizontal: false, vertical: true)
            } else if action == .markReadyForReview {
                Text("The pull request leaves draft: GitHub asks the requested reviewers and code owners to review it.")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                methodPicker
                if method != .rebase { commitMessage }
                if action == .enableAutoMerge { waitingFor }
                if action == .bypassRules { bypassWarning }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(SylvraColor.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: confirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking || (action == .bypassRules && !acknowledgesBypass))
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var methods: [MergeMethod] { detail.mergeOptions?.methods ?? [] }

    @ViewBuilder private var methodPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            if methods.count > 1 {
                Picker("Method", selection: $method) {
                    ForEach(methods) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            } else {
                Text(method.title).font(.callout.weight(.medium))
            }
            Text(method.explanation(commits: detail.commits.count, base: detail.summary.baseRefName))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The commit's title and message, prefilled like on GitHub; what stays unchanged GitHub writes itself.
    private var commitMessage: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Commit message").font(.callout.weight(.medium))
            TextField("Title", text: $message.headline, prompt: Text("GitHub's default title"))
                .textFieldStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .userInputField()
            TextEditor(text: $message.body)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 140)
                .userInputField()
        }
    }

    /// What still blocks the merge; GitHub merges once it is through.
    private var waitingFor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GitHub merges on its own once this is through:").font(.callout)
            ForEach(detail.mergeStatus.reasons, id: \.self) { reason in
                Label(reason, systemImage: "hourglass").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// What is skipped, and the checkbox that owns up to it.
    private var bypassWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("The branch rules are not met:", systemImage: "exclamationmark.shield.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(SylvraColor.statusWarning)
            ForEach(detail.mergeStatus.reasons, id: \.self) { reason in
                Text("· \(reason)").font(.callout).foregroundStyle(.secondary)
            }
            Toggle("Merge without waiting for these requirements", isOn: $acknowledgesBypass)
                .toggleStyle(.checkbox)
        }
    }

    private var title: String {
        switch action {
        case .merge: String(localized: "Merge pull request?")
        case .enableAutoMerge: String(localized: "Enable auto-merge?")
        case .disableAutoMerge: String(localized: "Disable auto-merge?")
        case .markReadyForReview: String(localized: "Mark as ready for review?")
        case .bypassRules: String(localized: "Merge and bypass the branch rules?")
        }
    }

    private var confirmTitle: String {
        switch action {
        case .merge: String(localized: "Merge")
        case .enableAutoMerge: String(localized: "Enable Auto-Merge")
        case .disableAutoMerge: String(localized: "Disable Auto-Merge")
        case .markReadyForReview: String(localized: "Ready for Review")
        case .bypassRules: String(localized: "Bypass Rules and Merge")
        }
    }
}

#Preview {
    @Previewable @State var method = MergeMethod.squash
    @Previewable @State var message = MergeCommitMessage(
        headline: "Retry failed webhooks (#1234)", body: "* Add retry queue\n\n* Back off exponentially")
    var detail = DemoPullRequestDetailLoader.detail(for: .init(owner: "acme", repository: "billing", number: 1234))
    detail.mergeOptions = MergeOptions(
        pullRequestNodeID: "PR_1", methods: [.squash, .merge], viewerCanMerge: true, viewerCanEnableAutoMerge: true)
    return MergeSheetView(
        detail: detail, action: .enableAutoMerge, method: $method, message: $message,
        error: "Pull request is in clean status",
        confirm: {}, cancel: {})
}
