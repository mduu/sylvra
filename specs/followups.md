# Sylvra — Follow-ups: from a review to a better repository

Status: **built** (first version). A review answers "can this pull request go in?". Follow-ups answer the second question: *what do we change in the repository itself, so the next pull request doesn't show the same weakness?* The goal is a stable "software factory" for agentic coding: the more a repository checks by itself and tells its agents, the more AI agents (Claude, Codex, Antigravity, …) can do on their own.

Code: slice `FeatureFollowUps`; composition in `App/FollowUpsWiring.swift` and `LocalReview/FollowUpBridge.swift`.

## 1. Principles

- **Sylvra never just changes something.** It proposes. A click starts the work — in its **own** pull request and agent session, separate from the pull request under review, in a Sylvra-managed worktree on the default branch.
- **A deterministic tool beats a rule in prose.** A lint rule, a test or a CI step fails before a person has to notice; a sentence in `AGENTS.md` only helps if it is read and followed.
- **Agent context stays short.** `AGENTS.md` is short and crisp and points to the specs; `CLAUDE.md` only points to `AGENTS.md`; details go to the folder the repository already uses for them.
- **One pull request is weak evidence.** What shows up again in later reviews counts more.
- **Human in control.** One pull request per follow-up, each started by its own click, always a draft. Nothing reaches GitHub without a confirmation.

## 2. How a follow-up is derived

1. **Inventory** (`RepoInventoryScanner`, no AI): what the checkout already has — agent configuration, specs and docs folders (well-known names, and folders the agent configuration points into), CI workflows and the commands they run, lint / format / hook configuration, scripts and task files, test folders. Which agents' configuration counts is a setting per repository: Claude / Codex (`AGENTS.md`, `CLAUDE.md`) and GitHub Copilot (`.github/copilot-instructions.md`) by default; Cursor (`.cursor/rules`) and Gemini / Antigravity (`GEMINI.md`) on request. Without a checkout nothing is known — which is not "nothing is there".
2. **Root-cause pass** (`FollowUpPrompt`, one read-only agent call after the review): the review's findings, violated patterns, whole-change points and slop signs, numbered, plus the inventory and what is already known for the repository. The question per point: *which gate or which context would have prevented this?* The agent runs like a review agent: Read, Grep and Glob only, no shell, no MCP servers, user settings only. Model and effort are fixed (Sonnet, medium): the task is bounded and structured, a stronger model adds cost, not accuracy. The language is the AI review's.
3. **Validation**: a suggestion is dropped when it has no title or key, an unknown priority, no evidence among the review's points, or is a *foundation* although the repository has an agent configuration. Paths outside the repository are removed.
4. **Ranking** (`FollowUpRanker`, no AI), see §3.

**When it runs**: automatically after a review that found a major or critical finding or a violated pattern. A repository without agent configuration gets its foundation follow-up after every review, without an agent call. Otherwise on *Derive Follow-ups*. Automatic deriving can be switched off per repository. It shows as *Follow-ups · repo #n* in the activity indicator and can be cancelled in the tab.

## 3. Priorities

| | Priority | What |
|---|---|---|
| P0 | **Gate** | A deterministic tool: lint rule, formatter, type check, test, CI step, architecture or dependency rule, pre-commit hook. |
| P1 | **Foundation** | The repository has no agent configuration at all. Always shown (within the limit), and it names how the existing gates are run (scripts, CI commands), from the inventory. |
| P2 | **Prose → gate** | A rule that is written down already and was broken anyway: check it with a tool instead of writing it again. |
| P3 | **Context** | Only where no tool can check: a section in the specs, at most one line with a pointer in the agent configuration. |

Within a priority, more evidence comes first: severe findings count most, and every further reviewed change the same weakness showed up in. At most **5** follow-ups per review. A follow-up that rests only on weak evidence (minor findings, whole-change points) from a single change is held back until it shows up a second time. `AGENTS.md` has a length hint per repository (150 lines by default) that the agent is told — a hint, not a limit.

## 4. Where it lives

