import Foundation
import SylvraCore
import Testing

@testable import FeatureInbox

struct InboxTodoListTests {
    private func pr(_ number: Int, title: String = "t") -> PullRequestSummary {
        PullRequestSummary(
            id: PullRequestID(owner: "o", repository: "r", number: number), title: title,
            author: UserRef(login: "a"), createdAt: .distantPast, updatedAt: .distantPast, additions: 1,
            deletions: 0, headRefName: "h\(number)", baseRefName: "main")
    }

    private func numbers(_ list: InboxTodoList) -> [Int] { list.ids.map(\.number) }

    @Test func addsOnceAtTheEndAndRemoves() {
        var list = InboxTodoList()
        list.add(pr(1))
        list.add(pr(2))
        list.add(pr(1))
        #expect(numbers(list) == [1, 2])
        list.remove(pr(1).id)
        #expect(numbers(list) == [2])
    }

    @Test func reordersByDragAndByStep() {
        var list = InboxTodoList([pr(1), pr(2), pr(3)])
        list.move(fromOffsets: [2], toOffset: 0)
        #expect(numbers(list) == [3, 1, 2])
        list.move(pr(3).id, by: 1)
        #expect(numbers(list) == [1, 3, 2])
        list.move(pr(2).id, by: -Int.max / 2)
        #expect(numbers(list) == [2, 1, 3])
        list.move(pr(3).id, by: 5)
        #expect(numbers(list) == [2, 1, 3])
    }

    @Test func keepsTheLatestSummaries() {
        var list = InboxTodoList([pr(1, title: "old"), pr(2, title: "gone")])
        let changed = list.update { $0.number == 1 ? pr(1, title: "new") : nil }
        #expect(changed)
        #expect(list.entries.map(\.title) == ["new", "gone"])
        #expect(!list.update { $0.number == 1 ? pr(1, title: "new") : nil })
    }
}

@MainActor
struct InboxTodoModelTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "InboxTodoTests-\(UUID().uuidString)"))
    }

    @Test func todosLeaveTheirSectionAndComeBackWhenDone() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader())
        await model.refresh()
        let first = try #require(model.snapshot.pullRequests(in: .requestedFromMe).first)
        model.addTodo(first)
        #expect(model.isTodo(first.id))
        #expect(model.visibleTodos.map(\.id) == [first.id])
        #expect(!model.visibleSections.flatMap(\.pullRequests).contains { $0.id == first.id })

        model.removeTodo(first.id)
        #expect(model.visibleTodos.isEmpty)
        #expect(model.visibleSections.first { $0.section == .requestedFromMe }?.pullRequests.contains(first) == true)
    }

    @Test func persistsTheOrder() async throws {
        let defaults = try defaults()
        let model = InboxScreenModel(loader: DemoInboxLoader(), defaults: defaults)
        await model.refresh()
        let pullRequests = Array(model.snapshot.pullRequests(in: .myTeams).prefix(3))
        pullRequests.forEach(model.addTodo)
        model.moveTodos(fromOffsets: [2], toOffset: 0)

        let restored = InboxScreenModel(loader: DemoInboxLoader(), defaults: defaults)
        let expected = [pullRequests[2], pullRequests[0], pullRequests[1]].map(\.id)
        #expect(restored.todos.ids == expected)
        // Listed and selectable before the inbox has loaded.
        #expect(restored.visibleTodos.map(\.id) == expected)
        #expect(restored.summary(for: pullRequests[2].id) != nil)
    }

    @Test func searchFiltersButFiltersDont() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader())
        await model.refresh()
        let pullRequest = try #require(model.snapshot.pullRequests(in: .myTeams).first)
        model.addTodo(pullRequest)
        model.updatePreferences { $0.hideAuthor(pullRequest.author.login) }
        #expect(model.visibleTodos.map(\.id) == [pullRequest.id])
        model.searchText = "zzz-no-match"
        #expect(model.visibleTodos.isEmpty)
    }

    @Test func staysVisibleInARepositoryWithoutDuplicates() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        await model.refresh()
        model.openRepository(InboxRepository(owner: "acme", name: "billing"))
        await model.browser?.load(matching: "", excludingAuthors: [])
        let pullRequest = try #require(model.browserGroups.first?.pullRequests.first)
        model.addTodo(pullRequest)
        #expect(model.visibleTodos.map(\.id) == [pullRequest.id])
        #expect(!model.browserGroups.flatMap(\.pullRequests).contains { $0.id == pullRequest.id })
    }

    @Test func marksClosedTodos() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader())
        await model.refresh()
        let closed = try #require(model.snapshot.pullRequests(in: .recentlyClosed).first)
        let open = try #require(model.snapshot.pullRequests(in: .myTeams).first)
        #expect(model.isClosed(closed.id))
        #expect(!model.isClosed(open.id))
    }
}

