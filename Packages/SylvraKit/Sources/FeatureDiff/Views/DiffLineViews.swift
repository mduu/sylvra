import AppKit
import DesignSystem
import SwiftUI
import SylvraCore

let diffRowHeight: CGFloat = 22
/// Gutter of one side-by-side half: hover buttons (comment, open in IDE: 38) + line number (34 + 8).
let halfGutterWidth: CGFloat = 80
/// Gutter of the inline layout: hover buttons + old and new line numbers.
let inlineGutterWidth: CGFloat = 122
private let codeFont = Font.system(size: 12.5, design: .monospaced)
/// Unchanged code is slightly dimmed, so the change is in the light (focus lens, see specs/ux.md §7.2).
private let contextOpacity = 0.62
let connectorWidth: CGFloat = 44

/// Request to start a comment on a line: side, line number and whether to extend the current range (⇧-click).
typealias CommentRequest = (_ side: CodeLocation.Side, _ line: Int, _ extendsRange: Bool) -> Void

/// One line in the inline (unified) layout (pure).
struct InlineLineView: View {
    @Environment(\.syntaxLanguage) private var language
    let line: DiffLine
    var onComment: CommentRequest?
    /// Opens this line in the IDE (`nil`: no IDE).
    var openInIDE: GutterIDEAction?
    /// The row's place for mouse selection (`nil`: not selectable).
    var selectionKey: DiffTextSelectionController.RowKey?
    /// The last row of its hunk (the selection's outline closes there).
    var isLastInHunk = false
    @Environment(\.diffTextSelection) private var selection

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                LineGutterButtons(
                    isHovered: selection.isHovered(selectionKey), comment: commentAction, openInIDE: openInIDE)
                LineNumber(line.oldNumber, kind: line.kind)
                LineNumber(line.newNumber, kind: line.kind)
            }
            .frame(maxHeight: .infinity)
            .background(SylvraColor.codeGutter)
            .commentOnClick(commentAction)
            HStack(spacing: 0) {
                ChangeBar(kind: line.kind)
                Text(marker)
                    .frame(width: 18)
                    .foregroundStyle(DiffColors.accent(line.kind) ?? .secondary)
                    .fontWeight(.semibold)
                ScrollingCodeText(
                    text: line.attributedText(language: language), length: line.text.count,
                    selectionKey: selectionKey, isLastInHunk: isLastInHunk
                )
                .opacity(line.kind == .context ? contextOpacity : 1)
            }
            .frame(maxHeight: .infinity)
            .background(DiffColors.background(line.kind))
        }
        .font(codeFont)
        .frame(height: diffRowHeight)
        .background(SylvraColor.codeSurface)
    }

    private var commentAction: ((Bool) -> Void)? {
        guard let onComment, let number else { return nil }
        return { onComment(side, number, $0) }
    }

    /// Removed lines are commented on the base side, everything else on the head side.
    private var side: CodeLocation.Side { line.kind == .removed ? .left : .right }
    private var number: Int? { line.kind == .removed ? line.oldNumber : line.newNumber }

    private var marker: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .context: ""
        }
    }
}

/// One row in the side-by-side layout (pure).
struct SideBySideRowView: View {
    let row: SideBySideRow
    var connector: ConnectorSegment?
    var onComment: CommentRequest?
    /// Opens the line of a half in the IDE (`nil`: no IDE).
    var openInIDE: (CodeLocation.Side) -> GutterIDEAction? = { _ in nil }
    /// File, hunk and row for mouse selection (`nil`: not selectable); each half is its own lane.
    var selectionPlace: DiffTextSelectionController.RowPlace?
    /// The last row of its hunk (the selection's outline closes there).
    var isLastInHunk = false

    var body: some View {
        HStack(spacing: 0) {
            SideBySideHalf(
                line: row.left, number: row.left?.oldNumber, side: .left, onComment: onComment,
                openInIDE: openInIDE(.left), selectionKey: key(.left), isLastInHunk: isLastInHunk)
            ConnectorRibbonView(segment: connector, rowHeight: diffRowHeight).frame(width: connectorWidth)
            SideBySideHalf(
                line: row.right, number: row.right?.newNumber, side: .right, onComment: onComment,
                openInIDE: openInIDE(.right), selectionKey: key(.right), isLastInHunk: isLastInHunk)
        }
        .font(codeFont)
        .frame(height: diffRowHeight)
    }

    private func key(_ lane: DiffSelectionLane) -> DiffTextSelectionController.RowKey? {
        selectionPlace?.key(lane)
    }
}

