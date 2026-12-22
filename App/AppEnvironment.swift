import FeatureAIReview
import FeatureActivity
import FeatureCustomTools
import FeatureDelivery
import FeatureDiff
import FeatureFeedback
import FeatureFollowUps
import FeatureInbox
import FeatureOpenInIDE
import FeaturePullRequest
import FeatureReview
import FeatureTerminal
import FeatureUpdates
import Foundation
import LocalReview
import Platform
import SylvraCore

/// Composition root: creates the services and feature models of the app.
///
/// Launch arguments (used for demos and screenshots):
/// - `--demo`: fixture data instead of GitHub
/// - `--select=owner/repo#number`: select that PR once the inbox is loaded
/// - `--tab=overview|commits|checks`: initial tab of the PR column; `--ai-tab=findings|patterns|chat` of the AI
///   inspector
/// - `--layout=inline`: inline instead of side-by-side diff
/// - `--scope=fullFile`: start the diff with full files
/// - `--focus`: hide the inbox sidebar; `--no-inspector`: hide the AI inspector
/// - `--new-commits` (demo): simulate a push a few seconds after start
/// - `--run-ai-review`: start an AI review as soon as a PR is selected; with `--turn-into-comment` the top
///   finding becomes a comment draft
/// - `--submit-review`: open the submit review sheet; `--compose=path:line`: open the comment composer
///   (`--draft=text` prefills it)
/// - `--terminal`: show the terminal panel with one tab; `--commands`: show the Commands list
/// - `--ask=question`: ask the AI chat this question once a PR is selected (screenshots)
/// - `--hint=text`: a hint for the reviewers of the first selected PR; `--edit-hints`: open the hints sheet;
///   `--open-visuals[=n|moves|contracts]`: open the change visuals large once the review drew them (on diagram
///   n, or that tab) (only
///   with `--demo`, for screenshots)
/// - `--derive-follow-ups`: derive the follow-ups for the repository once a review is there (with
///   `--ai-tab=followUps` for screenshots)
/// - `--window-layout=wide|compact|focus|…`: window layout for this launch (see `WindowLayout`)
/// - `--expand-reading-order`: the AI summary's reading order starts expanded
/// - `--select-finding=n`: show finding n (1-based) of the stored AI review in the diff
/// - `--update=available|downloading|…` (demo): show that step of the update card (see `DemoUpdates`)
/// - `--check-delivery` (demo): check the selected merged PR's dev stage with AI and show the result
/// - `--hide-pr=owner/repo#number` (demo): hide that PR in the inbox; `--reveal-hidden`: list the hidden ones
@MainActor
final class AppEnvironment {
    let isDemo: Bool
    let initialSelection: String?
    let startsFocused: Bool
    let showsInspector: Bool
    let autoRunsAIReview: Bool
    let autoTurnsIntoComment: Bool
    /// Screenshots: a question for the AI chat once a PR is selected (`--ask=…`).
    let initialQuestion: String?
    /// Screenshots: a hint for the reviewers of the selected PR (`--hint=…`), and the hints sheet (`--edit-hints`).
    let initialHint: String?
    let editsHints: Bool
    /// Screenshots: the change visuals open large (`--open-visuals`).
    let opensVisuals: String?
    /// Screenshots: review this commit (1-based) on its own (`--commit=2`).
    let initialCommit: Int?
    /// Screenshots: open the report of the first failing check (`--open-check`).
    let opensFailingCheck: Bool
    /// Screenshots: show this finding (1-based) of the stored AI review in the diff (`--select-finding=2`).
    let initialFinding: Int?
    let gitHub: GitHubClient
    let inbox: InboxScreenModel
    /// Creating a repository's team settings (`.github/sylvra.yml`) as a pull request, from the settings.
    let teamSettings: TeamSettingsCreation
    let pullRequest: PullRequestScreenModel
    let diff: DiffScreenModel
    let openInIDE: OpenInIDEModel
    /// Sylvra's worktrees: listed in the settings, cleaned up in the background.
    let worktrees: WorktreesModel
    let aiReview: AIReviewModel
    let chat: AIChatModel
    /// What is left of the Claude subscription's limits.
    let claudeUsage: ClaudeUsageModel
    let activity = ActivityCenter()
    let notifications = NotificationRouter()
    let review: ReviewScreenModel
    let conversation: ConversationModel
    /// Feedback to the Sylvra project (Help → Send Feedback).
    let feedback: FeedbackModel
    /// Merged pull requests on their way to production.
    let delivery: DeliveryModel
    /// Improvements to the repository itself that reviews lead to.
    let followUps: FollowUpsModel
    let terminal = TerminalModel()
    let bottomPanel = BottomPanelState()
    /// Selection and inspector state shared by the main and the review window.
    let window: WindowState
    let customTools = CustomToolStore()
    /// New releases on GitHub: checked at launch and every few hours, installed on request.
    let updates: UpdateModel

