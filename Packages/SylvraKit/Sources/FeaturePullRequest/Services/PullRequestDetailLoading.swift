import SylvraCore

/// Loads the full details of one pull request.
public protocol PullRequestDetailLoading: Sendable {
    func loadDetail(for id: PullRequestID) async throws -> PullRequestDetail
    /// The summary and annotations of one check run (loaded when the reviewer opens it).
    func loadCheckReport(nodeID: String) async throws -> CheckReport
    /// The stack the pull request belongs to (`nil`: none). Loaded after the details; failing is no reason to
    /// fail them.
    func loadStack(for detail: PullRequestDetail) async throws -> StackStatus?
}

extension PullRequestDetailLoading {
    public func loadCheckReport(nodeID: String) async throws -> CheckReport { CheckReport() }
    public func loadStack(for detail: PullRequestDetail) async throws -> StackStatus? { nil }
}

/// Merges a pull request on GitHub — only ever on the user's click.
public protocol PullRequestMerging: Sendable {
    /// Merges now. `expectedHeadSHA`: the head the user saw; GitHub refuses when it moved.
    func merge(
        _ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice, expectedHeadSHA: String
    ) async throws
    /// Lets GitHub merge once reviews and checks are through.
    func enableAutoMerge(_ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice) async throws
    func disableAutoMerge(_ options: MergeOptions) async throws
}
