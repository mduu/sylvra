import DesignSystem
import SwiftUI
import SylvraCore

/// A role's heading in the files grouped by folder (pure).
struct RoleGroupHeader: View {
    let role: ChangeRole
    let fileCount: Int
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            RoleSwatch(role: role)
            Text(role.title).font(.caption.weight(.semibold)).textCase(.uppercase)
            Text("\(fileCount)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            if !isFocused { Text("folded by focus").font(.caption2).foregroundStyle(.tertiary) }
            Spacer()
        }
        .padding(.top, 10)
        .help(role.detail)
    }
}

struct FolderRowView<Menu: View>: View {
    let folder: String
    let allViewed: Bool
    let setViewed: (Bool) -> Void
    let menu: Menu

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(folder.isEmpty ? "/" : folder).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.head)
            Spacer()
        }
        .padding(.top, 4)
        .contextMenu {
            Button("Mark all as viewed") { setViewed(true) }
            Button("Mark all as not viewed") { setViewed(false) }
            menu
        }
    }
}

struct FileRowView<Menu: View>: View {
    let file: FileDiff
    let isViewed: Bool
    let isSelected: Bool
    let select: () -> Void
    let toggleViewed: () -> Void
    let menu: Menu
    var readingNumber: Int?
    var role: FileRole?

