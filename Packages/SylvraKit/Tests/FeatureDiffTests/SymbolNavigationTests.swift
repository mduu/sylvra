import Foundation
import SylvraCore
import Testing

@testable import FeatureDiff

/// ⌘-click navigation: the name under the pointer, which lines declare it, the order of the hits.
struct SymbolNavigationTests {
    @Test func theIdentifierUnderTheClickIsFoundAlsoRightAfterIt() {
        let line = "    let sum = service.total(for: invoice)"
        #expect(SymbolNavigation.identifier(in: line, at: 22)?.name == "total")
        #expect(SymbolNavigation.identifier(in: line, at: 26)?.name == "total")  // just after the last letter
        #expect(SymbolNavigation.identifier(in: line, at: 22)?.columns == 22..<27)
        #expect(SymbolNavigation.identifier(in: line, at: 12) == nil)  // "=": nothing to look up
        #expect(SymbolNavigation.identifier(in: line, at: 4) == nil)  // a keyword
        #expect(SymbolNavigation.identifier(in: "x = 42", at: 5) == nil)  // a number
    }

    @Test(arguments: [
        ("func total(for invoice: Invoice) -> Decimal {", "A.swift"),
        ("    private static let total = 3", "A.swift"),
        ("struct Total {", "A.swift"),
        ("    case total(Decimal)", "A.swift"),
        ("    public decimal Total { get; set; }", "A.cs"),
        ("    private final List<Item> total;", "A.java"),
        ("    decimal Total(Invoice invoice)", "A.cs"),
        ("def total(items):", "a.py"),
        ("total = 3", "a.py"),
        ("fn total(items: &[Item]) -> u64 {", "a.rs"),
        ("func (s *Service) total(items []Item) int {", "a.go"),
        ("total := 0", "a.go"),
        ("export function total(items: Item[]): number {", "a.ts"),
        ("  async total(items: Item[]): Promise<number> {", "a.ts"),
        ("interface Total {", "a.ts"),
        ("val total: Int = 0", "a.kt"),
    ])
    func declarationsAreRecognized(line: String, path: String) {
        #expect(SymbolNavigation.isDeclaration(of: line.contains("Total") ? "Total" : "total", in: line, path: path))
    }

    @Test(arguments: [
        ("    let sum = service.total(for: invoice)", "A.swift"),
        ("    return total(items)", "A.swift"),
        ("    total(items) {", "A.swift"),  // a call with a trailing closure
        ("    if total > 0 {", "A.swift"),
        ("    var sum = total + 1", "A.swift"),
        ("    totalCount = 2", "a.py"),
        ("print(total)", "a.py"),
    ])
    func usagesAreNotDeclarations(line: String, path: String) {
        #expect(!SymbolNavigation.isDeclaration(of: "total", in: line, path: path))
    }

    @Test func declarationsComeFirstThenTheClickedFileThenThePullRequestsFiles() {
        let hits = [
            SymbolHit(path: "Other.swift", line: 3, text: "x.total()"),
            SymbolHit(path: "Changed.swift", line: 9, text: "func total() {}"),
            SymbolHit(path: "Clicked.swift", line: 5, text: "x.total()"),
            SymbolHit(path: "Changed.swift", line: 2, text: "y.total()"),
            SymbolHit(path: "Changed.swift", line: 2, text: "y.total()"),
        ]
        let ranked = SymbolNavigation.ranked(
            hits, name: "total", from: "Clicked.swift", changedPaths: ["Changed.swift", "Clicked.swift"])
        #expect(ranked.map(\.id) == ["Changed.swift:9", "Clicked.swift:5", "Changed.swift:2", "Other.swift:3"])
        #expect(ranked.map(\.isDeclaration) == [true, false, false, false])
    }

    @Test func grepOutputIsParsedWithAndWithoutARevision() {
        let output = "abc123:Sources/A.swift:12:    func total() -> Int {\nabc123:B.swift:3:let x = a:b\nnoise"
        let hits = SymbolNavigation.parseGrep(output, revision: "abc123")
        #expect(hits.map(\.id) == ["Sources/A.swift:12", "B.swift:3"])
        #expect(hits.last?.text == "let x = a:b")
        #expect(SymbolNavigation.parseGrep("A.swift:1:x").first?.path == "A.swift")
    }

