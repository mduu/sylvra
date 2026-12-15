import Foundation

// MARK: From the agents' answers

extension ChangeVisuals {
    /// The agents' pictures, checked and merged: a flow needs at least two nodes, one edge and something that
    /// changed (a sequence two messages); edges to unknown nodes are dropped; places only in files of the pull request. Flows and contracts
    /// several agents drew once (the first wins; a contract gets the members the others add). Moves from the files
    /// Git renamed come first. `nil` when nothing is left.
    static func merged(
        _ raws: [AgentReviewOutput.Visuals], files: [ReviewableFile], published: [String] = []
    ) -> ChangeVisuals? {
        let byPath = Set(files.map(\.path))
        func location(_ path: String?, _ line: Int?) -> CodeLocationText? {
            guard let path, byPath.contains(path) else { return nil }
            let line = max(line ?? 1, 1)
            return CodeLocationText(path: path, startLine: line, endLine: line)
        }
        var visuals = ChangeVisuals(moves: renames(in: files))
        for raw in raws {
            for flow in raw.flows ?? [] {
                guard let flow = Self.flow(flow, location: location),
                    !visuals.flows.contains(where: { Self.isSameFlow($0, flow) })
                else { continue }
                visuals.flows.append(flow)
            }
            for sequence in raw.sequences ?? [] {
                guard let sequence = Self.sequence(sequence, location: location),
                    !visuals.sequences.contains(where: { Self.isSameTitle($0.title, sequence.title) })
                else { continue }
                visuals.sequences.append(sequence)
            }
            for move in raw.moves ?? [] {
                let from = move.from.trimmingCharacters(in: .whitespaces)
                let to = move.to.trimmingCharacters(in: .whitespaces)
                guard !from.isEmpty, !to.isEmpty, from != to,
                    !visuals.moves.contains(where: { Self.sameName($0.from, from) && Self.sameName($0.to, to) })
                else { continue }
                visuals.moves.append(
                    MoveGroup(
                        kind: move.kind.flatMap(MoveGroup.Kind.init(rawValue:)) ?? .component, from: from, to: to,
                        items: Array((move.items ?? []).prefix(8)), reason: move.reason?.nonEmpty,
                        location: location(move.path, move.line)))
            }
            for contract in raw.contracts ?? [] {
                add(contract, location: location(contract.path, contract.line), to: &visuals.contracts)
            }
        }
        visuals.flows = Array(visuals.flows.prefix(maxFlows))
        visuals.sequences = Array(visuals.sequences.prefix(maxSequences))
        visuals.moves = Array(visuals.moves.prefix(maxMoves))
        // The team's published paths before the cut: a contract they make external must not fall away.
        visuals.markPublished(published)
        visuals.contracts = Array(sortedContracts(visuals.contracts).prefix(maxContracts))
        return visuals.isEmpty ? nil : visuals
    }

    private static func flow(
        _ raw: AgentReviewOutput.Visuals.Flow, location: (String?, Int?) -> CodeLocationText?
    ) -> FlowDiagram? {
        var seen = Set<String>()
        let nodes = raw.nodes.compactMap { node -> FlowDiagram.Node? in
            let label = node.label.trimmingCharacters(in: .whitespaces)
            guard !node.id.isEmpty, !label.isEmpty, seen.insert(node.id).inserted else { return nil }
            return FlowDiagram.Node(
                id: node.id, label: label, kind: node.kind.flatMap(FlowDiagram.NodeKind.init(rawValue:)) ?? .component,
                change: ElementChange(raw: node.change), detail: node.detail?.nonEmpty,
                location: location(node.path, node.line))
        }.prefix(maxNodes)
        let ids = Set(nodes.map(\.id))
        var edgeKeys = Set<String>()
        let edges = (raw.edges ?? []).compactMap { edge -> FlowDiagram.Edge? in
            guard ids.contains(edge.from), ids.contains(edge.to), edge.from != edge.to,
                edgeKeys.insert("\(edge.from)→\(edge.to)|\(edge.label ?? "")").inserted
            else { return nil }
            return FlowDiagram.Edge(
                from: edge.from, to: edge.to, label: edge.label?.nonEmpty, change: ElementChange(raw: edge.change),
                relation: edge.relation.flatMap(FlowDiagram.Relation.init(rawValue:)))
        }
        let title = raw.title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, nodes.count >= 2, !edges.isEmpty,
            nodes.contains(where: { $0.change != .unchanged }) || edges.contains(where: { $0.change != .unchanged })
        else { return nil }
        return FlowDiagram(
            title: title, kind: raw.kind.flatMap(FlowDiagram.Kind.init(rawValue:)) ?? .data,
            summary: raw.summary ?? "", nodes: Array(nodes), edges: edges)
    }

