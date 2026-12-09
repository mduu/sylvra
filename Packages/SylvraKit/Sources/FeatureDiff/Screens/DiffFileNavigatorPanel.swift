import DesignSystem
import SwiftUI
import SylvraCore

/// A file or folder row of the navigator (for app-provided context menu items).
public enum NavigatorItem: Hashable, Sendable {
    case file(path: String)
    /// Repository-relative folder; `""` is the root.
    case folder(path: String)
}

/// Change map + files by namespace with viewed toggles (container; placed in the PR column by the app).
/// `itemMenu` is a slot for extra context menu items of file and folder rows (e.g. custom tools).
public struct DiffFileNavigatorPanel<ItemMenu: View>: View {
    private let model: DiffScreenModel
    private let itemMenu: (NavigatorItem) -> ItemMenu
    /// `tree` (folder hierarchy) or `folders` (grouped by folder); remembered per user.
    @AppStorage("fileNavigatorStyle") private var style = "tree"

    public init(model: DiffScreenModel, @ViewBuilder itemMenu: @escaping (NavigatorItem) -> ItemMenu) {
        self.model = model
        self.itemMenu = itemMenu
    }

    public var body: some View {
        // The reader lives inside the PR column's scroll view; `scrollTo` scrolls that one.
        ScrollViewReader { proxy in
            content
                .onChange(of: model.navigatorRevealToken, initial: true) {
                    guard let path = model.selectedPath, model.navigatorRevealToken > 0 else { return }
                    // After the layout pass: opened folders and a just-shown Files tab need their rows first.
                    Task { @MainActor in
                        withAnimation(.snappy) { proxy.scrollTo(Self.rowID(path), anchor: .center) }
                    }
                }
        }
    }

    /// Row IDs differ from the diff's file IDs (the file path), so only the navigator's row is meant.
    static func rowID(_ path: String) -> String { "navigator:\(path)" }

    @ViewBuilder private var content: some View {
        if !model.files.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                header("Change map")
                ChangeMapView(tiles: tiles) { folder in
                    model.selectedPath = model.orderedFiles.first { $0.directory == folder }?.path
                }
                .frame(height: 120)

                ChangeFocusPanel(model: model)

                HStack {
                    header("Files")
                    Spacer()
                    Text("\(model.viewedCount) of \(model.files.count) viewed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("Files", selection: $style) {
                        Label("Tree", systemImage: "list.bullet.indent").tag("tree")
                        Label("Grouped by folder", systemImage: "folder").tag("folders")
                    }
                    .pickerStyle(.segmented)
                    .labelStyle(.iconOnly)
                    .fixedSize()
                    .labelsHidden()
                    .help("Show files as a tree or grouped by folder")
                }
                ProgressView(value: Double(model.viewedCount), total: Double(max(model.files.count, 1)))
                    .tint(SylvraColor.brandPrimary)
                if !model.readingOrder.isEmpty {
                    Toggle(isOn: Binding(get: { model.usesReadingOrder }, set: { model.usesReadingOrder = $0 })) {
                        Label("Sort diff by AI reading order", systemImage: "sparkles")
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if style == "tree" {
                    ForEach(model.fileTree) { node in treeRows(node, depth: 0) }
                } else {
                    groupedRows
                }
            }
            .animation(.snappy, value: model.collapsedFolders)
            .animation(.snappy, value: model.focus)
            .animation(.snappy, value: style)
        }
    }

    /// Folder hierarchy with collapsible folders (recursive; `AnyView` breaks the recursive opaque type).
    private func treeRows(_ node: FileTreeNode, depth: Int) -> AnyView {
        if let file = node.file {
            return AnyView(
                FileRowView(
                    file: file,
                    isViewed: model.isViewed(file.path),
                    isSelected: model.selectedPath == file.path,
                    select: { model.selectedPath = file.path },
                    toggleViewed: { Task { await model.toggleViewed(file.path) } },
                    menu: itemMenu(.file(path: file.path)),
                    readingNumber: model.readingStep(for: file.path)?.number,
                    role: model.role(of: file)
                )
                .padding(.leading, CGFloat(depth) * 14)
                .id(Self.rowID(file.path)))
        }
        let isCollapsed = model.isFolderCollapsed(node.path)
        let files = node.files
        let viewed = files.count { model.isViewed($0.path) }
        return AnyView(
            VStack(alignment: .leading, spacing: 0) {
                TreeFolderRowView(
                    node: node,
                    isCollapsed: isCollapsed,
                    viewedCount: viewed,
                    role: model.groupRole(node.path),
                    isFocused: model.groupRole(node.path).map(model.focus.shows) ?? true,
                    toggle: { model.toggleFolder(node.path) },
                    setViewed: { value in
                        Task {
                            for file in files where model.isViewed(file.path) != value {
                                await model.toggleViewed(file.path)
                            }
                        }
                    },
                    menu: itemMenu(.folder(path: node.path))
                )
                .padding(.leading, CGFloat(depth) * 14)
                if !isCollapsed {
                    ForEach(node.children) { child in treeRows(child, depth: depth + 1) }
                }
            })
    }

