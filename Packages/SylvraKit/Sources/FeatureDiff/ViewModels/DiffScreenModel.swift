import Foundation
import Observation
import SylvraCore

/// State of the diff view and the file navigator.
@MainActor
@Observable
public final class DiffScreenModel {
    public enum Scope: String, CaseIterable, Identifiable {
        case focused, fullFile
        /// Only what changed since the reviewer's last review (last reviewed commit → head).
        case sinceLastReview
        public var id: String { rawValue }
    }

    public enum LoadState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    public private(set) var diff: PullRequestDiff? {
        didSet { rolesGeneration += 1 }
    }
    public private(set) var loadState: LoadState = .idle
    /// Side by side or inline, remembered per pull request (see `DiffLayoutMemory`); pull requests without
    /// a choice start with the last one made.
    public var layout: Layout = .sideBySide {
        didSet {
            guard layout != oldValue, !isRestoringLayout else { return }
            defaults?.set(layout.rawValue, forKey: Self.layoutKey)
            if let defaults, let pullRequestID {
                DiffLayoutMemory(defaults: defaults).remember(layout, for: pullRequestID)
            }
        }
    }
    @ObservationIgnored var isRestoringLayout = false
    /// Where the layout is remembered (`nil`: not remembered, e.g. demo launches and tests).
    @ObservationIgnored let defaults: UserDefaults?
    public var scope: Scope = .focused
    /// File the reviewer jumped to (from the navigator).
    public var selectedPath: String?
    /// Files the reviewer expanded although they are collapsed by default (viewed / noise).
    public private(set) var expandedPaths: Set<String> = []
    /// Files the reviewer collapsed although they are open by default.
    public private(set) var collapsedPaths: Set<String> = []
    /// Head versions of files shown in full (scope `.fullFile`), loaded when a file is shown.
    public internal(set) var fullFileHunks: [String: Hunk] = [:]
    /// Files whose head version is loading for `.fullFile`.
    var loadingFullFiles: Set<String> = []
    /// The changes since the last review are loading (scope `.sinceLastReview`).
    public internal(set) var isLoadingSinceReview = false
    /// Files whose head version loads for revealing context (first expansion).
    public internal(set) var expandingPaths: Set<String> = []
    /// AI highlights, set by the app from findings.
    public var lineHighlights: [LineHighlight] = [] {
        didSet { highlightIndex = Dictionary(grouping: lineHighlights, by: \.path) }
    }
    var highlightIndex: [String: [LineHighlight]] = [:]
    /// Called with a finding ID when the reviewer clicks its highlight in the diff (set by the app).
    @ObservationIgnored public var selectFinding: ((String) -> Void)?
    /// ⌘-click on a name: what was found (see `lookUp`); places visited for back and forward.
    public internal(set) var symbolLookup: SymbolLookup?
    public internal(set) var navigationHistory = NavigationHistory()
    /// Searches the repository beyond the pull request's lines (`nil`: only those).
    @ObservationIgnored public var symbolSearcher: (any SymbolSearching)?
    /// Where the pull request's comment threads and the AI's signs of slop are (for the overview ruler).
    public var commentLocations: [CodeLocation] = []
    public var slopLocations: [CodeLocation] = []
    /// Last error of a background action (viewed sync, full-file loading), shown as a banner.
    public var lastError: String?

    /// The strongest highlight covering a new-side line.
    public func highlight(path: String, newLine: Int) -> LineHighlight? {
        (highlightIndex[path] ?? []).filter { $0.lines.contains(newLine) }
            .max { ($0.isSelected ? 2 : $0.intensity) < ($1.isSelected ? 2 : $1.intensity) }
    }

    let loader: any DiffLoading
    var pullRequestID: PullRequestID?
    var headSHA: String?

    public init(loader: any DiffLoading, pollInterval: Duration = .seconds(60), defaults: UserDefaults? = nil) {
        self.loader = loader
        self.pollInterval = pollInterval
        self.defaults = defaults
        layout = defaults?.string(forKey: Self.layoutKey).flatMap(Layout.init(rawValue:)) ?? .sideBySide
        focus = defaults?.string(forKey: Self.focusKey).flatMap(DiffFocus.init(rawValue:)) ?? .withoutNoise
    }