    // `startsBackgroundWork`: false in a copy that hands over to the running Sylvra (`SingleInstanceDelegate`),
    // so it neither cleans worktrees the running one uses nor checks for updates.
    // swiftlint:disable:next function_body_length
    init(arguments: [String] = CommandLine.arguments, startsBackgroundWork: Bool = true) {
        isDemo = arguments.contains("--demo")
        initialSelection = Self.value(of: "--select", in: arguments)
        startsFocused = arguments.contains("--focus")
        showsInspector = !arguments.contains("--no-inspector")
        window = WindowState(isInspectorPresented: !arguments.contains("--no-inspector"))
        autoRunsAIReview = arguments.contains("--run-ai-review")
        autoTurnsIntoComment = arguments.contains("--turn-into-comment")
        initialQuestion = Self.value(of: "--ask", in: arguments)
        initialHint = Self.value(of: "--hint", in: arguments)
        editsHints = arguments.contains("--edit-hints")
        opensVisuals =
            Self.value(of: "--open-visuals", in: arguments) ?? (arguments.contains("--open-visuals") ? "" : nil)
        initialCommit = Self.value(of: "--commit", in: arguments).flatMap(Int.init)
        opensFailingCheck = arguments.contains("--open-check")
        initialFinding = Self.value(of: "--select-finding", in: arguments).flatMap(Int.init)
        gitHub = GitHubClient(tokenProvider: GitHubCLITokenProvider())
        let inboxLoader: any InboxLoading = isDemo ? DemoInboxLoader() : GitHubInboxLoader(client: gitHub)
        let inbox = Self.makeInbox(loader: inboxLoader, gitHub: gitHub, isDemo: isDemo, arguments: arguments)
        self.inbox = inbox
        teamSettings = TeamSettingsCreation(
            publisher: isDemo ? DemoTeamSettingsPublisher() : GitHubTeamSettingsPublisher(client: gitHub)
        ) { inbox.scope.repositories.map { "\($0.owner)/\($0.name)" } }
        let detailLoader: any PullRequestDetailLoading =
            isDemo ? DemoPullRequestDetailLoader() : GitHubPullRequestDetailLoader(client: gitHub)
        pullRequest = PullRequestScreenModel(
            loader: detailLoader, merger: detailLoader as? any PullRequestMerging, defaults: isDemo ? nil : .standard)
        openInIDE =
            isDemo
            ? OpenInIDEModel(checkout: DemoCheckout(), opener: DemoIDEOpener())
            : OpenInIDEModel(checkout: CheckoutService(), opener: IDELauncher())
        let diffLoader: any DiffLoading =
            isDemo
            ? DemoDiffLoader(simulatesPush: arguments.contains("--new-commits")) : GitHubDiffLoader(client: gitHub)
        diff = DiffScreenModel(
            loader: diffLoader, pollInterval: isDemo ? .seconds(2) : .seconds(60), defaults: isDemo ? nil : .standard)
        // AI agents read a per-PR worktree (never the shared IDE worktree, which may switch PRs meanwhile).
        let checkout: CheckoutService? = isDemo ? nil : CheckoutService()
        diff.symbolSearcher = Self.symbolSearch(diffLoader: diffLoader, checkout: checkout)
        // The subscription's limits come with every Claude Code call (toolbar rings).
        let usage = ClaudeUsageModel(usage: isDemo ? .demo : nil)
        claudeUsage = usage
        let claude = ClaudeCodeProvider(onUsage: { reported in Task { @MainActor in usage.update(reported) } })
        if !isDemo { usage.probe = { try await claude.probeUsage() } }
        let agent: any AgentProvider = isDemo ? DemoAgentProvider() : claude
        aiReview = AIReviewModel(
            engine: ReviewEngine(provider: agent),
            files: { id in ReviewableFiles.make(from: try await diffLoader.loadDiff(for: id).files) },
            workspace: { id in try await checkout?.prepareWorktree(for: id, purpose: .agent) },
            changes: isDemo ? nil : Self.reviewChanges(diffLoader),
            cache: isDemo ? nil : JSONCache()
        )
        let reviews = aiReview
        let details = pullRequest
        aiReview.currentHeadSHA = { id in details.detail.flatMap { $0.summary.id == id ? $0.headSHA : nil } }
        chat = AIChatModel(
            provider: agent,
            settings: { id in reviews.settings(for: id) },
            prContext: { id in ChatContext.describe(id, detail: details.detail, review: reviews.results[id]) },
            workspace: { id in try await checkout?.prepareWorktree(for: id, purpose: .agent) }
        )
        Self.setUpAttachments(of: chat, checkout: checkout)
        review = ReviewScreenModel(service: isDemo ? DemoReviewService() : GitHubReviewService(client: gitHub))
        let verifier: any DeliveryVerifying =
            isDemo
            ? DemoDeliveryVerifier()
            : AgentDeliveryVerifier(
                provider: agent, settings: { reviews.defaultSettings },
                workspace: { id in try await checkout?.prepareWorktree(for: id, purpose: .agent) })
        delivery = DeliveryModel(
            loader: isDemo ? DemoDeliveryLoader() : GitHubDeliveryLoader(client: gitHub), verifier: verifier,
            defaults: isDemo ? nil : .standard, cache: isDemo ? nil : JSONCache())
        delivery.pullRequestInfo = { id in
            details.detail.flatMap { $0.summary.id == id ? .init(title: $0.summary.title, body: $0.body) : nil }
        }
        followUps = Self.makeFollowUps(
            agent: agent, gitHub: gitHub, checkout: checkout, reviews: reviews, details: details, inbox: inbox,
            terminal: terminal, derivesAtOnce: arguments.contains("--derive-follow-ups"))
        feedback = FeedbackModel(
            sender: isDemo
                ? DemoFeedbackSender()
                : GitHubFeedbackSender(
                    client: gitHub, owner: FeedbackWindow.owner, repository: FeedbackWindow.repository))
        feedback.systemInfo = {
            if reviews.agentVersion == nil { await reviews.detectAgent() }
            return SystemInfo.current(extras: reviews.agentVersion.map { [.init("Claude Code", $0)] } ?? [])
        }
        conversation = ConversationModel(
            service: isDemo ? DemoConversationService() : GitHubConversationService(client: gitHub))
        Self.configureCommentRewriting(review, agent: agent, isDemo: isDemo)
        // Resolving in the Comments tab and in the diff goes through the review model; both stay in step.
        let reviewModel = review
        let pullRequestModel = pullRequest
        pullRequest.resolveThread = { id, resolved in await reviewModel.setResolved(resolved, threadID: id) }
        review.onResolvedChange = { id, resolved in pullRequestModel.markResolved(id, resolved) }
        Self.checkOffCommentedFindings(review: review, aiReview: reviews)
        Self.postRatingComments(aiReview: reviews, conversation: conversation, inbox: inbox)
        Self.readTeamSettings(aiReview: reviews, inbox: inbox, gitHub: gitHub, isDemo: isDemo)
        conversation.rewriter = review.rewriter
        conversation.defaultCommentLanguage = review.defaultCommentLanguage
        review.isSubmitSheetPresented = arguments.contains("--submit-review")
        if let compose = Self.value(of: "--compose", in: arguments)?.split(separator: ":"), compose.count == 2,
            let line = Int(compose[1])
        {
            review.startComment(at: CodeLocation(path: String(compose[0]), line: line, side: .right), lineText: "")
            review.draft?.body = Self.value(of: "--draft", in: arguments) ?? ""
        }
        if arguments.contains("--terminal") { terminal.show() }
        if arguments.contains("--commands") { bottomPanel.showsCommands = true }
        Self.applyDiffArguments(arguments, to: diff)
        if let tab = Self.value(of: "--ai-tab", in: arguments).flatMap(AIReviewModel.Tab.init(rawValue:)) {
            aiReview.tab = tab
        }
        if let tab = Self.value(of: "--tab", in: arguments).flatMap(PullRequestScreenModel.Tab.init(rawValue:)) {
            pullRequest.tab = tab
        }
        updates = Self.makeUpdates(isDemo: isDemo, checks: startsBackgroundWork, arguments: arguments)
        worktrees = Self.makeWorktrees(
            gitHub: gitHub, isDemo: isDemo,
            usage: Self.worktreeUsage(
                window: window, aiReview: aiReview, chat: chat, terminal: terminal, followUps: followUps))
        if !isDemo, startsBackgroundWork {
            let worktrees = worktrees
            Task { await worktrees.keepCleaning() }
            // Diff layouts remembered for pull requests that were closed or not opened for a week.
            let diff = diff
            Task { await diff.pruneRememberedLayouts { try? await gitHub.isPullRequestOpen($0) } }
        }
    }