    var body: some View {
        HStack(spacing: 6) {
            Toggle("Viewed", isOn: Binding(get: { isViewed }, set: { _ in toggleViewed() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            FileKindIcon(kind: file.kind)
            Text(file.fileName).lineLimit(1)
                .foregroundStyle(nameStyle)
                .strikethrough(file.status == .deleted, color: SylvraColor.diffRemoved.opacity(0.6))
            if let role, role.role != .core, !role.reason.isEmpty {
                // The group names the role; the reason says why.
                Text(role.reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .background(role.role.tint.opacity(0.14), in: Capsule())
                    .help(role.isFromAI ? "Classified by the AI review" : "Classified by Sylvra")
            }
            if let readingNumber {
                Text(verbatim: "\(readingNumber)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(AIAccent.border, in: Circle())
                    .help("Suggested reading order (AI)")
            }
            Spacer(minLength: 4)
            FileChangeCountsView(status: file.status, additions: file.additions, deletions: file.deletions)
                .opacity(isViewed ? 0.6 : 1)
        }
        .font(.callout)
        .padding(.leading, 14)
        .padding(.vertical, 3)
        .padding(.trailing, 6)
        .background(isSelected ? SylvraColor.brandPrimary.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .contextMenu {
            Button(isViewed ? "Mark as not viewed" : "Mark as viewed", action: toggleViewed)
            menu
        }
    }

    /// New files green, deleted ones red, changed ones in the text color; paler once viewed or noise.
    private var nameStyle: AnyShapeStyle {
        let isDimmed = isViewed || role?.role == .noise
        switch file.status {
        case .added: return AnyShapeStyle(SylvraColor.diffAdded.opacity(isDimmed ? 0.55 : 1))
        case .deleted: return AnyShapeStyle(SylvraColor.diffRemoved.opacity(isDimmed ? 0.55 : 1))
        case .modified, .renamed: return isDimmed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
        }
    }
}

/// A file's added and removed lines in the diff colors, with an icon for its status (pure).
struct FileChangeCountsView: View {
    let status: FileDiff.Status
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 4) {
            switch status {
            case .added:
                Image(systemName: "plus.circle.fill").foregroundStyle(SylvraColor.diffAdded.opacity(0.85))
                count("+\(additions)", SylvraColor.diffAdded)
            case .deleted:
                Image(systemName: "minus.circle.fill").foregroundStyle(SylvraColor.diffRemoved.opacity(0.85))
                count("−\(deletions)", SylvraColor.diffRemoved)
            case .modified, .renamed:
                if status == .renamed { Image(systemName: "arrow.right.circle").foregroundStyle(.secondary) }
                count("+\(additions)", SylvraColor.diffAdded)
                count("−\(deletions)", SylvraColor.diffRemoved)
            }
        }
        .font(.caption.monospacedDigit())
        .help(help)
    }

    private func count(_ text: String, _ tint: Color) -> some View {
        Text(verbatim: text).foregroundStyle(tint.opacity(0.8))
    }

    private var help: String {
        switch status {
        case .added: String(localized: "New file · \(additions) lines")
        case .deleted: String(localized: "Deleted file · \(deletions) lines")
        case .renamed: String(localized: "Renamed · \(additions) added, \(deletions) removed")
        case .modified: String(localized: "Changed · \(additions) added, \(deletions) removed")
        }
    }
}

/// A folder in the tree: chevron, name, file count, aggregated +/− and an all-viewed checkbox (pure).
struct TreeFolderRowView<Menu: View>: View {
    let node: FileTreeNode
    let isCollapsed: Bool
    let viewedCount: Int
    /// The node is a role's group (core, supporting, noise), not a folder.
    var role: ChangeRole?
    var isFocused = true
    let toggle: () -> Void
    let setViewed: (Bool) -> Void
    let menu: Menu

    var body: some View {
        let fileCount = node.files.count
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .frame(width: 10)
                .foregroundStyle(.secondary)
            if let role {
                RoleSwatch(role: role, size: 9)
                Text(node.name).font(.callout.weight(.semibold)).lineLimit(1)
            } else {
                Image(systemName: isCollapsed ? "folder" : "folder.fill")
                    .foregroundStyle(SylvraColor.brandPrimary.opacity(0.8))
                Text(node.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            }
            Text("\(fileCount)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 5)
                .background(.quaternary, in: Capsule())
                .foregroundStyle(.secondary)
            if role != nil, !isFocused {
                Text("folded by focus").font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 4)
            FileChangeCountsView(status: .modified, additions: node.additions, deletions: node.deletions)
            Toggle("All viewed", isOn: Binding(get: { viewedCount == fileCount }, set: { setViewed($0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help("\(viewedCount) of \(fileCount) viewed")
        }
        .padding(.vertical, 4)
        .padding(.top, role == nil ? 0 : 6)
        .padding(.trailing, 6)
        .opacity(isFocused ? 1 : 0.7)
        .contentShape(Rectangle())
        .help(role?.detail ?? "")
        .onTapGesture(perform: toggle)
        .contextMenu {
            Button("Mark all as viewed") { setViewed(true) }
            Button("Mark all as not viewed") { setViewed(false) }
            menu
        }
    }
}

#Preview("Role groups") {
    VStack(alignment: .leading) {
        RoleGroupHeader(role: .core, fileCount: 5, isFocused: true)
        RoleGroupHeader(role: .supporting, fileCount: 4, isFocused: true)
        RoleGroupHeader(role: .noise, fileCount: 23, isFocused: false)
    }
    .padding()
    .frame(width: 320)
}

#Preview("File rows") {
    let hunk = { (added: Int, removed: Int) in
        [
            Hunk(
                oldStart: 1, oldCount: removed, newStart: 1, newCount: added,
                lines: (0..<removed).map { DiffLine(kind: .removed, oldNumber: $0 + 1, newNumber: nil, text: "") }
                    + (0..<added).map { DiffLine(kind: .added, oldNumber: nil, newNumber: $0 + 1, text: "") })
        ]
    }
    let files = [
        FileDiff(path: "Sources/Billing/InvoiceExport.swift", status: .added, hunks: hunk(120, 0)),
        FileDiff(path: "Sources/Billing/LegacyExport.swift", status: .deleted, hunks: hunk(0, 84)),
        FileDiff(path: "Sources/Billing/Invoice.swift", status: .modified, hunks: hunk(12, 3)),
        FileDiff(
            path: "Sources/Billing/Rounding.swift", previousPath: "Sources/Billing/Round.swift", status: .renamed,
            hunks: hunk(2, 2)),
    ]
    VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
            FileRowView(
                file: file, isViewed: index == 2, isSelected: index == 0, select: {}, toggleViewed: {},
                menu: EmptyView())
        }
    }
    .padding()
    .frame(width: 340)
}
