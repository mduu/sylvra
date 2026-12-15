import Foundation

extension AIReviewClipboard {
    /// The change's pictures as Markdown: each diagram in Mermaid with what differs colored (renders on GitHub
    /// and in most Markdown viewers): logic as a sequence diagram, data flows and interfaces as flowcharts; moves
    /// and contracts as lists.
    public static func visuals(_ visuals: ChangeVisuals) -> String {
        var parts = ["## Change visuals"]
        for diagram in visuals.diagrams {
            var lines = ["### \(diagram.kind.title): \(diagram.title)"]
            if !diagram.summary.isEmpty { lines.append(diagram.summary) }
            switch diagram {
            case .sequence(let sequence):
                lines.append("```mermaid\n\(mermaid(sequence))\n```")
                lines.append("Green band: added · red band, ✗: removed · orange band: changed.")
            case .flow(let flow):
                lines.append("```mermaid\n\(mermaid(flow))\n```")
                lines.append("Green: added · red, dashed: removed · orange: changed.")
            }
            parts.append(lines.joined(separator: "\n\n"))
        }
        if !visuals.moves.isEmpty {
            parts.append(
                (["### Moved"]
                    + visuals.moves.map { move in
                        var line = "- \(move.kind.rawValue) `\(move.from)` → `\(move.to)`"
                        if !move.items.isEmpty { line += ": " + move.items.map { "`\($0)`" }.joined(separator: ", ") }
                        if let reason = move.reason { line += " — \(reason)" }
                        if move.isFromGit { line += " (renamed by Git)" }
                        return line
                    }).joined(separator: "\n"))
        }
        if !visuals.contracts.isEmpty {
            parts.append((["### Changed contracts"] + visuals.contracts.map(contract)).joined(separator: "\n\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    private static func contract(_ contract: ContractChange) -> String {
        var lines = [
            "- **\(contract.isBreaking ? "⚠️ Breaking · " : "")\(contract.isExternal ? "external" : "internal") "
                + "\(contract.kind.rawValue) `\(contract.name)`**"
                + (contract.location.map { " (`\($0.path):\($0.startLine)`)" } ?? "")
                + (contract.summary.isEmpty ? "" : ": \(contract.summary)")
        ]
        if !contract.consumers.isEmpty { lines.append("  Used by: \(contract.consumers.joined(separator: ", "))") }
        if let reason = contract.reachReason { lines.append("  Reach: \(reason)") }
        for member in contract.members {
            var line = "  - \(member.change.symbol ?? "·") `\(member.name)`"
            switch (member.before, member.after) {
            case (let before?, let after?) where member.change == .changed: line += ": `\(before)` → `\(after)`"
            case (_, let after?) where member.change != .removed: line += ": `\(after)`"
            case (let before?, _): line += ": `\(before)`"
            default: break
            }
            if member.isBreaking { line += " — breaking" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// A Mermaid flowchart from left to right; nodes by kind (entry, store, external, data), the changes as
    /// classes and link styles.
    static func mermaid(_ flow: FlowDiagram) -> String {
        let ids = Dictionary(uniqueKeysWithValues: flow.nodes.enumerated().map { ($1.id, "n\($0)") })
        func label(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\"", with: "#quot;") + "\""
        }
        var lines = ["flowchart LR"]
        for node in flow.nodes {
            guard let id = ids[node.id] else { continue }
            let text = label(node.label)
            let shape = shape(node.kind, text)
            lines.append("  \(id)\(shape):::\(node.change.rawValue)")
        }
        var styles: [String] = []
        for (index, edge) in flow.edges.enumerated() {
            guard let from = ids[edge.from], let to = ids[edge.to] else { continue }
            let arrow = arrow(edge)
            lines.append("  \(from) \(arrow)" + (edge.label.map { "|\(label($0))|" } ?? "") + " \(to)")
            if let color = color(edge.change) { styles.append("  linkStyle \(index) stroke:\(color),stroke-width:2px") }
        }
        lines += styles
        lines += [
            "  classDef added fill:#DDF5E9,stroke:#1E9E6A,stroke-width:2px",
            "  classDef removed fill:#FBE3E7,stroke:#D8435E,stroke-width:2px,stroke-dasharray:5 4",
            "  classDef changed fill:#FDEFD9,stroke:#E8891C,stroke-width:2px",
            "  classDef unchanged fill:#F4F4F6,stroke:#9A98A6",
        ]
        return lines.joined(separator: "\n")
    }

    private static func shape(_ kind: FlowDiagram.NodeKind, _ text: String) -> String {
        switch kind {
        case .entry: "([\(text)])"
        case .store: "[(\(text))]"
        case .external: "{{\(text)}}"
        case .data: "[/\(text)/]"
        case .interface: "((\(text)))"
        case .component, .function: "[\(text)]"
        }
    }

    /// UML: a provider's line ends in the ball (a circle), a consumer's is a dashed dependency.
    private static func arrow(_ edge: FlowDiagram.Edge) -> String {
        switch edge.relation {
        case .provides: edge.change == .removed ? "-.-o" : "--o"
        case .requires: "-.->"
        default: edge.change == .removed ? "-.->" : "-->"
        }
    }

    /// A Mermaid sequence diagram: removed and added messages where they were and are, in colored bands.
    static func mermaid(_ sequence: SequenceDiagram) -> String {
        let ids = Dictionary(uniqueKeysWithValues: sequence.participants.enumerated().map { ($1.id, "p\($0)") })
        func text(_ value: String) -> String {
            value.replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "\n", with: " ")
        }
        var lines = ["sequenceDiagram"]
        for participant in sequence.participants {
            guard let id = ids[participant.id] else { continue }
            let mark = participant.change == .unchanged ? "" : " (\(participant.change.rawValue))"
            lines.append("  participant \(id) as \(text(participant.label))\(mark)")
        }
        for message in sequence.messages {
            guard let from = ids[message.from], let to = ids[message.to] else { continue }
            let arrow =
                switch message.kind {
                case .call: "->>"
                case .reply: "-->>"
                case .async: "-)"
                }
            let label = (message.change == .removed ? "✗ " : "") + text(message.label)
            let line = "\(from)\(arrow)\(to): \(label)"
            if let band = band(message.change) {
                lines += ["  rect \(band)", "    \(line)", "  end"]
            } else {
                lines.append("  \(line)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func band(_ change: ElementChange) -> String? {
        switch change {
        case .added: "rgba(30, 158, 106, 0.18)"
        case .removed: "rgba(216, 67, 94, 0.18)"
        case .changed: "rgba(232, 137, 28, 0.18)"
        case .unchanged: nil
        }
    }

    private static func color(_ change: ElementChange) -> String? {
        switch change {
        case .added: "#1E9E6A"
        case .removed: "#D8435E"
        case .changed: "#E8891C"
        case .unchanged: nil
        }
    }
}
