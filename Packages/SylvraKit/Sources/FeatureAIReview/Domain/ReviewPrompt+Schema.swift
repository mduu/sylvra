import Foundation

extension ReviewRequest {
    /// What to draw: only what really changed, in a structure Sylvra lays out itself.
    static let visualsTask = """
        ## Visuals

        Also draw what the change does to the system's structure (`visuals`), so a reviewer sees it at a glance. \
        Draw only what really changed and leave a list empty when nothing of its kind changed: most changes need \
        no flow, and a small fix needs no visuals at all.

        Each diagram shows before and after in one: mark every part with `change`: added (only after the \
        change), removed (only before), changed (in both, but different; say how in its `detail`) or unchanged \
        (context needed to follow it, few). Before is everything but the added parts, after everything but the \
        removed ones, so a replaced call is one removed and one added part. `title` names it ("Invoice export"), \
        `summary` says in one sentence how it differs from before. Give `path` and `line` of a part when it is in \
        the diff. Give each part a short stable `id` and a `label` (the name as in code, or a few words).

        - `sequences`: when the logic changes (what calls what, in which order, under which condition), a UML \
        sequence diagram (at most two): `participants` from left to right in the order they first take part (2 to \
        6: objects, services, functions, external systems; `kind` entry, component, function, store, external), \
        and `messages` from top to bottom in the order they happen (3 to 16): `from`, `to` (the same for a call to \
        itself), `label` (the call with its key argument, as in code: "export(format)", or a few words), `kind` \
        (call, reply: the answer to a call, only where the result matters; async: an event, message or task sent \
        without waiting). List removed and added messages in one sequence, each where it was or is: a call moved \
        to another place is one removed and one added message.
        - `flows`: when a data flow or an interface between parts changes, one diagram per flow (at most three) \
        with 3 to 12 `nodes` (`kind`: entry: where it starts, such as an endpoint, UI action, job or event; \
        component; function; data: a value or message passed along; store: a database, file or cache; external: \
        another system; interface: a protocol, interface or API other parts provide or require) and `edges` \
        (`from`, `to`, `label`). Data flow (`kind` data): from where data comes in, through what transforms it, to \
        where it is stored or sent; label each edge with the data and its shape ("[InvoiceItem]", "CSV rows", \
        "total: Decimal"), not the call. Interface (`kind` interface): one node of kind interface per interface \
        (its name as in code, the same as in `contracts` when it changed there), an edge from each part that \
        implements it to it with `relation` provides, and from each part that uses it to it with `relation` \
        requires; the label may name what the part uses of it.
        - `moves`: things moved to another place: namespaces, modules, components, types or folders (`kind`), \
        `from` and `to` (qualified names or folders), the moved `items` (at most eight names) and a short `reason` \
        if the change shows one. Files renamed or moved are listed below; report those only when a namespace or \
        module moves with them. Not code moved within a file.
        - `contracts`: changed contracts other code or systems rely on: public interfaces and protocols, API \
        endpoints, DTOs and schemas, events and messages, database tables, configuration keys (`kind`: interface, \
        endpoint, schema, event, database, config or other). Give each its `name`, a `summary`, its `consumers` \
        (who relies on it, if known), `path` and `line`, and the changed `members`: `name`, `change`, the `before` \
        and `after` signature or type (short, as in code) and `breaking: true` when existing consumers break \
        unless adapted (removed or renamed members, changed types or semantics, new required fields). Set \
        `breaking` on the contract when any member breaks it. Give each contract its `reach`: `external` when \
        other systems, teams or customers rely on it — a public or partner API, an endpoint other services call, \
        events or messages on a shared bus, a shared database, a published package or SDK, a schema in a \
        registry; `internal` when only code in this repository or service uses it. Say why in `reachReason` \
        (where it is published or who calls it); when you can't tell, it is `external`.
        """

