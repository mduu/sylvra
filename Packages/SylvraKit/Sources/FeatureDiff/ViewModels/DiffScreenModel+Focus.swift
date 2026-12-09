import Foundation
import SylvraCore

/// What the diff shows unfolded. Each step folds one more role: everything, everything without noise, or only
/// the core. What lies outside folds to one line with its reason; nothing disappears.
public enum DiffFocus: String, CaseIterable, Identifiable, Sendable {
    case all, withoutNoise, core

    public var id: String { rawValue }

    public func shows(_ role: ChangeRole) -> Bool {
        switch self {
        case .all: true
        case .withoutNoise: role != .noise
        case .core: role == .core
        }
    }
}

/// A noise hunk in the diff: folded to one line, or shown with its reason (the focus shows noise, the reviewer
/// unfolded it, or a finding lies in it).
public struct NoiseFold: Hashable, Sendable {
    public let reason: String
    /// Changed lines it holds.
    public let lineCount: Int
    public let isFolded: Bool
    /// An AI finding lies in it: it stays unfolded, since that is where a bug hides in a "pure rename".
    public let hasFinding: Bool

    static func key(path: String, hunk: Hunk) -> String { "\(path)#\(hunk.newStart)" }
}

extension DiffScreenModel {
    static let focusKey = "diff.focus"

    /// Tree node of the files of a role.
    static func roleGroup(_ role: ChangeRole) -> String { "#\(role.rawValue)" }

    /// The role whose group a tree node is (`nil`: a folder or file).
    public func groupRole(_ path: String) -> ChangeRole? {
        ChangeRole.allCases.first { Self.roleGroup($0) == path }
    }

    /// A click on a role in the legend: opens its group in the file list and shows its first file.
    public func showRole(_ role: ChangeRole) async {
        let group = Self.roleGroup(role)
        if isFolderCollapsed(group) { toggleFolder(group) }
        guard let first = orderedFiles.first(where: { self.role(of: $0).role == role }) else { return }
        await reveal(first.path)
        selectInNavigator(first.path)
    }

    /// Every current file's role (cached until the files or the AI's roles change).
    public var roles: [String: FileRole] {
        let key = "\(rolesGeneration)|\(selectedCommit?.sha ?? "")|\(scope == .sinceLastReview)"
        if let cache = roleCache, cache.key == key { return cache.roles }
        let roles = ChangeRoles.classify(files, ai: aiFocus)
        roleCache = (key, roles)
        return roles
    }

    public func role(of file: FileDiff) -> FileRole { roles[file.path] ?? FileRole(role: .core) }

    /// Folded by the focus: its role isn't shown, and no AI finding lies in it.
    public func isOutOfFocus(_ file: FileDiff) -> Bool {
        !focus.shows(role(of: file).role) && highlightIndex[file.path]?.isEmpty != false
    }

    /// The noise among a file's shown hunks, by hunk index.
    public func noiseFolds(for file: FileDiff, hunks: [Hunk]) -> [Int: NoiseFold] {
        let role = role(of: file)
        guard !role.noise.isEmpty else { return [:] }
        var folds: [Int: NoiseFold] = [:]
        for (index, hunk) in hunks.enumerated() {
            guard let reason = role.noiseReason(of: hunk) else { continue }
            let changed = hunk.lines.filter { $0.kind != .context }
            let hasFinding = changed.contains { line in
                line.newNumber.map { highlight(path: file.path, newLine: $0) != nil } ?? false
            }
            let isRevealed = revealedNoise.contains(NoiseFold.key(path: file.path, hunk: hunk))
            folds[index] = NoiseFold(
                reason: reason, lineCount: changed.count,
                isFolded: !focus.shows(.noise) && !isRevealed && !hasFinding, hasFinding: hasFinding)
        }
        return folds
    }

    /// Unfolds a noise hunk.
    public func revealNoise(path: String, hunk: Hunk) {
        revealedNoise.insert(NoiseFold.key(path: path, hunk: hunk))
    }

    /// Unfolds the noise hunk holding a new-side line, so a jump to it lands (a finding, a search match).
    func revealNoise(path: String, line: Int) {
        guard let file = files.first(where: { $0.path == path }) else { return }
        let shown = hunks(for: file)
        for (index, fold) in noiseFolds(for: file, hunks: shown) where fold.isFolded {
            let hunk = shown[index]
            if hunk.lines.contains(where: { $0.newNumber == line }) { revealNoise(path: path, hunk: hunk) }
        }
    }

    /// Hunks a reviewer sees lines of: without the folded noise.
    func unfoldedHunks(for file: FileDiff) -> [Hunk] {
        let shown = hunks(for: file)
        let folds = noiseFolds(for: file, hunks: shown)
        return shown.enumerated().filter { folds[$0.offset]?.isFolded != true }.map(\.element)
    }

    /// How much of the pull request is core, supporting and noise.
    public var focusShares: FocusShares { FocusShares(files: files, roles: roles) }

    /// Noise files not marked as viewed yet.
    public var unviewedNoise: [FileDiff] {
        files.filter { role(of: $0).role == .noise && !isViewed($0.path) }
    }

    /// Marks every noise file as viewed (one click, never on its own).
    public func markNoiseViewed() async {
        for file in unviewedNoise { await toggleViewed(file.path) }
    }

    /// A folder of the tree is closed. The groups of roles outside the focus start closed; a click opens them.
    public func isFolderCollapsed(_ path: String) -> Bool {
        let toggled = collapsedFolders.contains(path)
        guard let role = groupRole(path), !focus.shows(role) else { return toggled }
        return !toggled
    }
}

extension ChangeRole {
    public var title: String {
        switch self {
        case .core: String(localized: "Core")
        case .supporting: String(localized: "Supporting")
        case .noise: String(localized: "Noise")
        }
    }

    public var detail: String {
        switch self {
        case .core: String(localized: "What the change is about: new logic, changed rules, interfaces, data model")
        case .supporting: String(localized: "Needed, but derived from the core: tests, wiring, configuration")
        case .noise: String(localized: "Mechanical: formatting, renames followed through, imports, generated code")
        }
    }
}

extension DiffFocus {
    public var title: String {
        switch self {
        case .all: String(localized: "All")
        case .withoutNoise: String(localized: "Without noise")
        case .core: String(localized: "Core only")
        }
    }

    public var detail: String {
        switch self {
        case .all: String(localized: "Every change; noise is tagged")
        case .withoutNoise: String(localized: "Core and supporting changes; noise folds to a line")
        case .core: String(localized: "Only the core; supporting changes and noise fold to a line")
        }
    }

    public var icon: String {
        switch self {
        case .all: "square.stack.3d.up"
        case .withoutNoise: "line.3.horizontal.decrease.circle"
        case .core: "scope"
        }
    }
}
