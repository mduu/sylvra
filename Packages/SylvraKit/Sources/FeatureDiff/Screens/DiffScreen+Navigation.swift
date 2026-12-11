import SwiftUI
import SylvraCore

/// Getting around the diff: the overview ruler beside it and ⌘-click on a name.
extension DiffScreen {
    /// The overview beside the diff: marks jump to their row, the rest scrolls like a scroll bar.
    func overviewRuler(_ proxy: ScrollViewProxy) -> some View {
        DiffOverviewRulerPanel(model: model, geometry: scrollGeometry) { anchor in
            withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(anchor, anchor: .center) }
        } scroll: { fraction in
            guard let geometry = scrollGeometry else { return }
            let content = geometry.contentSize.height
            let visible = geometry.containerSize.height
            let target = min(max(fraction * content - visible / 2, 0), max(content - visible, 0))
            scrollPosition.scrollTo(y: target)
        }
    }

    /// ⌘-click: the name under the pointer, to its declaration or usages (new side; an old line's own number).
    func lookUpSymbol(at location: CGPoint) {
        let offset = min(model.horizontalOffset, model.maxHorizontalOffset(diffWidth: diffWidth.value))
        let hunks: (String) -> [Hunk] = { path in model.files.first { $0.path == path }.map(model.hunks(for:)) ?? [] }
        guard let symbol = textSelection.symbol(at: location, horizontalOffset: offset, hunks: hunks) else { return }
        let place = DiffPlace(path: symbol.path, line: symbol.line.newNumber ?? symbol.line.oldNumber ?? 1)
        Task { await model.lookUp(symbol.name, at: place, lineText: symbol.line.text) }
    }
}
