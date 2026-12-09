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
                .foregroundStyle(isViewed || role?.role == .noise ? .secondary : .primary)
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
            Text(verbatim: "+\(file.additions) −\(file.deletions)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
            Text(verbatim: "+\(node.additions) −\(node.deletions)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
