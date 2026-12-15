import Foundation

/// Canned findings for `--demo` (matches the demo diff of `FeatureDiff`).
public struct DemoAgentProvider: AgentProvider {
    public let name = "Claude Code"
    private let delay: Duration

    public init(delay: Duration = .milliseconds(900)) {
        self.delay = delay
    }

    public func detectVersion() async -> String? { "2.1 (demo)" }

    public func chat(_ request: ChatRequest) async throws -> ChatReply {
        try await Task.sleep(for: delay)
        let text = """
            ## Rounding
            Totals are now rounded **per line** (Sources/Billing/InvoiceService.swift:9). With many small \
            lines the total drifts by a few cents from today's value.

            - The PDF export still rounds once, so both can disagree
            - A test for this is missing (Tests/BillingTests/InvoiceServiceTests.swift:16)

            Rounding once after summing keeps the old totals:

            ```swift
            let total = lines.map(\\.amount).reduce(0, +).rounded(to: 2)
            ```
            """
        return ChatReply(text: text, sessionID: request.sessionID ?? "demo-session")
    }

    public func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        try await Task.sleep(for: delay)
        let json = Self.review.replacingOccurrences(of: "HINT_ANSWERS", with: hintAnswers(request.hints))
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }

    private static let review = """
        {"summary": "Adds CSV export next to JSON and changes how invoice totals are summed. The rounding change \
        affects every existing invoice — that is where the risk is.",
         "risk": {"level": "medium", "reasons": ["Invoice totals change for existing customers", \
        "Unescaped CSV can break imports and allow formula injection"]},
         "mergeability": {"level": "acceptable", "reasons": ["Invoice totals change without a test", \
        "CSV values are not escaped"]},
         "description": {"fit": "incomplete", "reason": "Says totals are now rounded per line item, but not that \
        existing customers' invoice totals change."},
         "slop": {"level": "some", "signs": [
          {"title": "Doc comment promises more than the code does", "rationale": "CSVEncoder claims RFC 4180, \
        but quotes, commas and line breaks in values are not escaped.", \
        "evidence": [{"path": "Sources/Export/CSVEncoder.swift", "startLine": 3, "endLine": 3}], \
        "comment": "The doc comment says RFC 4180, but values aren't quoted or escaped yet. Could you either \
        escape them or drop the claim?"},
          {"title": "Test checks only the header", "rationale": "exportsCSV passes as long as the header is \
        written; the rows could be anything.", \
        "evidence": [{"path": "Tests/BillingTests/InvoiceServiceTests.swift", "startLine": 18, "endLine": 18}], \
        "comment": "This passes as soon as the header is there. Could it also check a row, e.g. the sample's \
        first line item?"}
         ]},
         "knowledge": {"level": "notable", "takeaways": [
          {"kind": "domain", "text": "Invoice totals are now rounded per line item, as accounting needs to match \
        the PDF."},
          {"kind": "technical", "text": "ExportFormat picks the encoder, so a new format is one encoder and one \
        case."}
         ]},
         "hints": HINT_ANSWERS,
         "readingOrder": [
          {"path": "Sources/Billing/InvoiceService.swift", "reason": "Core change: totals are rounded per line", \
        "risky": true},
          {"path": "Sources/Billing/Invoice.swift", "reason": "New quantity field the totals depend on"},
          {"path": "Sources/Export/ExportFormat.swift", "reason": "New export API"},
          {"path": "Sources/Export/CSVEncoder.swift", "reason": "CSV output: escaping", "risky": true},
          {"path": "Tests/BillingTests/InvoiceServiceTests.swift", "reason": "Tests for the export"}
         ],
         "focus": {"summary": "The core is the per-line rounding in InvoiceService and the new CSV export; the \
        test supports it, and Dunning.swift is only reformatted.",
          "files": [
           {"path": "Sources/Billing/InvoiceService.swift", "role": "core", "reason": "Rounding per line, export \
        by format"},
           {"path": "Sources/Billing/Invoice.swift", "role": "core", "reason": "New quantity"},
           {"path": "Sources/Export/CSVEncoder.swift", "role": "core", "reason": "New CSV encoder"},
           {"path": "Sources/Export/ExportFormat.swift", "role": "core", "reason": "New export API"},
           {"path": "Tests/BillingTests/InvoiceServiceTests.swift", "role": "supporting", "reason": "Test for the \
        CSV export"},
           {"path": "Sources/Reports/Dunning.swift", "role": "noise", "reason": "Formatting only"}
          ]},
         "findings": [
          {"path": "Sources/Billing/InvoiceService.swift", "startLine": 9, "endLine": 9, "severity": "major",
           "category": "bug", "title": "Rounding per line item changes invoice totals",
           "rationale": "Each item is rounded before summing. With many small items the total drifts by several \
        cents compared to today and to the PDF export. Round once, after summing.",
           "suggestion": "            sum + item.price * item.quantity", "confidence": 0.86,
           "impact": "high", "likelihood": "high"},
          {"path": "Sources/Export/CSVEncoder.swift", "startLine": 8, "endLine": 8, "severity": "major",
           "category": "security", "title": "CSV values are not escaped",
           "rationale": "Names containing commas, quotes or newlines break the CSV and allow formula injection \
        when opened in Excel.", "confidence": 0.8, "impact": "high", "likelihood": "medium"},
          {"path": "Tests/BillingTests/InvoiceServiceTests.swift", "startLine": 16, "endLine": 19, "severity": "minor",
           "category": "tests", "title": "No test for rounding of many small items",
           "rationale": "The changed rounding behaviour is not covered.", "confidence": 0.7,
           "impact": "medium", "likelihood": "medium"},
          {"path": "Sources/Export/ExportFormat.swift", "startLine": 1, "endLine": 1, "severity": "nit",
           "category": "style", "title": "ExportFormat could be CaseIterable",
           "rationale": "Allows listing formats in the UI without duplication.", "confidence": 0.5,
           "impact": "low", "likelihood": "low"}
         ],
         "patterns": [
          {"name": "Service layer", "verdict": "followed", "rationale": "Logic stays in InvoiceService.", \
        "evidence": [{"path": "Sources/Billing/InvoiceService.swift", "startLine": 7, "endLine": 7}]},
          {"name": "Single rounding point", "verdict": "violated", "rationale": "specs/billing.md requires rounding \
        only on the invoice total.", "evidence": [{"path": "Sources/Billing/InvoiceService.swift", "startLine": 9, "endLine": 9}]},
          {"name": "Encoder strategy", "verdict": "introduced", "rationale": "ExportFormat selects the encoder.", \
        "evidence": [{"path": "Sources/Export/ExportFormat.swift", "startLine": 1, "endLine": 3}]}
         ],
         "overall": [
          {"kind": "scattered", "title": "Export formats are defined in two places", "rationale": \
        "ExportFormat and CSVEncoder both list the formats; keeping them in ExportFormat would make adding one a \
        one-file change."}
         ],
         "visuals": {
          "flows": [
           {"title": "Invoice total", "kind": "data", "summary": "Items are now rounded one by one before \
        summing, instead of rounding the sum once.",
            "nodes": [
             {"id": "items", "label": "Invoice.items", "kind": "data", "change": "changed", "detail": "new quantity", \
        "path": "Sources/Billing/Invoice.swift", "line": 5},
             {"id": "total", "label": "InvoiceService.total", "kind": "function", "change": "changed", \
        "path": "Sources/Billing/InvoiceService.swift", "line": 7},
             {"id": "line", "label": "round each line", "kind": "function", "change": "added", \
        "path": "Sources/Billing/InvoiceService.swift", "line": 9},
             {"id": "sum", "label": "round the sum", "kind": "function", "change": "removed"},
             {"id": "pdf", "label": "Invoice PDF", "kind": "external", "change": "unchanged"}
            ],
            "edges": [
             {"from": "items", "to": "total", "label": "price × quantity", "change": "changed"},
             {"from": "total", "to": "line", "label": "per item", "change": "added"},
             {"from": "total", "to": "sum", "label": "once", "change": "removed"},
             {"from": "line", "to": "pdf", "label": "total", "change": "added"},
             {"from": "sum", "to": "pdf", "label": "total", "change": "removed"}
            ]},
           {"title": "Export encoders", "kind": "interface", "summary": "InvoiceService no longer encodes JSON \
        itself: it requires ExportEncoding, which the JSON and the new CSV encoder provide.",
            "nodes": [
             {"id": "service", "label": "InvoiceService", "kind": "component", "change": "changed", \
        "path": "Sources/Billing/InvoiceService.swift", "line": 13},
             {"id": "encoding", "label": "ExportEncoding", "kind": "interface", "change": "added", \
        "path": "Sources/Export/ExportFormat.swift", "line": 1},
             {"id": "json", "label": "JSONExportEncoder", "kind": "component", "change": "changed"},
             {"id": "csv", "label": "CSVEncoder", "kind": "component", "change": "added", \
        "path": "Sources/Export/CSVEncoder.swift", "line": 3}
            ],
            "edges": [
             {"from": "service", "to": "encoding", "label": "encode(_:)", "change": "added", "relation": "requires"},
             {"from": "json", "to": "encoding", "change": "added", "relation": "provides"},
             {"from": "csv", "to": "encoding", "change": "added", "relation": "provides"}
            ]}
          ],
          "sequences": [
           {"title": "Export an invoice", "summary": "The service asks ExportFormat for the encoder instead of \
        always encoding JSON.",
            "participants": [
             {"id": "caller", "label": "ExportController", "kind": "entry", "change": "unchanged"},
             {"id": "service", "label": "InvoiceService", "kind": "component", "change": "changed", \
        "path": "Sources/Billing/InvoiceService.swift", "line": 13},
             {"id": "format", "label": "ExportFormat", "kind": "function", "change": "added", \
        "path": "Sources/Export/ExportFormat.swift", "line": 1},
             {"id": "encoder", "label": "Encoder", "kind": "component", "change": "unchanged"}
            ],
            "messages": [
             {"from": "caller", "to": "service", "label": "export(as: format)", "kind": "call", "change": "changed", \
        "detail": "takes the format", "path": "Sources/Billing/InvoiceService.swift", "line": 13},
             {"from": "service", "to": "service", "label": "total(for:)", "kind": "call", "change": "unchanged"},
             {"from": "service", "to": "encoder", "label": "JSONEncoder().encode", "kind": "call", \
        "change": "removed"},
             {"from": "service", "to": "format", "label": "encoder", "kind": "call", "change": "added", \
        "path": "Sources/Billing/InvoiceService.swift", "line": 14},
             {"from": "format", "to": "service", "label": "ExportEncoding", "kind": "reply", "change": "added"},
             {"from": "service", "to": "encoder", "label": "encode(invoice)", "kind": "call", "change": "added"},
             {"from": "encoder", "to": "service", "label": "Data", "kind": "reply", "change": "unchanged"},
             {"from": "service", "to": "caller", "label": "Data", "kind": "reply", "change": "unchanged"}
            ]}
          ],
          "moves": [
           {"kind": "module", "from": "Billing", "to": "Export", "items": ["JSON export"], \
        "reason": "Encoding moves out of billing into its own module."}
          ],
          "contracts": [
           {"name": "ExportEncoding", "kind": "interface", "summary": "New: one encoder per export format.", \
        "breaking": false, "reach": "internal", "reachReason": "Only the export module uses it", \
        "consumers": ["InvoiceService"], "path": "Sources/Export/ExportFormat.swift", \
        "line": 1, "members": [
             {"name": "encode", "change": "added", "after": "func encode(_ invoice: Invoice) throws -> Data"},
             {"name": "fileExtension", "change": "added", "after": "var fileExtension: String { get }"}]},
           {"name": "InvoiceService.export", "kind": "interface", "summary": "Takes the format to export.", \
        "breaking": true, "reach": "internal", "reachReason": "Its only caller is adapted in this pull request", \
        "consumers": ["ExportController"], "path": "Sources/Billing/InvoiceService.swift", \
        "line": 13, "members": [
             {"name": "export", "change": "changed", "before": "func export() -> Data", \
        "after": "func export(as format: ExportFormat) -> Data", "breaking": true}]},
           {"name": "Invoice.Item", "kind": "schema", "summary": "Items carry a quantity.", "breaking": false, \
        "reach": "external", "reachReason": "Part of the invoice API the accounting service reads", \
        "consumers": ["Accounting service"], \
        "path": "Sources/Billing/Invoice.swift", "line": 5, "members": [
             {"name": "quantity", "change": "added", "after": "let quantity: Int"}]}
          ]
         },
         "history": ["#812 “Fix VAT rounding” changed the same total calculation — this PR partly reverts it."]}
        """

    /// One canned answer per hint the reviewer gave.
    private func hintAnswers(_ hints: [String]) -> String {
        let answers = hints.map {
            [
                "hint": $0,
                "answer": "Partly: the CSV encoder could reuse the JSON export's field list, which saves "
                    + "one of the seven files. The rounding change needs the files it touches.",
            ]
        }
        return (try? JSONEncoder().encode(answers)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}
