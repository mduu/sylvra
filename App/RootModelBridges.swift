import FeatureAIReview
import FeatureActivity
import FeatureDelivery
import FeatureDiff
import FeatureInbox
import FeatureOpenInIDE
import SwiftUI
import SylvraCore

/// Keeps the feature models in step (commits → diff, AI results → diff highlights, jobs → activity, …).
///
/// A zero-size view with its own observation: these `onChange` values were read in `RootScreen.body`, so
/// each change (a selected file or finding, an IDE status, an inbox refresh) re-evaluated the whole window,
/// the diff with every row included.
struct RootModelBridges: View {
    let root: RootScreen

    private var environment: AppEnvironment { root.environment }
    private var role: WindowRole { root.role }
    private var layout: WindowLayout { root.layout }
    private var selection: PullRequestSummary? { root.selection }
    private var aiReadingOrder: [ReadingStep] { root.aiReadingOrder }
    private var aiHighlights: [LineHighlight] { root.aiHighlights }
    private var selectedID: PullRequestID? {
        get { root.selectedID }
        nonmutating set { root.selectedID = newValue }
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: environment.pullRequest.detail?.commits, initial: true) { _, commits in
                // Commit-by-commit review needs the PR's commits (oldest first, as GitHub lists them).
                root.applyCommits(commits)
            }
            .onChange(of: environment.diff.selectedPath) { _, path in
                environment.chat.context.file = path
            }
            .onChange(of: environment.diff.navigatorRevealToken) {
                // A click on a file header in the diff shows the file in the Files tab of the PR column.
                guard role == .main else { return }
                withAnimation(.snappy) {
                    environment.pullRequest.tab = .files
                    root.isInboxListed = false
                }
            }
            .onChange(of: environment.aiReview.selectedFindingID) { _, id in
                environment.chat.context.finding =
                    environment.aiReview.findings(for: selection?.id)
                    .first { $0.id == id }?.title
            }
            .onChange(of: aiReadingOrder, initial: true) { _, order in
                withAnimation(.snappy) { environment.diff.readingOrder = order }
            }
            .onChange(of: root.aiFocus, initial: true) { _, focus in
                withAnimation(.snappy) { environment.diff.aiFocus = focus }
            }
            .onChange(of: aiHighlights) { _, highlights in
                withAnimation(.snappy) { environment.diff.lineHighlights = highlights }
            }
            .onChange(of: environment.review.threads.map(\.location), initial: true) { _, locations in
                environment.diff.commentLocations = locations
            }
            .onChange(of: environment.aiReview.slopMarks(for: selection?.id), initial: true) { _, marks in
                environment.diff.slopLocations = marks.map(\.codeLocation)
            }
            .onChange(of: environment.aiReview.preparation) {
                if environment.aiReview.runState == .running { environment.activity.start(aiReviewJob) }
            }
            .onChange(of: environment.aiReview.progress) {
                // The overview shows how far the review got; the inspector has the agents in detail.
                if environment.aiReview.runState == .running { environment.activity.start(aiReviewJob) }
            }
            .onChange(of: environment.aiReview.runState) { _, state in
                let id = "ai-review"
                switch state {
                case .running:
                    environment.activity.start(aiReviewJob)
                case .done:
                    let review = environment.aiReview
                    let count = review.visibleFindings(for: review.runningPullRequest).count
                    var message = String(localized: "Review finished — \(count) findings")
                    if let tokens = review.runningPullRequest.flatMap({ review.results[$0]?.tokens }) {
                        message += " · " + tokens.label
                    }
                    environment.activity.finish(id, message: message)
                case .failed(let message):
                    environment.activity.finish(id, message: message)
                case .idle:
                    environment.activity.finish(id, message: nil)
                }
            }
            .onChange(of: environment.openInIDE.status) { _, status in
                if case .working(let message) = status {
                    environment.activity.start(ActivityJob(id: "checkout", kind: .checkout, title: message))
                } else {
                    environment.activity.finish("checkout", message: nil)
                }
            }
            .onChange(of: root.followUpJobs.map(\.id), initial: true) { old, ids in
                guard role == .main else { return }
                for id in old where !ids.contains(id) {
                    environment.activity.finish(id, message: root.followUpJobMessage(id))
                }
                for job in root.followUpJobs { environment.activity.start(job) }
            }
            .onChange(of: deliveryJobs, initial: true) { old, jobs in
                guard role == .main else { return }
                for job in old where !jobs.contains(where: { $0.id == job.id }) {
                    environment.activity.finish(job.id, message: nil)
                }
                for job in jobs { environment.activity.start(job) }
            }
            .onChange(of: environment.delivery.runningChecks, initial: true) { old, checks in
                // A followed delivery's verdict is notified with the delivery's own events, not twice.
                guard role == .main else { return }
                let delivery = environment.delivery
                for check in old where !checks.contains(check) {
                    environment.activity.finish(
                        Self.jobID(check), message: delivery.outcome(of: check), notifies: !delivery.isReported(check))
                }
                for check in checks { environment.activity.start(Self.job(check)) }
            }
            .onChange(of: environment.inbox.snapshot, initial: true) { _, snapshot in
                // Merged pull requests in the inbox show their delivery without being opened.
                guard role == .main else { return }
                let closed = snapshot.pullRequests(in: .recentlyClosed).map(\.id)
                Task { await environment.delivery.preload(closed) }
            }
            .modifier(InitialSelection(root: root))
    }
}

