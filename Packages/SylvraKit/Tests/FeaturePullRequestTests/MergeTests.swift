import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeaturePullRequest

/// Records what was sent to GitHub; refuses while `refusal` is set.
private final class RecordingMerger: PullRequestMerging, @unchecked Sendable {
    var calls: [String] = []
    var messages: [MergeMessageChoice] = []
    var refusal: String?

    private func record(_ call: String) throws {
        if let refusal { throw GitHubError.graphQL([refusal]) }
        calls.append(call)
    }

    func merge(
        _ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice, expectedHeadSHA: String
    ) async throws {
        try record("merge \(method.rawValue) \(expectedHeadSHA)")
        messages.append(message)
    }
    func enableAutoMerge(_ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice) async throws {
        try record("auto \(method.rawValue)")
        messages.append(message)
    }
    func disableAutoMerge(_ options: MergeOptions) async throws { try record("auto off") }
    func markReadyForReview(_ options: MergeOptions) async throws { try record("ready") }
}

/// The demo pull request with a merge state and merge options.
private struct MergeableLoader: PullRequestDetailLoading {
    var state = "CLEAN"
    var isDraft = false
    var options = MergeOptions(pullRequestNodeID: "PR_1", methods: [.merge, .squash], viewerCanMerge: true)

    func loadDetail(for id: PullRequestID) async throws -> PullRequestDetail {
        var detail = DemoPullRequestDetailLoader.detail(for: id)
        detail.mergeStatus = .derive(
            state: .open, mergeStateStatus: state, reviewDecision: state == "CLEAN" ? .approved : .reviewRequired,
            checks: [], isDraft: isDraft)
        detail.mergeOptions = options
        return detail
    }
}

struct MergeOptionsTests {
    private func options(auto: Bool = false, on: MergeMethod? = nil, canMerge: Bool = true) -> MergeOptions {
        MergeOptions(
            pullRequestNodeID: "PR_1", methods: [.squash], viewerCanMerge: canMerge, viewerCanEnableAutoMerge: auto,
            autoMerge: on)
    }

    @Test func offersWhatThePullRequestAllows() {
        #expect(options().action(for: MergeStatus(kind: .ready)) == .merge)
        // Blocked by reviews or checks: only auto-merge, and only where the repository allows it.
        #expect(options().action(for: MergeStatus(kind: .blocked)) == nil)
        #expect(options(auto: true).action(for: MergeStatus(kind: .blocked)) == .enableAutoMerge)
        #expect(options(auto: true, on: .squash).action(for: MergeStatus(kind: .blocked)) == .disableAutoMerge)
        #expect(options(auto: true).action(for: MergeStatus(kind: .conflicts)) == nil)
        #expect(options().action(for: MergeStatus(kind: .merged)) == nil)
        // No write access: no button.
        #expect(options(canMerge: false).action(for: MergeStatus(kind: .ready)) == nil)
        // A draft: only marking it ready, for whoever may change the pull request.
        var draft = options(canMerge: false)
        #expect(draft.action(for: MergeStatus(kind: .draft)) == nil)
        draft.viewerCanMarkReady = true
        #expect(draft.action(for: MergeStatus(kind: .draft)) == .markReadyForReview)
    }

