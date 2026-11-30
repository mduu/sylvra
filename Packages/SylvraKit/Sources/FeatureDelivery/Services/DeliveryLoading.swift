import Foundation
import SylvraCore

/// Reads a merged pull request's way to production from GitHub and approves waiting deployments.
public protocol DeliveryLoading: Sendable {
    /// The delivery of a pull request; `nil` while it is not merged.
    func loadDelivery(for id: PullRequestID) async throws -> Delivery?
    /// Approves a deployment that waits for the signed-in user — only ever on their click.
    func approve(_ approval: DeliveryStage.Approval) async throws
    /// The whole log of a job (GitHub Actions' job number); throws `JobLogNotAvailable` when GitHub has none.
    func loadLog(jobID: Int, in id: PullRequestID) async throws -> String
}

/// GitHub has no log for a job: not yet while it runs (it archives the log once the job is done), or no longer.
public struct JobLogNotAvailable: Error, Equatable, Sendable, LocalizedError {
    public init() {}

    public var errorDescription: String? {
        String(localized: "GitHub has no log for this job; it keeps logs only for a limited time.")
    }
}

/// Checks a stage of a delivery with an AI agent (read-only; see specs/delivery.md §3).
public protocol DeliveryVerifying: Sendable {
    func verify(_ request: VerificationRequest) async throws -> StageVerification
}

/// What the Delivery tab needs to know about the pull request to ask for a verification.
public struct DeliveryPullRequestInfo: Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}