    @Test func historyGoesBackAndForwardAndANewJumpDropsWhatWasAhead() {
        var history = NavigationHistory()
        let a = DiffPlace(path: "A", line: 1)
        let b = DiffPlace(path: "B", line: 2)
        let c = DiffPlace(path: "C", line: 3)
        history.record(from: a, to: b)
        #expect(history.goBack() == a)
        #expect(history.goForward() == b)
        #expect(history.goForward() == nil)
        history.record(from: b, to: c)
        #expect(history.goBack() == b)
        #expect(history.goBack() == a)
        history.record(from: a, to: c)
        #expect(history.forward.isEmpty)
    }

    @Test func contentSearchFindsWholeWordsOnly() async throws {
        let search = ContentSymbolSearch(paths: ["A.swift"]) { _, _, _ in "let total = 1\nlet totals = 2\nf(total)" }
        let hits = try await search.occurrences(
            of: "total", in: PullRequestID(owner: "o", repository: "r", number: 1), at: nil)
        #expect(hits.map(\.line) == [1, 3])
    }
}

/// The diff model: ⌘-click to a declaration in the diff, a preview for what the diff doesn't show, back again.
@MainActor
struct DiffSymbolLookupTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    /// Answers with fixed hits, like `git grep` in the worktree.
    private struct FixedSearch: SymbolSearching {
        let hits: [SymbolHit]
        func occurrences(of name: String, in pullRequest: PullRequestID, at headSHA: String?) async throws
            -> [SymbolHit]
        { hits }
    }

    private func loaded(_ search: (any SymbolSearching)? = nil) async -> DiffScreenModel {
        let model = DiffScreenModel(loader: DemoDiffLoader())
        model.symbolSearcher = search
        await model.load(id, headSHA: "head")
        return model
    }

    /// A line of the diff that declares a function, and its name.
    private func declaration(in model: DiffScreenModel) throws -> (name: String, hit: SymbolHit) {
        for file in model.files {
            for line in model.hunks(for: file).flatMap(\.lines) where line.kind != .removed {
                guard let number = line.newNumber,
                    let match = line.text.range(of: #"func \w+"#, options: .regularExpression)
                else { continue }
                let name = String(line.text[match].dropFirst(5))
                return (name, SymbolHit(path: file.path, line: number, text: line.text))
            }
        }
        throw CancellationError()
    }

    @Test func aDeclarationInTheDiffIsJumpedToAndBackLeadsToTheClick() async throws {
        let model = await loaded()
        let (name, target) = try declaration(in: model)
        let origin = DiffPlace(path: "Sources/Export/CSVEncoder.swift", line: 1)
        await model.lookUp(name, at: origin, lineText: "let x = \(name)()")
        #expect(model.symbolLookup == nil)
        #expect(model.focusedLine?.path == target.path && model.focusedLine?.line == target.line)
        #expect(model.canGoBack)
        model.goBack()
        #expect(model.focusedLine?.path == origin.path)
        #expect(model.canGoForward)
    }

    @Test func onItsDeclarationTheUsagesAreListed() async throws {
        let model = await loaded()
        let (name, target) = try declaration(in: model)
        await model.lookUp(name, at: DiffPlace(path: target.path, line: target.line), lineText: target.text)
        #expect(model.symbolLookup?.purpose == .usages)
    }

    @Test func aHitOutsideThePullRequestOpensAsAPreviewAndSeveralAreListed() async throws {
        let outside = SymbolHit(path: "Sources/Elsewhere/Rates.swift", line: 40, text: "func vatRate() -> Decimal {")
        let other = SymbolHit(path: "Sources/Elsewhere/Legacy.swift", line: 8, text: "func vatRate() -> Double {")
        let model = await loaded(FixedSearch(hits: [outside, other]))
        let origin = DiffPlace(path: "Sources/Billing/InvoiceService.swift", line: 8)
        await model.lookUp("vatRate", at: origin, lineText: "let rate = vatRate()")
        #expect(model.symbolLookup?.declarations.count == 2)
        #expect(model.symbolLookup?.isSearchingRepository == false)
        await model.open(outside)
        #expect(model.symbolLookup?.peek?.hit == outside)
        model.closePeek()
        #expect(model.symbolLookup?.peek == nil)
        model.closeSymbolLookup()
        #expect(model.symbolLookup == nil)
    }
}
