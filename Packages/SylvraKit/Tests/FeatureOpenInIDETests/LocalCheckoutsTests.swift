import Foundation
import SylvraCore
import Testing

@testable import FeatureOpenInIDE

@MainActor
struct LocalCheckoutsTests {
    @Test func readsBranchesFromTheWorktreeList() {
        let list = """
            worktree /Users/me/Dev/billing
            HEAD abc
            branch refs/heads/main

            worktree /Users/me/Dev/billing-export
            HEAD def
            branch refs/heads/feature/export

            worktree /Users/me/Dev/billing-detached
            HEAD 123
            detached

            worktree /Users/me/Dev/billing-gone
            HEAD 456
            branch refs/heads/feature/gone
            prunable gitdir file points to non-existent location

            """
        let checkouts = LocalCheckoutsModel.checkouts(inPorcelain: list)
        #expect(checkouts["main"] == LocalCheckout(path: "/Users/me/Dev/billing", isWorktree: false))
        #expect(checkouts["feature/export"] == LocalCheckout(path: "/Users/me/Dev/billing-export", isWorktree: true))
        #expect(checkouts.count == 2)
    }

    @Test func answersPerRepositoryAndBranch() async {
        let model = LocalCheckoutsModel { owner, name in
            owner == "acme" && name == "billing" ? ["feature/export": LocalCheckout(path: "/x", isWorktree: true)] : [:]
        }
        let billing = PullRequestID(owner: "acme", repository: "billing", number: 1)
        let other = PullRequestID(owner: "acme", repository: "payments", number: 2)
        await model.refresh(for: [billing, other])
        #expect(model.checkout(of: billing, branch: "feature/export")?.isWorktree == true)
        #expect(model.checkout(of: billing, branch: "main") == nil)
        #expect(model.checkout(of: other, branch: "feature/export") == nil)
    }

    /// Regression: a refresh cancelled by a newer one wrote empty results over what was known.
    @Test func aCancelledRefreshKeepsWhatIsKnown() async {
        let state = ReaderState()
        let model = LocalCheckoutsModel { _, _ in
            guard await state.isSlow() else { return ["feature/export": LocalCheckout(path: "/x", isWorktree: true)] }
            try? await Task.sleep(for: .seconds(5))
            return [:]
        }
        let billing = PullRequestID(owner: "acme", repository: "billing", number: 1)
        await model.refresh(for: [billing])
        await state.becomeSlow()
        let refresh = Task { await model.refresh(for: [billing]) }
        refresh.cancel()
        await refresh.value
        #expect(model.checkout(of: billing, branch: "feature/export") != nil)
    }
}

/// Regression: a clone search cancelled by a newer refresh was kept as "no clone" for 15 minutes.
@Test func aCancelledCloneSearchIsNotRemembered() async {
    let calls = Calls()
    let cache = CloneCache { _, _ in
        await calls.count()
        // Stands for a search that git or Spotlight can't finish once cancelled.
        try? await Task.sleep(for: .seconds(30))
        return Task.isCancelled ? nil : URL(fileURLWithPath: "/Users/me/Dev/billing")
    }
    let search = Task { await cache.clone(owner: "acme", name: "billing") }
    while await calls.value == 0 { await Task.yield() }
    search.cancel()
    #expect(await search.value == nil)
    // Not remembered: the next refresh searches again.
    let again = Task { await cache.clone(owner: "acme", name: "billing") }
    while await calls.value == 1 { await Task.yield() }
    again.cancel()
    _ = await again.value
    #expect(await calls.value == 2)
}

@Test func sylvrasOwnWorktreesDontCount() {
    let root = URL(fileURLWithPath: "/Users/me/Library/Application Support/Sylvra")
    let checkouts = [
        "feature/export": LocalCheckout(path: "/Users/me/Dev/billing-export", isWorktree: true),
        "feature/review": LocalCheckout(path: root.path + "/worktrees/acme/billing", isWorktree: true),
    ]
    #expect(Array(LocalCheckoutsModel.usersOwn(checkouts, storageRoot: root).keys) == ["feature/export"])
}

private actor Calls {
    private(set) var value = 0
    func count() { value += 1 }
}

private actor ReaderState {
    private var slow = false
    func isSlow() -> Bool { slow }
    func becomeSlow() { slow = true }
}
