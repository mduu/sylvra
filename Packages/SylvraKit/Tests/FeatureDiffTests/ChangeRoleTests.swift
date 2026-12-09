import Foundation
import SylvraCore
import Testing

@testable import FeatureDiff

/// Core, supporting and noise: what Sylvra recognizes on its own, what the AI adds, and how the diff folds it.
struct NoiseDetectorTests {
    private func hunk(removed: [String], added: [String], oldStart: Int = 10) -> Hunk {
        let lines =
            removed.enumerated().map { DiffLine(kind: .removed, oldNumber: oldStart + $0, newNumber: nil, text: $1) }
            + added.enumerated().map { DiffLine(kind: .added, oldNumber: nil, newNumber: oldStart + $0, text: $1) }
        return Hunk(
            oldStart: oldStart, oldCount: removed.count, newStart: oldStart, newCount: added.count, lines: lines)
    }

    private func file(_ path: String, _ hunks: [Hunk], status: FileDiff.Status = .modified) -> FileDiff {
        FileDiff(path: path, status: status, hunks: hunks)
    }

    @Test func reformattingIsNoiseExceptWhereWhitespaceMatters() {
        let reformatted = hunk(removed: ["f(a:b,c:d)"], added: ["f(a: b, c: d)"])
        #expect(NoiseDetector.reason(for: reformatted, path: "A.swift", renames: []) == "Formatting only")
        #expect(NoiseDetector.reason(for: reformatted, path: "a.py", renames: []) == nil)
        let blankLines = hunk(removed: [], added: ["", "  "])
        #expect(NoiseDetector.reason(for: blankLines, path: "A.swift", renames: []) == "Formatting only")
        let changed = hunk(removed: ["let total = a + b"], added: ["let total = a - b"])
        #expect(NoiseDetector.reason(for: changed, path: "A.swift", renames: []) == nil)
    }

    @Test func importsAreNoiseButNotUsingStatements() {
        let imports = hunk(removed: ["import Foundation"], added: ["import BillingCore", "@testable import App"])
        #expect(NoiseDetector.reason(for: imports, path: "A.swift", renames: []) == "Imports only")
        #expect(NoiseDetector.isImportOnly(["using System.Linq;", "from x import y", "use std::fmt;"]))
        #expect(!NoiseDetector.isImportOnly(["using (var stream = File.Open(path))"]))
        #expect(!NoiseDetector.isImportOnly(["using Alias = Some.Type;"]))
    }

    @Test func aRenameIsNoiseOnlyWhenFollowedThroughInSeveralFiles() {
        let service = file(
            "Service.swift",
            [
                hunk(removed: ["func load() -> InvoiceDTO {"], added: ["func load() -> InvoiceRecord {"]),
                hunk(removed: ["let cache: [InvoiceDTO]"], added: ["let cache: [InvoiceRecord]"], oldStart: 40),
            ])
        let report = file(
            "Report.swift", [hunk(removed: ["let rows: [invoiceDTO]"], added: ["let rows: [invoiceRecord]"])])
        let renames = NoiseDetector.frequentRenames(in: [service, report])
        #expect(renames == [NoiseDetector.Rename(old: "dto", new: "record")])
        #expect(
            NoiseDetector.reason(for: report.hunks[0], path: report.path, renames: renames)
                == "Rename invoiceDTO → invoiceRecord")
        // Once in one file: as likely a change of logic.
        #expect(NoiseDetector.frequentRenames(in: [report]).isEmpty)
        let swapped = hunk(removed: ["return a"], added: ["return b"])
        #expect(NoiseDetector.reason(for: swapped, path: "A.swift", renames: renames) == nil)
    }

    @Test func filesGetARoleFromTheirPathAndTheirLines() {
        let source = file("Sources/A.swift", [hunk(removed: ["x = 1"], added: ["x = 2"])])
        let formatted = file("Sources/B.swift", [hunk(removed: ["f(a:b)"], added: ["f(a: b)"])])
        let tests = file("Tests/ATests.swift", [hunk(removed: [], added: ["@Test func a() {}"])])
        let lockfile = file("Package.resolved", [hunk(removed: ["a"], added: ["b"])])
        let moved = file("New/C.swift", [], status: .renamed)
        let roles = ChangeRoles.classify([source, formatted, tests, lockfile, moved])
        #expect(roles["Sources/A.swift"]?.role == .core)
        #expect(roles["Sources/B.swift"]?.role == .noise)
        #expect(roles["Sources/B.swift"]?.reason == "Formatting only")
        #expect(roles["Tests/ATests.swift"]?.role == .supporting)
        #expect(roles["Package.resolved"]?.role == .noise)
        #expect(roles["New/C.swift"]?.reason == "Moved")
        #expect(formatted.isFormattingOnly && !source.isFormattingOnly)
    }

    @Test func theAIsRolesWinAndItsNoiseLinesFoldHunks() {
        let source = file(
            "A.swift",
            [hunk(removed: ["x = 1"], added: ["x = 2"]), hunk(removed: ["y = 1"], added: ["y = 2"], oldStart: 30)])
        let ai = ChangeFocus(
            summary: "",
            files: [.init(path: "A.swift", role: .supporting, reason: "wiring", noiseLines: [28...31])])
        let role = ChangeRoles.classify([source], ai: ai)["A.swift"]
        #expect(role?.role == .supporting)
        #expect(role?.isFromAI == true)
        #expect(role.flatMap { $0.noiseReason(of: source.hunks[0]) } == nil)
        #expect(role.flatMap { $0.noiseReason(of: source.hunks[1]) } == "Noise (AI)")
    }

    @Test func sharesCountNoiseHunksOfOtherFilesAsNoise() {
        let mixed = file(
            "A.swift",
            [hunk(removed: ["x = 1"], added: ["x = 2"]), hunk(removed: ["f(a:b)"], added: ["f(a: b)"], oldStart: 30)])
        let tests = file("Tests/ATests.swift", [hunk(removed: [], added: ["a", "b"])])
        let shares = FocusShares(files: [mixed, tests], roles: ChangeRoles.classify([mixed, tests]))
        #expect(shares.core.lines == 2)
        #expect(shares.noise.lines == 2)
        #expect(shares.supporting.lines == 2)
        #expect(shares.core.files == 1)
    }
}

