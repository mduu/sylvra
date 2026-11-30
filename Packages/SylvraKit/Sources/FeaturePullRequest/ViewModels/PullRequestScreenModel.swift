import Foundation
import Observation
import Platform
import SylvraCore

/// State of the PR column.
@MainActor
@Observable
public final class PullRequestScreenModel {
    public enum Tab: String, CaseIterable, Identifiable {
        case overview, files, commits, checks, comments
        public var id: String { rawValue }
    }

    public enum LoadState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    public private(set) var detail: PullRequestDetail?
    public private(set) var loadState: LoadState = .idle
    /// The stack around the pull request (`nil`: none, or not loaded yet).
    public private(set) var stack: StackStatus?
    /// A reload of the shown pull request is running (the details stay visible).
    public private(set) var isRefreshing = false
    /// When the details were last loaded.
    public private(set) var lastUpdated: Date?
    public var tab: Tab = .overview
    /// Which section of the Comments tab is shown.
    public var discussionFilter: DiscussionFilter = .conversation
    /// The check whose report is shown (sheet).
    public var openedCheck: PullRequestDetail.CheckRun?

    /// The merge sheet is shown.
    public var isMergeSheetPresented = false
    /// A merge (or auto-merge change) is being sent to GitHub.
    public internal(set) var isMerging = false
    /// Why GitHub refused the last merge action (shown in the sheet).
    public internal(set) var mergeError: String?
    /// What the open merge sheet is about to do.
    public internal(set) var pendingMergeAction: MergeOptions.Action?
    /// The method chosen in the sheet.
    public var mergeMethod: MergeMethod = .merge {
        didSet { adoptMergeMessage(from: oldValue) }
    }
    /// The commit message in the sheet: GitHub's default for the method until the user changes it.
    public var mergeMessage = MergeCommitMessage(headline: "", body: "")

    /// Called after a merge through Sylvra went through (wired by the app: follows the delivery).
    @ObservationIgnored public var onMerged: ((PullRequestID) -> Void)?

    private let loader: any PullRequestDetailLoading
    let merger: (any PullRequestMerging)?
    let defaults: UserDefaults?
    private static let logger = SylvraLog.logger("pullRequest")
    /// Resolves or reopens a code thread on GitHub (wired by the app; `nil` hides *Resolve*). `false` on failure.
    @ObservationIgnored public var resolveThread: ((_ id: String, _ resolved: Bool) async -> Bool)?

    /// Shows a thread as resolved or open right away (after a change here or in the diff).
    public func markResolved(_ id: String, _ resolved: Bool) {
        guard var detail, let index = detail.discussion.firstIndex(where: { $0.id == id }),
            detail.discussion[index].isResolved != resolved
        else { return }
        detail.discussion[index] = detail.discussion[index].settingResolved(resolved)
        self.detail = detail
    }

    /// *Resolve* / *Unresolve* in the Comments tab: shown at once, undone if GitHub refuses.
    public func toggleResolved(_ item: DiscussionItem) async {
        guard let resolveThread, item.codeLocation != nil else { return }
        let resolved = !item.isResolved
        markResolved(item.id, resolved)
        if await !resolveThread(item.id, resolved) { markResolved(item.id, !resolved) }
    }

    /// GitHub's summary of a check run; commit statuses only have their description.
    public func report(for check: PullRequestDetail.CheckRun) async throws -> CheckReport {
        guard let nodeID = check.nodeID else { return CheckReport(summary: check.statusDescription) }
        return try await loader.loadCheckReport(nodeID: nodeID)
    }

    /// - Parameters:
    ///   - merger: merges on GitHub; `nil` hides the merge button.
    ///   - defaults: remembers the merge method per repository.
    public init(
        loader: any PullRequestDetailLoading, merger: (any PullRequestMerging)? = nil, defaults: UserDefaults? = nil
    ) {
        self.loader = loader
        self.merger = merger
        self.defaults = defaults
    }

    public func load(_ id: PullRequestID?) async {
        guard let id else {
            detail = nil
            loadState = .idle
            return
        }
        if detail?.summary.id != id {
            detail = nil
            stack = nil
            loadState = .loading
        }
        do {
            let loaded = try await loader.loadDetail(for: id)
            guard !Task.isCancelled else { return }
            // An unchanged answer must not re-render the column.
            if detail != loaded { detail = loaded }
            loadState = .loaded
            lastUpdated = .now
        } catch {
            guard !Task.isCancelled else { return }
            loadState = .failed(String(describing: error))
            return
        }
        await loadStack()
    }

    /// How often the shown pull request is reloaded (status, checks, approvals and comments change on GitHub).
    public static let refreshInterval: Duration = .seconds(60)

    /// Loads the shown pull request again, keeping it visible meanwhile (a failure keeps what is shown).
    public func refresh() async {
        guard let id = detail?.summary.id, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let loaded = try await loader.loadDetail(for: id)
            guard !Task.isCancelled, detail?.summary.id == id else { return }
            if detail != loaded { detail = loaded }
            lastUpdated = .now
        } catch {
            Self.logger.error("Refreshing the pull request failed: \(String(describing: error), privacy: .public)")
            return
        }
        await loadStack()
    }

    /// Reloads every `interval` until the task is cancelled (another pull request is shown).
    public func keepRefreshing(every interval: Duration = refreshInterval) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    /// After the details, so the pull request shows without waiting for its neighbours.
    private func loadStack() async {
        guard let detail else { return }
        do {
            let loaded = try await loader.loadStack(for: detail)
            guard !Task.isCancelled, self.detail?.summary.id == detail.summary.id else { return }
            if stack != loaded { stack = loaded }
        } catch {
            // Keeps what was shown: a failing refresh shouldn't make the stack flicker away.
            Self.logger.error("Loading the stack failed: \(String(describing: error), privacy: .public)")
        }
    }
}
