import AppKit
import DesignSystem
import SwiftUI
import SylvraCore

/// The PR column (container): loads details for the selected PR and handles copy / open actions.
/// Slots provided by the app (slices don't import each other): `summary` (pinned above the tabs, e.g. the AI
/// summary), `files` (file navigator) and `conversation` (the comments on the pull request itself, with
/// writing). Selecting a commit reviews it on its own (`selectCommit`, `nil` = all
/// changes). `openPullRequest` opens another layer of the pull request's stack (`nil` hides the stack bar).
/// `descriptionCheck` sits above the description in the overview (e.g. the AI review's check of it).
/// `shareSummary` gives one or two sentences about the pull request for *Copy Link with Description* (e.g. the
/// AI summary; `nil`: taken from its description).
/// The details reload every minute and with the header's refresh button; `refreshOthers` reloads what the app
/// shows next to them (comments, threads, new commits).
public struct PullRequestScreen<Files: View, Summary: View, Conversation: View>: View {
    @Bindable private var model: PullRequestScreenModel
    private let pullRequest: PullRequestSummary?
    private let files: Files
    private let summary: Summary
    private let conversation: Conversation
    private let selectedCommitSHA: String?
    private let selectCommit: ((Commit?) -> Void)?
    private let showInCode: ((String, Int?) -> Void)?
    private let openPullRequest: ((PullRequestSummary) -> Void)?
    private let refreshOthers: (() async -> Void)?
    private let shareSummary: (() -> String?)?
    private let descriptionCheck: AnyView?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The tab content is scrolled down: the header shows only a line (`HeaderCondensing`).
    @State private var isHeaderCondensed = false
    /// The header's height full and condensed (measured; condensed starts with an estimate).
    @State private var headerHeights = (full: CGFloat(0), condensed: CGFloat(90))

    public init(
        model: PullRequestScreenModel, pullRequest: PullRequestSummary?,
        selectedCommitSHA: String? = nil, selectCommit: ((Commit?) -> Void)? = nil,
        showInCode: ((String, Int?) -> Void)? = nil,
        openPullRequest: ((PullRequestSummary) -> Void)? = nil,
        refreshOthers: (() async -> Void)? = nil,
        shareSummary: (() -> String?)? = nil,
        descriptionCheck: AnyView? = nil,
        @ViewBuilder summary: () -> Summary,
        @ViewBuilder files: () -> Files,
        @ViewBuilder conversation: () -> Conversation
    ) {
        self.summary = summary()
        self.conversation = conversation()
        self.model = model
        self.pullRequest = pullRequest
        self.selectedCommitSHA = selectedCommitSHA
        self.selectCommit = selectCommit
        self.showInCode = showInCode
        self.openPullRequest = openPullRequest
        self.refreshOthers = refreshOthers
        self.shareSummary = shareSummary
        self.descriptionCheck = descriptionCheck
        self.files = files()
    }

