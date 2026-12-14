import Foundation

/// Something the reviewer gave a chat to read besides the pull request: a file (copied for the chat) or a
/// repository (checked out at its default branch by Sylvra). The agent reads it with its read-only tools.
public struct ChatAttachment: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable, Equatable { case file, repository }

    public let id = UUID()
    public let kind: Kind
    /// `spec.pdf`, `acme/shared-kit`.
    public let title: String
    /// The file's copy, or the repository's checkout.
    public var url: URL
    /// `main at 4f2c9e1` for a repository.
    public var detail: String?

    public init(kind: Kind, title: String, url: URL, detail: String? = nil) {
        self.kind = kind
        self.title = title
        self.url = url
        self.detail = detail
    }

    /// The folder the agent is given (`--add-dir`): a file's own folder for the chat, a repository's checkout.
    var directory: URL { kind == .file ? url.deletingLastPathComponent() : url }

    /// How the agent learns about it, with the path to read.
    var promptLine: String {
        switch kind {
        case .file: "- File \(title): \(url.path)"
        case .repository:
            "- Repository \(title) (\(detail ?? "default branch"), a read-only checkout, not the pull request): "
                + url.path
        }
    }

    /// `owner/repo` from what the reviewer typed: `acme/kit`, a GitHub URL (`https://github.com/acme/kit/…`,
    /// `.git`) or an SSH remote (`git@github.com:acme/kit.git`).
    public static func repositoryName(from text: String) -> (owner: String, repository: String)? {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "git@github.com:", "github.com/", "www.github.com/"]
        where rest.lowercased().hasPrefix(prefix) {
            rest = String(rest.dropFirst(prefix.count))
        }
        let parts = rest.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let owner = parts[0]
        var repository = parts[1]
        if repository.hasSuffix(".git") { repository = String(repository.dropLast(4)) }
        let allowed = { (name: String) in
            !name.isEmpty && !name.hasPrefix(".") && !name.hasPrefix("-")
                && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
        }
        guard allowed(owner), allowed(repository) else { return nil }
        return (owner, repository)
    }
}

/// A repository checked out for a chat to read (provided by the app, see `AIChatModel.contextRepository`).
public struct ContextRepository: Sendable, Equatable {
    public let worktree: URL
    public let branch: String
    public let revision: String

    public init(worktree: URL, branch: String, revision: String) {
        self.worktree = worktree
        self.branch = branch
        self.revision = revision
    }
}
