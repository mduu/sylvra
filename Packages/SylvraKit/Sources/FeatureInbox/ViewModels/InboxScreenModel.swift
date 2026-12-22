import Foundation
import Observation
import Platform
import SylvraCore

/// State of the inbox screen.
@MainActor
@Observable
public final class InboxScreenModel {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public private(set) var snapshot = InboxSnapshot(sections: [:], loadedAt: .distantPast)
    /// Called after a refresh with pull requests where someone acted after the reviewer's last comment
    /// (wired by the app for notifications).
    @ObservationIgnored var linkedSearchCache: (query: String, ids: Set<String>)?
    @ObservationIgnored public var onNewActivity: (([PullRequestSummary]) -> Void)?
    /// Called after a refresh with what happened on the user's own pull requests (wired by the app for
    /// notifications).
    @ObservationIgnored public var onOwnPullRequestEvents: (([OwnPullRequestEvent]) -> Void)?
    /// A merged pull request's delivery in short (wired by the app; read while rows render, so they update).
    @ObservationIgnored public var deliveryBadge: ((PullRequestID) -> DeliveryBadge?)?
    /// Where a pull request's branch is checked out on this Mac (wired by the app; `nil`: not checked out).
    @ObservationIgnored public var localCheckout: ((PullRequestSummary) -> InboxLocalCheckout?)?
    public private(set) var loadState: LoadState = .idle
    /// A refresh runs (manual or periodic); the refresh button shows a spinner meanwhile.
    public var isRefreshing: Bool { runningRefreshes > 0 }
    private var runningRefreshes = 0
    public var searchText = ""
    /// Repositories the broad sections search (persisted; empty = all).
    public private(set) var scope: InboxScope
    /// Filter preferences (persisted) and temporary quick filters.
    public internal(set) var filter = PullRequestFilter()
    /// Shows the sheet for choosing the inbox repositories.
    public var isChoosingRepositories = false

    private let loader: any InboxLoading
    private let cache: JSONCache?
    let defaults: UserDefaults?
    /// Repository search for the chooser; `nil` hides it.
    public let repositorySearcher: (any RepositorySearching)?
    /// Searches pull requests of repositories on GitHub; `nil` hides the repository list and the search of closed
    /// pull requests.
    public let repositoryLoader: (any RepositoryPullRequestLoading)?
    /// Open pull requests per repository (`InboxRepository.id`).
    public private(set) var repositoryCounts: [String: Int] = [:]
    /// The repository shown instead of the inbox (`nil` = inbox).
    public private(set) var browsedRepository: InboxRepository?
    /// All pull requests of the browsed repository (`nil` = inbox).
    public private(set) var browser: PullRequestSearchModel?
    /// Counts finished refreshes, also those that changed nothing (`snapshot` only changes with its content).
    public private(set) var completedRefreshes = 0
    /// What was closed or merged in the browsed repository in the last 7 days (below its open pull requests).
    public private(set) var browserRecentlyClosed: PullRequestSearchModel?
    /// The inbox repositories searched on GitHub: closed and merged pull requests, or ones named by number or
    /// link (see `gitHubSearchMode`).
    public private(set) var gitHubSearch: PullRequestSearchModel?

    private static let logger = SylvraLog.logger("inbox")
    static let scopeKey = "inbox.scope"
    static let filterKey = "inbox.filter"
    static let collapsedKey = "inbox.collapsedSections"
    static let todosKey = "inbox.todos"
    static let browsedKey = "inbox.browsedRepository"
    static let selectionKey = "inbox.selection"

    /// The pull request selected when Sylvra last quit: selected again once a list shows it (persisted).
    public internal(set) var restoredSelection: PullRequestID?
    /// A refresh from GitHub finished (the cached inbox shown at launch may be outdated).
    var hasRefreshed = false

    /// Pull requests the reviewer put on their to-do list, in their order (persisted).
    public internal(set) var todos = InboxTodoList()
    /// Pull request links pasted or dropped on the inbox, while they are looked up (or why that failed).
    public internal(set) var linkStatus: LinkStatus?

    /// Sidebar sections the user collapsed (section raw values and `repositories`; persisted).
    public private(set) var collapsedSections: Set<String> = []

    public func isExpanded(_ section: String) -> Bool { !collapsedSections.contains(section) }

    public func setExpanded(_ section: String, _ isExpanded: Bool) {
        if isExpanded { collapsedSections.remove(section) } else { collapsedSections.insert(section) }
        defaults?.set(Array(collapsedSections).sorted(), forKey: Self.collapsedKey)
    }

