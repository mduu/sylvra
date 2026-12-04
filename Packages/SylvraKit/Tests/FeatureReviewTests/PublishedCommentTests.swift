import Foundation
import SylvraCore
import Testing

@testable import FeatureReview

/// A comment the app writes (the AI review's rating) is added once and updated by later reviews.
@MainActor
struct PublishedCommentTests {
    let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    @Test func addsTheCommentOnceThenUpdatesIt() async throws {
        let service = DemoConversationService()
        let model = ConversationModel(service: service)
        let before = try await service.loadConversation(for: id).entries.count
        _ = try await model.publish("<!-- m -->\nfirst", marker: "<!-- m -->", on: id)
        _ = try await model.publish("<!-- m -->\nsecond", marker: "<!-- m -->", on: id)
        let entries = try await service.loadConversation(for: id).entries
        #expect(entries.count == before + 1)
        #expect(entries.last?.comment.body == "<!-- m -->\nsecond")
    }
}