    @ViewBuilder private var groupedRows: some View {
        let groups = groups
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.id) { group in
                if let role = group.startsRole {
                    RoleGroupHeader(
                        role: role, fileCount: groups.filter { $0.role == role }.reduce(0) { $0 + $1.files.count },
                        isFocused: model.focus.shows(role))
                }
                FolderRowView(
                    folder: group.folder,
                    allViewed: group.files.allSatisfy { model.isViewed($0.path) },
                    setViewed: { viewed in Task { await model.setViewed(viewed, folder: group.folder) } },
                    menu: itemMenu(.folder(path: group.folder))
                )
                ForEach(group.files) { file in
                    FileRowView(
                        file: file,
                        isViewed: model.isViewed(file.path),
                        isSelected: model.selectedPath == file.path,
                        select: { model.selectedPath = file.path },
                        toggleViewed: { Task { await model.toggleViewed(file.path) } },
                        menu: itemMenu(.file(path: file.path)),
                        readingNumber: model.readingStep(for: file.path)?.number,
                        role: model.role(of: file)
                    )
                    .id(Self.rowID(file.path))
                }
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
    }

    /// Files by folder within their role, in the diff's order; `startsRole` on each role's first folder when
    /// the files have more than one role.
    private var groups: [FolderGroup] {
        var order: [FolderGroup.Key] = []
        var byKey: [FolderGroup.Key: [FileDiff]] = [:]
        for file in model.orderedFiles {
            let key = FolderGroup.Key(role: model.role(of: file).role, folder: file.directory)
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(file)
        }
        let hasRoles = order.contains { $0.role != .core }
        return order.enumerated().map { index, key in
            let starts = hasRoles && (index == 0 || order[index - 1].role != key.role)
            return FolderGroup(key: key, files: byKey[key] ?? [], startsRole: starts ? key.role : nil)
        }
    }

    private var tiles: [ChangeMapView.Tile] { ChangeMapView.tiles(for: model.orderedFiles) }
}

/// The change map on its own (container), e.g. at the top of the PR overview.
public struct ChangeMapPanel: View {
    private let model: DiffScreenModel

    public init(model: DiffScreenModel) {
        self.model = model
    }

    public var body: some View {
        let tiles = ChangeMapView.tiles(for: model.orderedFiles)
        if !tiles.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Change map").font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
                ChangeMapView(tiles: tiles) { folder in
                    model.selectedPath = model.orderedFiles.first { $0.directory == folder }?.path
                }
                .frame(height: 120)
            }
        }
    }
}

extension DiffFileNavigatorPanel where ItemMenu == EmptyView {
    public init(model: DiffScreenModel) {
        self.init(model: model) { _ in EmptyView() }
    }
}

private struct FolderGroup {
    struct Key: Hashable {
        let role: ChangeRole
        let folder: String
    }

    let key: Key
    let files: [FileDiff]
    let startsRole: ChangeRole?

    var id: Key { key }
    var role: ChangeRole { key.role }
    var folder: String { key.folder }
}
/// What the pull request is about, and the focus (container), e.g. at the top of the PR overview.
public struct ChangeFocusPanel: View {
    private let model: DiffScreenModel

    public init(model: DiffScreenModel) {
        self.model = model
    }

    public var body: some View {
        if !model.files.isEmpty {
            ChangeFocusView(
                shares: model.focusShares, summary: model.aiFocus?.summary, focus: model.focus,
                unviewedNoise: model.unviewedNoise.count,
                setFocus: { focus in withAnimation(.snappy) { model.focus = focus } },
                markNoiseViewed: { Task { await model.markNoiseViewed() } },
                selectRole: { role in Task { await model.showRole(role) } })
        }
    }
}
