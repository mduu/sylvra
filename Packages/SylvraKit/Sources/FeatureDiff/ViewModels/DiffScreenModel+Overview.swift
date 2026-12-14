import Foundation
import SylvraCore

/// Where the diff's changes, AI findings and comment threads lie along its length: the overview ruler beside the
/// diff (see specs/ux.md §7.1). Positions are by row (file headers, hunk headers, lines), so rows taller than a
/// line (threads, finding cards) shift them a little; a click jumps to the mark's row itself.
public struct DiffOverview: Equatable, Sendable {
    public enum Kind: Int, Sendable, CaseIterable {
        case added, removed, changed, finding, comment, slop
    }

    public struct Mark: Equatable, Sendable {
        public let kind: Kind
        /// First and last row (0-based) it covers.
        public let rows: ClosedRange<Int>
        /// The first row's scroll anchor.
        public let anchor: String
    }

    public let marks: [Mark]
    public let rowCount: Int

    public static let empty = DiffOverview(marks: [], rowCount: 0)

    /// The rows of one file as the diff shows it.
    struct File {
        let path: String
        let hunks: [Hunk]
        let isCollapsed: Bool
        /// Hunks folded as noise (shown as a header and one fold row).
        var foldedHunks: Set<Int> = []
        /// Lines (new side) an AI finding points at.
        var findingLines: Set<Int> = []
        /// Lines (new side) a sign of slop points at.
        var slopLines: Set<Int> = []
        /// Lines with a comment thread, by side.
        var commentedNewLines: Set<Int> = []
        var commentedOldLines: Set<Int> = []
    }

    /// One row's old and new line (`nil`: a header or a fold).
    private typealias Row = (old: DiffLine?, new: DiffLine?)

    static func make(_ files: [File], layout: DiffScreenModel.Layout) -> DiffOverview {
        var builder = Builder()
        for file in files {
            builder.addHeader()
            guard !file.isCollapsed else { continue }
            for (index, hunk) in file.hunks.enumerated() {
                builder.addHeader()
                if file.foldedHunks.contains(index) {
                    builder.addHeader()
                    continue
                }
                for row in rows(of: hunk, layout: layout) {
                    builder.add(row, in: file)
                }
            }
        }
        return builder.overview
    }

    private static func rows(of hunk: Hunk, layout: DiffScreenModel.Layout) -> [Row] {
        switch layout {
        case .inline:
            hunk.lines.map { line -> Row in
                switch line.kind {
                case .removed: (line, nil)
                case .added: (nil, line)
                case .context: (line, line)
                }
            }
        case .sideBySide:
            SideBySideRow.rows(for: hunk).map { ($0.left, $0.right) }
        }
    }

    /// Collects marks row by row, joining a run of rows of the same kind into one mark.
    private struct Builder {
        private var marks: [Mark] = []
        private var open: [Kind: (start: Int, anchor: String)] = [:]
        private var row = 0

        var overview: DiffOverview {
            var copy = self
            copy.close(except: [])
            return DiffOverview(
                marks: copy.marks.sorted {
                    ($0.rows.lowerBound, $0.kind.rawValue) < ($1.rows.lowerBound, $1.kind.rawValue)
                },
                rowCount: row)
        }

        /// A file or hunk header, or a fold: no mark.
        mutating func addHeader() {
            close(except: [])
            row += 1
        }

        mutating func add(_ line: Row, in file: File) {
            let anchor =
                line.new.flatMap(\.newNumber).map { DiffScreenModel.lineAnchor(path: file.path, line: $0) }
                ?? "\(file.path)#old\(line.old?.oldNumber ?? 0)"
            var kinds: Set<Kind> = []
            switch (line.old?.kind == .removed, line.new?.kind == .added) {
            case (true, true): kinds.insert(.changed)
            case (true, false): kinds.insert(.removed)
            case (false, true): kinds.insert(.added)
            case (false, false): break
            }
            if let new = line.new?.newNumber {
                if file.findingLines.contains(new) { kinds.insert(.finding) }
                if file.commentedNewLines.contains(new) { kinds.insert(.comment) }
                if file.slopLines.contains(new) { kinds.insert(.slop) }
            }
            if let old = line.old?.oldNumber, line.old?.kind == .removed, file.commentedOldLines.contains(old) {
                kinds.insert(.comment)
            }
            close(except: kinds)
            for kind in kinds where open[kind] == nil { open[kind] = (row, anchor) }
            row += 1
        }

        private mutating func close(except kinds: Set<Kind>) {
            for (kind, start) in open where !kinds.contains(kind) {
                marks.append(Mark(kind: kind, rows: start.start...(row - 1), anchor: start.anchor))
                open[kind] = nil
            }
        }
    }
}

extension DiffScreenModel {
    /// The overview of the files as shown: their hunks in the chosen scope, collapsed files as their header,
    /// folded noise as one row.
    public var overview: DiffOverview {
        let commitMode = selectedCommit != nil
        let threads = Dictionary(grouping: commentLocations, by: \.path)
        let slop = Dictionary(grouping: slopLocations, by: \.path)
        let files = shownFiles.map { file in
            let hunks = hunks(for: file)
            var entry = DiffOverview.File(path: file.path, hunks: hunks, isCollapsed: isCollapsed(file))
            guard !entry.isCollapsed, !commitMode else { return entry }
            entry.foldedHunks = Set(noiseFolds(for: file, hunks: hunks).filter(\.value.isFolded).keys)
            entry.findingLines = Set((highlightIndex[file.path] ?? []).flatMap(\.lines))
            entry.slopLines = Set((slop[file.path] ?? []).flatMap { min($0.startLine ?? $0.line, $0.line)...$0.line })
            for location in threads[file.path] ?? [] {
                if location.side == .left {
                    entry.commentedOldLines.insert(location.line)
                } else {
                    entry.commentedNewLines.insert(location.line)
                }
            }
            return entry
        }
        return DiffOverview.make(files, layout: layout)
    }
}