    /// JSON schema of the structured output.
    public static let outputSchema = """
        {"type":"object","required":["summary","risk","mergeability","slop","knowledge","description","findings","overall","patterns"],\
        "properties":{\
        "summary":{"type":"string"},\
        "risk":{"type":"object","required":["level","reasons"],"properties":{\
        "level":{"type":"string","enum":["low","medium","high"]},"reasons":{"type":"array","items":{"type":"string"}}}},\
        "mergeability":{"type":"object","required":["level","reasons"],"properties":{\
        "level":{"type":"string","enum":["excellent","good","acceptable","notMergeable"]},\
        "reasons":{"type":"array","items":{"type":"string"}}}},\
        "knowledge":{"type":"object","required":["level","takeaways"],"properties":{\
        "level":{"type":"string","enum":["notable","minor","routine"]},\
        "takeaways":{"type":"array","items":{"type":"object","required":["kind","text"],"properties":{\
        "kind":{"type":"string","enum":["domain","technical"]},"text":{"type":"string"}}}}}},\
        "description":{"type":"object","required":["fit","reason"],"properties":{\
        "fit":{"type":"string","enum":["matches","incomplete","outdated","missing"]},"reason":{"type":"string"}}},\
        "slop":{"type":"object","required":["level","signs"],"properties":{\
        "level":{"type":"string","enum":["none","some","many"]},\
        "signs":{"type":"array","items":{"type":"object","required":["title","rationale","evidence","comment"],"properties":{\
        "title":{"type":"string"},"rationale":{"type":"string"},"comment":{"type":"string"},\
        "evidence":{"type":"array","items":{"type":"object",\
        "required":["path","startLine","endLine"],\
        "properties":{"path":{"type":"string"},"startLine":{"type":"integer"},"endLine":{"type":"integer"}}}}}}}}},\
        "findings":{"type":"array","items":{"type":"object",\
        "required":["path","startLine","endLine","severity","category","title","rationale","confidence","impact",\
        "likelihood"],"properties":{\
        "path":{"type":"string"},"startLine":{"type":"integer"},"endLine":{"type":"integer"},\
        "severity":{"type":"string","enum":["critical","major","minor","nit"]},\
        "category":{"type":"string","enum":["bug","security","performance","concurrency","design","tests","style","pattern"]},\
        "title":{"type":"string"},"rationale":{"type":"string"},"suggestion":{"type":"string"},\
        "confidence":{"type":"number"},"impact":{"type":"string","enum":["low","medium","high"]},\
        "likelihood":{"type":"string","enum":["low","medium","high"]}}}},\
        "overall":{"type":"array","items":{"type":"object","required":["kind","title","rationale"],"properties":{\
        "kind":{"type":"string","enum":["simpler","tooMuchCode","scattered","other"]},"title":{"type":"string"},\
        "rationale":{"type":"string"}}}},\
        "patterns":{"type":"array","items":{"type":"object","required":["name","verdict","rationale","evidence"],\
        "properties":{\
        "name":{"type":"string"},"verdict":{"type":"string","enum":["followed","violated","introduced"]},\
        "rationale":{"type":"string"},"evidence":{"type":"array","minItems":1,"items":{"type":"object",\
        "required":["path","startLine","endLine"],\
        "properties":{"path":{"type":"string"},"startLine":{"type":"integer"},"endLine":{"type":"integer"}}}}}}},\
        "readingOrder":{"type":"array","items":{"type":"object","required":["path","reason"],"properties":{\
        "path":{"type":"string"},"reason":{"type":"string"},"risky":{"type":"boolean"}}}},\
        "history":{"type":"array","items":{"type":"string"}},\
        "hints":{"type":"array","items":{"type":"object","required":["hint","answer"],"properties":{\
        "hint":{"type":"string"},"answer":{"type":"string"}}}},\
        "focus":{"type":"object","required":["summary","files"],"properties":{"summary":{"type":"string"},\
        "files":{"type":"array","items":{"type":"object","required":["path","role","reason"],"properties":{\
        "path":{"type":"string"},"role":{"type":"string","enum":["core","supporting","noise"]},\
        "reason":{"type":"string"},"noiseLines":{"type":"array","items":{"type":"object",\
        "required":["startLine","endLine"],\
        "properties":{"startLine":{"type":"integer"},"endLine":{"type":"integer"}}}}}}}}},\
        "visuals":{"type":"object","properties":{\
        "flows":{"type":"array","items":{"type":"object","required":["title","kind","summary","nodes","edges"],\
        "properties":{"title":{"type":"string"},"kind":{"type":"string","enum":["data","interface"]},\
        "summary":{"type":"string"},"nodes":{"type":"array","items":{"type":"object",\
        "required":["id","label","kind","change"],"properties":{"id":{"type":"string"},"label":{"type":"string"},\
        "kind":{"type":"string","enum":["entry","component","function","data","store","external","interface"]},\
        "change":{"type":"string","enum":["added","removed","changed","unchanged"]},"detail":{"type":"string"},\
        "path":{"type":"string"},"line":{"type":"integer"}}}},\
        "edges":{"type":"array","items":{"type":"object","required":["from","to","change"],"properties":{\
        "from":{"type":"string"},"to":{"type":"string"},"label":{"type":"string"},\
        "change":{"type":"string","enum":["added","removed","changed","unchanged"]},\
        "relation":{"type":"string","enum":["calls","passes","provides","requires"]}}}}}}},\
        "sequences":{"type":"array","items":{"type":"object","required":["title","summary","participants","messages"],\
        "properties":{"title":{"type":"string"},"summary":{"type":"string"},\
        "participants":{"type":"array","items":{"type":"object","required":["id","label","kind","change"],\
        "properties":{"id":{"type":"string"},"label":{"type":"string"},\
        "kind":{"type":"string","enum":["entry","component","function","store","external"]},\
        "change":{"type":"string","enum":["added","removed","changed","unchanged"]},\
        "path":{"type":"string"},"line":{"type":"integer"}}}},\
        "messages":{"type":"array","items":{"type":"object","required":["from","to","label","kind","change"],\
        "properties":{"from":{"type":"string"},"to":{"type":"string"},"label":{"type":"string"},\
        "kind":{"type":"string","enum":["call","reply","async"]},\
        "change":{"type":"string","enum":["added","removed","changed","unchanged"]},"detail":{"type":"string"},\
        "path":{"type":"string"},"line":{"type":"integer"}}}}}}},\
        "moves":{"type":"array","items":{"type":"object","required":["kind","from","to"],"properties":{\
        "kind":{"type":"string","enum":["namespace","module","component","type","folder"]},\
        "from":{"type":"string"},"to":{"type":"string"},"items":{"type":"array","items":{"type":"string"}},\
        "reason":{"type":"string"},"path":{"type":"string"},"line":{"type":"integer"}}}},\
        "contracts":{"type":"array","items":{"type":"object",\
        "required":["name","kind","summary","breaking","reach","members"],\
        "properties":{"name":{"type":"string"},\
        "kind":{"type":"string","enum":["interface","endpoint","schema","event","database","config","other"]},\
        "summary":{"type":"string"},"breaking":{"type":"boolean"},"consumers":{"type":"array","items":{"type":"string"}},\
        "reach":{"type":"string","enum":["external","internal"]},"reachReason":{"type":"string"},\
        "path":{"type":"string"},"line":{"type":"integer"},"members":{"type":"array","items":{"type":"object",\
        "required":["name","change"],"properties":{"name":{"type":"string"},\
        "change":{"type":"string","enum":["added","removed","changed","unchanged"]},"before":{"type":"string"},\
        "after":{"type":"string"},"breaking":{"type":"boolean"}}}}}}}}}}}
        """
}

