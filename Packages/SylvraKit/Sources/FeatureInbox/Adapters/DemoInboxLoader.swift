import Foundation
import SylvraCore

/// Fixture data for screenshots, previews and the `--demo` launch argument.
public struct DemoInboxLoader: InboxLoading {
    public init() {}

    public func loadInbox(scope: InboxScope) async throws -> InboxSnapshot {
        var sections = Self.sections
        for section in InboxSection.allCases where section.followsScope && !scope.isAll {
            sections[section] = sections[section]?.filter {
                scope.contains(owner: $0.id.owner, name: $0.id.repository)
            }
        }
        return InboxSnapshot(sections: InboxStacks.annotate(sections, native: Self.stacks), viewerLogin: "mduu")
    }

    /// "Add invoice export" and "Email invoices as CSV attachments" form a GitHub stack.
    static let stacks: [PullRequestID: StackMembership] = [
        PullRequestID(owner: "acme", repository: "billing", number: 1234): StackMembership(
            id: "github:demo", position: 1, size: 2),
        PullRequestID(owner: "acme", repository: "billing", number: 1238): StackMembership(
            id: "github:demo", position: 2, size: 2),
    ]

    public static let sections: [InboxSection: [PullRequestSummary]] = [
        .requestedFromMe: [
            pr(
                "billing", 1234, "Add invoice export", "lkeller", "Lena Keller", hoursAgo: 2, 182, 41, .success,
                .reviewRequired),
            pr(
                "payments", 881,
                "Retry failed webhooks with exponential backoff and move permanent failures to a dead-letter queue",
                "jmeier", "Jonas Meier", hoursAgo: 5, 64, 12,
                .pending),
            pr(
                "billing", 1238, "Email invoices as CSV attachments", "lkeller", "Lena Keller", hoursAgo: 6, 64, 9,
                .success),
        ],
        .myTeams: [
            pr("identity", 412, "Migrate auth to passkeys", "srossi", "Sara Rossi", hoursAgo: 26, 930, 610, .failure),
            pr("ios-app", 2201, "Bump SwiftLint to 0.65", "dbrunner", "David Brunner", hoursAgo: 30, 3, 3, .success),
            pr(
                "payments", 902, "Update dependency stripe to v14", "dg-renovate", "Renovate", hoursAgo: 40, 12, 9,
                .success),
            pr(
                "catalog", 77, "Cache product images on disk", "anovak", "Ana Novak", hoursAgo: 52, 210, 18, .success,
                draft: true),
        ],
        .involved: [
            pr(
                "billing", 1229, "Split pricing module", "twagner", "Tim Wagner", hoursAgo: 75, 420, 388, .success,
                .approved, respondedHoursAgo: 20)
        ],
        .myPullRequests: [
            pr(
                "billing", 1240, "Feature flags for exports", "mduu", "Marc Dürst", hoursAgo: 8, 96, 20, .success,
                .changesRequested)
        ],
        .recentlyClosed: [
            pr(
                "billing", 812, "Fix VAT rounding", "lkeller", "Lena Keller", hoursAgo: 120, 34, 12, .success,
                .approved,
                state: .merged)
        ],
    ]

    // swiftlint:disable:next function_parameter_count
    static func pr(
        _ repository: String,
        _ number: Int,
        _ title: String,
        _ login: String,
        _ name: String,
        hoursAgo: Double,
        _ additions: Int,
        _ deletions: Int,
        _ checks: CheckState,
        _ review: ReviewDecision = .reviewRequired,
        draft: Bool = false,
        respondedHoursAgo: Double? = nil,
        state: PullRequestListState = .open
    ) -> PullRequestSummary {
        let updated = Date.now.addingTimeInterval(-hoursAgo * 3600)
        // The reviewer's last comment; others were last active at `updated`.
        let activity = respondedHoursAgo.map {
            ViewerActivity(lastActionAt: Date.now.addingTimeInterval(-$0 * 3600), othersLastActivityAt: updated)
        }
        var summary = PullRequestSummary(
            id: PullRequestID(owner: "acme", repository: repository, number: number),
            title: title,
            author: UserRef(login: login, name: name),
            url: URL(string: "https://github.com/acme/\(repository)/pull/\(number)"),
            isDraft: draft,
            createdAt: updated.addingTimeInterval(-86_400),
            updatedAt: updated,
            additions: additions,
            deletions: deletions,
            headRefName: "feature/\(title.lowercased().split(separator: " ").prefix(2).joined(separator: "-"))",
            baseRefName: "main",
            checkState: checks,
            reviewDecision: review,
            mergeability: .mergeable,
            viewerActivity: activity,
            commentCount: (number * 7) % 13
        )
        summary.state = state
        return summary
    }
}

/// Fixture repository search for demo mode and previews.
public struct DemoRepositorySearcher: RepositorySearching {
    public init() {}

    public static let repositories: [InboxRepository] = [
        InboxRepository(owner: "acme", name: "billing", summary: "Invoices, pricing and VAT"),
        InboxRepository(owner: "acme", name: "billing-legacy", summary: "Old billing system (read-only)"),
        InboxRepository(owner: "acme", name: "payments", summary: "Payment providers and webhooks"),
        InboxRepository(owner: "acme", name: "identity", summary: "Sign-in, passkeys and sessions"),
        InboxRepository(owner: "acme", name: "catalog", summary: "Products, images and search"),
        InboxRepository(owner: "acme", name: "ios-app", summary: "The iOS app"),
    ]

