import Foundation

extension ReviewMerger {
    /// Breaking an external contract is always at least a major finding: the finding about it (naming it, or a
    /// bug or design finding at its place) is raised to major; without one, the contract becomes one, anchored
    /// like the agents' findings. Not for a contract whose finding the reviewer dismissed in an earlier round
    /// (`dismissed`), nor for one without a place in the pull request's files.
    static func flaggingBrokenContracts(
        _ findings: [ReviewFinding], contracts: [ContractChange], files: [ReviewableFile],
        dismissed: [ReviewFinding] = []
    ) -> [ReviewFinding] {
        var findings = findings
        for contract in contracts where contract.breaksOtherSystems {
            guard let location = contract.location,
                // A dismissed finding's lines may point elsewhere by now: it has to name the contract.
                !dismissed.contains(where: { relevance($0, to: contract, at: location) == 2 })
            else { continue }
            let best = findings.indices.max {
                relevance(findings[$0], to: contract, at: location)
                    < relevance(findings[$1], to: contract, at: location)
            }
            if let index = best, relevance(findings[index], to: contract, at: location) > 0 {
                if findings[index].severity > .major { findings[index] = findings[index].raised(to: .major) }
            } else {
                let file = files.first { $0.path == location.path }
                findings.append(finding(for: contract, at: anchored(location, in: file)))
            }
        }
        return findings
    }

    /// How surely a bug, design or security finding in the contract's file (no nit) is about it: it names it (2),
    /// or it lies within three lines of its place (1); 0: not about it.
    private static func relevance(_ finding: ReviewFinding, to contract: ContractChange, at location: CodeLocationText)
        -> Int
    {
        guard finding.path == location.path, finding.severity <= .minor,
            ["bug", "design", "security"].contains(finding.category)
        else { return 0 }
        if [finding.title, finding.rationale].contains(where: { $0.localizedCaseInsensitiveContains(contract.name) }) {
            return 2
        }
        return (finding.startLine - 3...finding.endLine + 3).contains(location.startLine) ? 1 : 0
    }

    /// The contract's place on a line the diff shows (or the nearest within five lines), and whether there is one.
    private static func anchored(_ location: CodeLocationText, in file: ReviewableFile?) -> (CodeLocationText, Bool) {
        guard let file else { return (location, false) }
        if file.visibleNewLines.contains(location.startLine) { return (location, true) }
        if let nearest = file.visibleNewLines.min(by: { abs($0 - location.startLine) < abs($1 - location.startLine) }),
            abs(nearest - location.startLine) <= 5
        {
            return (CodeLocationText(path: location.path, startLine: nearest, endLine: nearest), true)
        }
        return (location, false)
    }

    private static func finding(for contract: ContractChange, at place: (CodeLocationText, Bool)) -> ReviewFinding {
        let location = place.0
        let members = contract.members.filter(\.isBreaking).map(\.name)
        var rationale = contract.summary.isEmpty ? [] : [contract.summary]
        if !members.isEmpty {
            rationale.append(String(localized: "Breaks: \(members.joined(separator: ", "))."))
        }
        if !contract.consumers.isEmpty {
            rationale.append(String(localized: "Relied on by: \(contract.consumers.joined(separator: ", "))."))
        }
        if let reason = contract.reachReason { rationale.append(String(localized: "Published: \(reason).")) }
        rationale.append(
            String(
                localized:
                    "Keep it compatible: add the new form next to the old, or version it with a deprecation period."))
        return ReviewFinding(
            path: location.path, startLine: location.startLine, endLine: location.endLine, severity: .major,
            category: "design", title: String(localized: "Breaking change to the external contract \(contract.name)"),
            rationale: rationale.joined(separator: " "), confidence: 0.8, impact: .high, likelihood: .high,
            isAnchored: place.1)
    }
}

extension ReviewFinding {
    func raised(to severity: FindingSeverity) -> ReviewFinding {
        var raised = ReviewFinding(
            id: id, path: path, startLine: startLine, endLine: endLine, severity: severity, category: category,
            title: title, rationale: rationale, suggestion: suggestion, confidence: confidence, impact: impact,
            likelihood: likelihood, sources: sources, isAnchored: isAnchored)
        raised.isOnUnchangedCode = isOnUnchangedCode
        return raised
    }
}