    public var files: [FileDiff] {
        if selectedCommit != nil { return commitFiles ?? [] }
        return scope == .sinceLastReview ? (sinceReviewFiles ?? []) : (diff?.files ?? [])
    }

    // MARK: - Commit by commit

    /// The PR's commits, oldest first (set by the app from the PR details).
    public var commits: [Commit] = []
    /// The commit shown on its own; `nil` shows all changes of the PR.
    public internal(set) var selectedCommit: Commit?
    /// Files changed by `selectedCommit`.
    public internal(set) var commitFiles: [FileDiff]? {
        didSet { rolesGeneration += 1 }
    }
    public internal(set) var isLoadingCommit = false

    // MARK: - Since last review / new pushes

    /// Head and last reviewed commit, refreshed when loading and while polling.
    public internal(set) var progress: ReviewProgress?
    /// Files changed between the last reviewed commit and head (scope `.sinceLastReview`).
    public internal(set) var sinceReviewFiles: [FileDiff]? {
        didSet { rolesGeneration += 1 }
    }
    /// Files of the changes since the last review left out because only a rebase changed them
    /// (see `SinceReviewFilter`).
    public internal(set) var sinceReviewHiddenFiles = 0
    /// Someone pushed after the diff was loaded.
    public internal(set) var hasNewCommits = false
    /// How often to check for new pushes.
    public let pollInterval: Duration

    /// AI-suggested reading order, set by the app from the review result.
    public var readingOrder: [ReadingStep] = []
    /// Sort the diff by `readingOrder` (else repository order).
    public var usesReadingOrder = true

    /// Position (1-based) and step of a file in the reading order.
    public func readingStep(for path: String) -> (number: Int, step: ReadingStep)? {
        guard let index = readingOrder.firstIndex(where: { $0.path == path }) else { return nil }
        return (index + 1, readingOrder[index])
    }

    // MARK: - Focus

    /// Which roles the diff shows; the others fold to a line each. Remembered per user.
    public var focus: DiffFocus = .withoutNoise {
        didSet { if focus != oldValue { defaults?.set(focus.rawValue, forKey: Self.focusKey) } }
    }
    /// The AI review's roles and summary (set by the app from the review result).
    public var aiFocus: ChangeFocus? {
        didSet { if aiFocus != oldValue { rolesGeneration += 1 } }
    }
    /// Noise hunks the reviewer unfolded (`NoiseFold.key`).
    public internal(set) var revealedNoise: Set<String> = []
    /// Roles of the current files; rebuilt when the files or the AI's roles change (`rolesGeneration`).
    @ObservationIgnored var roleCache: (key: String, roles: [String: FileRole])?
    @ObservationIgnored var rolesGeneration = 0

