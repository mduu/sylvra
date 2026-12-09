import Foundation
import SylvraCore

/// What a changed file is to its pull request (core, supporting or noise), why, and which of its hunks are noise
/// all the same.
public struct FileRole: Hashable, Sendable {
    public let role: ChangeRole
    /// Why, in a few words ("Tests", "Rename InvoiceDTO → InvoiceRecord"); empty for core files Sylvra can't
    /// say more about.
    public let reason: String
    /// The AI review classified it (else Sylvra did, from the path and the lines).
    public let isFromAI: Bool
    /// Changed lines that are noise in a file that isn't, and why.
    public let noise: [NoiseSpan]

    public init(role: ChangeRole, reason: String = "", isFromAI: Bool = false, noise: [NoiseSpan] = []) {
        self.role = role
        self.reason = reason
        self.isFromAI = isFromAI
        self.noise = noise
    }

    /// Why a hunk is noise: all its changed lines lie in noise spans (`nil`: some don't). Works on hunks with
    /// revealed context as well, since spans hold line numbers.
    public func noiseReason(of hunk: Hunk) -> String? {
        let changed = hunk.lines.filter { $0.kind != .context }
        guard !changed.isEmpty, !noise.isEmpty else { return nil }
        var reasons: [String] = []
        for line in changed {
            guard let span = noise.first(where: { $0.contains(line) }) else { return nil }
            if !reasons.contains(span.reason) { reasons.append(span.reason) }
        }
        return reasons.prefix(2).joined(separator: " · ")
    }
}

/// Changed lines that are noise, by old and new line number.
public struct NoiseSpan: Hashable, Sendable {
    public let oldLines: Set<Int>
    public let newLines: Set<Int>
    public let reason: String

    func contains(_ line: DiffLine) -> Bool {
        switch line.kind {
        case .removed: line.oldNumber.map(oldLines.contains) ?? false
        case .added: line.newNumber.map(newLines.contains) ?? false
        case .context: true
        }
    }

    init(hunk: Hunk, reason: String) {
        oldLines = Set(hunk.lines.filter { $0.kind == .removed }.compactMap(\.oldNumber))
        newLines = Set(hunk.lines.filter { $0.kind == .added }.compactMap(\.newNumber))
        self.reason = reason
    }
}

public enum ChangeRoles {
    /// Every file's role: the AI review's where it classified the file, else Sylvra's own from the path and
    /// the lines. Noise hunks come from both.
    public static func classify(_ files: [FileDiff], ai: ChangeFocus? = nil) -> [String: FileRole] {
        let renames = NoiseDetector.frequentRenames(in: files)
        let classified = Dictionary(
            (ai?.files ?? []).map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var roles: [String: FileRole] = [:]
        for file in files {
            var spans = file.hunks.compactMap { hunk in
                NoiseDetector.reason(for: hunk, path: file.path, renames: renames)
                    .map { NoiseSpan(hunk: hunk, reason: $0) }
            }
            if let entry = classified[file.path] {
                spans += aiSpans(entry, in: file).filter { !spans.contains($0) }
                roles[file.path] = FileRole(role: entry.role, reason: entry.reason, isFromAI: true, noise: spans)
            } else {
                roles[file.path] = role(of: file, noise: spans)
            }
        }
        return roles
    }

    /// Sylvra's own guess: generated files, lockfiles, pure moves and files whose every hunk is noise are noise;
    /// tests, configuration, docs and assets support; the rest is core.
    static func role(of file: FileDiff, noise: [NoiseSpan]) -> FileRole {
        switch file.kind {
        case .lockfile: return FileRole(role: .noise, reason: String(localized: "Lockfile"))
        case .generated: return FileRole(role: .noise, reason: String(localized: "Generated"))
        default: break
        }
        if file.status == .renamed, file.hunks.isEmpty {
            return FileRole(role: .noise, reason: String(localized: "Moved"))
        }
        if !file.hunks.isEmpty, noise.count == file.hunks.count {
            var reasons: [String] = []
            for span in noise where !reasons.contains(span.reason) { reasons.append(span.reason) }
            return FileRole(role: .noise, reason: reasons.prefix(2).joined(separator: " · "), noise: noise)
        }
        if let supporting = file.kind.supportingReason {
            return FileRole(role: .supporting, reason: supporting, noise: noise)
        }
        return FileRole(role: .core, noise: noise)
    }

    /// Hunks of a file whose added lines all lie in the lines the AI called noise (a hunk that only removes
    /// lines: where it was).
    private static func aiSpans(_ entry: ChangeFocus.File, in file: FileDiff) -> [NoiseSpan] {
        guard !entry.noiseLines.isEmpty else { return [] }
        let reason = entry.role == .noise ? entry.reason : String(localized: "Noise (AI)")
        let inNoise: (Int) -> Bool = { line in entry.noiseLines.contains { $0.contains(line) } }
        return file.hunks.compactMap { hunk in
            let added = hunk.lines.filter { $0.kind == .added }.compactMap(\.newNumber)
            let isNoise =
                added.isEmpty
                ? hunk.lines.first { $0.kind == .removed }.map { inNoise(hunk.headLine(for: $0)) } ?? false
                : added.allSatisfy(inNoise)
            return isNoise ? NoiseSpan(hunk: hunk, reason: reason) : nil
        }
    }
}

/// How much of a pull request is core, supporting and noise, by changed lines (noise hunks of other files count
/// as noise).
public struct FocusShares: Hashable, Sendable {
    public struct Share: Hashable, Sendable {
        public var lines = 0
        public var files = 0
    }

    public var core = Share()
    public var supporting = Share()
    public var noise = Share()

    public subscript(role: ChangeRole) -> Share {
        get {
            switch role {
            case .core: core
            case .supporting: supporting
            case .noise: noise
            }
        }
        set {
            switch role {
            case .core: core = newValue
            case .supporting: supporting = newValue
            case .noise: noise = newValue
            }
        }
    }

    public var totalLines: Int { core.lines + supporting.lines + noise.lines }

    public init() {}

    public init(files: [FileDiff], roles: [String: FileRole]) {
        for file in files {
            let role = roles[file.path] ?? FileRole(role: .core)
            let changed = file.additions + file.deletions
            let noiseLines =
                role.role == .noise ? 0 : role.noise.reduce(0) { $0 + $1.oldLines.count + $1.newLines.count }
            self[role.role].lines += max(changed - noiseLines, 0)
            self[role.role].files += 1
            self[.noise].lines += min(noiseLines, changed)
        }
    }
}

extension FileKind {
    /// Why a file of this kind supports the change rather than being its core (`nil`: it may be the core).
    var supportingReason: String? {
        switch self {
        case .test: String(localized: "Tests")
        case .config: String(localized: "Configuration")
        case .docs: String(localized: "Documentation")
        case .asset: String(localized: "Asset")
        case .source, .generated, .lockfile: nil
        }
    }
}

extension FileDiff {
    /// Every hunk only reformats (in a language where whitespace doesn't matter): nothing for an AI reviewer to
    /// read, so the review leaves it out like a lockfile.
    public var isFormattingOnly: Bool {
        !hunks.isEmpty
            && hunks.allSatisfy { hunk in
                NoiseDetector.isWhitespaceOnly(
                    removed: hunk.lines.filter { $0.kind == .removed }.map(\.text),
                    added: hunk.lines.filter { $0.kind == .added }.map(\.text), path: path)
            }
    }
}
