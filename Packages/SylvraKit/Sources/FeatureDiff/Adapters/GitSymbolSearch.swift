import Foundation
import Platform
import SylvraCore

/// Finds a name with `git grep` in a Sylvra-managed checkout of the pull request (never the user's working
/// copy): whole words, text files only, at the head commit when the checkout has it.
public struct GitSymbolSearch: SymbolSearching {
    /// The checkout of a pull request (e.g. the review worktree); `nil`: none available.
    public typealias Workspace = @Sendable (PullRequestID) async throws -> URL?

    private let workspace: Workspace
    private let git: GitRunner
    /// Enough to choose from; a name used everywhere isn't worth listing in full.
    static let maxHits = 300

    public init(workspace: @escaping Workspace, git: GitRunner = GitRunner()) {
        self.workspace = workspace
        self.git = git
    }

    public func occurrences(of name: String, in pullRequest: PullRequestID, at headSHA: String?) async throws
        -> [SymbolHit]
    {
        guard let directory = try await workspace(pullRequest) else { return [] }
        let arguments = ["grep", "-n", "-I", "-w", "-F", "--no-color", "-e", name]
        if let headSHA, let output = try? await grep(arguments + [headSHA], in: directory) {
            return Array(SymbolNavigation.parseGrep(output, revision: headSHA).prefix(Self.maxHits))
        }
        let output = try await grep(arguments, in: directory)
        return Array(SymbolNavigation.parseGrep(output).prefix(Self.maxHits))
    }

    /// `git grep` ends with 1 and says nothing when nothing matches.
    private func grep(_ arguments: [String], in directory: URL) async throws -> String {
        do {
            return try await git.run(arguments, in: directory)
        } catch GitError.failed(_, let message) where message.isEmpty {
            return ""
        }
    }
}

/// Finds a name in files whose content at the head it can load, e.g. the demo pull request's.
public struct ContentSymbolSearch: SymbolSearching {
    public typealias Content =
        @Sendable (_ pullRequest: PullRequestID, _ path: String, _ head: String?) async throws
        -> String

    private let paths: [String]
    private let content: Content

    public init(paths: [String], content: @escaping Content) {
        self.paths = paths
        self.content = content
    }

    public func occurrences(of name: String, in pullRequest: PullRequestID, at headSHA: String?) async throws
        -> [SymbolHit]
    {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b"
        var hits: [SymbolHit] = []
        for path in paths {
            guard let text = try? await content(pullRequest, path, headSHA) else { continue }
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.range(of: pattern, options: .regularExpression) != nil {
                hits.append(SymbolHit(path: path, line: index + 1, text: String(line)))
            }
        }
        return hits
    }
}
