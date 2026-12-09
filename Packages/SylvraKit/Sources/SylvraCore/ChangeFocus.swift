/// What a changed file (or part of it) is to its pull request: what the change is about, what it needs along
/// with it, or what merely comes with it (see specs/ux.md, "Focus").
public enum ChangeRole: String, Hashable, Sendable, Codable, CaseIterable, Comparable {
    /// What the change is about: new logic, changed rules, interfaces, the data model.
    case core
    /// Needed, but derived from the core: its tests, wiring, configuration, a migration for a model change.
    case supporting
    /// Mechanical, without a decision of its own: formatting, a rename followed through, imports, generated code.
    case noise

    public static func < (lhs: ChangeRole, rhs: ChangeRole) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}

/// The AI review's view of what a pull request is about: one sentence, and a role per file with its reason.
public struct ChangeFocus: Hashable, Sendable, Codable {
    public struct File: Hashable, Sendable, Codable {
        public let path: String
        public let role: ChangeRole
        /// Why, in a few words ("tests for the rounding", "rename InvoiceDTO → InvoiceRecord").
        public let reason: String
        /// New-side lines of a core or supporting file that are noise all the same (a reformatted block).
        public let noiseLines: [ClosedRange<Int>]

        public init(path: String, role: ChangeRole, reason: String, noiseLines: [ClosedRange<Int>] = []) {
            self.path = path
            self.role = role
            self.reason = reason
            self.noiseLines = noiseLines
        }
    }

    /// What the pull request is about and what is only noise, in one or two sentences.
    public var summary: String
    public var files: [File]

    public init(summary: String, files: [File]) {
        self.summary = summary
        self.files = files
    }
}
