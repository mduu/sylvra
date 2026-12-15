import Foundation

/// Pictures of what a change does to the system's structure (see specs/ux.md §6.3): changed logic as sequence
/// diagrams, data flows and interfaces as flows, each before and after; things moved to another place; and changed
/// contracts. Drawn from the agents' answer, moves also from the files Git renamed.
public struct ChangeVisuals: Hashable, Sendable, Codable {
    public var flows: [FlowDiagram]
    /// Changed logic: who calls whom in which order.
    public var sequences: [SequenceDiagram]
    public var moves: [MoveGroup]
    public var contracts: [ContractChange]

    public init(
        flows: [FlowDiagram] = [], sequences: [SequenceDiagram] = [], moves: [MoveGroup] = [],
        contracts: [ContractChange] = []
    ) {
        self.flows = flows
        self.sequences = sequences
        self.moves = moves
        self.contracts = contracts
    }

    private enum CodingKeys: String, CodingKey { case flows, sequences, moves, contracts }

    // Visuals cached before sequence diagrams decode without them.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        flows = try container.decodeIfPresent([FlowDiagram].self, forKey: .flows) ?? []
        sequences = try container.decodeIfPresent([SequenceDiagram].self, forKey: .sequences) ?? []
        moves = try container.decodeIfPresent([MoveGroup].self, forKey: .moves) ?? []
        contracts = try container.decodeIfPresent([ContractChange].self, forKey: .contracts) ?? []
    }

    public var isEmpty: Bool { flows.isEmpty && sequences.isEmpty && moves.isEmpty && contracts.isEmpty }

    /// The diagrams in the order they are shown: the logic first, then data flows and interfaces.
    public var diagrams: [ChangeDiagram] {
        sequences.map(ChangeDiagram.sequence)
            + flows.sorted { $0.kind.order < $1.kind.order }.map(ChangeDiagram.flow)
    }

    /// The contract an interface in a flow stands for (same name), to show its members.
    public func contract(named name: String) -> ContractChange? {
        contracts.first { $0.name.compare(name, options: [.caseInsensitive]) == .orderedSame }
    }

    /// How many flows, moves and contracts at most are kept.
    static let maxFlows = 4
    static let maxSequences = 3
    static let maxParticipants = 8
    static let maxMessages = 24
    static let maxNodes = 16
    static let maxMoves = 12
    static let maxContracts = 8
    static let maxMembers = 16
}

/// How a part of a picture differs from before.
public enum ElementChange: String, Codable, Sendable, CaseIterable {
    /// Only after the change.
    case added
    /// Only before the change.
    case removed
    /// Before and after, but different.
    case changed
    /// The same before and after: context to follow the flow.
    case unchanged

    init(raw: String?) { self = raw.flatMap(Self.init(rawValue:)) ?? .unchanged }
}

/// One diagram of the change: a sequence (logic) or a flow (data, interface).
public enum ChangeDiagram: Identifiable, Hashable, Sendable {
    case sequence(SequenceDiagram)
    case flow(FlowDiagram)

    public var id: String {
        switch self {
        case .sequence(let diagram): "sequence:\(diagram.title)"
        case .flow(let diagram): "flow:\(diagram.title)"
        }
    }

    public var title: String {
        switch self {
        case .sequence(let diagram): diagram.title
        case .flow(let diagram): diagram.title
        }
    }

    public var summary: String {
        switch self {
        case .sequence(let diagram): diagram.summary
        case .flow(let diagram): diagram.summary
        }
    }

    /// Logic is drawn as a sequence; older reviews may still have a control flow.
    public var kind: FlowDiagram.Kind {
        switch self {
        case .sequence: .control
        case .flow(let diagram): diagram.kind
        }
    }
}

