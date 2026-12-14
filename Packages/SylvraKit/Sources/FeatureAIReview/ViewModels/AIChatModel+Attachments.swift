import Foundation
import SylvraCore

/// Files and repositories a chat reads besides the pull request (see specs/ux.md §10). Nothing is uploaded or
/// posted: files are copied to a folder of the chat, repositories checked out by Sylvra, and the agent reads them
/// with its read-only tools.
extension AIChatModel {
    /// Larger files are refused (the agent reads them in full).
    nonisolated static let maxAttachmentSize = 25 * 1024 * 1024

    public func attachments(for id: PullRequestID?) -> [ChatAttachment] {
        id.flatMap(activeChat(for:))?.attachments ?? []
    }

    /// The checkouts of attached repositories in all chats (the worktree cleanup keeps them).
    public var attachedRepositoryDirectories: [URL] {
        chats.values.flatMap { $0 }.flatMap(\.attachments).filter { $0.kind == .repository }.map(\.url)
    }

    /// Copies files into the active chat's folder and attaches them (folders and very large files are refused).
    public func attachFiles(_ urls: [URL], for id: PullRequestID) async {
        var chat = ensureActiveChat(for: id)
        let folder = Self.attachmentFolder(for: chat.id)
        let copied = await Task.detached { urls.map { Self.copy($0, into: folder) } }.value
        chat = chats[id]?.first(where: { $0.id == chat.id }) ?? chat
        var failures: [String] = []
        for result in copied {
            switch result {
            case .success(let copy):
                chat.attachments.append(ChatAttachment(kind: .file, title: copy.lastPathComponent, url: copy))
            case .failure(let failure): failures.append(failure.message)
            }
        }
        update(chat, in: id)
        attachmentError = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    /// Checks `owner/repo` (or a GitHub URL) out at its default branch and attaches it to the active chat.
    public func attachRepository(_ text: String, for id: PullRequestID) async {
        guard let contextRepository else { return }
        guard let (owner, name) = ChatAttachment.repositoryName(from: text) else {
            attachmentError = String(localized: "Not a repository: “\(text)”. Use owner/name or a GitHub link.")
            return
        }
        let title = "\(owner)/\(name)"
        let chatID = ensureActiveChat(for: id).id
        if attachments(for: id).contains(where: { $0.kind == .repository && $0.title == title }) { return }
        preparingRepository = title
        attachmentError = nil
        defer { preparingRepository = nil }
        do {
            let checkout = try await contextRepository(owner, name, true)
            guard var chat = chats[id]?.first(where: { $0.id == chatID }) else { return }
            chat.attachments.append(
                ChatAttachment(kind: .repository, title: title, url: checkout.worktree, detail: Self.detail(checkout)))
            update(chat, in: id)
        } catch {
            attachmentError = String(localized: "Couldn't check out \(title): \(error.localizedDescription)")
        }
    }

    public func removeAttachment(_ attachmentID: ChatAttachment.ID, for id: PullRequestID) {
        guard var chat = activeChat(for: id), let index = chat.attachments.firstIndex(where: { $0.id == attachmentID })
        else { return }
        let removed = chat.attachments.remove(at: index)
        if removed.kind == .file { try? FileManager.default.removeItem(at: removed.url) }
        update(chat, in: id)
    }

    /// The folders the agent may read for this chat; repositories are checked out again if the cleanup removed
    /// them meanwhile (and their use is recorded, so they stay).
    func attachmentDirectories(of chat: Chat) async -> [URL] {
        var directories: [URL] = []
        for attachment in chat.attachments {
            if attachment.kind == .repository, let contextRepository,
                let (owner, name) = ChatAttachment.repositoryName(from: attachment.title),
                let checkout = try? await contextRepository(owner, name, false)
            {
                directories.append(checkout.worktree)
            } else {
                directories.append(attachment.directory)
            }
        }
        var seen = Set<String>()
        return directories.filter { seen.insert($0.path).inserted }
    }

    func markAnnounced(_ ids: [ChatAttachment.ID], in chatID: Chat.ID, for id: PullRequestID) {
        guard var chat = chats[id]?.first(where: { $0.id == chatID }) else { return }
        chat.announced.formUnion(ids)
        update(chat, in: id)
    }

    /// Tells the agent about attachments new in this chat.
    static func attachmentNote(_ attachments: [ChatAttachment]) -> String {
        guard !attachments.isEmpty else { return "" }
        return "\n\n(Attached to this chat — read them with your tools when they help:\n"
            + attachments.map(\.promptLine).joined(separator: "\n") + ")"
    }

    static func detail(_ checkout: ContextRepository) -> String {
        "\(checkout.branch) at \(checkout.revision.prefix(7))"
    }

    /// Deletes the file copies of chats that are gone (`reset`), or of all chats (`nil`: at launch, chats aren't
    /// kept across launches).
    nonisolated static func removeAttachmentCopies(of chatIDs: [UUID]?) {
        let root = FileManager.default.temporaryDirectory.appending(path: "Sylvra-chat", directoryHint: .isDirectory)
        guard let chatIDs else {
            try? FileManager.default.removeItem(at: root)
            return
        }
        for chatID in chatIDs { try? FileManager.default.removeItem(at: attachmentFolder(for: chatID)) }
    }

    /// At launch: copies left by an earlier run.
    public static func removeLeftoverAttachments() {
        removeAttachmentCopies(of: nil)
    }

    /// `…/Sylvra-chat/<chat>/` in the temporary folder: only this chat's files are given to the agent.
    nonisolated static func attachmentFolder(for chatID: UUID) -> URL {
        FileManager.default.temporaryDirectory.appending(
            path: "Sylvra-chat/\(chatID.uuidString)", directoryHint: .isDirectory)
    }

    struct AttachmentFailure: Error {
        let message: String
    }

    /// A copy of the file (links resolved) in `folder`, renamed if the name is taken.
    nonisolated static func copy(_ url: URL, into folder: URL) -> Result<URL, AttachmentFailure> {
        let manager = FileManager.default
        let source = url.resolvingSymlinksInPath()
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let values = try? source.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        guard values?.isDirectory != true else {
            return .failure(
                AttachmentFailure(message: String(localized: "\(url.lastPathComponent) is a folder: attach files.")))
        }
        guard (values?.fileSize ?? 0) <= maxAttachmentSize else {
            return .failure(
                AttachmentFailure(message: String(localized: "\(url.lastPathComponent) is larger than 25 MB.")))
        }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            var target = folder.appending(path: source.lastPathComponent)
            var number = 2
            while manager.fileExists(atPath: target.path) {
                let base = source.deletingPathExtension().lastPathComponent
                let suffix = source.pathExtension.isEmpty ? "" : ".\(source.pathExtension)"
                target = folder.appending(path: "\(base) \(number)\(suffix)")
                number += 1
            }
            try manager.copyItem(at: source, to: target)
            return .success(target)
        } catch {
            return .failure(
                AttachmentFailure(
                    message: String(
                        localized: "Couldn't attach \(url.lastPathComponent): \(error.localizedDescription)")))
        }
    }
}
