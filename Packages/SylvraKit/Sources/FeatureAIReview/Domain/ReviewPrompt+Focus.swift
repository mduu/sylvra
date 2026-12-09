import Foundation
import SylvraCore

extension ReviewRequest {
    /// Tell the core of the change from what merely comes with it, so the diff can fold the noise.
    static let focusTask = """
        ## Focus

        Tell what this change is about from what merely comes with it (`focus`), so a reviewer can read the core \
        first and fold the rest. Give each changed file of this review a `role`: core (what the change is about: \
        new or changed logic, rules, interfaces, the data model), supporting (needed, but derived from the core: \
        its tests, wiring and registration, configuration, a migration for a model change, docs) or noise \
        (mechanical, without a decision of its own: formatting, a rename or move followed through in callers, \
        imports, generated code, version bumps). A file that mixes both takes the role of its most important part; \
        list the noise in it as `noiseLines` (new-side line ranges, only whole blocks of noise, not single lines). \
        Give each file a `reason` of a few words ("tests for the rounding", "rename InvoiceDTO → InvoiceRecord"). \
        Be strict with noise: a change of behavior, however small, is never noise, and a rename that also changes \
        what the code does is core. In `summary`, one or two sentences on what the change is about and how much \
        of it is noise ("Two thirds are the rename of InvoiceDTO; the core is the export in InvoiceService.").
        """
}

extension AgentReviewOutput {
    /// What the change is about, as the agent classified it; checked by `ReviewMerger.focus`.
    public struct Focus: Decodable, Sendable {
        struct File: Decodable, Sendable {
            let path: String
            let role: String
            let reason: String?
            let noiseLines: [Lines]?
        }

        struct Lines: Decodable, Sendable {
            let startLine: Int
            let endLine: Int
        }

        let summary: String?
        let files: [File]?
    }
}

extension ReviewMerger {
    /// One focus from all agents asked for it: the first summary, and per file of the pull request the first
    /// role given (shards classify different files).
    static func focus(_ outputs: [AgentReviewOutput.Focus], files: [ReviewableFile]) -> ChangeFocus? {
        let paths = Set(files.map(\.path))
        var result = ChangeFocus(summary: "", files: [])
        for output in outputs {
            if result.summary.isEmpty { result.summary = output.summary ?? "" }
            for raw in output.files ?? [] {
                guard paths.contains(raw.path), let role = ChangeRole(rawValue: raw.role),
                    !result.files.contains(where: { $0.path == raw.path })
                else { continue }
                let lines = (raw.noiseLines ?? []).compactMap { range -> ClosedRange<Int>? in
                    guard range.startLine > 0, range.endLine >= range.startLine else { return nil }
                    return range.startLine...range.endLine
                }
                result.files.append(
                    ChangeFocus.File(path: raw.path, role: role, reason: raw.reason ?? "", noiseLines: lines))
            }
        }
        return result.files.isEmpty && result.summary.isEmpty ? nil : result
    }
}
