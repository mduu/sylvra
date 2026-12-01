import AppKit
import DesignSystem
import FeatureAIReview
import FeatureActivity
import FeatureDiff
import FeatureFollowUps
import FeatureInbox
import FeatureOpenInIDE
import FeaturePullRequest
import FeatureReview
import FeatureUpdates
import SwiftUI
import SylvraCore

/// Main window layout: inbox · pull request · diff, with the AI inspector on the right.
/// Composes feature slices — slices themselves never import each other.
struct RootScreen: View {
    @Environment(\.openURL) var openURL
    let environment: AppEnvironment
    /// Which window this is: the main window, or the review window of the two-window layout.
    let role: WindowRole

    /// The selected PR's latest summary from the inbox.
    var selection: PullRequestSummary? { selectedID.flatMap(environment.inbox.summary(for:)) }
    @State var columnVisibility: NavigationSplitViewVisibility
    @State var overlay: Overlay?
    @State private var keyboard = KeyboardNavigator()
    /// Remembers columns, layout and window frames per screen combination.
    let displays = DisplaySetupMonitor.shared
    /// Column widths last used with these screens (see `ColumnLayout`).
    var inboxWidth: CGFloat { displays.width(.inbox) }
    var pullRequestWidth: CGFloat { displays.width(.pullRequest) }
    var inspectorWidth: CGFloat { displays.width(.inspector) }
    @AppStorage(WindowLayout.storageKey) var layoutMode = WindowLayout.automatic.rawValue
    /// Settings › AI › Follow-ups.
    @AppStorage(FollowUpPreferences.enabledKey) var followUpsEnabled = true
    /// The window is narrower than `WindowLayout.compactBelow` (only this changes the automatic layout).
    @State var isNarrowWindow: Bool
    /// Width of the pull request box in the toolbar, in steps by window width.
    @State var titleBoxWidth = PullRequestTitleView.narrowWidth
    /// Focus layout: the inbox floats over the diff while open.
    @State var isInboxFloating = false
    /// Compact layout: the pull request column lists the inbox instead of the pull request.
    @State var isInboxListed = false

    /// The layout in effect (automatic resolves by window width).
    var layout: WindowLayout {
        // The review window of the two-window layout is always a focused diff with the AI sidebar.
        if role == .review { return .focus }
        return (WindowLayout(rawValue: layoutMode) ?? .automatic).resolved(isNarrow: isNarrowWindow)
    }

    init(environment: AppEnvironment, role: WindowRole = .main) {
        self.environment = environment
        self.role = role
        _columnVisibility = State(initialValue: environment.startsFocused ? .doubleColumn : .all)
        // Measured once the window is on screen; until then the expected width avoids starting wide and
        // switching to compact right away.
        let width = DisplaySetupMonitor.shared.expectedMainWindowWidth() ?? WindowLayout.compactBelow
        _isNarrowWindow = State(initialValue: width < WindowLayout.compactBelow)
    }