/// Links pasted or dropped on the inbox go on the to-do list.
@MainActor
struct InboxLinkTodoTests {
    @Test func linkedPullRequestsGoOnTheToDoListWhateverTheirState() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        await model.refresh()
        let closed = try #require(
            DemoRepositoryPullRequestLoader.closedPullRequests(in: InboxRepository(owner: "acme", name: "billing"))
                .first)
        let message = "Kannst du das reviewen? https://github.com/\(closed.id.owner)/billing/pull/\(closed.id.number)"
        let first = await model.addTodos(linkedIn: message)
        #expect(first == closed.id)
        #expect(model.isTodo(closed.id))
        #expect(model.linkStatus == nil)
    }

    @Test func unknownPullRequestsAreReported() async {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        #expect(await model.addTodos(linkedIn: "https://github.com/acme/billing/pull/99999") == nil)
        #expect(model.linkStatus == .failed("Not found on GitHub: acme/billing#99999"))
        #expect(await model.addTodos(linkedIn: "no link here") == nil)
        #expect(model.linkStatus == .failed("No links to pull requests on the clipboard"))
    }

    /// GitHub ignores the case of owner and repository: the to-do opened is the one GitHub names.
    @Test func aLinkInAnotherCaseOpensThePullRequestAsGitHubNamesIt() async {
        let canonical = PullRequestID(owner: "acme", repository: "billing", number: 7)
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: CaseInsensitiveLoader())
        let first = await model.addTodos(linkedIn: "https://github.com/Acme/Billing/pull/7")
        #expect(first == canonical)
        #expect(model.isTodo(canonical))
    }

    @Test func aLinkInTheSearchFindsItsPullRequestInAnyCase() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader())
        await model.refresh()
        let target = try #require(model.visibleSections.first?.pullRequests.first)
        let id = target.id
        model.searchText =
            "Bitte reviewen: https://github.com/\(id.owner.uppercased())/\(id.repository)/pull/\(id.number)\n"
        #expect(model.visibleSections.flatMap(\.pullRequests).map(\.id) == [id])
    }
}

/// Finds any pull request, named in lowercase as GitHub would.
private struct CaseInsensitiveLoader: RepositoryPullRequestLoading {
    func openPullRequestCounts(for repositories: [InboxRepository]) async throws -> [String: Int] { [:] }

    func loadPullRequests(_ query: PullRequestQuery, after cursor: String?) async throws -> RepositoryPullRequestPage {
        RepositoryPullRequestPage(pullRequests: [], totalCount: 0, nextCursor: nil)
    }

    func pullRequest(_ id: PullRequestID) async throws -> PullRequestSummary? {
        PullRequestSummary(
            id: PullRequestID(owner: id.owner.lowercased(), repository: id.repository.lowercased(), number: id.number),
            title: "t", author: UserRef(login: "a"), createdAt: .distantPast, updatedAt: .distantPast, additions: 1,
            deletions: 0, headRefName: "h", baseRefName: "main")
    }
}
