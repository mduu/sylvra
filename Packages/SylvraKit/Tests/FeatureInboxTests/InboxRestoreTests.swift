import Foundation
import SylvraCore
import Testing

@testable import FeatureInbox

/// After a restart the inbox is back where the reviewer left it: the browsed repository and the selected pull request.
@MainActor
struct InboxRestoreTests {
    private let billing = InboxRepository(owner: "acme", name: "billing")

    private func model(_ defaults: UserDefaults) -> InboxScreenModel {
        InboxScreenModel(
            loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader(), defaults: defaults)
    }

    @Test func opensTheRepositoryBrowsedBeforeTheRestart() throws {
        let defaults = try #require(UserDefaults(suiteName: "InboxRestoreTests-\(UUID().uuidString)"))
        model(defaults).openRepository(billing)
        #expect(model(defaults).browsedRepository == billing)
        #expect(model(defaults).browser != nil)
        model(defaults).closeRepository()
        #expect(model(defaults).browsedRepository == nil)
    }

    @Test func selectsTheLastPullRequestOnceAListShowsIt() async throws {
        let defaults = try #require(UserDefaults(suiteName: "InboxRestoreTests-\(UUID().uuidString)"))
        let first = model(defaults)
        await first.refresh()
        let id = try #require(first.snapshot.sections.values.joined().first?.id)
        first.rememberSelection(id)

        let restarted = model(defaults)
        #expect(restarted.takeRestoredSelection() == nil)
        await restarted.refresh()
        #expect(restarted.takeRestoredSelection() == id)
        // Taken once: a later refresh doesn't select it again.
        #expect(restarted.takeRestoredSelection() == nil)
    }

    @Test func givesUpOnAPullRequestNoListShowsAfterLoading() async throws {
        let defaults = try #require(UserDefaults(suiteName: "InboxRestoreTests-\(UUID().uuidString)"))
        model(defaults).rememberSelection(PullRequestID(owner: "acme", repository: "gone", number: 1))
        let restarted = model(defaults)
        await restarted.refresh()
        #expect(restarted.takeRestoredSelection() == nil)
        #expect(restarted.restoredSelection == nil)
    }

    @Test func aSelectionMadeByTheReviewerReplacesTheOneToRestore() throws {
        let defaults = try #require(UserDefaults(suiteName: "InboxRestoreTests-\(UUID().uuidString)"))
        model(defaults).rememberSelection(PullRequestID(owner: "acme", repository: "billing", number: 1))
        let restarted = model(defaults)
        restarted.rememberSelection(PullRequestID(owner: "acme", repository: "billing", number: 2))
        #expect(restarted.restoredSelection == nil)
        #expect(model(defaults).restoredSelection?.number == 2)
    }
}
