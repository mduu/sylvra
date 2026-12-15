import Foundation

extension ReviewMerger {
    /// Breaking an external contract is always at least a major finding: a finding about it (at its place, or
    /// naming it in its file) is raised to major; without one, the contract becomes one. Contracts without a place
    /// in the pull request's files are left to the agents.
    static func flaggingBrokenContracts(_ findings: [ReviewFinding], contracts: [ContractChange]) -> [ReviewFinding] {
        var findings = findings
        for contract in contracts where contract.breaksOtherSystems {
            guard let location = contract.location else { continue }
            if let index = findings.firstIndex(where: { isAbout($0, contract, at: location) }) {
                if findings[index].severity > .major { findings[index] = findings[index].raised(to: .major) }
            } else {
                findings.append(finding(for: contract, at: location))
            }
        }
        return findings
    }

    private static func isAbout(_ finding: ReviewFinding, _ contract: ContractChange, at location: CodeLocationText)
        -> Bool
    {
        guard finding.path == location.path else { return false }
        let near = (finding.startLine - 5...finding.endLine + 5).contains(location.startLine)
        let names = [finding.title, finding.rationale].contains { $0.localizedCaseInsensitiveContains(contract.name) }
        return near || names
    }

    private static func finding(for contract: ContractChange, at location: CodeLocationText) -> ReviewFinding {
        let members = contract.members.filter(\.isBreaking).map(\.name)
        var rationale = contract.summary.isEmpty ? [] : [contract.summary]
        if !members.isEmpty {
            rationale.append(String(localized: "Breaks: \(members.joined(separator: ", "))."))
        }
        if !contract.consumers.isEmpty {
            rationale.append(String(localized: "Relied on by: \(contract.consumers.joined(separator: ", "))."))
        }
        if let reason = contract.reachReason { rationale.append(String(localized: "Published: \(reason).")) }
        return ReviewFinding(
            path: location.path, startLine: location.startLine, endLine: location.endLine, severity: .major,
            category: "design", title: String(localized: "Breaking change to the external contract \(contract.name)"),
            rationale: rationale.joined(separator: " "),
            suggestion: String(
                localized:
                    "Keep it compatible: add the new form next to the old, or version it with a deprecation period."),
            confidence: 0.8, impact: .high, likelihood: .high)
    }
}

extension ReviewFinding {
    /// The same finding with another severity.
    func raised(to severity: FindingSeverity) -> ReviewFinding {
        var raised = ReviewFinding(
            id: id, path: path, startLine: startLine, endLine: endLine, severity: severity, category: category,
            title: title, rationale: rationale, suggestion: suggestion, confidence: confidence, impact: impact,
            likelihood: likelihood, sources: sources, isAnchored: isAnchored)
        raised.isOnUnchangedCode = isOnUnchangedCode
        return raised
    }
}