@MainActor
struct DiffFocusTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)
    private let dunning = "Sources/Reports/Dunning.swift"
    private let tests = "Tests/BillingTests/InvoiceServiceTests.swift"

    private func loaded() async -> DiffScreenModel {
        let model = DiffScreenModel(loader: DemoDiffLoader())
        await model.load(id, headSHA: "head")
        return model
    }

    @Test func eachFocusFoldsOneMoreRole() async throws {
        let model = await loaded()
        let noise = try #require(model.files.first { $0.path == dunning })
        let test = try #require(model.files.first { $0.path == tests })
        #expect(model.focus == .withoutNoise)
        #expect(model.isOutOfFocus(noise) && model.isCollapsed(noise))
        #expect(!model.isOutOfFocus(test))
        model.focus = .core
        #expect(model.isOutOfFocus(test))
        model.focus = .all
        #expect(!model.isOutOfFocus(noise) && !model.isCollapsed(noise))
        // The reviewer can still open a folded file.
        model.focus = .core
        model.toggleExpanded(noise.path)
        #expect(!model.isCollapsed(noise))
    }

    @Test func aFindingKeepsNoiseInView() async throws {
        let model = await loaded()
        let noise = try #require(model.files.first { $0.path == dunning })
        model.lineHighlights = [LineHighlight(path: dunning, lines: 12...12, intensity: 1, isSelected: false)]
        #expect(!model.isOutOfFocus(noise))
        let folds = model.noiseFolds(for: noise, hunks: model.hunks(for: noise))
        #expect(folds[0]?.isFolded == false)
        #expect(folds[0]?.hasFinding == true)
    }

    @Test func noiseHunksFoldUntilUnfolded() async throws {
        let model = await loaded()
        let noise = try #require(model.files.first { $0.path == dunning })
        let hunks = model.hunks(for: noise)
        #expect(model.noiseFolds(for: noise, hunks: hunks)[0]?.isFolded == true)
        #expect(model.unfoldedHunks(for: noise).isEmpty)
        model.revealNoise(path: dunning, hunk: hunks[0])
        #expect(model.noiseFolds(for: noise, hunks: hunks)[0]?.isFolded == false)
    }

    @Test func filesAreOrderedCoreSupportingNoise() async {
        let model = await loaded()
        let roles = model.orderedFiles.map { model.role(of: $0).role }
        #expect(roles == roles.sorted())
        #expect(model.orderedFiles.suffix(2).map(\.path) == [dunning, "Package.resolved"])
        #expect(model.fileTree.map(\.name) == ["Core", "Supporting", "Noise"])
        #expect(model.isFolderCollapsed("#noise"))
        #expect(!model.isFolderCollapsed("#supporting"))
    }

    @Test func aRoleInTheLegendOpensItsGroupAndShowsItsFirstFile() async {
        let model = await loaded()
        #expect(model.isFolderCollapsed("#noise"))
        await model.showRole(.noise)
        #expect(!model.isFolderCollapsed("#noise"))
        #expect(model.selectedPath == dunning)
        #expect(model.files.first { $0.path == dunning }.map(model.isCollapsed) == false)
    }

    @Test func aTreeWithoutRolesHasNoGroups() async {
        let model = await loaded()
        model.aiFocus = ChangeFocus(
            summary: "", files: model.files.map { .init(path: $0.path, role: .core, reason: "") })
        #expect(model.fileTree.allSatisfy { model.groupRole($0.path) == nil })
    }

    @Test func theAIsRolesReplaceSylvrasGuess() async throws {
        let model = await loaded()
        let service = "Sources/Billing/InvoiceService.swift"
        model.aiFocus = ChangeFocus(summary: "s", files: [.init(path: service, role: .noise, reason: "AI says so")])
        let file = try #require(model.files.first { $0.path == service })
        #expect(model.role(of: file).reason == "AI says so")
        #expect(model.isOutOfFocus(file))
    }

    @Test func theFocusIsRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "focus-\(UUID())"))
        DiffScreenModel(loader: DemoDiffLoader(), defaults: defaults).focus = .core
        #expect(DiffScreenModel(loader: DemoDiffLoader(), defaults: defaults).focus == .core)
    }
}
