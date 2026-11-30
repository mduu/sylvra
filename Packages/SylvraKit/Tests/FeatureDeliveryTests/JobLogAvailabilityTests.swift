import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureDelivery

/// Answers with the demo delivery; GitHub has no job logs (as while a job runs).
private final class DemoWithoutLogs: DeliveryLoading, @unchecked Sendable {
    func loadDelivery(for id: PullRequestID) async throws -> Delivery? { DemoDeliveryLoader.delivery(for: id) }
    func approve(_ approval: DeliveryStage.Approval) async throws {}
    func loadLog(jobID: Int, in id: PullRequestID) async throws -> String { throw JobLogNotAvailable() }
}

/// Answers every request with a 404, as GitHub's log link does while a job runs ("BlobNotFound").
private struct NotFoundTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(
            url: request.url ?? URL(fileURLWithPath: "/"), statusCode: 404, httpVersion: nil, headerFields: nil)
        return (Data("BlobNotFound The specified blob does not exist.".utf8), response ?? HTTPURLResponse())
    }
}

private struct Token: GitHubTokenProviding {
    func token() async throws -> String? { "secret" }
}

@MainActor
struct JobLogAvailabilityTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 812)

    private func jobNumber(_ name: String, in model: DeliveryModel) throws -> Int {
        try #require(model.delivery(for: id)?.stages.flatMap(\.jobs).first { $0.id == name }?.jobID)
    }

    /// Regression: a running job's log showed GitHub's 404 "BlobNotFound" as an error.
    @Test func aRunningJobWithoutALogYetIsPendingNotFailed() async throws {
        let model = DeliveryModel(loader: DemoWithoutLogs())
        await model.load(id)
        let running = try jobNumber("Deploy test", in: model)
        await model.loadLog(running, of: id)
        #expect(model.logs[running] == .pending)
    }

    @Test func aFinishedJobWithoutALogIsAnError() async throws {
        let model = DeliveryModel(loader: DemoWithoutLogs())
        await model.load(id)
        let finished = try jobNumber("Deploy dev", in: model)
        await model.loadLog(finished, of: id)
        guard case .failed = model.logs[finished] else {
            Issue.record("expected an error, got \(String(describing: model.logs[finished]))")
            return
        }
    }

    @Test func gitHubsNotFoundMeansNoLog() async {
        let loader = GitHubDeliveryLoader(
            client: GitHubClient(tokenProvider: Token(), transport: NotFoundTransport(), retryDelays: []))
        await #expect(throws: JobLogNotAvailable.self) {
            _ = try await loader.loadLog(jobID: 1, in: id)
        }
    }
}
