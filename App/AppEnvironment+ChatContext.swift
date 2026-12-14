import FeatureAIReview
import FeatureOpenInIDE

extension AppEnvironment {
    /// Files and repositories for the chat; file copies left by an earlier launch are deleted.
    static func setUpAttachments(of chat: AIChatModel, checkout: CheckoutService?) {
        chat.contextRepository = contextRepository(checkout: checkout)
        AIChatModel.removeLeftoverAttachments()
    }

    /// Repositories the chat reads as context: a worktree of their default branch, in the user's clone or a
    /// shallow cache clone (Settings › Worktrees lists and cleans them up). The demo has none.
    static func contextRepository(checkout: CheckoutService?)
        -> (@Sendable (String, String, Bool) async throws -> ContextRepository)?
    {
        guard let checkout else { return nil }
        return { owner, repository, refresh in
            let context = try await checkout.prepareContextWorktree(
                owner: owner, repository: repository, maxAge: refresh ? CheckoutService.contextMaxAge : nil)
            return ContextRepository(worktree: context.worktree, branch: context.branch, revision: context.revision)
        }
    }
}