    /// Demo launches never look on GitHub; `--update=<state>` shows one step of the update card.
    private static func makeUpdates(isDemo: Bool, checks: Bool, arguments: [String]) -> UpdateModel {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(
            ReleaseVersion.init)
        let model = UpdateModel(
            fetcher: isDemo ? DemoReleaseFetcher() : GitHubReleaseFetcher(),
            installer: isDemo ? DemoUpdateInstaller() : SystemUpdateInstaller(),
            currentVersion: version, defaults: isDemo ? nil : .standard)
        if isDemo {
            if let demo = value(of: "--update", in: arguments).flatMap(DemoUpdates.state(named:)) {
                model.present(demo.state, card: demo.card)
            }
        } else if checks {
            Task { await model.keepChecking() }
        }
        return model
    }

    /// Worktrees in use (shown, reviewed, open in a terminal tab, a follow-up's build, a chat's context) are never removed
    /// automatically.
    private static func worktreeUsage(
        window: WindowState, aiReview: AIReviewModel, chat: AIChatModel, terminal: TerminalModel,
        followUps: FollowUpsModel
    ) -> @MainActor () -> WorktreesModel.Usage {
        {
            var pullRequests = Set([window.selectedID].compactMap { $0 })
            if aiReview.runState == .running, let running = aiReview.runningPullRequest {
                pullRequests.insert(running)
            }
            // Deriving follow-ups reads the pull request's worktree.
            pullRequests.formUnion(followUps.derivingPullRequests)
            return WorktreesModel.Usage(
                pullRequests: pullRequests,
                directories: terminal.sessions.map(\.directory) + followUps.buildDirectories
                    + chat.attachedRepositoryDirectories)
        }
    }

