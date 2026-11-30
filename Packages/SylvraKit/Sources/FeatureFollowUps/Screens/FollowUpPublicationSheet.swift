import DesignSystem
import SwiftUI

/// Confirms a write to GitHub: the draft pull request of a built follow-up, or an issue describing one. Title
/// and text are the AI's draft and can be edited; nothing is sent before the button is clicked (container).
struct FollowUpPublicationSheet: View {
    @State private var publication: FollowUpPublication
    /// Sends it; returns what went wrong, or `nil`.
    private let publish: (FollowUpPublication) async -> String?
    private let cancel: () -> Void
    /// The branch the pull request goes into.
    private let baseBranch: String?
    @State private var isSending = false
    @State private var error: String?

    init(
        publication: FollowUpPublication, baseBranch: String? = nil,
        publish: @escaping (FollowUpPublication) async -> String?, cancel: @escaping () -> Void
    ) {
        _publication = State(initialValue: publication)
        self.baseBranch = baseBranch
        self.publish = publish
        self.cancel = cancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).font(.headline)
            Text(explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Label("Drafted by AI — edit before sending", systemImage: "sparkles")
                .aiFont(.caption, weight: .semibold)
                .foregroundStyle(AIAccent.border)
            TextField("Title", text: $publication.draft.title)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Title")
            TextEditor(text: $publication.draft.body)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 220)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(AIAccent.border.opacity(0.45)) }
                .accessibilityLabel("Description")
            if publication.kind == .pullRequest { fileList }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(SylvraColor.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            HStack {
                if isSending { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button(confirmTitle) {
                    isSending = true
                    error = nil
                    Task {
                        error = await publish(publication)
                        isSending = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(SylvraColor.brandPrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(isSending || publication.draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 560)
    }

    /// Pull request: the files that will be committed and pushed.
    private var files: [String] { publication.files }

    /// Everything that will be committed: a session may leave files behind the user never looked at.
    private var fileList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Files to commit (\(files.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(files, id: \.self) { file in
                        Text(verbatim: file)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 96)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private var repository: String { publication.pullRequest.repositoryName }

    private var heading: LocalizedStringKey {
        switch publication.kind {
        case .pullRequest: "Open a Draft Pull Request"
        case .issue: "Create an Issue"
        }
    }

    private var confirmTitle: LocalizedStringKey {
        switch publication.kind {
        case .pullRequest: "Open Draft Pull Request"
        case .issue: "Create Issue"
        }
    }

    private var explanation: String {
        switch publication.kind {
        case .pullRequest:
            String(
                localized: """
                    Sylvra commits the session's changes to a new branch, pushes it to \(repository) and opens a \
                    draft pull request into \(baseBranch ?? "the default branch") with your GitHub account.
                    """)
        case .issue:
            String(localized: "Creates an issue in \(repository) with your GitHub account.")
        }
    }
}

#Preview {
    FollowUpPublicationSheet(
        publication: FollowUpPublication(
            kind: .pullRequest, followUp: DemoFollowUps.followUps[0],
            pullRequest: .init(owner: "acme", repository: "billing", number: 1234),
            draft: FollowUpText.pullRequest(
                for: DemoFollowUps.followUps[0], reviewedChange: DemoFollowUps.evidence.change),
            snapshot: FollowUpSnapshot(tree: "demo", files: [".github/workflows/pr.yml", "scripts/test.sh"])),
        baseBranch: "main", publish: { _ in nil }, cancel: {})
}
