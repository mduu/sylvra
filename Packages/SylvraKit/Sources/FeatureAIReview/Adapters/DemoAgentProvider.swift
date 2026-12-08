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
         "slop": {"level": "none", "signs": []},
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