extension RootModelBridges {
    /// One job per followed delivery: "Delivery · billing #881" with its headline; opens that pull request.
    fileprivate var deliveryJobs: [ActivityJob] {
        environment.delivery.followed.map { id in
            ActivityJob(
                id: "delivery-\(id)", kind: .delivery,
                title: String(localized: "Delivery · \(id.repository) #\(id.number)"),
                detail: environment.delivery.delivery(for: id)?.headline(),
                pullRequest: id,
                // Stable, or every reload would count as a new job.
                startedAt: environment.delivery.delivery(for: id)?.mergedAt ?? .distantPast)
        }
    }

    fileprivate static func jobID(_ check: DeliveryModel.RunningCheck) -> String { "delivery-check-\(check.key)" }

    /// "AI check · billing #881" on the stage being checked; opens that pull request.
    fileprivate static func job(_ check: DeliveryModel.RunningCheck) -> ActivityJob {
        ActivityJob(
            id: jobID(check), kind: .deliveryCheck,
            title: String(localized: "AI check · \(check.pullRequest.repository) #\(check.pullRequest.number)"),
            detail: check.stageName, pullRequest: check.pullRequest)
    }

    /// "AI review · billing #881" with the agents done so far; opens that pull request.
    fileprivate var aiReviewJob: ActivityJob {
        let review = environment.aiReview
        let pullRequest = review.runningPullRequest
        let title =
            pullRequest.map { String(localized: "AI review · \($0.repository) #\($0.number)") }
            ?? String(localized: "AI review")
        let combining = review.progress.first { $0.id == ReviewEngine.consolidationID && $0.state == .running }
        let detail =
            review.progress.isEmpty
            ? review.preparation
            : combining?.title
                ?? String(localized: "\(review.finishedAgentCount) of \(review.agentProgress.count) agents")
        return ActivityJob(id: "ai-review", kind: .aiReview, title: title, detail: detail, pullRequest: pullRequest)
    }
}

/// The Open in IDE status toast, observing the status itself.
struct RootOpenInIDEToast: View {
    let model: OpenInIDEModel

    var body: some View {
        OpenInIDEStatusToast(status: model.status)
            .padding(.bottom, 16)
            .animation(.snappy, value: model.status)
    }
}

/// Selects the pull request Sylvra was opened for (`--select`), or else the one selected at the last quit, once a
/// list knows it; and remembers the selection for the next launch. A modifier of its own: in `RootModelBridges`'
/// chain the expression took too long to type-check.
private struct InitialSelection: ViewModifier {
    let root: RootScreen

    private var inbox: InboxScreenModel { root.environment.inbox }

    func body(content: Content) -> some View {
        content
            // Initial too: an inbox restored from the cache is there before this view observes it.
            .onChange(of: inbox.snapshot, initial: true) { select() }
            // The repository browsed at the last quit loads after launch; it may list the pull request to restore.
            .onChange(of: inbox.browser?.pullRequests.map(\.id)) { select() }
            .onChange(of: inbox.browser?.loadState) { select() }
            .onChange(of: root.selectedID) { _, id in
                if root.role == .main { inbox.rememberSelection(id) }
            }
    }

    private func select() {
        guard root.role == .main, root.selectedID == nil else { return }
        if let wanted = root.environment.initialSelection {
            let pullRequests: [PullRequestSummary] = Array(inbox.snapshot.sections.values.joined())
            root.selectedID = pullRequests.first { $0.id.description == wanted }?.id
        } else if let restored = inbox.takeRestoredSelection() {
            root.selectedID = restored
        }
    }
}