    /// Files ordered for reviewing: core, supporting, noise; each in the AI reading order (if any and enabled).
    public var orderedFiles: [FileDiff] {
        let roles = roles
        let rank =
            usesReadingOrder
            ? Dictionary(readingOrder.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
            : [:]
        let original = Dictionary(files.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
        let role: (FileDiff) -> ChangeRole = { roles[$0.path]?.role ?? .core }
        return files.sorted { lhs, rhs in
            if role(lhs) != role(rhs) { return role(lhs) < role(rhs) }
            return (rank[lhs.path] ?? Int.max, original[lhs.path] ?? 0)
                < (rank[rhs.path] ?? Int.max, original[rhs.path] ?? 0)
        }
    }

    public var viewedCount: Int { files.count { isViewed($0.path) } }

    public func isViewed(_ path: String) -> Bool { diff?.viewedPaths.contains(path) ?? false }

    /// Viewed files and noise are collapsed unless the reviewer opens them; any other file stays open until the
    /// reviewer collapses it.
    public func isCollapsed(_ file: FileDiff) -> Bool {
        // A file shown in full is shown on its own: the reviewer chose it.
        if isShowingSingleFile { return false }
        if collapsedPaths.contains(file.path) { return true }
        let isFolded = isViewed(file.path) || file.kind.isNoise || file.isBinary || isOutOfFocus(file)
        return isFolded && !expandedPaths.contains(file.path)
    }

    /// Moves the selection to the next / previous file in review order (`]` / `[`).
    public func selectFile(offset: Int) {
        let paths = orderedFiles.map(\.path)
        guard !paths.isEmpty else { return }
        let current = selectedPath.flatMap(paths.firstIndex(of:)) ?? (offset > 0 ? -1 : paths.count)
        selectedPath = paths[min(max(current + offset, 0), paths.count - 1)]
    }

    /// A line the diff should scroll to (new side), e.g. an AI finding; reset after scrolling.
    public private(set) var focusedLine: FocusedLine?

    /// How far the code is scrolled sideways (all rows together; gutters stay put).
    public var horizontalOffset: CGFloat = 0
    /// Longest shown line, cached per diff state (scrolling re-renders often).
    @ObservationIgnored var longestLineCache: (key: Int, length: Int)?

    /// A scroll request to a new-side line; `token` makes repeated requests for the same line distinct.
    public struct FocusedLine: Equatable, Sendable {
        public let path: String
        public let line: Int
        public let token = UUID()
    }

    /// Scrolls to a line of the new version and expands its file if it is collapsed. A line the diff doesn't
    /// show (e.g. an AI finding on unchanged code) snaps to the nearest shown line, so the jump still lands.
    public func focus(path: String, line: Int) {
        var target = line
        if let file = files.first(where: { $0.path == path }) {
            if isCollapsed(file) { toggleExpanded(path) }
            revealNoise(path: path, line: line)
            target = Self.nearestShownLine(to: line, in: hunks(for: file)) ?? line
        }
        selectedPath = path
        focusedLine = FocusedLine(path: path, line: target)
    }

    // MARK: - Change navigation and find

    /// A block of changed lines to jump to (new-side line of its first visible row).
    public struct ChangeTarget: Equatable, Sendable {
        public let path: String
        public let line: Int
    }

    var lastChange: ChangeTarget?

    public var isSearchPresented = false
    public var searchQuery = "" {
        didSet { currentSearchMatch = nil }
    }
    /// The match the reviewer jumped to last.
    public internal(set) var currentSearchMatch: ChangeTarget?

    /// Scroll anchor ID of a new-side line.
    public nonisolated static func lineAnchor(path: String, line: Int) -> String { "\(path)#L\(line)" }

    /// Folders the reviewer collapsed in the file tree.
    public internal(set) var collapsedFolders: Set<String> = []

    public func toggleFolder(_ path: String) {
        if collapsedFolders.contains(path) { collapsedFolders.remove(path) } else { collapsedFolders.insert(path) }
    }

    /// Bumped when the navigator should bring `selectedPath` into view (a click on a file header in the diff).
    public internal(set) var navigatorRevealToken = 0
    /// The next `selectedPath` change came from the diff itself: the diff keeps its scroll position.
    @ObservationIgnored var keepsDiffPosition = false
    /// Brings a file's header to the top of the diff, also when the file is already selected (`id` makes each
    /// request a change).
    public internal(set) var headerRequest: (path: String, id: UUID)?

    /// Changed files as a folder tree, in a group per role (core, supporting, noise); a plain tree when every
    /// file is core.
    public var fileTree: [FileTreeNode] {
        let roles = roles
        let byRole = Dictionary(grouping: files) { roles[$0.path]?.role ?? .core }
        guard byRole.keys.contains(where: { $0 != .core }) else { return FileTreeNode.build(files) }
        return ChangeRole.allCases.compactMap { role in
            guard let files = byRole[role], !files.isEmpty else { return nil }
            return FileTreeNode(
                path: Self.roleGroup(role), name: role.title, file: nil, children: FileTreeNode.build(files))
        }
    }

    /// The chevron on a file header: opens a collapsed file, collapses an open one.
    public func toggleExpanded(_ path: String) {
        let isCollapsed = files.first { $0.path == path }.map(isCollapsed) ?? !expandedPaths.contains(path)
        if isCollapsed {
            collapsedPaths.remove(path)
            expandedPaths.insert(path)
        } else {
            expandedPaths.remove(path)
            collapsedPaths.insert(path)
        }
    }

    /// Hunks to show for a file in the current scope (with context the reviewer revealed).
    public func hunks(for file: FileDiff) -> [Hunk] {
        // Full files and revealed context come from head; a single commit's lines may differ.
        if selectedCommit != nil { return file.hunks }
        if scope == .fullFile, let full = fullFileHunks[file.path] { return [full] }
        guard let revealed = revealedContext[file.path], let lines = headLines[file.path] else { return file.hunks }
        return ContextExpander.expand(file.hunks, revealed: revealed, headLines: lines)
    }

    // MARK: - Context expansion

    /// Context lines revealed above each hunk, per file.
    public internal(set) var revealedContext: [String: [Int: Int]] = [:]
    /// File contents at head, loaded on the first expansion.
    var headLines: [String: [String]] = [:]

    /// Text of the lines at a location (joined with newlines), used to pre-fill code suggestions.
    public func text(at location: CodeLocation) -> String {
        guard let file = files.first(where: { $0.path == location.path }) else { return "" }
        let lines = (hunks(for: file) + file.hunks).lazy.flatMap(\.lines)
        return location.lines.compactMap { number in
            lines.first { line in
                switch location.side {
                case .left: line.kind != .added && line.oldNumber == number
                case .right: line.kind != .removed && line.newNumber == number
                }
            }?.text
        }
        .joined(separator: "\n")
    }

    public func load(_ id: PullRequestID?, headSHA: String?) async {
        guard let id else {
            diff = nil
            loadState = .idle
            return
        }
        if pullRequestID != id { resetForNewPullRequest(id) }
        pullRequestID = id
        // Files shown in full belong to a head; after a push they load again.
        if self.headSHA != headSHA { fullFileHunks = [:] }
        self.headSHA = headSHA
        do {
            let loaded = try await loader.loadDiff(for: id)
            guard !Task.isCancelled else { return }
            // A reload with the same diff (e.g. a refresh) must not re-render it.
            if diff != loaded { diff = loaded }
            if loadState != .loaded { loadState = .loaded }
            await loadProgress(id)
            if scope == .fullFile { await loadFullFile() }
            if scope == .sinceLastReview { await loadSinceReview() }
        } catch {
            guard !Task.isCancelled else { return }
            loadState = .failed(String(describing: error))
        }
    }

    /// Toggles the viewed state locally (optimistic) and on GitHub.
    public func toggleViewed(_ path: String) async {
        guard var diff else { return }
        let viewed = !diff.viewedPaths.contains(path)
        if viewed { diff.viewedPaths.insert(path) } else { diff.viewedPaths.remove(path) }
        // Viewed collapses, unviewed opens again.
        expandedPaths.remove(path)
        collapsedPaths.remove(path)
        self.diff = diff
        guard let nodeID = diff.nodeID else { return }
        let pullRequest = pullRequestID
        do {
            try await loader.setViewed(viewed, path: path, pullRequestNodeID: nodeID)
        } catch {
            // Roll back on failure — only if the same PR is still shown.
            guard pullRequestID == pullRequest else { return }
            if viewed { self.diff?.viewedPaths.remove(path) } else { self.diff?.viewedPaths.insert(path) }
            lastError = String(localized: "Couldn't update “viewed” on GitHub: \(error.localizedDescription)")
        }
    }

    /// Marks all files below a folder as viewed / not viewed.
    public func setViewed(_ viewed: Bool, folder: String) async {
        let prefix = folder.isEmpty ? "" : folder + "/"
        for file in files where file.path.hasPrefix(prefix) && isViewed(file.path) != viewed {
            await toggleViewed(file.path)
        }
    }

    public func setScope(_ scope: Scope) async {
        self.scope = scope
        if scope == .fullFile { await loadFullFile() }
        if scope == .sinceLastReview, sinceReviewFiles == nil { await loadSinceReview() }
    }
}

extension DiffScreenModel {
    public enum Layout: String, CaseIterable, Identifiable, Codable {
        case sideBySide, inline
        public var id: String { rawValue }
    }

    static let layoutKey = "diff.layout"
}

extension DiffScreenModel {
    /// Another pull request: nothing of the previous one stays; its own layout comes back.
    fileprivate func resetForNewPullRequest(_ id: PullRequestID) {
        diff = nil
        expandedPaths = []
        collapsedPaths = []
        fullFileHunks = [:]
        selectedPath = nil
        progress = nil
        sinceReviewFiles = nil
        sinceReviewHiddenFiles = 0
        revealedContext = [:]
        revealedNoise = []
        headLines = [:]
        selectedCommit = nil
        commitFiles = nil
        horizontalOffset = 0
        if scope == .sinceLastReview { scope = .focused }
        loadState = .loading
        restoreLayout(for: id)
    }
}