- **Follow-ups tab** in the AI inspector, between *Patterns* and *Chat*, with a count badge. The tab's content comes from `FeatureFollowUps` and is placed by the app (`InspectorExtraTab`).
- **One line in the AI summary** ("Follow-ups for the repository: 3") opens the tab.
- **Complexity** (`low` / `medium` / `high`) is how complex the follow-up is for a coding agent to build, never a person's working time: *low*, one focused change done in one pass (a rule, a config line, a short section); *medium*, several files or a new check to wire in (a CI step, a script), or existing code the new check flags must be fixed; *high*, a new tool, many existing violations, or decisions the team must make first. Follow-ups stored with the earlier sizes (`small` / `medium` / `large`) are read as low / medium / high.
- A card shows: priority and tool (a filled chip for gates, a dashed one for context), what became of it (*PR #12 open*, *Issue #7*, *Seen in 3 changes*), title, why, the evidence (findings and patterns jump into the diff), what to change, files and complexity. All of it is AI content and carries the AI accent.
- The `…` menu holds the repository's follow-up settings and *Derive Again*. Dismissed follow-ups are listed below with *Restore*.
- A repository view over all reviews ("Health") is not built (see `backlog.md`).

## 5. Memory

Per repository, on this Mac only (`follow-ups-memory` in the cache): for every follow-up its state — proposed, dismissed, pull request open, issue created, merged — and the changes whose review led to it (the evidence counter). The identity of a follow-up is its kind and a short key the agent chooses; known keys are given to the agent, so the same suggestion keeps its identity across reviews. Dismissed follow-ups and those with an open pull request or issue are not suggested again; a pull request closed without merging frees its follow-up. The state of follow-up pull requests is read from GitHub when a repository is shown, again after five minutes, so one merged or closed while Sylvra runs is noticed.

## 6. Actions

| Action | What happens |
|---|---|
| **Build PR** | A worktree of its own on the default branch, then an interactive agent session in Sylvra's terminal with the follow-up as its task. Only with push access to the repository. |
| **AI Session** | The same worktree and session, but the agent first explains how it would do it and what the alternatives are. In Sylvra's terminal or the external terminal app. |
| **Chat** | Asks the review chat whether this is the right way and which others there are. |
| **Copy as Prompt / Copy as Issue** | Markdown for a coding agent, or an issue text with the evidence. |
| **Create Issue on GitHub…** | A confirmation sheet with editable title and text, then the issue is created. For repositories where the user can't push. |
| **Dismiss / Restore** | Never suggested again for this repository, until restored. |

**The build**, step by step:

1. **Worktree** — `followup-worktrees/<owner>/<repo>/<name>` (the title's slug plus a short hash of the follow-up's identity, so similar titles never share a worktree or branch), detached at the head of the default branch (`CheckoutService.prepareFollowUpWorktree`). Not the user's clone, not the worktree of the pull request under review.
2. **Agent session** — an interactive Claude Code session the user drives (`ClaudeSessions`). The opening prompt tells the agent to make this one change, run the gate, and not to commit or push. Sylvra's own agents still write nothing.
3. **Review** — Sylvra watches the worktree for changed files (while it is the active app) and offers *Review Changes*: a **snapshot** of the worktree (everything in the worktree staged in an index of Sylvra's own — a copy of the worktree's, so what the session staged stays as it is — and written as a git tree, new and binary files included; files not ignored by `.gitignore` count, and show in the list) and its diff against the start, in a sheet. Nothing is on GitHub yet.
4. **Pull request** — *Open Pull Request…* — only in *Review Changes*, never from the card, so a push always follows a read of the diff — shows title and text (drafted by AI, editable) and the files of the snapshot just reviewed. What the review can't show (lines past its limit, binary content) is named next to the button. Before pushing, Sylvra takes the snapshot again; if it can't be read, nothing is pushed; if it differs from the one shown (the session went on, even in the same files), nothing is pushed, the sheet closes and *Review Changes* opens with the new changes and a note — a file list can't show changed content, so there is no second confirmation without a review. On confirmation Sylvra runs `git` in the worktree — **one commit** with exactly the confirmed tree on the worktree's start and the confirmed title (`commit-tree`, signed when `commit.gpgSign` is set; no commit hooks run). Commits the session made on the way, and their messages, are not pushed. It goes to a new branch `sylvra/<name>-<first 7 characters of that commit>` on `origin` (no local branch is created; building again after a closed pull request gets a branch of its own) — and opens a **draft** pull request into the default branch through the GitHub API. The worktree is removed. *Open on GitHub* and *Show in Sylvra* then lead to the new pull request; reviewing it in Sylvra is reviewing any pull request.

Git is used as a command line tool to place the pull request, with the user's own git identity and credentials (so file modes, signing and workflow files work as in their terminal). There is no staging, commit or branch UI. If the push fails, the session and the worktree stay as they are; if the push went through and only the pull request failed, confirming the same changes with the same title again opens the pull request from the branch already pushed (a new title is a new commit and branch).

A session open when Sylvra quits is found again at the next launch. *Discard* removes the worktree and what was changed in it. A preparation that failed offers *Try Again*. The builds' worktrees are left alone by the automatic worktree cleanup; one no build knows any more goes after a week unused, unless it has changes (see `architecture.md`).

## 7. Command line

`sylvra review` adds a section *Follow-ups for the repository* to its Markdown (and `followUps` to its JSON) under the same rule as the app: after a review that found something severe, or when the repository has no agent configuration. It follows the app's switch (§8); `--no-follow-ups` skips it for one run. The tool doesn't use the app's memory and builds nothing.

## 8. Settings

**App-wide**, in *Settings › AI › Follow-ups* (on by default): off hides the Follow-ups tab and the line in the AI summary, runs no root-cause pass and no `git` in the background for open builds; what is remembered per repository stays. The `sylvra` command line tool follows it too, and `--no-follow-ups` skips them for one run.

**Per repository**, in the tab's `…` menu: derive automatically after a review (on), which agents' configuration to look for (§2), the `AGENTS.md` length hint.

## 9. Product rules touched

- *AI agents run read-only* — unchanged. Deriving reads. Building happens in an interactive session the user starts and drives, like fixing in `delivery.md`.
- *Don't touch the user's working copy* — unchanged: every build has its own Sylvra-managed worktree.
- *Never post to GitHub without an explicit user action* — the draft pull request and the issue each need a click and a confirmation with the final text.
- *No Git client scope creep* — reworded: Sylvra may run git (stage in its own worktree, commit, push to a new remote branch) to open a pull request the user asked for from a Sylvra-managed worktree. Still no staging, committing or branching UI.

## 10. Not built yet

- The full diff view for a build's changes: before the pull request opens, they are shown in a simple diff sheet; the full view is available once the draft pull request exists.
- Pushing through the GitHub API when git has no credentials for the repository (e.g. a worktree in Sylvra's own clone): the push then fails with git's message.
- A repository view over all reviews, the effect of merged follow-ups, deriving over several reviews at once.