    /// - Parameters:
    ///   - cache: shows the last loaded inbox immediately at launch (`nil` in demo mode and tests).
    ///   - defaults: stores the chosen repositories (`nil` in tests: nothing is persisted).
    public init(
        loader: any InboxLoading, cache: JSONCache? = nil, repositorySearcher: (any RepositorySearching)? = nil,
        repositoryLoader: (any RepositoryPullRequestLoading)? = nil, defaults: UserDefaults? = nil
    ) {
        self.repositoryLoader = repositoryLoader
        self.loader = loader
        self.cache = cache
        self.repositorySearcher = repositorySearcher
        self.defaults = defaults
        scope =
            defaults?.data(forKey: Self.scopeKey).flatMap { try? JSONDecoder().decode(InboxScope.self, from: $0) }
            ?? .all
        collapsedSections = Set(defaults?.stringArray(forKey: Self.collapsedKey) ?? [])
        filter.preferences =
            defaults?.data(forKey: Self.filterKey).flatMap {
                try? JSONDecoder().decode(InboxFilterPreferences.self, from: $0)
            } ?? InboxFilterPreferences()
        todos =
            defaults?.data(forKey: Self.todosKey).flatMap { try? JSONDecoder().decode(InboxTodoList.self, from: $0) }
            ?? InboxTodoList()
        gitHubSearch = repositoryLoader.map { PullRequestSearchModel(repositories: scope.repositories, loader: $0) }
        // Back where the reviewer left off: the repository they browsed and the pull request they had open.
        if let repository = Self.decoded(InboxRepository.self, from: defaults, key: Self.browsedKey) {
            openRepository(repository)
        }
        restoredSelection = Self.decoded(PullRequestID.self, from: defaults, key: Self.selectionKey)
        if let cached = cache?.load(InboxSnapshot.self, key: "inbox") {
            snapshot = cached
            loadState = .loaded
        }
    }

    /// Sections with the PRs matching the current search; the layers of a stack stay together.
    /// Empty sections are hidden to keep the sidebar calm. Pull requests on the to-do list are listed there only.
    public var visibleSections: [(section: InboxSection, pullRequests: [PullRequestSummary])] {
        InboxSection.allCases.compactMap { section in
            let pullRequests = snapshot.pullRequests(in: section).filter {
                !todos.contains($0.id) && matchesSearch($0) && activeFilter.matches($0)
            }
            guard !pullRequests.isEmpty else { return nil }
            return (section, InboxStacks.grouped(Self.waitingLast(pullRequests, in: section)))
        }
    }

    /// Pull requests opened from elsewhere (another layer of a stack) that no section lists.
    private var opened: [PullRequestID: PullRequestSummary] = [:]

    /// The latest summary of a PR in any section.
    public func summary(for id: PullRequestID) -> PullRequestSummary? {
        latestSummary(for: id)
            ?? opened[id]
            ?? todos.entries.first { $0.id == id }
    }

    /// The freshest loaded summary: open sections before *Recently closed*, then the browsed repository.
    func latestSummary(for id: PullRequestID) -> PullRequestSummary? {
        InboxSection.allCases.lazy.flatMap { self.snapshot.pullRequests(in: $0) }.first { $0.id == id }
            ?? browser?.pullRequests.first { $0.id == id }
            ?? gitHubSearch?.pullRequests.first { $0.id == id }
    }

    func saveTodos() {
        if let data = try? JSONEncoder().encode(todos) { defaults?.set(data, forKey: Self.todosKey) }
    }

    /// Makes a pull request the inbox doesn't list selectable (e.g. the layer below in a stack).
    public func remember(_ pullRequest: PullRequestSummary) {
        opened[pullRequest.id] = pullRequest
    }

    public func refresh() async {
        runningRefreshes += 1
        defer { runningRefreshes -= 1 }
        if snapshot.isEmpty { loadState = .loading }
        do {
            let loaded = try await loader.loadInbox(scope: scope)
            let previous = snapshot
            // Unchanged results leave the list alone (no re-render while the reviewer scrolls).
            if !loaded.hasSameContent(as: previous) { snapshot = loaded }
            // The to-do list remembers the latest summaries for pull requests no section finds any more.
            if todos.update(with: latestSummary(for:)) { saveTodos() }
            if loadState != .loaded { loadState = .loaded }
            hasRefreshed = true
            completedRefreshes += 1
            cache?.saveInBackground(loaded, key: "inbox")
            let active = loaded.newActivity(comparedTo: previous)
            if !active.isEmpty { onNewActivity?(active) }
            let events = loaded.ownPullRequestEvents(comparedTo: previous)
            if !events.isEmpty { onOwnPullRequestEvents?(events) }
            await refreshRepositoryCounts()
        } catch is CancellationError {
            if snapshot.isEmpty { loadState = .idle }
        } catch {
            Self.logger.error("Loading the inbox failed: \(String(describing: error), privacy: .public)")
            loadState = .failed(Self.message(for: error))
        }
    }

    /// The refresh button: the inbox and, when shown, the browsed repository.
    public func refreshAll() async {
        guard !isRefreshing else { return }
        runningRefreshes += 1
        defer { runningRefreshes -= 1 }
        await refresh()
        if let browser {
            await browser.reload()
        } else if gitHubSearchMode != nil {
            await gitHubSearch?.reload()
        }
    }