    public func searchRepositories(matching text: String) async throws -> [InboxRepository] {
        let words = text.split(separator: " ").filter { !$0.contains(":") }
        return Self.repositories.filter { repository in
            words.allSatisfy { repository.fullName.localizedCaseInsensitiveContains($0) }
        }
    }
}

/// Fixture pull requests per repository for demo mode, open and closed (paged like GitHub).
public struct DemoRepositoryPullRequestLoader: RepositoryPullRequestLoading {
    private let pageSize: Int

    public init(pageSize: Int = 15) {
        self.pageSize = pageSize
    }

    static let openCounts = ["billing": 38, "payments": 12, "identity": 6, "catalog": 5, "ios-app": 9]

    private static let titles = [
        "Refactor tax calculation", "Add retry to export job", "Update dependency swift-nio to v2.80",
        "Fix flaky invoice test", "Remove legacy PDF renderer", "Log export duration", "Translate emails to French",
        "Speed up customer lookup", "Use new pricing API", "Clean up feature flags",
    ]
    private static let people = [
        ("lkeller", "Lena Keller"), ("twagner", "Tim Wagner"), ("dg-renovate", "Renovate"), ("srossi", "Sara Rossi"),
        ("mduu", "Marc Dürst"), ("anovak", "Ana Novak"),
    ]

    public func openPullRequestCounts(for repositories: [InboxRepository]) async throws -> [String: Int] {
        Dictionary(uniqueKeysWithValues: repositories.map { ($0.id, Self.openCounts[$0.name] ?? 0) })
    }

    public func loadPullRequests(_ query: PullRequestQuery, after cursor: String?) async throws
        -> RepositoryPullRequestPage
    {
        let repositories = query.repositories.isEmpty ? DemoRepositorySearcher.repositories : query.repositories
        // Qualifiers such as `closed:>=2026-12-15` are GitHub's to evaluate; the demo matches the words.
        let words = query.text.split(separator: " ").filter { !$0.contains(":") }.joined(separator: " ")
        let all = repositories.flatMap { repository in
            switch query.state {
            case .open: Self.pullRequests(in: repository)
            case .closed: Self.closedPullRequests(in: repository)
            case .all: Self.pullRequests(in: repository) + Self.closedPullRequests(in: repository)
            }
        }
        .filter { pullRequest in
            !query.excludedAuthors.contains(pullRequest.author.login.lowercased())
                && (words.isEmpty || pullRequest.title.localizedCaseInsensitiveContains(words))
        }
        .sorted { $0.updatedAt > $1.updatedAt }
        let start = cursor.flatMap(Int.init) ?? 0
        let end = min(start + pageSize, all.count)
        return RepositoryPullRequestPage(
            pullRequests: Array(all[start..<end]), totalCount: all.count, nextCursor: end < all.count ? "\(end)" : nil)
    }

    public func pullRequest(_ id: PullRequestID) async throws -> PullRequestSummary? {
        let repository = InboxRepository(owner: id.owner, name: id.repository)
        return (Self.pullRequests(in: repository) + Self.closedPullRequests(in: repository)).first { $0.id == id }
    }

    /// Merged (three in four) and closed pull requests of the last weeks, after *Fix VAT rounding* in billing.
    static func closedPullRequests(in repository: InboxRepository) -> [PullRequestSummary] {
        let recent = DemoInboxLoader.sections[.recentlyClosed, default: []].filter {
            $0.id.repository == repository.name
        }
        let count = (openCounts[repository.name] ?? 0) / 2
        let generated = (0..<count).map { index in
            let person = people[(index + 2) % people.count]
            let hoursAgo = Double(200 + index * 31)
            return DemoInboxLoader.pr(
                repository.name, 1100 - index * 5, titles[(index + 3) % titles.count], person.0, person.1,
                hoursAgo: hoursAgo, 15 + index * 23 % 300, index * 11 % 70, .success, .approved,
                state: index % 4 == 3 ? .closed : .merged)
        }
        return (recent + generated).sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Every sixth generated PR waits on others (the reviewer responded after the last activity), the one
    /// three later has new activity after the reviewer's comment.
    static func respondedHoursAgo(index: Int, hoursAgo: Double) -> Double? {
        switch index % 6 {
        case 1: max(hoursAgo - 4, 1)
        case 4: hoursAgo + 6
        default: nil
        }
    }

    static func pullRequests(in repository: InboxRepository) -> [PullRequestSummary] {
        let known = DemoInboxLoader.sections.values.joined().filter {
            $0.id.repository == repository.name && $0.id.number != 812
        }
        let count = max((openCounts[repository.name] ?? 0) - known.count, 0)
        let generated = (0..<count).map { index in
            let person = people[index % people.count]
            let isDraft = index % 7 == 3
            return DemoInboxLoader.pr(
                repository.name, 1299 - index * 3, titles[index % titles.count], person.0, person.1,
                hoursAgo: Double(10 + index * 9), 20 + index * 17 % 400, index * 7 % 90,
                index % 5 == 2 ? .failure : .success, index % 4 == 0 ? .approved : .reviewRequired, draft: isDraft,
                respondedHoursAgo: Self.respondedHoursAgo(index: index, hoursAgo: Double(10 + index * 9)))
        }
        return (Array(known) + generated).sorted { $0.updatedAt > $1.updatedAt }
    }
}