    /// Demo launches use an empty folder, so screenshots never list or touch real worktrees.
    private static func makeWorktrees(
        gitHub: GitHubClient, isDemo: Bool, usage: @escaping @MainActor () -> WorktreesModel.Usage
    ) -> WorktreesModel {
        let cleaner =
            isDemo
            ? WorktreeCleaner(storageRoot: FileManager.default.temporaryDirectory.appending(path: "SylvraDemo"))
            : WorktreeCleaner()
        return WorktreesModel(
            cleaner: cleaner, isOpen: { id in isDemo ? nil : try? await gitHub.isPullRequestOpen(id) }, usage: usage)
    }

    private static func makeInbox(
        loader: any InboxLoading, gitHub: GitHubClient, isDemo: Bool, arguments: [String]
    ) -> InboxScreenModel {
        let inbox = InboxScreenModel(
            loader: loader, cache: isDemo ? nil : JSONCache(),
            repositorySearcher: isDemo ? DemoRepositorySearcher() : GitHubRepositorySearcher(client: gitHub),
            repositoryLoader: isDemo
                ? DemoRepositoryPullRequestLoader() : GitHubRepositoryPullRequestLoader(client: gitHub),
            defaults: isDemo ? nil : .standard)
        inbox.isChoosingRepositories = arguments.contains("--choose-repositories")
        if isDemo {
            // Demo: a few repositories in the sidebar; `--repository=billing` opens one.
            Task { @MainActor in
                for name in ["billing", "payments", "identity", "catalog", "ios-app"] {
                    await inbox.addRepository(InboxRepository(owner: "acme", name: name))
                }
                applyDemoInboxArguments(arguments, to: inbox)
            }
        }
        return inbox
    }