    var body: some View {
        columns
            .containerBackground(SylvraColor.surfacePrimary, for: .window)
            .toolbarBackground(SylvraColor.surfacePrimary, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .navigationTitle(Text(verbatim: selection.map { "\($0.id.repository) #\($0.id.number)" } ?? "Sylvra"))
            .navigationSubtitle(Text(verbatim: selection?.title ?? ""))
            // The title stays set for the Window menu; the toolbar shows clickable chips instead.
            .toolbar(removing: .title)
            .inspector(isPresented: dockedInspector) {
                inspectorContent
                    .panelHandle(.leading, isVisible: true) { aiHandle }
                    .rememberedColumn(.inspector, ideal: inspectorWidth)
                    .inspectorColumnWidth(
                        min: ColumnLayout.Column.inspector.range.lowerBound, ideal: inspectorWidth,
                        max: ColumnLayout.Column.inspector.range.upperBound)
            }
            // Other screens: rebuild the columns with the widths remembered for them.
            .id(displays.setup)
            .onChange(of: layoutMode) { _, mode in
                if role == .main { displays.saveLayoutMode(mode) }
            }
            .windowLayout(self)
            .task(id: selection?.id) {
                guard role == .main, environment.autoRunsAIReview, let selection else { return }
                await environment.aiReview.run(selection.id, title: selection.title, body: "")
                // Screenshots / demos: show the top finding in the diff right away.
                if let first = environment.aiReview.findings(for: selection.id).first {
                    environment.aiReview.selectedFindingID = first.id
                    if environment.autoTurnsIntoComment { startComment(from: first) }
                }
            }
            .task(id: selection?.id) {
                // Screenshots: a stored finding in the diff, once the diff has loaded.
                guard role == .main, let number = environment.initialFinding, let id = selection?.id else { return }
                for _ in 0..<100 where environment.diff.diff == nil {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                let findings = environment.aiReview.findings(for: id)
                guard findings.indices.contains(number - 1) else { return }
                environment.aiReview.selectedFindingID = findings[number - 1].id
                jump(to: findings[number - 1])
            }
            .task(id: selection?.id) {
                guard role == .main, let question = environment.initialQuestion, let id = selection?.id else { return }
                environment.aiReview.tab = .chat
                await environment.chat.send(question, for: id)
            }
            .task {
                // One follower for the app: the review window shows the same deliveries.
                if role == .main { await environment.delivery.keepFollowing() }
            }
            .focusedSceneValue(\.reviewActions, reviewActions)
            // Model-to-model wiring observes on its own: read here, every change re-evaluated the whole window.
            .background { RootModelBridges(root: self) }
            .onAppear(perform: connectModels)
            .onDisappear { keyboard.stop() }
            .sheet(item: $overlay) { overlay in
                switch overlay {
                case .palette: CommandPaletteSheet(items: paletteItems)
                case .shortcuts: KeyboardShortcutsSheet()
                }
            }
            .overlay(alignment: .bottom) {
                RootOpenInIDEToast(model: environment.openInIDE)
            }
            .overlay(alignment: .topTrailing) {
                if role == .main { UpdatePanel(model: environment.updates) }
            }
            .toolbar { mainToolbar }
    }

    /// Prefills the review composer with an AI finding; the reviewer edits and owns the comment.
    /// - Parameter reveal: scrolls the diff to the finding; not needed from the inline card (already in view).
    func startComment(from finding: ReviewFinding, reveal: Bool = true) {
        let location = CodeLocation(
            path: finding.path, line: finding.endLine, side: .right, startLine: finding.startLine)
        let lineText = environment.diff.text(at: location)
        let body = SuggestionBlock.commentBody(
            rationale: finding.rationale, code: finding.suggestion, replacing: lineText)
        environment.review.draft = CommentDraft(location: location, lineText: lineText, body: body)
        if reveal { environment.diff.focus(path: finding.path, line: finding.endLine) }
        // Start from a personal draft in the language last used for this repository; the reviewer edits it.
        Task { await environment.review.rewriteDraft() }
    }

    /// Menu bar / keyboard actions for this window.

    func jump(to finding: ReviewFinding?) {
        guard let finding else { return }
        // A floating AI panel (compact) would cover the finding's card in the diff: it closes instead.
        withAnimation(.snappy) { isInspectorPresented = layout.docksInspector }
        Task { await environment.diff.revealFinding(path: finding.path, line: finding.startLine) }
    }

    /// Below a diff line (its own view: what it reads only invalidates this line, not the whole diff).
    func lineAccessory(at location: CodeLocation) -> some View {
        LineAccessoryView(root: self, location: location)
    }

    /// Review threads, and the selected AI finding as an inline card at its last line.
    @ViewBuilder
    func lineAccessoryContent(at location: CodeLocation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ReviewThreadsPanel(model: environment.review, location: location)
            if environment.chat.isDiscussed(location, in: selectedID) {
                DiscussionMarkerView(open: openChat)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            if location.side == .right, let finding = selectedFinding, location.path == finding.path,
                location.line == finding.endLine
            {
                InlineFindingCard(
                    finding: finding,
                    originalLines: environment.diff.text(
                        at: CodeLocation(
                            path: finding.path, line: finding.endLine, side: .right, startLine: finding.startLine)),
                    ideName: selection.map { environment.openInIDE.preferredIDE(for: $0.id).name },
                    actions: FindingActions(
                        turnIntoComment: { startComment(from: finding, reveal: false) },
                        askInChat: {
                            if let id = selection?.id { environment.chat.ask(aboutFinding: finding.title, for: id) }
                            environment.aiReview.tab = .chat
                            isInspectorPresented = true
                        },
                        openInIDE: {
                            guard let id = selection?.id else { return }
                            Task { await environment.openInIDE.open(id, file: finding.path, line: finding.startLine) }
                        },
                        dismiss: { withAnimation(.snappy) { environment.aiReview.dismiss(finding) } }
                    )
                )
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .animation(.snappy, value: environment.aiReview.selectedFindingID)
    }

    var aiReadingOrder: [ReadingStep] {
        selection.flatMap { environment.aiReview.results[$0.id]?.readingOrder } ?? []
    }

    private var selectedFinding: ReviewFinding? {
        guard let id = environment.aiReview.selectedFindingID else { return nil }
        return environment.aiReview.findings(for: selectedID).first { $0.id == id }
    }
}

// MARK: - AI discussion

extension RootScreen {
    /// Hands the PR's commits to the diff (commit-by-commit review); demo launches open a commit or a check.
    func applyCommits(_ commits: [Commit]?) {
        environment.diff.commits = commits ?? []
        if let number = environment.initialCommit, let commits, commits.indices.contains(number - 1) {
            environment.pullRequest.tab = .commits
            Task {
                // The diff of the PR loads in parallel; the commit needs it first.
                for _ in 0..<30 where environment.diff.loadState != .loaded {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                await environment.diff.showCommit(commits[number - 1])
            }
        }
        if environment.opensFailingCheck,
            let failing = environment.pullRequest.detail?.checks.first(where: { $0.state == .failure })
        {
            environment.pullRequest.tab = .checks
            environment.pullRequest.openedCheck = failing
        }
    }

    /// *Ask AI* on code selected in the diff: a chat with the file and the code as context; the reviewer asks.
    func askAI(about location: CodeLocation, code: String) {
        guard let id = selection?.id else { return }
        environment.chat.prepareDiscussion(AIChatModel.CodeSnippet(location: location, text: code), for: id)
        openChat()
    }

    /// Sends a question about the pull request to the chat (e.g. about a delivery stage).
    func askAI(_ question: String) {
        guard let id = selection?.id else { return }
        openChat()
        Task { await environment.chat.send(question, for: id) }
    }

    /// Shows the chat with the cursor in its input, ready for the reviewer's (next) question.
    private func openChat() {
        environment.aiReview.tab = .chat
        isInspectorPresented = true
        environment.chat.requestInputFocus()
    }

    /// Composer → private AI discussion about the selected lines.
    private func discuss(_ location: CodeLocation, code: String, question: String) {
        guard let id = selection?.id else { return }
        openChat()
        Task {
            await environment.chat.discuss(
                AIChatModel.CodeSnippet(location: location, text: code), question: question, for: id)
        }
    }

    /// Chat answer → short, factual draft comment on the discussed code (edited before posting).
    func useAsComment(_ answer: String, at location: CodeLocation) {
        // About an existing discussion ("Ask AI" on a thread): the suggestion goes into its reply field.
        if let thread = environment.review.threads(at: location).first(where: \.viewerCanReply) {
            environment.review.setReplyDraft(ReviewScreenModel.suggestedReply(in: answer), for: thread.id)
            if location.side == .right { environment.diff.focus(path: location.path, line: location.line) }
            return
        }
        environment.review.draft = CommentDraft(
            location: location, lineText: environment.diff.text(at: location), body: answer)
        if location.side == .right { environment.diff.focus(path: location.path, line: location.line) }
        Task { await environment.review.rewriteDraft(.shorten) }
    }
}

extension RootScreen {
    /// AI findings of the selected PR as diff highlights (bridges FeatureAIReview → FeatureDiff).
    var aiHighlights: [LineHighlight] {
        findingHighlights + patternHighlights
    }

    /// Violated patterns are always marked (lightly); the selected pattern as well, whatever its verdict.
    private var patternHighlights: [LineHighlight] {
        let review = environment.aiReview
        let patterns = selection.flatMap { review.results[$0.id] }?.patterns ?? []
        return patterns.flatMap { pattern -> [LineHighlight] in
            let isSelected = pattern.id == review.selectedPatternID
            guard isSelected || pattern.verdict == .violated else { return [] }
            return pattern.evidence.map { evidence in
                LineHighlight(
                    path: evidence.path, lines: evidence.startLine...max(evidence.startLine, evidence.endLine),
                    intensity: 0.3, isSelected: isSelected, findingID: Self.patternPrefix + pattern.id)
            }
        }
    }

    /// Highlight IDs of patterns (findings use their UUID).
    static let patternPrefix = "pattern:"

    private var findingHighlights: [LineHighlight] {
        environment.aiReview.findings(for: selection?.id).map { finding in
            let intensity: Double =
                switch finding.severity {
                case .critical: 1
                case .major: 0.8
                case .minor: 0.5
                case .nit: 0.25
                }
            return LineHighlight(
                path: finding.path, lines: finding.startLine...finding.endLine, intensity: intensity,
                isSelected: finding.id == environment.aiReview.selectedFindingID, findingID: finding.id.uuidString)
        }
    }
}

#Preview {
    RootScreen(environment: AppEnvironment(arguments: ["--demo"]))
}

extension RootScreen {
    /// Wires the slices' callbacks to each other (they never import each other).
    fileprivate func connectModels() {
        TitlebarDoubleClick.shared.start()
        // A click on an AI highlight in the diff opens that finding (card in the diff, row in the inspector).
        environment.diff.selectFinding = { id in
            if id.hasPrefix(Self.patternPrefix) {
                isInspectorPresented = true
                withAnimation(.snappy) {
                    environment.aiReview.showPattern(String(id.dropFirst(Self.patternPrefix.count)))
                }
                return
            }
            guard let id = UUID(uuidString: id) else { return }
            // The finding's card shows in the diff; a floating panel (compact) would only cover it.
            if layout.docksInspector { isInspectorPresented = true }
            withAnimation(.snappy) { environment.aiReview.showFinding(id) }
        }
        environment.openInIDE.headBranch = { environment.inbox.summary(for: $0)?.headRefName }
        // Replies after the reviewer's comments: notify; a click on the notification opens the PR.
        environment.inbox.onNewActivity = { environment.activity.notifyNewActivity(on: $0) }
        // My own pull requests: reviews, comments and finished checks.
        environment.inbox.onOwnPullRequestEvents = { events in
            for event in events.prefix(5) {
                let isChecks = event.kind == .checksPassed || event.kind == .checksFailed
                environment.activity.notify(
                    isChecks ? .ownChecks : .ownFeedback, about: event.pullRequest, message: event.message)
            }
        }
        // Delivery: a merge through Sylvra is followed to production; each stage raises a notification.
        environment.chat.continueInSession = { prompt, external in openClaudeSession(prompt, external: external) }
        environment.pullRequest.onMerged = { id in
            environment.delivery.follow(id)
            environment.delivery.setShowsDelivery(true, for: id)
        }
        environment.inbox.deliveryBadge = { id in environment.delivery.badge(for: id) }
        environment.delivery.onEvent = { event in
            environment.activity.notify(
                .delivery, about: event.pullRequest, title: event.title, message: event.message)
        }
        environment.notifications.open = { id in
            NSApplication.shared.activate()
            selectedID = id
        }
        environment.notifications.install()
        environment.review.threadDiscussionHandler = { thread in
            discuss(
                thread.location, code: environment.diff.text(at: thread.location),
                question: environment.review.aiQuestion(about: thread))
        }
        environment.review.discussHandler = { location, code, question in
            discuss(location, code: code, question: question)
        }
        // Both windows install handlers; with two windows only the review window's reacts (no double moves).
        keyboard.handler = { key in
            guard role == .review || layout != .twoWindows else { return false }
            return handleKey(key)
        }
        keyboard.start()
    }
}

/// One diff line's accessory; observes threads, chat and the selected finding for itself.
private struct LineAccessoryView: View {
    let root: RootScreen
    let location: CodeLocation

    var body: some View { root.lineAccessoryContent(at: location) }
}
