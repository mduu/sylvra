import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// Files and repositories attached to a chat: copied or checked out, given to the agent as folders, announced once.
@MainActor
struct ChatAttachmentTests {
    let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    /// Records what the agent was asked.
    private final class Recorder: AgentProvider, @unchecked Sendable {
        let name = "Recorder"
        var requests: [ChatRequest] = []
        func detectVersion() async -> String? { nil }
        func review(_ request: ReviewRequest) async throws -> AgentReviewOutput { throw CancellationError() }
        func chat(_ request: ChatRequest) async throws -> ChatReply {
            requests.append(request)
            return ChatReply(text: "ok", sessionID: "s")
        }
    }

    @Test(arguments: [
        ("acme/shared-kit", "acme", "shared-kit"),
        ("https://github.com/acme/shared-kit/tree/main/Sources", "acme", "shared-kit"),
        ("github.com/acme/shared-kit.git", "acme", "shared-kit"),
        ("git@github.com:acme/shared-kit.git", "acme", "shared-kit"),
    ])
    func repositoryNamesAreReadFromWhatWasTyped(text: String, owner: String, repository: String) {
        let name = ChatAttachment.repositoryName(from: text)
        #expect(name?.owner == owner && name?.repository == repository)
    }

    @Test(arguments: ["acme", "acme/", "-x/kit", "acme/..", "acme/kit name"])
    func otherTextIsNoRepository(text: String) {
        #expect(ChatAttachment.repositoryName(from: text) == nil)
    }

    @Test func attachmentsAreGivenToTheAgentAndAnnouncedOnce() async throws {
        let recorder = Recorder()
        let chat = AIChatModel(
            provider: recorder, settings: { _ in ReviewSettings() }, prContext: { _ in "PR" }, workspace: { _ in nil })
        let kit = FileManager.default.temporaryDirectory.appending(path: "kit-\(UUID().uuidString)")
        chat.contextRepository = { _, _, _ in ContextRepository(worktree: kit, branch: "main", revision: "4f2c9e1a7b") }
        let file = FileManager.default.temporaryDirectory.appending(path: "spec-\(UUID().uuidString).md")
        try "# Spec".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }

        await chat.attachFiles([file], for: id)
        await chat.attachRepository("https://github.com/acme/shared-kit", for: id)
        await chat.attachRepository("acme/shared-kit", for: id)  // already attached
        let attachments = chat.attachments(for: id)
        #expect(attachments.map(\.title) == [file.lastPathComponent, "acme/shared-kit"])
        #expect(attachments.last?.detail == "main at 4f2c9e1")
        let copy = try #require(attachments.first?.url)
        #expect(copy != file && (try? String(contentsOf: copy, encoding: .utf8)) == "# Spec")
        #expect(chat.attachedRepositoryDirectories == [kit])

        await chat.send("What does the spec say?", for: id)
        await chat.send("And the kit?", for: id)
        #expect(recorder.requests.count == 2)
        #expect(recorder.requests[0].additionalDirectories == [copy.deletingLastPathComponent(), kit])
        #expect(recorder.requests[0].message.contains("- Repository acme/shared-kit (main at 4f2c9e1"))
        #expect(recorder.requests[0].message.contains(copy.path))
        #expect(!recorder.requests[1].message.contains("Attached to this chat"))
        #expect(recorder.requests[1].additionalDirectories.count == 2)

        chat.removeAttachment(try #require(attachments.first).id, for: id)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(chat.attachments(for: id).count == 1)
    }

    @Test func foldersAreRefused() async {
        let chat = AIChatModel(
            provider: Recorder(), settings: { _ in ReviewSettings() }, prContext: { _ in "PR" }, workspace: { _ in nil }
        )
        await chat.attachFiles([FileManager.default.temporaryDirectory], for: id)
        #expect(chat.attachments(for: id).isEmpty)
        #expect(chat.attachmentError?.contains("is a folder") == true)
    }

    @Test func chatsGiveTheAgentEveryFolderToRead() {
        let request = ChatRequest(
            message: "hi", sessionID: "s", model: "opus", language: "German",
            workingDirectory: URL(fileURLWithPath: "/w"), additionalDirectories: [URL(fileURLWithPath: "/kit")])
        let arguments = ClaudeCodeProvider.chatArguments(for: request)
        let index = arguments.firstIndex(of: "--add-dir") ?? 0
        #expect(Array(arguments[(index + 1)...(index + 2)]) == ["/w", "/kit"])
        #expect(arguments.last == "s")
    }
}