/// A data or interface flow the change alters (logic is a `SequenceDiagram`; older reviews drew it as a control
/// flow): its parts (nodes) and what goes between them (edges). Before is everything but what was added; after
/// everything but what was removed.
public struct FlowDiagram: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// The logic: what calls what (now drawn as a sequence).
        case control
        /// Where data comes in, how it is transformed, where it goes.
        case data
        /// Who provides an interface and who requires it (drawn like UML: ball and socket).
        case interface

        var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    }

    /// What an edge means.
    public enum Relation: String, Codable, Sendable {
        /// Calls the other part.
        case calls
        /// Passes data to the other part.
        case passes
        /// Provides (implements) the interface it points to.
        case provides
        /// Requires (uses) the interface it points to.
        case requires
    }

    public enum NodeKind: String, Codable, Sendable, CaseIterable {
        /// Where the flow starts: an endpoint, a UI action, a job, an event.
        case entry
        case component
        case function
        /// A value or message passed along.
        case data
        /// A database, file or cache.
        case store
        /// Another system.
        case external
        /// An interface (protocol, API) parts provide or require.
        case interface
    }

    public struct Node: Identifiable, Hashable, Sendable, Codable {
        public let id: String
        public let label: String
        public let kind: NodeKind
        public let change: ElementChange
        /// A few words on what changed (shown in the tooltip).
        public var detail: String?
        public var location: CodeLocationText?

        public init(
            id: String, label: String, kind: NodeKind = .component, change: ElementChange = .unchanged,
            detail: String? = nil, location: CodeLocationText? = nil
        ) {
            self.id = id
            self.label = label
            self.kind = kind
            self.change = change
            self.detail = detail
            self.location = location
        }
    }

    public struct Edge: Hashable, Sendable, Codable {
        public let from: String
        public let to: String
        public var label: String?
        public let change: ElementChange
        /// `nil`: calls in a control flow, passes data in a data flow.
        public var relation: Relation?

        public init(
            from: String, to: String, label: String? = nil, change: ElementChange = .unchanged,
            relation: Relation? = nil
        ) {
            self.from = from
            self.to = to
            self.label = label
            self.change = change
            self.relation = relation
        }
    }

    public var id: String { title }
    public let title: String
    public let kind: Kind
    /// How it differs from before, in one sentence.
    public let summary: String
    public let nodes: [Node]
    public let edges: [Edge]

    public init(title: String, kind: Kind = .data, summary: String = "", nodes: [Node], edges: [Edge]) {
        self.title = title
        self.kind = kind
        self.summary = summary
        self.nodes = nodes
        self.edges = edges
    }

    /// How visible a part is between before (`0`) and after (`1`): what was added fades in, what was removed
    /// fades out, the rest stays. `nil`: both sides at once, everything visible.
    public static func visibility(of change: ElementChange, at blend: Double?) -> Double {
        guard let blend else { return 1 }
        let clamped = min(max(blend, 0), 1)
        switch change {
        case .added: return clamped
        case .removed: return 1 - clamped
        case .changed, .unchanged: return 1
        }
    }

    /// Drawn like UML (ball and socket): an interface flow whose parts provide or require an interface node.
    public var isInterfaceDiagram: Bool {
        kind == .interface && nodes.contains { $0.kind == .interface }
            && edges.contains { $0.relation == .provides || $0.relation == .requires }
    }

    /// Changed parts, for the overview ("2 added, 1 removed").
    public var counts: [ElementChange: Int] {
        Dictionary(grouping: nodes.map(\.change) + edges.map(\.change), by: { $0 }).mapValues(\.count)
    }
}

/// Things moved from one place to another: a namespace, module, component, type or folder.
public struct MoveGroup: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case namespace, module, component, type, folder
    }

    public var id: String { "\(from)→\(to)" }
    public let kind: Kind
    public let from: String
    public let to: String
    /// What moved (names or files), at most a few.
    public var items: [String]
    public var reason: String?
    public var location: CodeLocationText?
    /// Found from the files Git renamed, not reported by an agent.
    public var isFromGit: Bool

    public init(
        kind: Kind, from: String, to: String, items: [String] = [], reason: String? = nil,
        location: CodeLocationText? = nil, isFromGit: Bool = false
    ) {
        self.kind = kind
        self.from = from
        self.to = to
        self.items = items
        self.reason = reason
        self.location = location
        self.isFromGit = isFromGit
    }
}

/// A changed contract other code or systems rely on, with its changed members before and after.
public struct ContractChange: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// A public interface, protocol or API of a module.
        case interface
        /// An HTTP, gRPC or other remote endpoint.
        case endpoint
        /// A DTO, message format or data schema.
        case schema
        case event
        case database
        case config
        case other
    }

    /// Who the contract reaches beyond this change.
    public enum Reach: String, Codable, Sendable, CaseIterable {
        /// Published: other systems, teams or customers rely on it (a public or partner API, events on a shared
        /// bus, a shared database, a published package).
        case external
        /// Only code in this repository or service uses it.
        case `internal`
    }

    public struct Member: Identifiable, Hashable, Sendable, Codable {
        public var id: String { name }
        public let name: String
        public let change: ElementChange
        public var before: String?
        public var after: String?
        /// Existing consumers break without being adapted.
        public var isBreaking: Bool

        public init(
            name: String, change: ElementChange, before: String? = nil, after: String? = nil, isBreaking: Bool = false
        ) {
            self.name = name
            self.change = change
            self.before = before
            self.after = after
            self.isBreaking = isBreaking
        }
    }

    public var id: String { name }
    public let name: String
    public let kind: Kind
    public var summary: String
    /// Who relies on it, if known.
    public var consumers: [String]
    public var members: [Member]
    public var location: CodeLocationText?
    /// The agent called it breaking, or a member breaks it.
    public var isBreaking: Bool
    /// `nil` for reviews from before the reach was asked (treated as external: rather looked at once too often).
    public var reach: Reach?
    /// Why it is external or internal ("OpenAPI spec in api/public", "a team path in `published`").
    public var reachReason: String?

    /// Other systems may depend on it.
    public var isExternal: Bool { reach != .internal }
    /// Existing consumers elsewhere break: always at least a major finding.
    public var breaksOtherSystems: Bool { isExternal && isBreaking }

    public init(
        name: String, kind: Kind, summary: String = "", consumers: [String] = [], members: [Member] = [],
        location: CodeLocationText? = nil, isBreaking: Bool = false, reach: Reach? = nil, reachReason: String? = nil
    ) {
        self.reach = reach
        self.reachReason = reachReason
        self.name = name
        self.kind = kind
        self.summary = summary
        self.consumers = consumers
        self.members = members
        self.location = location
        self.isBreaking = isBreaking || members.contains(where: \.isBreaking)
    }
}
