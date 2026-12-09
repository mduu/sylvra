import Foundation

/// Places a flow's nodes in columns from left to right along its edges (a layered layout): each node one column
/// after the nodes that lead to it, ordered within its column to keep edges from crossing. Both sides of the
/// change are laid out together, so a node keeps its place when switching between before and after.
public enum FlowLayout {
    public struct Place: Hashable, Sendable {
        public let column: Int
        /// The row within the column, centered against the tallest column (may be half a row).
        public let row: Double
    }

    public struct Result: Equatable, Sendable {
        public let places: [String: Place]
        public let columns: Int
        public let rows: Int
    }

    public static func layout(_ flow: FlowDiagram) -> Result {
        let ids = flow.nodes.map(\.id)
        guard !ids.isEmpty else { return Result(places: [:], columns: 0, rows: 0) }
        let forward = acyclicEdges(ids: ids, edges: flow.edges)
        let columnOf = columns(ids: ids, edges: forward)
        let columnCount = (columnOf.values.max() ?? 0) + 1
        var layers = (0..<columnCount).map { column in ids.filter { columnOf[$0] == column } }
        order(&layers, edges: forward)
        let rows = layers.map(\.count).max() ?? 0
        var places: [String: Place] = [:]
        for (column, layer) in layers.enumerated() {
            let offset = Double(rows - layer.count) / 2
            for (row, id) in layer.enumerated() {
                places[id] = Place(column: column, row: Double(row) + offset)
            }
        }
        return Result(places: places, columns: columnCount, rows: rows)
    }

    /// The edges without those that close a cycle (found by a depth-first search in the nodes' order), so every
    /// node gets a column; the dropped edges are still drawn, backwards.
    static func acyclicEdges(ids: [String], edges: [FlowDiagram.Edge]) -> [(String, String)] {
        let pairs = edges.map { ($0.from, $0.to) }
        let outgoing = Dictionary(grouping: pairs, by: \.0).mapValues { $0.map(\.1) }
        var state: [String: Int] = [:]  // 1: on the current path, 2: done
        var back = Set<String>()
        func visit(_ id: String) {
            state[id] = 1
            for next in outgoing[id] ?? [] {
                switch state[next] {
                case 1: back.insert("\(id)→\(next)")
                case nil: visit(next)
                default: break
                }
            }
            state[id] = 2
        }
        // Sources first, so a cycle is cut where the flow comes back, not where it starts.
        let targets = Set(pairs.map(\.1))
        for id in ids.filter({ !targets.contains($0) }) + ids where state[id] == nil { visit(id) }
        return pairs.filter { !back.contains("\($0.0)→\($0.1)") }
    }

    /// Each node's column: the longest path to it from a node nothing leads to.
    static func columns(ids: [String], edges: [(String, String)]) -> [String: Int] {
        var column = Dictionary(uniqueKeysWithValues: ids.map { ($0, 0) })
        var incoming = Dictionary(grouping: edges, by: \.1).mapValues(\.count)
        let outgoing = Dictionary(grouping: edges, by: \.0).mapValues { $0.map(\.1) }
        var ready = ids.filter { incoming[$0, default: 0] == 0 }
        while !ready.isEmpty {
            let id = ready.removeFirst()
            for next in outgoing[id] ?? [] {
                column[next] = max(column[next] ?? 0, (column[id] ?? 0) + 1)
                incoming[next, default: 0] -= 1
                if incoming[next] == 0 { ready.append(next) }
            }
        }
        return column
    }

    /// Orders each column by the average row of its neighbours, a few sweeps right and left (fewer crossings).
    static func order(_ layers: inout [[String]], edges: [(String, String)]) {
        guard layers.count > 1 else { return }
        let predecessors = Dictionary(grouping: edges, by: \.1).mapValues { $0.map(\.0) }
        let successors = Dictionary(grouping: edges, by: \.0).mapValues { $0.map(\.1) }
        func sort(_ index: Int, by neighbours: [String: [String]], in reference: [String]) {
            let position = Dictionary(uniqueKeysWithValues: reference.enumerated().map { ($1, Double($0)) })
            let current = layers[index]
            let keys = current.enumerated().map { offset, id -> (Double, Int) in
                let rows = (neighbours[id] ?? []).compactMap { position[$0] }
                // Without neighbours there, a node keeps its place.
                return (rows.isEmpty ? Double(offset) : rows.reduce(0, +) / Double(rows.count), offset)
            }
            layers[index] = zip(current, keys).sorted { $0.1 < $1.1 }.map(\.0)
        }
        for _ in 0..<3 {
            for index in 1..<layers.count { sort(index, by: predecessors, in: layers[index - 1]) }
            for index in stride(from: layers.count - 2, through: 0, by: -1) {
                sort(index, by: successors, in: layers[index + 1])
            }
        }
    }
}
