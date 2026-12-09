import SwiftUI

/// Any diagram of the change (pure): a sequence for logic, ball and socket for interfaces, a flow otherwise.
struct ChangeDiagramView: View {
    let diagram: ChangeDiagram
    var blend: Double?
    var isCompact = false
    var contract: (String) -> ContractChange? = { _ in nil }
    var open: (CodeLocationText) -> Void = { _ in }

    static func size(of diagram: ChangeDiagram, isCompact: Bool) -> CGSize {
        switch diagram {
        case .sequence(let sequence): SequenceDiagramView.size(of: sequence, isCompact: isCompact)
        case .flow(let flow) where flow.isInterfaceDiagram: InterfaceDiagramView.size(of: flow, isCompact: isCompact)
        case .flow(let flow): FlowDiagramView.size(of: flow, isCompact: isCompact)
        }
    }

    var body: some View {
        switch diagram {
        case .sequence(let sequence):
            SequenceDiagramView(diagram: sequence, blend: blend, isCompact: isCompact, open: open)
        case .flow(let flow) where flow.isInterfaceDiagram:
            InterfaceDiagramView(flow: flow, blend: blend, isCompact: isCompact, contract: contract, open: open)
        case .flow(let flow):
            FlowDiagramView(flow: flow, blend: blend, isCompact: isCompact, open: open)
        }
    }
}

/// A diagram scaled to fit the space it gets (pure): the overview's thumbnail (compact, a fixed height, only
/// shrinking), or the large view (all the space, growing a little, scrolling when it would get too small to read).
struct FittedDiagramView: View {
    let diagram: ChangeDiagram
    var blend: Double?
    var isCompact = true
    /// The thumbnail's height (`nil`: all the space there is).
    var height: CGFloat? = 96
    var contract: (String) -> ContractChange? = { _ in nil }
    var open: (CodeLocationText) -> Void = { _ in }

    private static let largestScale: CGFloat = 1.3
    /// Below this, the large view scrolls instead of shrinking further.
    private static let smallestScale: CGFloat = 0.6

    var body: some View {
        let size = ChangeDiagramView.size(of: diagram, isCompact: isCompact)
        GeometryReader { geometry in
            let fit = min(
                geometry.size.width / size.width, (height ?? geometry.size.height) / size.height,
                isCompact ? 1 : Self.largestScale)
            let view = ChangeDiagramView(
                diagram: diagram, blend: blend, isCompact: isCompact, contract: contract, open: open)
            if isCompact || fit >= Self.smallestScale {
                view
                    .scaleEffect(fit, anchor: .topLeading)
                    .frame(width: size.width * fit, height: size.height * fit, alignment: .topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    view
                        .scaleEffect(Self.smallestScale, anchor: .topLeading)
                        .frame(
                            width: size.width * Self.smallestScale, height: size.height * Self.smallestScale,
                            alignment: .topLeading)
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(!isCompact)
    }
}
