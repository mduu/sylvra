import DesignSystem
import SwiftUI

/// A unified diff as colored lines: enough to read a small change before it becomes a pull request (pure).
struct FollowUpDiffView: View {
    /// Parsed once, and capped: a generated file or lockfile must not make the sheet slow.
    private let lines: [Line]
    private let omitted: Int

    static let lineLimit = 5_000

    init(diff: String) {
        let all = Self.lines(of: diff)
        lines = Array(all.prefix(Self.lineLimit))
        omitted = all.count - lines.count
    }

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line.text.isEmpty ? " " : line.text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(line.kind.foreground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(line.kind.background)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            if omitted > 0 {
                Text("\(omitted) more lines are not shown here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
        .background(SylvraColor.codeSurface)
    }

    struct Line: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case file, hunk, added, removed, context }
        let kind: Kind
        let text: String
    }

    /// The lines of a unified diff with what they are; git's `index` and `---`/`+++` lines are left out, but only
    /// in a file's header (before its first hunk): content such as a removed `-- comment` stays. What the header
    /// says beyond the content stays too: file modes (an executable bit, a symlink `120000`), renames, copies,
    /// deleted files, binary files — all of it is pushed, so all of it is shown.
    nonisolated static func lines(of diff: String) -> [Line] {
        var inHeader = false
        return diff.split(separator: "\n", omittingEmptySubsequences: false).compactMap { raw -> Line? in
            let text = String(raw)
            if text.hasPrefix("diff --git ") {
                inHeader = true
                let path = text.components(separatedBy: " b/").last ?? text
                return Line(kind: .file, text: path)
            }
            if text.hasPrefix("@@") {
                inHeader = false
                return Line(kind: .hunk, text: text)
            }
            if inHeader { return Self.isShownHeader(text) ? Line(kind: .hunk, text: text) : nil }
            if text.hasPrefix("+") { return Line(kind: .added, text: text) }
            if text.hasPrefix("-") { return Line(kind: .removed, text: text) }
            return Line(kind: .context, text: text)
        }
    }

    private nonisolated static let shownHeaders = [
        "old mode ", "new mode ", "new file mode ", "deleted file mode ", "rename from ", "rename to ", "copy from ",
        "copy to ", "similarity index ", "Binary files ",
    ]

    private nonisolated static func isShownHeader(_ line: String) -> Bool {
        shownHeaders.contains { line.hasPrefix($0) }
    }
}

extension FollowUpDiffView.Line.Kind {
    fileprivate var foreground: AnyShapeStyle {
        switch self {
        case .file: AnyShapeStyle(.primary)
        case .hunk: AnyShapeStyle(.secondary)
        case .added: AnyShapeStyle(SylvraColor.diffAdded)
        case .removed: AnyShapeStyle(SylvraColor.diffRemoved)
        case .context: AnyShapeStyle(.primary.opacity(0.85))
        }
    }

    fileprivate var background: Color {
        switch self {
        case .file: SylvraColor.codeGutter
        case .added: SylvraColor.diffAdded.opacity(0.12)
        case .removed: SylvraColor.diffRemoved.opacity(0.12)
        case .hunk, .context: .clear
        }
    }
}

/// The changes an agent session made for a follow-up, to read before opening the pull request (pure).
struct FollowUpChangesView: View {
    /// What the pull request contains but the sheet can't show: lines past the limit, binary content.
    static func unseenWarning(for diff: String) -> String? {
        var lineCount = 0
        var binaryFiles = 0
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            lineCount += 1
            if line.hasPrefix("Binary files ") { binaryFiles += 1 }
        }
        var parts: [String] = []
        if lineCount > FollowUpDiffView.lineLimit {
            parts.append(
                String(
                    localized: "Only the first \(FollowUpDiffView.lineLimit) of \(lineCount) lines are shown here."))
        }
        if binaryFiles > 0 {
            parts.append(String(localized: "Binary files can't be shown here: \(binaryFiles)."))
        }
        guard !parts.isEmpty else { return nil }
        return (parts + [String(localized: "The pull request contains all of it.")]).joined(separator: " ")
    }

    let changes: FollowUpChanges
    var canOpenPullRequest = true
    var openPullRequest: () -> Void = {}
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Changes for “\(changes.followUp.title)”", systemImage: "sparkles")
                    .aiFont(.headline)
                    .lineLimit(2)
                Spacer()
                Text("Written by an agent session in a Sylvra worktree")
                    .aiFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let notice = changes.notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(SylvraColor.statusWarning)
            }
            Text(verbatim: changes.files.joined(separator: " · "))
                .aiFont(.caption, design: .monospaced)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if changes.diff.isEmpty {
                ContentUnavailableView(
                    "No Changes Yet", systemImage: "doc", description: Text("The session has not changed any files."))
            } else {
                FollowUpDiffView(diff: changes.diff)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(AIAccent.border.opacity(0.5)) }
            }
            if let warning = Self.unseenWarning(for: changes.diff) {
                Label(warning, systemImage: "eye.slash")
                    .font(.callout)
                    .foregroundStyle(SylvraColor.statusWarning)
            }
            HStack {
                Text("Nothing is on GitHub yet.").aiFont(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                if canOpenPullRequest {
                    Button("Open Pull Request…", action: openPullRequest)
                        .buttonStyle(.borderedProminent)
                        .tint(SylvraColor.brandPrimary)
                        .disabled(changes.diff.isEmpty)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 720, idealWidth: 860, minHeight: 480, idealHeight: 600)
    }
}

#Preview {
    FollowUpChangesView(
        changes: FollowUpChanges(
            followUp: DemoFollowUps.followUps[0],
            pullRequest: .init(owner: "acme", repository: "billing", number: 1234),
            snapshot: FollowUpSnapshot(tree: "demo", files: [".github/workflows/pr.yml"]), diff: DemoFollowUps.diff))
}