    private static func add(
        _ raw: AgentReviewOutput.Visuals.Contract, location: CodeLocationText?, to contracts: inout [ContractChange]
    ) {
        let name = raw.name.trimmingCharacters(in: .whitespaces)
        let members = (raw.members ?? []).compactMap { member -> ContractChange.Member? in
            let memberName = member.name.trimmingCharacters(in: .whitespaces)
            guard !memberName.isEmpty else { return nil }
            return ContractChange.Member(
                name: memberName, change: ElementChange(raw: member.change), before: member.before?.nonEmpty,
                after: member.after?.nonEmpty, isBreaking: member.breaking ?? false)
        }
        guard !name.isEmpty, !members.isEmpty || raw.summary?.nonEmpty != nil else { return }
        let reach = raw.reach.flatMap(ContractChange.Reach.init(rawValue:)) ?? .external
        if let index = contracts.firstIndex(where: { sameName($0.name, name) }) {
            for member in members where !contracts[index].members.contains(where: { $0.name == member.name }) {
                contracts[index].members.append(member)
            }
            contracts[index].members = Array(contracts[index].members.prefix(maxMembers))
            contracts[index].isBreaking =
                contracts[index].isBreaking || raw.breaking == true || members.contains(where: \.isBreaking)
            // Agents that disagree: external, rather looked at once too often.
            if contracts[index].reach == .internal, reach != .internal {
                contracts[index].reach = reach
                contracts[index].reachReason = raw.reachReason?.nonEmpty
            }
            return
        }
        contracts.append(
            ContractChange(
                name: name, kind: raw.kind.flatMap(ContractChange.Kind.init(rawValue:)) ?? .other,
                summary: raw.summary ?? "", consumers: Array((raw.consumers ?? []).prefix(6)),
                members: Array(members.prefix(maxMembers)), location: location, isBreaking: raw.breaking ?? false,
                reach: reach, reachReason: raw.reachReason?.nonEmpty))
    }

    /// Files Git renamed into another folder, one move per pair of folders (a rename in the same folder is no move).
    static func renames(in files: [ReviewableFile]) -> [MoveGroup] {
        var moves: [MoveGroup] = []
        for file in files {
            guard let previous = file.previousPath else { continue }
            let from = (previous as NSString).deletingLastPathComponent
            let to = file.directory
            guard from != to else { continue }
            let item = (file.path as NSString).lastPathComponent
            if let index = moves.firstIndex(where: { $0.from == from && $0.to == to }) {
                moves[index].items.append(item)
            } else {
                moves.append(
                    MoveGroup(
                        kind: .folder, from: from.isEmpty ? "/" : from, to: to.isEmpty ? "/" : to, items: [item],
                        isFromGit: true))
            }
        }
        return moves
    }

    /// Two agents drew the same flow when they named it alike.
    private static func isSameFlow(_ lhs: FlowDiagram, _ rhs: FlowDiagram) -> Bool {
        isSameTitle(lhs.title, rhs.title)
    }

    private static func isSameTitle(_ lhs: String, _ rhs: String) -> Bool {
        sameName(lhs, rhs) || ReviewMerger.overlap(ReviewMerger.stems(lhs), ReviewMerger.stems(rhs)) >= 0.6
    }

    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

extension String {
    fileprivate var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: Contracts other systems rely on

extension ChangeVisuals {
    /// External contracts first, breaking ones first within each reach; otherwise in the agents' order.
    static func sortedContracts(_ contracts: [ContractChange]) -> [ContractChange] {
        func rank(_ contract: ContractChange) -> Int { (contract.isExternal ? 0 : 2) + (contract.isBreaking ? 0 : 1) }
        return contracts.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// Contracts in the team's `published` paths are external, whatever the agents said.
    mutating func markPublished(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        for index in contracts.indices {
            guard contracts[index].reach != .external, let path = contracts[index].location?.path,
                paths.contains(where: { Glob.matches($0, path) })
            else { continue }
            contracts[index].reach = .external
            contracts[index].reachReason = String(localized: "In a path the team marks as published")
        }
    }
}