    /// `--flag=value` (preferred: a separate bare value would be opened as a document by AppKit, and the
    /// main window would not appear) or `--flag value`.
    /// `--layout inline`, `--scope <scope>` and `--diff-focus <focus>` (screenshots).
    private static func applyDiffArguments(_ arguments: [String], to diff: DiffScreenModel) {
        if value(of: "--layout", in: arguments) == "inline" { diff.layout = .inline }
        if let scope = value(of: "--scope", in: arguments).flatMap(DiffScreenModel.Scope.init(rawValue:)) {
            diff.scope = scope
        }
        if let focus = value(of: "--diff-focus", in: arguments).flatMap(DiffFocus.init(rawValue:)) {
            diff.focus = focus
        }
    }

    private static func value(of flag: String, in arguments: [String]) -> String? {
        if let inline = arguments.first(where: { $0.hasPrefix(flag + "=") }) {
            return String(inline.dropFirst(flag.count + 1))
        }
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// Comment language default and the AI rewriter (demo: canned rewrite without an agent call).
    private static func configureCommentRewriting(_ review: ReviewScreenModel, agent: any AgentProvider, isDemo: Bool) {
        review.defaultCommentLanguage = UserDefaults.standard.string(forKey: "commentLanguage") ?? "English"
        let rewriter = CommentRewriter(provider: agent)
        review.rewriter =
            isDemo
            ? { @Sendable text, language, style in
                try await DemoCommentRewriter.rewrite(text, language: language, style: style)
            }
            : { @Sendable text, language, style in try await rewriter.rewrite(text, language: language, style: style) }
    }
}

extension AppEnvironment {
    /// The AI review's rating goes to the pull request as a comment (on a click, or on the user's own pull
    /// requests when they chose so); the inbox knows who wrote a pull request.
    fileprivate static func postRatingComments(
        aiReview: AIReviewModel, conversation: ConversationModel, inbox: InboxScreenModel
    ) {
        aiReview.publishRating = { id, body in
            try await conversation.publish(body, marker: AIReviewRatingComment.marker, on: id)
        }
        aiReview.isOwnPullRequest = { id in
            guard let viewer = inbox.snapshot.viewerLogin, let author = inbox.summary(for: id)?.author.login
            else { return false }
            return viewer.caseInsensitiveCompare(author) == .orderedSame
        }
    }

    /// The team settings of the branch the pull request goes into, not of the pull request itself.
    /// None in the demo.
    fileprivate static func readTeamSettings(
        aiReview: AIReviewModel, inbox: InboxScreenModel, gitHub: GitHubClient, isDemo: Bool
    ) {
        guard !isDemo else { return }
        let loader = GitHubTeamSettingsLoader(client: gitHub)
        aiReview.teamSettings = { id in await loader.settings(for: id, ref: inbox.summary(for: id)?.baseRefName) }
    }

    /// A comment made from a finding (*Turn into comment*) checks the finding off once it is on GitHub.
    fileprivate static func checkOffCommentedFindings(review: ReviewScreenModel, aiReview: AIReviewModel) {
        review.onDraftPosted = { draft in
            if let finding = draft.source.flatMap(UUID.init(uuidString:)) { aiReview.markDone(findingID: finding) }
        }
    }
}

extension AppEnvironment {
    /// What changed between two reviewed commits, for the AI review's next round. Not in the demo: its diff
    /// between commits is fixed and would mark the demo findings at random.
    fileprivate static func reviewChanges(_ loader: any DiffLoading) -> AIReviewModel.ChangesProvider {
        { id, base, head in ReviewableFiles.make(from: try await loader.loadDiff(for: id, from: base, to: head)) }
    }
}

extension AppEnvironment {
    /// Screenshots: check the dev stage of the selected merged PR with AI (`--check-delivery`).
    var checksDelivery: Bool { isDemo && CommandLine.arguments.contains("--check-delivery") }
}

extension AppEnvironment {
    /// `--repository=billing`, `--hide-pr=owner/repo#number` and `--reveal-hidden` (demo screenshots).
    fileprivate static func applyDemoInboxArguments(_ arguments: [String], to inbox: InboxScreenModel) {
        if let name = value(of: "--repository", in: arguments) {
            inbox.openRepository(InboxRepository(owner: "acme", name: name))
        }
        if let text = value(of: "--hide-pr", in: arguments), let id = PullRequestID(text) {
            inbox.updatePreferences { $0.hide(id, title: "Add invoice export") }
        }
        if arguments.contains("--reveal-hidden") { inbox.toggleRevealsHidden() }
    }
}
