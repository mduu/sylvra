import Foundation
import SylvraCore

/// ⌘-click on a name: to its declaration, or (on the declaration itself) to its usages; back and forward
/// between the places visited. Search-based (see `SymbolNavigation`): the pull request's lines first, then the
/// repository at the head (`symbolSearcher`).
public struct SymbolLookup: Equatable, Sendable {
    public enum Purpose: Sendable { case declaration, usages }

    public let name: String
    public let purpose: Purpose
    /// Where the reviewer clicked.
    public let origin: DiffPlace
    /// Declarations first (see `SymbolNavigation.ranked`).
    public internal(set) var hits: [SymbolHit] = []
    public internal(set) var isSearchingRepository = false
    public internal(set) var failure: String?
    /// A hit the diff doesn't show (another file, unchanged code), shown with the lines around it.
    public internal(set) var peek: Peek?

    public var declarations: [SymbolHit] { hits.filter(\.isDeclaration) }

    public struct Peek: Equatable, Sendable {
        public let hit: SymbolHit
        /// The lines around it, numbered; empty while loading.
        public internal(set) var lines: [(number: Int, text: String)] = []
        public internal(set) var failure: String?

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.hit == rhs.hit && lhs.failure == rhs.failure && lhs.lines.map(\.number) == rhs.lines.map(\.number)
        }
    }
}

/// A line of the new version in the diff (for back and forward).
public struct DiffPlace: Hashable, Sendable {
    public let path: String
    public let line: Int

    public init(path: String, line: Int) {
        self.path = path
        self.line = line
    }
}

/// The places jumped from and to, like an editor's back and forward.
public struct NavigationHistory: Equatable, Sendable {
    public internal(set) var back: [DiffPlace] = []
    public internal(set) var forward: [DiffPlace] = []
    var current: DiffPlace?

    /// A jump from `origin` to `target`: back leads to `origin` again; what was ahead is dropped.
    mutating func record(from origin: DiffPlace, to target: DiffPlace) {
        if back.last != origin { back.append(origin) }
        forward.removeAll()
        current = target
    }

    mutating func goBack() -> DiffPlace? {
        guard let previous = back.popLast() else { return nil }
        if let current { forward.append(current) }
        current = previous
        return previous
    }

    mutating func goForward() -> DiffPlace? {
        guard let next = forward.popLast() else { return nil }
        if let current { back.append(current) }
        current = next
        return next
    }
}

extension DiffScreenModel {
    /// ⌘-click on `name` at `origin`: on its declaration, lists its usages; elsewhere goes to the declaration
    /// (a single one at once), else lists what was found.
    public func lookUp(_ name: String, at origin: DiffPlace, lineText: String) async {
        let purpose: SymbolLookup.Purpose =
            SymbolNavigation.isDeclaration(of: name, in: lineText, path: origin.path) ? .usages : .declaration
        var lookup = SymbolLookup(name: name, purpose: purpose, origin: origin)
        let changed = Set(files.map(\.path))
        let inDiff = diffOccurrences(of: name)
        lookup.hits = SymbolNavigation.ranked(inDiff, name: name, from: origin.path, changedPaths: changed)
        lookup.isSearchingRepository = symbolSearcher != nil && pullRequestID != nil
        symbolLookup = lookup
        if purpose == .declaration, lookup.declarations.count == 1, symbolSearcher == nil,
            let only = lookup.declarations.first
        {
            await open(only)
            return
        }
        guard let searcher = symbolSearcher, let id = pullRequestID else { return }
        let head = headSHA
        do {
            let found = try await searcher.occurrences(of: name, in: id, at: head)
            guard symbolLookup?.origin == origin, symbolLookup?.name == name else { return }
            lookup.hits = SymbolNavigation.ranked(inDiff + found, name: name, from: origin.path, changedPaths: changed)
        } catch {
            lookup.failure = String(localized: "Couldn't search the repository: \(error.localizedDescription)")
        }
        guard symbolLookup?.origin == origin, symbolLookup?.name == name else { return }
        lookup.isSearchingRepository = false
        symbolLookup = lookup
        if purpose == .declaration, lookup.declarations.count == 1, let only = lookup.declarations.first {
            await open(only)
        }
    }

    /// Goes to a hit: in the diff when it shows the line, else a preview of the lines around it.
    public func open(_ hit: SymbolHit) async {
        guard let origin = symbolLookup?.origin else { return }
        if let file = files.first(where: { $0.path == hit.path }),
            hunks(for: file).contains(where: { $0.lines.contains { $0.newNumber == hit.line } })
        {
            navigate(from: origin, to: DiffPlace(path: hit.path, line: hit.line))
            symbolLookup = nil
            return
        }
        symbolLookup?.peek = SymbolLookup.Peek(hit: hit)
        await loadPeek(hit)
    }

    /// Shows a hit of a changed file in full, at its line (from the preview).
    public func showInFullFile(_ hit: SymbolHit) async {
        guard let origin = symbolLookup?.origin else { return }
        symbolLookup = nil
        scope = .fullFile
        selectedPath = hit.path
        await loadFullFile()
        navigate(from: origin, to: DiffPlace(path: hit.path, line: hit.line))
    }

    public func closeSymbolLookup() {
        symbolLookup = nil
    }

    public func closePeek() {
        symbolLookup?.peek = nil
    }

    public var canGoBack: Bool { !navigationHistory.back.isEmpty }
    public var canGoForward: Bool { !navigationHistory.forward.isEmpty }

    public func goBack() {
        guard let place = navigationHistory.goBack() else { return }
        show(place)
    }

    public func goForward() {
        guard let place = navigationHistory.goForward() else { return }
        show(place)
    }

    private func navigate(from origin: DiffPlace, to target: DiffPlace) {
        navigationHistory.record(from: origin, to: target)
        show(target)
    }

    private func show(_ place: DiffPlace) {
        symbolLookup = nil
        focus(path: place.path, line: place.line)
    }

    /// New-side lines of the pull request's files (changed and context) that hold the name as a word.
    func diffOccurrences(of name: String) -> [SymbolHit] {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b"
        return files.flatMap { file in
            hunks(for: file).flatMap(\.lines).compactMap { line -> SymbolHit? in
                guard line.kind != .removed, let number = line.newNumber,
                    line.text.range(of: pattern, options: .regularExpression) != nil
                else { return nil }
                return SymbolHit(path: file.path, line: number, text: line.text)
            }
        }
    }

    private func loadPeek(_ hit: SymbolHit) async {
        guard let id = pullRequestID, let headSHA else { return }
        let loader = loader
        do {
            let content = try await loader.loadFileContent(for: id, path: hit.path, ref: headSHA)
            guard symbolLookup?.peek?.hit == hit else { return }
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
            // A file shorter than the hit (another version): at least the hit's own line.
            let numbers = max(hit.line - 6, 1)...max(min(hit.line + 12, lines.count), hit.line)
            let shown = numbers.compactMap { number in
                lines.indices.contains(number - 1) ? (number, String(lines[number - 1])) : nil
            }
            symbolLookup?.peek?.lines = shown.isEmpty ? [(hit.line, hit.text)] : shown
        } catch {
            guard symbolLookup?.peek?.hit == hit else { return }
            symbolLookup?.peek?.lines = [(hit.line, hit.text)]
            symbolLookup?.peek?.failure = error.localizedDescription
        }
    }
}
