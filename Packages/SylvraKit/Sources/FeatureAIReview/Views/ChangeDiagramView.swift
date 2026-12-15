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

/// A diagram shrunk to fit a thumbnail (pure): the overview's, a fixed height, never enlarged. The large view
/// zooms and pans instead (`ZoomableDiagramView`).
struct FittedDiagramView: View {
    let diagram: ChangeDiagram
    var height: CGFloat = 96

    var body: some View {
        let size = ChangeDiagramView.size(of: diagram, isCompact: true)
        GeometryReader { geometry in
            let fit = min(geometry.size.width / size.width, height / size.height, 1)
            ChangeDiagramView(diagram: diagram, isCompact: true)
                .scaleEffect(fit, anchor: .topLeading)
                .frame(width: size.width * fit, height: size.height * fit, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}
