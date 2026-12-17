import Foundation
import Testing

@testable import FeatureAIReview

struct AIWritingStyleTests {
    /// German findings said "Vertrag" for a contract: every prompt keeps the terms English and asks for plain
    /// controlled language (ASD-STE100).
    @Test func everyPromptKeepsTheTermsAndAsksForPlainLanguage() {
        let review = ReviewRequest(
            pullRequestTitle: "Add export", pullRequestBody: "", shard: ShardPlanner.Shard(name: "All", files: []),
            repositoryContext: [], history: [], model: "opus", effort: "high", language: "German",
            workingDirectory: nil
        ).prompt
        let chat = ClaudeCodeProvider.chatSystemPrompt(language: "German")
        for prompt in [review, chat] {
            #expect(prompt.contains("Write in German"))
            #expect(prompt.contains("ASD-STE100"))
            #expect(prompt.contains("do not translate them (for example contract"))
        }
        // The reviewer's own comment keeps its voice: only the terms rule.
        let rewrite = CommentRewriter.prompt(for: "Der Vertrag bricht.", language: "German", style: .translate)
        #expect(rewrite.contains("do not translate them"))
        #expect(!rewrite.contains("ASD-STE100"))
    }
}
