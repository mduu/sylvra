import DesignSystem
import SwiftUI
import SylvraCore

/// One worktree in the settings list (pure).
struct WorktreeRowView: View {
    let entry: WorktreesModel.Entry
    let reveal: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(
                    entry.record.purpose == .ide ? AnyShapeStyle(.secondary) : AnyShapeStyle(AIAccent.border)
                )
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.record.repository).fontWeight(.medium)
                    if let number = entry.record.pullRequest?.number {
                        Text(verbatim: "#\(number)").foregroundStyle(SylvraColor.brandPrimary)
                    }
                }
                Text(details).font(.caption).foregroundStyle(.secondary)
                if entry.hasChanges {
                    Label("Changed files — only removed on request", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(SylvraColor.accentGold)
                }
            }
            Spacer(minLength: 8)
            Button("Show in Finder", systemImage: "folder", action: reveal)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Show in Finder")
            Button("Remove", systemImage: "trash", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove this worktree")
        }
        .padding(.vertical, 2)
    }

    private var symbol: String {
        switch entry.record.purpose {
        case .ide: "hammer"
        case .context: "books.vertical"
        case .agent, .followUp: "sparkles"
        }
    }

    private var details: String {
        let purpose =
            switch entry.record.purpose {
            case .agent: String(localized: "AI review and chat")
            case .ide: String(localized: "IDE and terminal")
            case .followUp: String(localized: "Follow-up for the repository")
            case .context: String(localized: "Context for the AI chat")
            }
        let used = entry.record.lastUsedAt.formatted(.relative(presentation: .named))
        let clone =
            entry.isInUserClone
            ? String(localized: "in your clone") : String(localized: "in Sylvra's clone")
        var text = String(localized: "\(purpose) · used \(used) · \(clone)")
        if let branch = entry.record.branch, let revision = entry.record.revision {
            let fetched = entry.record.fetchedAt?.formatted(.relative(presentation: .named))
            text +=
                "\n"
                + (fetched.map { String(localized: "\(branch) at \(String(revision.prefix(7))), fetched \($0)") }
                    ?? String(localized: "\(branch) at \(String(revision.prefix(7)))"))
        }
        return text
    }
}

#Preview {
    let record = WorktreeRecord(
        path: "/tmp/agent-worktrees/acme/billing/pr-1234", purpose: .agent,
        pullRequest: PullRequestID(owner: "acme", repository: "billing", number: 1234),
        clonePath: "/Users/me/Dev/billing",
        createdAt: .now.addingTimeInterval(-86_400), lastUsedAt: .now.addingTimeInterval(-3_600))
    var context = WorktreeRecord(
        path: "/tmp/context-worktrees/acme/shared-kit", purpose: .context, pullRequest: nil,
        clonePath: "/tmp/repos/acme/shared-kit", createdAt: .now.addingTimeInterval(-7_200),
        lastUsedAt: .now.addingTimeInterval(-600))
    context.branch = "main"
    context.revision = "4f2c9e1a7b"
    context.fetchedAt = .now.addingTimeInterval(-1_800)
    return Form {
        WorktreeRowView(
            entry: .init(record: context, hasChanges: false, isInUserClone: false), reveal: {}, remove: {})
        WorktreeRowView(
            entry: .init(record: record, hasChanges: false, isInUserClone: true), reveal: {}, remove: {})
        WorktreeRowView(
            entry: .init(record: record, hasChanges: true, isInUserClone: false), reveal: {}, remove: {})
    }
    .formStyle(.grouped)
    .frame(width: 520)
}
