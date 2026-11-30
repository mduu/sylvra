import DesignSystem
import SwiftUI
import SylvraCore

/// The Follow-ups tab of the AI inspector: what to improve in the repository so future pull requests don't show
/// the same weaknesses, with the actions to get there (container; see specs/followups.md §4). Placed by the app
/// inside the inspector's scroll view.
public struct FollowUpsPanel: View {
    @Bindable private var model: FollowUpsModel
    private let pullRequestID: PullRequestID
    private let hasReview: Bool
    private let externalTerminal: String
    private let openLocation: (String, Int) -> Void
    private let chat: (String) -> Void
    private let showPullRequest: (PullRequestID) -> Void
    private let showTerminal: (URL) -> Bool
    @State private var showsDismissed = false

    /// - Parameters:
    ///   - hasReview: an AI review of the pull request exists (follow-ups are derived from it).
    ///   - externalTerminal: the name of the user's terminal app.
    ///   - openLocation: shows a path and line in the diff.
    ///   - chat: sends a question to the review chat.
    ///   - showPullRequest: opens another pull request in Sylvra (the one a build opened).
    ///   - showTerminal: brings the terminal tab of the agent session in a folder forward; `false` when there is
    ///     none (the session ran in the external terminal, or its tab was closed).
    public init(
        model: FollowUpsModel, pullRequestID: PullRequestID, hasReview: Bool, externalTerminal: String,
        openLocation: @escaping (String, Int) -> Void, chat: @escaping (String) -> Void,
        showPullRequest: @escaping (PullRequestID) -> Void, showTerminal: @escaping (URL) -> Bool
    ) {
        self.model = model
        self.pullRequestID = pullRequestID
        self.hasReview = hasReview
        self.externalTerminal = externalTerminal
        self.openLocation = openLocation
        self.chat = chat
        self.showPullRequest = showPullRequest
        self.showTerminal = showTerminal
    }