    public var body: some View {
        Group {
            if let detail = model.detail {
                content(detail)
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SylvraColor.surfacePrimary)
        .task(id: pullRequest?.id) {
            await model.load(pullRequest?.id)
            await model.keepRefreshing()
        }
        .sheet(isPresented: $model.isMergeSheetPresented) {
            if let detail = model.detail, let action = model.pendingMergeAction {
                MergeSheet(model: model, detail: detail, action: action)
            }
        }
        .sheet(item: $model.openedCheck) { check in
            CheckReportSheet(
                check: check, load: { try await model.report(for: check) }, openOnGitHub: { open(check.url) })
        }
    }

    /// Header, summary and tabs stay at the top; only the tab content scrolls. While it is scrolled down, the
    /// header condenses to a line and the summary to its ratings (`HeaderCondensing`); at the top all is back.
    private func content(_ detail: PullRequestDetail) -> some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                header(detail) { withAnimation(motion) { proxy.scrollTo(Self.contentTop, anchor: .top) } }
                    .padding([.horizontal, .top], isHeaderCondensed ? 10 : 16)
                    .padding(.bottom, 10)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: { height in
                        if isHeaderCondensed { headerHeights.condensed = height } else { headerHeights.full = height }
                    }
                Divider().opacity(0.5)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        tabContent(detail)
                    }
                    .padding(16)
                    .animation(.snappy, value: model.tab)
                    .id(Self.contentTop)
                }
                .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                    [geometry.contentOffset.y, geometry.contentSize.height - geometry.containerSize.height]
                } action: { _, values in
                    let condensed = HeaderCondensing.isCondensed(
                        offset: values[0], scrollableDistance: values[1],
                        freedHeight: max(headerHeights.full - headerHeights.condensed, 0),
                        wasCondensed: isHeaderCondensed)
                    guard condensed != isHeaderCondensed else { return }
                    withAnimation(motion) { isHeaderCondensed = condensed }
                }
            }
        }
    }

    private static var contentTop: String { "pullRequestContentTop" }
    private var motion: Animation? { reduceMotion ? nil : .snappy }

    private func header(_ detail: PullRequestDetail, expand: @escaping @MainActor () -> Void) -> some View {
        VStack(alignment: .leading, spacing: isHeaderCondensed ? 8 : 12) {
            PullRequestHeaderView(
                detail: detail, isRefreshing: model.isRefreshing, lastUpdated: model.lastUpdated,
                refresh: { Task { await refresh() } }, mergeAction: model.mergeAction,
                merge: { model.startMerge() },
                bypassRules: model.canBypassRules ? { model.startMerge(bypassingRules: true) } : nil,
                copyLink: { copyLink(detail, withDescription: $0) },
                openOnGitHub: { open(detail.summary.url) },
                isCondensed: isHeaderCondensed,
                stackPosition: model.stack.map { String(localized: "Stack \($0.position)/\($0.size)") },
                expand: expand)
            if !isHeaderCondensed, let stack = model.stack, let openPullRequest {
                StackBarView(status: stack, open: openPullRequest)
            }
            summary
                .environment(\.isHeaderCondensed, isHeaderCondensed)
                .environment(\.expandHeader, ExpandHeaderAction(expand))
            // All tabs side by side; narrow columns get smaller text or symbols, never a menu.
            SectionTabBar(items: PullRequestTabItem.items(for: detail).map(\.barItem), selection: $model.tab)
        }
    }

    @ViewBuilder private func tabContent(_ detail: PullRequestDetail) -> some View {
        switch model.tab {
        case .overview:
            OverviewView(detail: detail, open: open, descriptionCheck: descriptionCheck)
        case .files:
            files
        case .commits:
            commitList(detail)
        case .comments:
            SectionTabBar(
                items: DiscussionFilter.allCases.map { filter in
                    SectionTabItem(
                        tab: filter, title: filter.title, symbol: filter.symbol,
                        count: filter.count(in: detail.discussion))
                },
                selection: $model.discussionFilter)
            if model.discussionFilter == .conversation, Conversation.self != EmptyView.self {
                conversation
            } else {
                DiscussionListView(
                    items: model.discussionFilter.apply(detail.discussion), showInCode: showInCode,
                    toggleResolved: model.resolveThread == nil
                        ? nil : { item in Task { await model.toggleResolved(item) } },
                    open: open)
            }
        case .checks:
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(detail.checks) { check in
                    CheckRowView(check: check, showReport: { model.openedCheck = check }, open: { open(check.url) })
                }
                if detail.checks.isEmpty { Text("No checks").foregroundStyle(.secondary) }
            }
        }
    }

    /// Commits oldest first; selecting one shows only its changes in the diff.
    private func commitList(_ detail: PullRequestDetail) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if let selectCommit {
                AllChangesRowView(isSelected: selectedCommitSHA == nil) { selectCommit(nil) }
                Text("Select a commit to review it on its own (⌥] / ⌥[ step through).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
            }
            ForEach(Array(detail.commits.enumerated()), id: \.element.id) { index, commit in
                CommitRowView(
                    commit: commit,
                    number: selectCommit == nil ? nil : index + 1,
                    isSelected: commit.sha == selectedCommitSHA,
                    select: selectCommit.map { select in { select(commit) } },
                    copySHA: { copy($0 ? commit.sha : commit.shortSHA) },
                    open: { open(commit.url ?? commitURL(detail, commit)) }
                )
                Divider()
            }
        }
    }

    @ViewBuilder private var placeholder: some View {
        switch model.loadState {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't load pull request", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { Task { await model.load(pullRequest?.id) } }
            }
        default:
            ContentUnavailableView(
                "No pull request selected", systemImage: "arrow.triangle.pull",
                description: Text("Pick one from the inbox."))
        }
    }

    // MARK: - Side effects

    private func refresh() async {
        await model.refresh()
        await refreshOthers?()
    }

    private func open(_ url: URL?) {
        if let url { openURL(url) }
    }

    private func copyLink(_ detail: PullRequestDetail, withDescription: Bool) {
        guard let url = detail.summary.url?.absoluteString else { return }
        guard withDescription else { return Clipboard.copy(url) }
        let summary = shareSummary?()
        Clipboard.copy(
            PullRequestShareText.text(for: detail, summary: summary),
            html: PullRequestShareText.html(for: detail, summary: summary))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func commitURL(_ detail: PullRequestDetail, _ commit: Commit) -> URL? {
        URL(
            string: "https://github.com/\(detail.summary.id.owner)/\(detail.summary.id.repository)/commit/\(commit.sha)"
        )
    }
}

extension PullRequestScreen
where Files == EmptyView, Summary == EmptyView, Conversation == EmptyView {
    public init(model: PullRequestScreenModel, pullRequest: PullRequestSummary?) {
        self.init(
            model: model, pullRequest: pullRequest, summary: { EmptyView() },
            files: { EmptyView() }, conversation: { EmptyView() })
    }
}

#Preview {
    PullRequestScreen(
        model: PullRequestScreenModel(loader: DemoPullRequestDetailLoader()),
        pullRequest: DemoPullRequestDetailLoader.detail(for: .init(owner: "acme", repository: "billing", number: 1234))
            .summary
    )
    .frame(width: 340, height: 800)
}
