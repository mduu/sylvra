import Foundation
import SylvraCore
import Testing

@testable import FeatureDiff

/// The overview ruler: which rows carry which marks, and where a click on them goes.
struct DiffOverviewTests {
    private func context(_ number: Int) -> DiffLine {
        DiffLine(kind: .context, oldNumber: number, newNumber: number, text: "")
    }

    /// Lines 1–2 context, line 3 replaced, lines 4–5 added, line 6 context.
    private let hunk = Hunk(
        oldStart: 1, oldCount: 4, newStart: 1, newCount: 6,
        lines: [
            DiffLine(kind: .context, oldNumber: 1, newNumber: 1, text: ""),
            DiffLine(kind: .context, oldNumber: 2, newNumber: 2, text: ""),
            DiffLine(kind: .removed, oldNumber: 3, newNumber: nil, text: "a"),
            DiffLine(kind: .added, oldNumber: nil, newNumber: 3, text: "b"),
            DiffLine(kind: .added, oldNumber: nil, newNumber: 4, text: "c"),
            DiffLine(kind: .added, oldNumber: nil, newNumber: 5, text: "d"),
            DiffLine(kind: .context, oldNumber: 4, newNumber: 6, text: ""),
        ])

    @Test func sideBySideJoinsRunsAndTellsReplacedFromAdded() {
        let file = DiffOverview.File(path: "A.swift", hunks: [hunk], isCollapsed: false)
        let overview = DiffOverview.make([file], layout: .sideBySide)
        // File header, hunk header, then six rows (the replaced line pairs up with the first added one).
        #expect(overview.rowCount == 8)
        #expect(overview.marks.map(\.kind) == [.changed, .added])
        #expect(overview.marks.map(\.rows) == [4...4, 5...6])
        #expect(overview.marks.first?.anchor == DiffScreenModel.lineAnchor(path: "A.swift", line: 3))
    }

    @Test func inlineShowsTheRemovedLineOnItsOwnRow() {
        let file = DiffOverview.File(path: "A.swift", hunks: [hunk], isCollapsed: false)
        let overview = DiffOverview.make([file], layout: .inline)
        #expect(overview.rowCount == 9)
        #expect(overview.marks.map(\.kind) == [.removed, .added])
        #expect(overview.marks.first?.anchor == "A.swift#old3")
        #expect(overview.marks.last?.rows == 5...7)
    }

    @Test func findingsAndCommentsAreMarkedBesideTheChanges() {
        let file = DiffOverview.File(
            path: "A.swift", hunks: [hunk], isCollapsed: false, findingLines: [4, 5], commentedNewLines: [1],
            commentedOldLines: [3])
        let marks = DiffOverview.make([file], layout: .inline).marks
        #expect(marks.filter { $0.kind == .finding }.map(\.rows) == [6...7])
        #expect(marks.filter { $0.kind == .comment }.map(\.rows) == [2...2, 4...4])
    }

    @Test func signsOfSlopHaveTheirOwnMark() {
        let file = DiffOverview.File(
            path: "A.swift", hunks: [hunk], isCollapsed: false, findingLines: [4], slopLines: [4, 5])
        let marks = DiffOverview.make([file], layout: .inline).marks
        #expect(marks.filter { $0.kind == .slop }.map(\.rows) == [6...7])
        #expect(marks.filter { $0.kind == .finding }.map(\.rows) == [6...6])
    }

    @Test func collapsedFilesAndFoldedNoiseTakeLittleRoom() {
        let collapsed = DiffOverview.File(path: "A.swift", hunks: [hunk], isCollapsed: true)
        let folded = DiffOverview.File(path: "B.swift", hunks: [hunk], isCollapsed: false, foldedHunks: [0])
        let shown = DiffOverview.File(path: "C.swift", hunks: [hunk], isCollapsed: false)
        let overview = DiffOverview.make([collapsed, folded, shown], layout: .sideBySide)
        // A: its header; B: header, hunk header and the fold; C: as above.
        #expect(overview.rowCount == 1 + 3 + 8)
        #expect(overview.marks.allSatisfy { $0.anchor.hasPrefix("C.swift") })
        #expect(overview.marks.first?.rows == 8...8)
    }

    @MainActor
    @Test func theModelMarksTheShownFilesFindingsAndThreads() async throws {
        let model = DiffScreenModel(loader: DemoDiffLoader())
        await model.load(PullRequestID(owner: "acme", repository: "billing", number: 1234), headSHA: "head")
        let file = try #require(model.shownFiles.first { !model.isCollapsed($0) })
        let line = try #require(model.hunks(for: file).first?.lines.first { $0.kind == .added }?.newNumber)
        model.lineHighlights = [LineHighlight(path: file.path, lines: line...line, intensity: 1, isSelected: false)]
        model.commentLocations = [CodeLocation(path: file.path, line: line, side: .right)]
        let anchor = DiffScreenModel.lineAnchor(path: file.path, line: line)
        let marks = model.overview.marks.filter { $0.anchor == anchor }
        #expect(Set(marks.map(\.kind)).isSuperset(of: [.finding, .comment]))
    }
}