    // MARK: - Repository browser

    public func openRepository(_ repository: InboxRepository) {
        guard let repositoryLoader else { return }
        searchText = ""
        browsedRepository = repository
        browser = PullRequestSearchModel(repositories: [repository], loader: repositoryLoader)
        browserRecentlyClosed = PullRequestSearchModel(repositories: [repository], loader: repositoryLoader)
        defaults?.set(try? JSONEncoder().encode(repository), forKey: Self.browsedKey)
    }

    public func closeRepository() {
        searchText = ""
        browsedRepository = nil
        browser = nil
        browserRecentlyClosed = nil
        defaults?.removeObject(forKey: Self.browsedKey)
    }

    private static func decoded<T: Decodable>(_ type: T.Type, from defaults: UserDefaults?, key: String) -> T? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Whether a row shows "waiting on others": the reviewer acted last. A personal review request always
    /// means work, even after an earlier comment.
    public nonisolated static func showsWaiting(_ pullRequest: PullRequestSummary, in section: InboxSection?) -> Bool {
        section != .requestedFromMe && pullRequest.isWaitingOnOthers
    }

    /// Pull requests waiting on others move to the end of their section (stable otherwise).
    nonisolated static func waitingLast(_ pullRequests: [PullRequestSummary], in section: InboxSection)
        -> [PullRequestSummary]
    {
        pullRequests.filter { !showsWaiting($0, in: section) } + pullRequests.filter { showsWaiting($0, in: section) }
    }

    /// Pull requests of the browsed repository the client-side filters hide.
    public var browserHiddenCount: Int {
        browser.map { $0.pullRequests.filter { !hidingFilter.matches($0) }.count } ?? 0
    }

    private func refreshRepositoryCounts() async {
        guard let repositoryLoader, !scope.isAll else { return }
        if let counts = try? await repositoryLoader.openPullRequestCounts(for: scope.repositories) {
            repositoryCounts = counts
        }
    }

    // MARK: - Filters

    var activeFilter: PullRequestFilter {
        var filter = filter
        filter.viewerLogin = snapshot.viewerLogin
        return filter
    }

    /// Pull requests the filters hide (shown as a hint, so an emptier list isn't confusing).
    public var hiddenCount: Int {
        snapshot.sections.values.joined().filter { matchesSearch($0) && !hidingFilter.matches($0) }.count
    }

    /// Authors of the loaded pull requests, for the author filter.
    public var authors: [String] {
        let pullRequests =
            browser?.pullRequests
            ?? (gitHubSearchMode == .replacesSections ? gitHubSearch?.pullRequests : nil)
            ?? Array(snapshot.sections.values.joined())
        return Array(Set(pullRequests.map(\.author.login))).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func toggle(_ quickFilter: QuickFilter) {
        if filter.quickFilters.contains(quickFilter) {
            filter.quickFilters.remove(quickFilter)
        } else {
            filter.quickFilters.insert(quickFilter)
        }
    }

    public func showOnly(author: String?) {
        filter.author = author
    }

    public func clearTemporaryFilters() {
        filter.quickFilters = []
        filter.author = nil
        filter.state = .open
        filter.revealsHidden = false
    }

    public func updatePreferences(_ change: (inout InboxFilterPreferences) -> Void) {
        change(&filter.preferences)
        if let data = try? JSONEncoder().encode(filter.preferences) { defaults?.set(data, forKey: Self.filterKey) }
    }

    // MARK: - Repositories

    public func addRepository(_ repository: InboxRepository) async {
        guard !scope.repositories.contains(repository) else { return }
        var repositories = scope.repositories + [repository]
        repositories.sort { $0.id < $1.id }
        await setScope(InboxScope(repositories: repositories))
    }

    public func removeRepository(_ repository: InboxRepository) async {
        await setScope(InboxScope(repositories: scope.repositories.filter { $0 != repository }))
    }

    /// Back to all repositories.
    public func showAllRepositories() async {
        await setScope(.all)
    }

    /// Repositories that appear in the current inbox but aren't chosen yet (suggestions for the chooser).
    public var suggestedRepositories: [InboxRepository] {
        var seen = Set(scope.repositories)
        return snapshot.sections.values.flatMap { $0 }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { InboxRepository(owner: $0.id.owner, name: $0.id.repository) }
            .filter { seen.insert($0).inserted }
    }

    private func setScope(_ newScope: InboxScope) async {
        guard newScope != scope else { return }
        scope = newScope
        gitHubSearch = repositoryLoader.map { PullRequestSearchModel(repositories: newScope.repositories, loader: $0) }
        if let data = try? JSONEncoder().encode(newScope) { defaults?.set(data, forKey: Self.scopeKey) }
        await refresh()
    }

    /// Refreshes periodically while the task is alive (cancelled with the view).
    public func keepRefreshing(every interval: Duration = .seconds(120)) async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: interval)
        }
    }

    private static func message(for error: any Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return String(describing: error)
    }
}