    @Test func readsTheRepositorysMethodsWithTheViewersDefaultFirst() throws {
        let json = PullRequestDetailMappingTests.json
            .replacingOccurrences(
                of: #""number": 5,"#, with: #""id": "PR_5", "viewerCanEnableAutoMerge": true, "number": 5,"#
            )
            .replacingOccurrences(
                of: #""repository": {"name": "r", "owner": {"login": "o"}}"#,
                with: #"""
                    "repository": {"name": "r", "owner": {"login": "o"}, "viewerPermission": "WRITE",
                      "viewerDefaultMergeMethod": "SQUASH", "mergeCommitAllowed": true, "squashMergeAllowed": true,
                      "rebaseMergeAllowed": false, "squashMergeCommitTitle": "PR_TITLE",
                      "squashMergeCommitMessage": "PR_BODY"}
                    """#)
        let node = try #require(
            try GitHubJSON.decoder.decode(DetailResponse.self, from: Data(json.utf8)).repository?.pullRequest)
        let options = try #require(node.mergeOptions)
        #expect(options.methods == [.squash, .merge])
        #expect(options.viewerCanMerge && options.viewerCanEnableAutoMerge && options.autoMerge == nil)
        #expect(options.pullRequestNodeID == "PR_5")
        #expect(options.messageSettings == MergeMessageSettings(squashTitle: "PR_TITLE", squashMessage: "PR_BODY"))
    }
}

@MainActor
struct MergeModelTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    private func defaults() -> UserDefaults {
        let name = "merge-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func mergesOnlyAfterConfirmingAndRemembersTheMethod() async throws {
        let merger = RecordingMerger()
        let defaults = defaults()
        let model = PullRequestScreenModel(loader: MergeableLoader(), merger: merger, defaults: defaults)
        await model.load(id)
        #expect(model.mergeAction == .merge)
        model.startMerge()
        #expect(model.isMergeSheetPresented && merger.calls.isEmpty)
        model.mergeMethod = .squash
        await model.confirmMerge()
        let head = try #require(model.detail?.headSHA)
        #expect(merger.calls == ["merge SQUASH \(head)"])
        #expect(!model.isMergeSheetPresented)

        // The next merge in this repository starts with the method used last.
        model.startMerge()
        #expect(model.mergeMethod == .squash)
    }

    /// GitHub's refusal stays in the sheet (an alert next to a sheet opens a second window).
    @Test func aRefusalIsShownInTheSheet() async {
        let merger = RecordingMerger()
        merger.refusal = "Head branch was modified"
        let model = PullRequestScreenModel(loader: MergeableLoader(), merger: merger)
        await model.load(id)
        model.startMerge()
        await model.confirmMerge()
        #expect(model.isMergeSheetPresented)
        #expect(model.mergeError?.contains("Head branch was modified") == true)
    }

    /// The author marks their draft ready, also without write access to the repository.
    @Test func aDraftCanBeMarkedReadyForReview() async {
        let merger = RecordingMerger()
        var loader = MergeableLoader(state: "DRAFT", isDraft: true)
        loader.options.viewerCanMerge = false
        loader.options.viewerCanMarkReady = true
        let model = PullRequestScreenModel(loader: loader, merger: merger)
        await model.load(id)
        #expect(model.mergeAction == .markReadyForReview)
        #expect(!model.canBypassRules)
        model.startMerge()
        await model.confirmMerge()
        #expect(merger.calls == ["ready"])
        #expect(!model.isMergeSheetPresented)
    }

    @Test func blockedPullRequestsOfferAutoMerge() async {
        let merger = RecordingMerger()
        var loader = MergeableLoader(state: "BLOCKED")
        loader.options.viewerCanEnableAutoMerge = true
        let model = PullRequestScreenModel(loader: loader, merger: merger)
        await model.load(id)
        #expect(model.mergeAction == .enableAutoMerge)
        model.startMerge()
        await model.confirmMerge()
        #expect(merger.calls == ["auto MERGE"])
    }

    /// Hotfixes and trivial changes: an admin merges past missing reviews and checks, on a separate button.
    @Test func bypassingTheRulesMergesABlockedPullRequest() async throws {
        let merger = RecordingMerger()
        var loader = MergeableLoader(state: "BLOCKED")
        loader.options.viewerCanBypassRules = true
        let model = PullRequestScreenModel(loader: loader, merger: merger)
        await model.load(id)
        // No regular action (auto-merge isn't allowed here), but the bypass.
        #expect(model.mergeAction == nil && model.canBypassRules)
        var merged: [PullRequestID] = []
        model.onMerged = { merged.append($0) }
        model.startMerge(bypassingRules: true)
        #expect(model.pendingMergeAction == .bypassRules && merger.calls.isEmpty)
        await model.confirmMerge()
        let head = try #require(model.detail?.headSHA)
        #expect(merger.calls == ["merge MERGE \(head)"] && merged == [id])
    }

    @Test func noBypassWithoutTheRightOrWhenNothingBlocks() async {
        let blocked = PullRequestScreenModel(loader: MergeableLoader(state: "BLOCKED"), merger: RecordingMerger())
        await blocked.load(id)
        blocked.startMerge(bypassingRules: true)
        #expect(!blocked.canBypassRules && !blocked.isMergeSheetPresented)

        var loader = MergeableLoader()
        loader.options.viewerCanBypassRules = true
        let ready = PullRequestScreenModel(loader: loader, merger: RecordingMerger())
        await ready.load(id)
        #expect(!ready.canBypassRules && ready.mergeAction == .merge)
        // Conflicts cannot be bypassed.
        #expect(!loader.options.canBypassRules(for: MergeStatus(kind: .conflicts)))
    }

    /// The sheet shows the commit message to change; only what was changed is sent, the rest GitHub writes.
    @Test func sendsOnlyTheChangedPartsOfTheCommitMessage() async throws {
        let merger = RecordingMerger()
        let model = PullRequestScreenModel(loader: MergeableLoader(), merger: merger)
        await model.load(id)
        let detail = try #require(model.detail)
        model.startMerge()
        model.mergeMethod = .squash
        #expect(model.mergeMessage == detail.defaultMergeMessage(for: .squash))
        await model.confirmMerge()
        #expect(merger.messages == [MergeMessageChoice()])

        model.startMerge()
        model.mergeMessage.headline = "Retry webhooks (#1234)"
        await model.confirmMerge()
        #expect(merger.messages.last == MergeMessageChoice(headline: "Retry webhooks (#1234)"))
    }

    @Test func anotherMethodKeepsWhatTheUserWrote() async throws {
        let model = PullRequestScreenModel(loader: MergeableLoader(), merger: RecordingMerger())
        await model.load(id)
        let detail = try #require(model.detail)
        model.startMerge()
        model.mergeMethod = .merge
        model.mergeMessage.headline = "Mine"
        model.mergeMethod = .squash
        #expect(model.mergeMessage.headline == "Mine")
        #expect(model.mergeMessage.body == detail.defaultMergeMessage(for: .squash)?.body)
    }

    @Test func noButtonWithoutAMerger() async {
        let model = PullRequestScreenModel(loader: MergeableLoader())
        await model.load(id)
        #expect(model.mergeAction == nil)
    }
}

struct MergeCommitMessageTests {
    private func detail(_ settings: MergeMessageSettings, commits: Int = 2) -> PullRequestDetail {
        var detail = DemoPullRequestDetailLoader.detail(for: .init(owner: "acme", repository: "billing", number: 7))
        detail.body = "Why and how."
        detail.headOwner = "fork"
        detail.commits = (1...commits).map {
            Commit(
                sha: "s\($0)", subject: "Step \($0)", body: $0 == 1 ? "Details" : "", author: UserRef(login: "a"),
                authoredAt: .now)
        }
        detail.mergeOptions = MergeOptions(pullRequestNodeID: "PR", methods: [.squash], viewerCanMerge: true)
        detail.mergeOptions?.messageSettings = settings
        return detail
    }

    @Test func squashLikeGitHub() {
        let title = detail(MergeMessageSettings()).summary.title
        #expect(
            detail(MergeMessageSettings()).defaultMergeMessage(for: .squash)
                == MergeCommitMessage(headline: "\(title) (#7)", body: "* Step 1\n\nDetails\n\n* Step 2"))
        // One commit: its subject and body.
        #expect(
            detail(MergeMessageSettings(), commits: 1).defaultMergeMessage(for: .squash)
                == MergeCommitMessage(headline: "Step 1 (#7)", body: "Details"))
        #expect(
            detail(MergeMessageSettings(squashTitle: "PR_TITLE", squashMessage: "PR_BODY"), commits: 1)
                .defaultMergeMessage(for: .squash)
                == MergeCommitMessage(headline: "\(title) (#7)", body: "Why and how."))
        #expect(detail(MergeMessageSettings(squashMessage: "BLANK")).defaultMergeMessage(for: .squash)?.body == "")
    }

    @Test func mergeCommitLikeGitHub() {
        let pullRequest = detail(MergeMessageSettings())
        let branch = pullRequest.summary.headRefName
        #expect(
            pullRequest.defaultMergeMessage(for: .merge)
                == MergeCommitMessage(
                    headline: "Merge pull request #7 from fork/\(branch)", body: pullRequest.summary.title))
        #expect(
            detail(MergeMessageSettings(mergeTitle: "PR_TITLE", mergeMessage: "PR_BODY")).defaultMergeMessage(
                for: .merge)
                == MergeCommitMessage(headline: "\(pullRequest.summary.title) (#7)", body: "Why and how."))
        #expect(pullRequest.defaultMergeMessage(for: .rebase) == nil)
    }

    @Test func unchangedPartsAreLeftToGitHub() {
        let suggested = MergeCommitMessage(headline: "T (#1)", body: "B")
        #expect(MergeMessageChoice(edited: suggested, suggested: suggested) == MergeMessageChoice())
        #expect(
            MergeMessageChoice(edited: .init(headline: "  ", body: ""), suggested: suggested)
                == MergeMessageChoice(headline: nil, body: ""))
        #expect(
            MergeMessageChoice(edited: .init(headline: "New", body: "B"), suggested: suggested)
                == MergeMessageChoice(headline: "New"))
    }
}
