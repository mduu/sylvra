# AGENTS.md

Guidelines for AI coding agents (Claude Code, Codex, Copilot, …) working on this repository.

## Project

**Sylvra** is a native macOS PR review client for GitHub, written in Swift and SwiftUI: it helps to bring a change from pull request to live production. It is *not* a Git client. Read these before making non-trivial changes:

- `specs/projectidea.md` — vision, scope, non-goals
- `specs/architecture.md` — feature slices, integrations, data model, CI and release
- `specs/ux.md` — layout, interactions, color system, motion
- `specs/delivery.md` — concept: merge, following deployments, verifying them up to production
- `specs/followups.md` — follow-ups: what a review suggests to improve in the repository itself, built as its own PR

If a change contradicts the specs, point it out and update the spec in the same change (or ask first if it is a product decision).

## Language

- Everything in the repository is **English**: code, comments, commit messages, docs, UI strings (localizable via String Catalogs).

## Tech stack

- Swift 6 with strict concurrency checking; no warnings in new code.
- SwiftUI first; AppKit via `NSViewRepresentable` only where needed (diff rendering, terminal, performance-critical text).
- Observation (`@Observable`), `async/await`, actors. No Combine in new code.
- Swift Testing (`import Testing`) for unit tests.
- Minimal third-party dependencies. Do not add a dependency without stating why in the PR description.

## Code organization: feature slices

Code is organized **by topic**, inspired by vertical slice architecture (not a strict 1:1 implementation). See `specs/architecture.md` §3.

```
App/                          App target: @main, scenes, composition root, routing
Packages/SylvraKit/Sources/
  SylvraCore/                 Shared domain models and protocols (no UI, no I/O)
  Platform/                   Shared infrastructure: GitHubClient, GitRunner, ProcessRunner, Keychain, Persistence …
  DesignSystem/               Color tokens, typography, animations, AI highlight styles, shared components
  Feature<Name>/              One slice per topic: Inbox, PullRequest, Diff, Review, AIReview,
                              OpenInIDE, Terminal, CustomTools, Activity, Settings, Updates, Delivery, Feedback,
                              FollowUps
    Screens/ Views/ ViewModels/ Domain/ Services/ Adapters/
  LocalReview/                Composition shared by the app and the `sylvra` CLI (may import slices)
  SylvraCLI/                  The `sylvra` command line tool (thin main over LocalReview)
```

Rules:
- Feature slices **never import each other**. Compose them in the `App` target, in `LocalReview` (what the app and the CLI share) or via protocols in `SylvraCore`.
- Put code into a shared module only if at least two slices really need it. When in doubt, keep it in the slice.
- `SylvraCore` depends on nothing; `Platform` and `DesignSystem` depend only on `SylvraCore`.

## SwiftUI conventions

- **Container / presentational** split:
  - `*Screen` — top-level destination; owns its `*ScreenModel`, loading and side effects.
  - `*Panel`, `*Inspector`, `*Sheet` — containers for screen regions; may own state and side effects.
  - `*View`, `*Row`, `*Badge` — **pure** presentational views: data in, closures out. No services, no side-effecting `Task {}`, no service lookups from the environment.
- `*ScreenModel` / `*Model` are `@Observable @MainActor`.
- Every presentational view has a SwiftUI preview with fixture data.
- Colors, fonts, spacing and animations come from `DesignSystem` — no hardcoded colors.
- Follow Apple's Human Interface Guidelines. Any deviation must be listed with its reason in `specs/ux.md` §2.
- Animations must help understanding, be short and interruptible, and respect Reduce Motion.
- Support Auto / Light / Dark appearance.
- Accessibility: take the cheap wins (labels, keyboard navigation), but functionality and ease of use take priority.

## Build, lint and test

```bash
scripts/test.sh        # package tests (swift test) + app build
scripts/lint.sh        # SwiftLint + swift format lint
scripts/format.sh      # swift format (in place)

# Individually
swift test --package-path Packages/SylvraKit
xcodebuild -project Sylvra.xcodeproj -scheme Sylvra -destination 'platform=macOS' build
```

- All feature code and its tests live in the `SylvraKit` package; the app target (`App/`) only composes slices.
- The Xcode project uses synchronized folders: new files in `App/` are picked up automatically — never edit `project.pbxproj` by hand for that.
- New slice = new target in `Packages/SylvraKit/Package.swift` (+ test target), never a folder in `App/`.

Run lint and the relevant tests before reporting a task as done. If you cannot run them, say so.

## Coding conventions

- Follow the Swift API Design Guidelines. Prefer value types; use `final class` only when reference semantics are needed.
- No force unwraps (`!`) or `try!` outside tests.
- All I/O (network, git, agent processes, terminal, disk) runs off the main actor.
- Spawn processes with argument arrays — never build shell command strings from user or GitHub data (branch names, paths, titles). User-configured custom tools are the only exception.
- AI agents and IDEs are accessed only through the `AgentProvider` / `IDEProvider` protocols — no provider-specific code outside its adapter.
- Use `Logger` (OSLog) with a subsystem/category; never log tokens or full code contents.
- Public types and non-obvious logic get concise doc comments. No comments that restate the code.

## Product rules (must not be violated)

1. **Don't touch the user's working copy unasked.** PR checkouts happen in Sylvra-managed worktrees by default. The main clone is only used after an explicit user choice; a dirty working tree is never stashed or changed silently.
2. **Never post to GitHub without an explicit user action.** AI findings are suggestions, not comments. The one exception is one the user opts into: the AI review's rating comment on pull requests they wrote (Settings › AI review); on anyone else's pull request it is always a click.
3. **AI agents run read-only.** No file edits, no pushes, no network side effects. The delivery verification agent may query monitoring and logging tools through the user's own local access, reading only; fixing (and building a follow-up) happens in an interactive session the user drives.
4. **Secrets only in the Keychain.** No tokens in `UserDefaults`, files or logs.
5. **No Git client scope creep.** No staging, committing, branching or local merging UI. Merging a pull request on GitHub (on a click) is in scope; so is running git to open a pull request the user asked for from a Sylvra-managed worktree (follow-ups).
6. **AI content is always visually marked** with the AI accent style.
7. **Long-running work is visible** (activity indicator) and cancellable.

## Testing guidelines

- Unit-test parsers and transforms thoroughly (`FeatureDiff` domain, finding validation, shard planning, file classification, repo context discovery) using fixture data in `Tests/Fixtures`.
- Abstract `Process`, PTY and networking behind protocols so services can be tested with fakes. Tests must not call the real GitHub API or real AI agents.
- Add a regression test with every bug fix.

## CI

- PR validation runs on GitHub Actions (`.github/workflows/`). Keep it lean: no new workflows, triggers, matrix builds or artifact uploads without a clear reason.
- Releases (TestFlight / App Store / Developer ID) are built locally, not on CI.

## Git workflow

- Small, focused commits with imperative messages (`Add intra-line diff for modified line pairs`).
- Do not commit or push unless asked.
- Do not commit secrets, `.DS_Store`, `xcuserdata` or build products.