extension AgentReviewOutput {
    /// Flows, moves and contracts as the agent drew them; checked by `ChangeVisuals.merged`.
    public struct Visuals: Decodable, Sendable {
        struct Flow: Decodable, Sendable {
            let title: String
            let kind: String?
            let summary: String?
            let nodes: [Node]
            let edges: [Edge]?
        }

        struct Node: Decodable, Sendable {
            let id: String
            let label: String
            let kind: String?
            let change: String?
            let detail: String?
            let path: String?
            let line: Int?
        }

        struct Edge: Decodable, Sendable {
            let from: String
            let to: String
            let label: String?
            let change: String?
            let relation: String?
        }

        struct Sequence: Decodable, Sendable {
            let title: String
            let summary: String?
            let participants: [Participant]
            let messages: [Message]
        }

        struct Participant: Decodable, Sendable {
            let id: String
            let label: String
            let kind: String?
            let change: String?
            let path: String?
            let line: Int?
        }

        struct Message: Decodable, Sendable {
            let from: String
            let to: String
            let label: String
            let kind: String?
            let change: String?
            let detail: String?
            let path: String?
            let line: Int?
        }

        struct Move: Decodable, Sendable {
            let kind: String?
            let from: String
            let to: String
            let items: [String]?
            let reason: String?
            let path: String?
            let line: Int?
        }

        struct Contract: Decodable, Sendable {
            let name: String
            let kind: String?
            let summary: String?
            let breaking: Bool?
            let consumers: [String]?
            let reach: String?
            let reachReason: String?
            let path: String?
            let line: Int?
            let members: [Member]?
        }

        struct Member: Decodable, Sendable {
            let name: String
            let change: String?
            let before: String?
            let after: String?
            let breaking: Bool?
        }

        let flows: [Flow]?
        let sequences: [Sequence]?
        let moves: [Move]?
        let contracts: [Contract]?
    }
}
