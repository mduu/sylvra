import FeatureInbox
import FeatureOpenInIDE
import SwiftUI
import SylvraCore

/// Inbox rows show where a branch is checked out on this Mac: the user's clones are read again whenever the
/// inbox or the browsed repository loads.
struct LocalCheckoutsWiring: ViewModifier {
    let environment: AppEnvironment
    /// Only the main window wires the inbox (both windows share it).
    let isActive: Bool
    @State private var checkouts: LocalCheckoutsModel

    init(environment: AppEnvironment, isActive: Bool) {
        self.environment = environment
        self.isActive = isActive
        _checkouts = State(initialValue: environment.isDemo ? Self.demo : LocalCheckoutsModel())
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard isActive else { return }
                let checkouts = checkouts
                environment.inbox.localCheckout = { pullRequest in
                    // A fork's branch lives elsewhere: a local branch of the same name is another one.
                    guard pullRequest.isCrossRepository != true else { return nil }
                    return checkouts.checkout(of: pullRequest.id, branch: pullRequest.headRefName)
                        .map { InboxLocalCheckout(path: $0.path, isWorktree: $0.isWorktree) }
                }
            }
            .task(id: refreshKey) { if isActive { await checkouts.refresh(for: listedPullRequests) } }
    }

    /// Changes whenever a list finished loading, whether or not its pull requests changed (not while typing a
    /// search: the to-dos counted are all of them, not the matching ones).
    private var refreshKey: String {
        let inbox = environment.inbox
        return "\(inbox.completedRefreshes)|\(inbox.browsedRepository?.id ?? "")|"
            + "\(inbox.browser?.completedLoads ?? 0)|\(inbox.gitHubSearch?.completedLoads ?? 0)|"
            + "\(inbox.todos.ids.count)"
    }

    private var listedPullRequests: [PullRequestID] {
        let inbox = environment.inbox
        return inbox.snapshot.sections.values.joined().map(\.id) + (inbox.browser?.pullRequests.map(\.id) ?? [])
            + (inbox.gitHubSearch?.pullRequests.map(\.id) ?? []) + inbox.todos.ids
    }

    /// Demo: two branches of acme/billing are checked out, one in a worktree, one in the clone itself.
    private static var demo: LocalCheckoutsModel {
        LocalCheckoutsModel { owner, name in
            guard owner == "acme", name == "billing" else { return [:] }
            return [
                "feature/add-invoice": LocalCheckout(path: "~/Dev/billing-add-invoice", isWorktree: true),
                "feature/feature-flags": LocalCheckout(path: "~/Dev/billing", isWorktree: false),
            ]
        }
    }
}
