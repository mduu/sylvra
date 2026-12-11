import FeatureDiff
import FeatureOpenInIDE

extension AppEnvironment {
    /// ⌘-click on a name searches the repository in the per-PR worktree the AI agents read (never the user's
    /// clone); the demo searches its own files (no checkout).
    static func symbolSearch(diffLoader: any DiffLoading, checkout: CheckoutService?) -> any SymbolSearching {
        guard let checkout else {
            return ContentSymbolSearch(paths: DemoDiffLoader.pathsWithContent) { id, path, head in
                try await diffLoader.loadFileContent(for: id, path: path, ref: head ?? "")
            }
        }
        return GitSymbolSearch { id in try await checkout.prepareWorktree(for: id, purpose: .agent) }
    }
}