private struct SideBySideHalf: View {
    @Environment(\.syntaxLanguage) private var language
    let line: DiffLine?
    let number: Int?
    let side: CodeLocation.Side
    let onComment: CommentRequest?
    let openInIDE: GutterIDEAction?
    let selectionKey: DiffTextSelectionController.RowKey?
    let isLastInHunk: Bool
    @Environment(\.diffTextSelection) private var selection

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                LineGutterButtons(
                    isHovered: line != nil && selection.isHovered(selectionKey), comment: commentAction,
                    openInIDE: line == nil ? nil : openInIDE)
                LineNumber(number, kind: line?.kind ?? .context)
            }
            .frame(maxHeight: .infinity)
            .background(SylvraColor.codeGutter)
            .commentOnClick(commentAction)
            if let line {
                HStack(spacing: 0) {
                    ChangeBar(kind: line.kind)
                    ScrollingCodeText(
                        text: line.attributedText(language: language), length: line.text.count,
                        selectionKey: selectionKey, isLastInHunk: isLastInHunk
                    )
                    .opacity(line.kind == .context ? contextOpacity : 1)
                    .padding(.leading, 8)
                }
                .frame(maxHeight: .infinity)
                .background(DiffColors.background(line.kind))
            } else {
                HatchPattern().frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .background(SylvraColor.codeSurface)
    }

    private var commentAction: ((Bool) -> Void)? {
        guard let onComment, let number, line != nil else { return nil }
        return { onComment(side, number, $0) }
    }
}

extension DiffTextSelectionController? {
    /// Whether the pointer is over this row lane (the diff tracks the pointer once, not every row).
    @MainActor
    func isHovered(_ key: DiffTextSelectionController.RowKey?) -> Bool {
        guard let self, let key else { return false }
        return self.hoverFlag(for: key).isHovered
    }
}

extension View {
    /// Clicking a line number starts a comment, like the gutter `+` button.
    fileprivate func commentOnClick(_ action: ((Bool) -> Void)?) -> some View {
        contentShape(Rectangle())
            .onTapGesture { action?(NSEvent.modifierFlags.contains(.shift)) }
    }
}

/// Hunk separator: a hairline with a capsule naming the enclosing scope and line range (pure).
struct HunkHeaderView: View {
    let hunk: Hunk
    /// Unchanged lines hidden above this hunk.
    var hiddenLines = 0
    /// The lines to reveal are loading.
    var isExpanding = false
    /// Reveals more lines above (`nil`: all of them).
    var expand: ((Int?) -> Void)?
    /// The hunk is noise, shown all the same: say so (and why it is shown when a finding lies in it).
    var noise: NoiseFold?

    static let step = 20

