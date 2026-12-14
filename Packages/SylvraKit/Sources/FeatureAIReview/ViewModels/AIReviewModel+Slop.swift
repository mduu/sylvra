import Foundation
import SylvraCore

/// A sign of slop at one of its places (one line in the diff each).
public struct SlopMark: Hashable, Sendable, Identifiable {
    public let sign: SlopSign
    public let location: CodeLocationText

    public var id: String { "\(sign.title)@\(location.path):\(location.startLine)" }

    /// Its place as a range of new lines; the line below which it is shown is the last one.
    public var codeLocation: CodeLocation {
        let first = min(location.startLine, location.endLine)
        let last = max(location.startLine, location.endLine)
        return CodeLocation(path: location.path, line: last, side: .right, startLine: first < last ? first : nil)
    }
}

extension AIReviewModel {
    /// Every place of the latest review's slop signs, in the order of the signs.
    public func slopMarks(for id: PullRequestID?) -> [SlopMark] {
        guard let id, let signs = results[id]?.slop?.signs else { return [] }
        return signs.flatMap { sign in sign.evidence.map { SlopMark(sign: sign, location: $0) } }
    }

    /// The slop marks whose place ends on a line (new side), shown below it.
    public func slopMarks(endingAt path: String, line: Int, for id: PullRequestID?) -> [SlopMark] {
        slopMarks(for: id).filter { $0.location.path == path && $0.codeLocation.line == line }
    }
}