    public var body: some View {
        let id = pullRequestID
        VStack(alignment: .leading, spacing: 8) {
            if model.results[id] != nil { header }
            switch model.deriveState(for: id) {
            case .deriving: derivingRow
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .aiFont(.caption)
                    .foregroundStyle(SylvraColor.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
            case .idle: EmptyView()
            }
            if model.results[id] == nil {
                if model.deriveState(for: id) != .deriving { emptyState }
            } else {
                cards
            }
            dismissedSection
        }
        .task(id: id) { await model.loadRepository(of: id) }
        // One sheet whose content changes between the review and the confirmation: two sheets swapped in the
        // same moment, SwiftUI may leave the second one out.
        .sheet(item: sheet) { sheet in
            switch sheet {
            case .changes(let changes):
                FollowUpChangesView(
                    changes: changes, canOpenPullRequest: model.canPush(to: changes.pullRequest) != false,
                    openPullRequest: {
                        Task { await model.proposePullRequest(for: changes.followUp, in: changes.pullRequest) }
                    },
                    close: { model.reviewedChanges = nil })
            case .publication(let publication):
                FollowUpPublicationSheet(
                    publication: publication,
                    baseBranch: model.build(of: publication.followUp, in: publication.pullRequest)?.baseBranch,
                    publish: { await model.publish($0) }, cancel: { model.publication = nil })
            }
        }
    }

    private enum Sheet: Identifiable {
        case changes(FollowUpChanges)
        case publication(FollowUpPublication)

        /// The same for both steps of one follow-up, so the sheet stays open while its content changes.
        var id: String {
            switch self {
            case .changes(let changes): "\(changes.pullRequest)|\(changes.followUp.id)"
            case .publication(let publication): "\(publication.pullRequest)|\(publication.followUp.id)"
            }
        }
    }

    private var sheet: Binding<Sheet?> {
        Binding(
            get: {
                if let publication = model.publication { return .publication(publication) }
                return model.reviewedChanges.map(Sheet.changes)
            },
            set: { value in
                guard value == nil else { return }
                model.publication = nil
                model.reviewedChanges = nil
            })
    }

    private var repository: String { pullRequestID.repositoryName }

    private var settings: Binding<FollowUpSettings> {
        Binding(get: { model.settings(for: repository) }, set: { model.setSettings($0, for: repository) })
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("For the repository \(repository), not for this pull request.")
                .aiFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Menu {
                Button("Derive Again") { model.derive(pullRequestID) }
                    .disabled(!hasReview || model.deriveState(for: pullRequestID) == .deriving)
                Divider()
                FollowUpSettingsMenuItems(settings: settings)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Follow-up settings for this repository")
            .accessibilityLabel("Follow-up settings")
        }
    }

    private var derivingRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Deriving follow-ups… The agent only reads the repository.")
                .aiFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Cancel", role: .cancel) { model.cancelDeriving(pullRequestID) }.controlSize(.small)
        }
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.triangle.branch").aiFont(.title2).foregroundStyle(AIAccent.border)
                .accessibilityHidden(true)
            Text("No follow-ups yet").aiFont(.headline)
            Text(
                hasReview
                    ? "What should change in the repository so the next pull request doesn't show the same "
                        + "weaknesses: a lint rule, a CI check, a line in AGENTS.md."
                    : "Follow-ups for the repository are derived from an AI review."
            )
            .aiFont(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            if hasReview {
                HStack(spacing: 6) {
                    Button {
                        model.derive(pullRequestID)
                    } label: {
                        Label("Derive Follow-ups", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SylvraColor.brandPrimary)
                    Menu {
                        FollowUpSettingsMenuItems(settings: settings)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Follow-up settings")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    @ViewBuilder private var cards: some View {
        let followUps = model.followUps(for: pullRequestID)
        let memory = model.memory(for: pullRequestID)
        if followUps.isEmpty, model.deriveState(for: pullRequestID) == .idle {
            Text("Nothing to improve in the repository was found for this review.")
                .aiFont(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
        }
        ForEach(followUps) { followUp in
            if model.selectedID == followUp.id {
                detail(followUp, record: memory[followUp.id])
            } else {
                FollowUpRowView(followUp: followUp, record: memory[followUp.id])
                    .onTapGesture { withAnimation(.snappy) { model.selectedID = followUp.id } }
            }
        }
    }

    private func detail(_ followUp: FollowUp, record: FollowUpRecord?) -> some View {
        let id = pullRequestID
        let canPush = model.canPush(to: id)
        let build = model.build(of: followUp, in: id)
        let isOpen = record?.state == .pullRequest
        return FollowUpDetailView(
            followUp: followUp, record: record, repository: repository,
            reviewedChange: model.results[id]?.change, externalTerminal: externalTerminal,
            buildHint: canPush == false
                ? String(localized: "You can't push to \(repository): create an issue or copy the prompt instead.")
                : nil,
            actions: FollowUpActions(
                build: canPush == true && build == nil && !isOpen
                    ? { model.startSession(for: followUp, in: id, mode: .build) } : nil,
                openSession: { model.startSession(for: followUp, in: id, mode: .explore, external: $0) },
                chat: { chat(FollowUpText.chatQuestion(for: followUp)) },
                createIssue: { model.proposeIssue(for: followUp, in: id) },
                dismiss: { withAnimation(.snappy) { model.dismiss(followUp, in: id) } },
                openLocation: { location in
                    let parts = location.split(separator: ":")
                    openLocation(String(parts.first ?? ""), parts.dropFirst().first.flatMap { Int($0) } ?? 1)
                })
        ) {
            if let build {
                FollowUpBuildStatusView(
                    build: build,
                    actions: FollowUpBuildActions(
                        showSession: {
                            guard let directory = build.workspace?.directory, showTerminal(directory) else {
                                return model.startAgain(followUp, in: id)
                            }
                        },
                        reviewChanges: { Task { await model.reviewChanges(of: followUp, in: id) } },
                        discard: { Task { await model.discardBuild(of: followUp, in: id) } },
                        tryAgain: { model.startAgain(followUp, in: id) },
                        showInSylvra: { reference in
                            showPullRequest(
                                PullRequestID(owner: id.owner, repository: id.repository, number: reference.number))
                        }))
            }
        }
    }

    @ViewBuilder private var dismissedSection: some View {
        let dismissed = model.dismissed(for: pullRequestID)
        if !dismissed.isEmpty {
            DisclosureGroup(isExpanded: $showsDismissed) {
                ForEach(dismissed, id: \.id) { item in
                    HStack {
                        Text(verbatim: item.title).aiFont(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore") { model.restore(item.id, in: pullRequestID) }
                            .buttonStyle(.link)
                            .aiFont(.caption)
                    }
                }
            } label: {
                Text("Dismissed (\(dismissed.count))").aiFont(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)
    let model = FollowUpsModel(
        deriver: FollowUpDeriver(agent: DemoFollowUpAgent(delay: .zero), unscanned: DemoFollowUps.inventory),
        publisher: DemoFollowUpServices(),
        workspaces: DemoFollowUpServices(), git: DemoFollowUpServices())
    model.evidence = { _ in DemoFollowUps.evidence }
    return ScrollView {
        FollowUpsPanel(
            model: model, pullRequestID: id, hasReview: true, externalTerminal: "Ghostty", openLocation: { _, _ in },
            chat: { _ in }, showPullRequest: { _ in }, showTerminal: { _ in true }
        )
        .padding()
    }
    .frame(width: 400, height: 640)
    .task { model.derive(id) }
}