    var body: some View {
        HStack(spacing: 10) {
            hairline.frame(width: 24)
            if hiddenLines > 0, isExpanding {
                ProgressView().controlSize(.mini).help("Loading the file…")
            } else if hiddenLines > 0, let expand {
                HStack(spacing: 2) {
                    Button {
                        expand(Self.step)
                    } label: {
                        Label("\(min(Self.step, hiddenLines))", systemImage: "arrow.up.to.line.compact")
                    }
                    .help("Show \(min(Self.step, hiddenLines)) more lines above (⌥-click: all \(hiddenLines))")
                    .simultaneousGesture(TapGesture().modifiers(.option).onEnded { expand(nil) })
                    if hiddenLines > Self.step {
                        Button("All \(hiddenLines)") { expand(nil) }
                            .help("Show all \(hiddenLines) hidden lines above")
                    }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(SylvraColor.brandPrimary)
            }
            HStack(spacing: 6) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(SylvraColor.brandPrimary)
                if !hunk.section.isEmpty {
                    Text(hunk.section)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(1)
                }
                Text(verbatim: "lines \(hunk.newStart)–\(hunk.newStart + max(hunk.newCount - 1, 0))")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                if let noise {
                    RoleTag(role: .noise, reason: noise.reason)
                    if noise.hasFinding {
                        Label("A finding lies in it", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(SylvraColor.statusWarning)
                            .help("Classified as noise, but the AI review found something here: shown on purpose")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(SylvraColor.brandPrimary.opacity(0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(SylvraColor.brandPrimary.opacity(0.22)))
            hairline
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(SylvraColor.codeSurface)
    }

    private var hairline: some View {
        Rectangle().fill(SylvraColor.codeHairline).frame(height: 1)
    }
}

/// The slice of a change block's ribbon on this row: a curved band from the removed lines (left, coral)
/// to the added lines (right, green). Each row draws the whole block shape shifted by its index and clipped,
/// so the slices join into one continuous ribbon (pure, see specs/ux.md §7.2).
struct ConnectorRibbonView: View {
    let segment: ConnectorSegment?
    let rowHeight: CGFloat

    var body: some View {
        Canvas { context, size in
            // Hairline through unchanged rows keeps the two halves visually apart.
            context.fill(
                Path(CGRect(x: size.width / 2 - 0.5, y: 0, width: 1, height: size.height)),
                with: .color(SylvraColor.codeHairline))
            guard let segment else { return }
            context.translateBy(x: 0, y: -CGFloat(segment.indexInBlock) * rowHeight)
            let left = CGFloat(max(segment.leftRows, 0)) * rowHeight
            let right = CGFloat(max(segment.rightRows, 0)) * rowHeight
            let width = size.width
            var band = Path()
            band.move(to: CGPoint(x: 0, y: 1))
            band.addLine(to: CGPoint(x: width, y: 1))
            band.addLine(to: CGPoint(x: width, y: max(right - 1, 1)))
            band.addCurve(
                to: CGPoint(x: 0, y: max(left - 1, 1)),
                control1: CGPoint(x: width * 0.45, y: max(right - 1, 1)),
                control2: CGPoint(x: width * 0.55, y: max(left - 1, 1)))
            band.closeSubpath()
            let gradient = Gradient(colors: [
                SylvraColor.diffRemoved.opacity(0.42), SylvraColor.diffAdded.opacity(0.42),
            ])
            context.fill(
                band, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)))
            var edges = Path()
            edges.move(to: CGPoint(x: 0, y: 1))
            edges.addLine(to: CGPoint(x: width, y: 1))
            edges.move(to: CGPoint(x: width, y: max(right - 1, 1)))
            edges.addCurve(
                to: CGPoint(x: 0, y: max(left - 1, 1)),
                control1: CGPoint(x: width * 0.45, y: max(right - 1, 1)),
                control2: CGPoint(x: width * 0.55, y: max(left - 1, 1)))
            let edgeGradient = Gradient(colors: [
                SylvraColor.diffRemoved.opacity(0.85), SylvraColor.diffAdded.opacity(0.85),
            ])
            context.stroke(
                edges, with: .linearGradient(edgeGradient, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)),
                lineWidth: 1.5)
        }
        .background(SylvraColor.codeSurface)
        .frame(height: rowHeight)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The ribbon continued straight down through content inserted inside a change block (pure):
/// same colors, with the cross-section where the row above meets the next one.
struct RibbonContinuationView: View {
    /// Covered part of the width (0 = left), `nil` = only the hairline.
    let crossSection: ClosedRange<CGFloat>?

    var body: some View {
        Canvas { context, size in
            guard let crossSection else {
                context.fill(
                    Path(CGRect(x: size.width / 2 - 0.5, y: 0, width: 1, height: size.height)),
                    with: .color(SylvraColor.codeHairline))
                return
            }
            let width = size.width
            let rect = CGRect(
                x: crossSection.lowerBound * width, y: 0,
                width: (crossSection.upperBound - crossSection.lowerBound) * width, height: size.height)
            let gradient = Gradient(colors: [
                SylvraColor.diffRemoved.opacity(0.42), SylvraColor.diffAdded.opacity(0.42),
            ])
            context.fill(
                Path(rect), with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)))
            // The curved edge continues as a vertical line where it crossed the row boundary.
            let edgeGradient = Gradient(colors: [
                SylvraColor.diffRemoved.opacity(0.85), SylvraColor.diffAdded.opacity(0.85),
            ])
            for x in [crossSection.lowerBound, crossSection.upperBound] where x > 0.001 && x < 0.999 {
                var edge = Path()
                edge.move(to: CGPoint(x: x * width, y: 0))
                edge.addLine(to: CGPoint(x: x * width, y: size.height))
                context.stroke(
                    edge,
                    with: .linearGradient(edgeGradient, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)),
                    lineWidth: 1.5)
            }
        }
        .background(SylvraColor.codeSurface)
        .accessibilityHidden(true)
    }
}

/// Glowing bar at the gutter edge of changed lines (pure).
struct ChangeBar: View {
    let kind: DiffLine.Kind

    var body: some View {
        if let accent = DiffColors.accent(kind) {
            // The glow is a wider, faint capsule behind the bar: a shadow per row needed an offscreen pass
            // for every changed line on each frame of a resize.
            Capsule()
                .fill(accent)
                .frame(width: 3)
                .padding(.vertical, 1)
                .background {
                    Capsule().fill(accent.opacity(0.22)).frame(width: 9)
                }
        } else {
            Color.clear.frame(width: 3)
        }
    }
}

private struct LineNumber: View {
    let number: Int?
    let kind: DiffLine.Kind

    init(_ number: Int?, kind: DiffLine.Kind) {
        self.number = number
        self.kind = kind
    }

    var body: some View {
        Text(number.map(String.init) ?? "")
            .font(.system(size: 11, weight: kind == .context ? .regular : .semibold, design: .monospaced))
            .foregroundStyle(DiffColors.accent(kind).map { AnyShapeStyle($0.opacity(0.9)) } ?? AnyShapeStyle(.tertiary))
            .frame(width: 34, alignment: .trailing)
            .padding(.trailing, 8)
    }
}

#Preview {
    let hunk = UnifiedDiffParser.parse(DemoDiffLoader.diff).first?.hunks.first
    VStack(spacing: 0) {
        if let hunk {
            ForEach(Array(SideBySideRow.rows(for: hunk).enumerated()), id: \.offset) { _, row in
                SideBySideRowView(row: row) { _, _, _ in }
            }
        }
    }
    .frame(width: 900)
}
