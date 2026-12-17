<p align="center">
  <img src="assets/AppIcon-preview.png" alt="Sylvra app icon" width="160">
</p>

<h1 align="center">Sylvra</h1>

<p align="center"><em>A quiet place for focused review.</em></p>

Sylvra is a native macOS app for reviewing GitHub pull requests. It runs AI reviews and chats through your locally installed Claude Code. It started as my personal review tool; a few colleagues use it too.

Sylvra is **not a Git client** and does not generate code. It shows a change, its discussion and an AI review side by side; what to comment and whether to approve stays with you.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/app-30-overview-dark.png"><img src="docs/screenshots/app-30-overview.png" alt="Sylvra: inbox, pull request with AI summary and change map, diff with a review thread and an AI finding, AI panel" width="100%"></picture>
</p>

**Why "Sylvra"?** The name is a coined word from Latin *silva* and English *sylvan*: forest, wooded. A forest is a quiet place where you can think — that is the mood Sylvra aims for: a calm space to read a change carefully, without the noise of a busy web page. It also fits the subject: code lives in (work-)trees and branches, and a good review sees the forest, not just the trees.

## Install

**Requirements**

- A Mac with Apple silicon and macOS 27 or later
- [Git](https://git-scm.com), installed (e.g. `brew install git`)
- A github.com account and the [GitHub CLI](https://cli.github.com) (`gh`), installed (e.g. `brew install gh`) and logged in with `gh auth login` — Sylvra uses its token
- Optional, for the AI review and chat: [Claude Code](https://docs.claude.com/en/docs/claude-code), installed and logged in

**Steps**

1. Download `Sylvra-<version>.dmg` from the [latest release](https://github.com/mduu/sylvra/releases/latest) (signed and notarized by Apple).
2. Open the DMG and drag **Sylvra** into **Applications**, then start it from there.
3. Install the GitHub CLI and log in once, if you haven't already — Sylvra uses its token:
   ```bash
   brew install gh
   gh auth login
   ```
4. Optional, for the AI review and chat: install [Claude Code](https://docs.claude.com/en/docs/claude-code) and log in.
5. Optional, to review and fix your local changes from Claude Code: *Settings → AI Review → Use from Claude Code → Install* puts the skills `sylvra-review` and `sylvra-fix` in place (see [Claude Code skills](#claude-code-skills)).

Sylvra keeps itself up to date: it looks for new releases at launch and every few hours and installs them with one click (*Sylvra → Check for Updates…*).

To try it without a GitHub account, start it with sample data: `open -a Sylvra --args --demo`.

## Compared to reviewing on github.com

Sylvra uses the same data as the GitHub web UI: reviews, comments, threads, viewed files and merges sync both ways. On top of that it adds:

| | GitHub web UI | Sylvra |
|---|---|---|
| **Finding PRs** | Notifications and per-repository PR lists | One inbox across your repositories, grouped by why you're involved (review request, mention, your own, new activity since your last action), plus a personal to-do list |
| **Stacked PRs** | GitHub's own stacks only | Also stacks from other tools, detected by their branches; layers grouped and ordered, with a note when the layer below isn't merged or a restack is due |
| **Re-reviews** | *Changes since your last review*, by commits; after a force-push often the whole PR again | Only what changed since your last review; files touched only by a rebase are left out |
| **File order** | Alphabetical | Ordered by the AI's reading order; each file classified as core, supporting or noise, with a filter to hide noise |
| **Diff** | Browser page; context expandable | Native diff with a ribbon between old and new, keyboard navigation, overview ruler, go to declaration and find usages across the repository at the head commit |
| **AI review** | Copilot posts its review as PR comments | Runs locally through your Claude Code, several models in parallel; findings stay private until you turn one into a comment; adds risk, mergeability, signs of unreviewed code, a check of the description against the diff, and change diagrams |
| **Comments** | Plain editor | Tone check, rephrasing, shortening and EN/DE translation of drafts |
| **After the merge** | Actions pages per run; errors in production are looked up in the monitoring tool | The PR shows its delivery stage by stage, notifies when a stage is through or failed, and an AI check reads your logs and monitoring: did each stage deploy without new errors, and does the change have the effect it was made for (e.g. the error it fixes is gone) |
| **Local code** | — | Opens the PR in your IDE, a terminal or your own tools, from a separate worktree; your working copy is not touched |
| **Before a PR exists** | — | `sylvra review` and the `sylvra-review` skill review a local branch |
| **Fixing findings** | — | The `sylvra-fix` skill loops in Claude Code: review, fix, run the repository's checks, review again, until the change meets your bar (at most 3 rounds by default); nothing is committed or posted |

## Features

### Inbox
- Sections: review requests to you and your teams, PRs you're involved in, your own PRs, recently closed.
- To-do list above the inbox: add PRs from the context menu, reorder them by drag and drop, check them off.
- Your repositories below the inbox, with their number of open PRs. Opening one lists all its open PRs (waiting for you, yours, others), searched on GitHub and loaded while you scroll; this also works for repositories with hundreds of open PRs.
- Filters: hide bots (Renovate, Dependabot, …), specific authors or other people's drafts; chips for author, *needs review*, *CI failing* and small PRs. Right-click a PR to hide its author.
- Involvement: where you were @-mentioned (description, comments, code comments with file and line), and what is new since your last comment or review (commits, comments, reviews).
- Stacked PRs are listed together, bottom layer first, with their position (`2/4`). Supports GitHub stacks (`gh stack`) and stacks from other tools, detected by their branches.
- PRs where you acted last are dimmed and grouped until someone responds. Replies to you show as *New activity* and as a macOS notification.
- Paste or drop a message with PR links (Teams, Slack, e-mail, also Microsoft Safe Links) on the inbox: the linked PRs go on your to-do list, whatever their repository or state.
- `open -a Sylvra https://github.com/owner/repo/pull/12`, or another app opening a PR link with Sylvra, selects that PR — see [Opening Sylvra from other apps](docs/open-from-other-apps.md).
- The *State* chip searches closed and merged PRs; `#1234`, `owner/repo#1234` or a PR link in the search field finds a PR in any state.
- Search and section counts; the last loaded PRs stay available offline.
- Large organizations: you choose the repositories, so searches stay small; GitHub timeouts are retried and SSO restrictions are explained.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-inbox-dark.png"><img src="docs/screenshots/closeup-inbox.png" alt="The inbox with its sections, and all open pull requests of one repository" width="55%"></picture>
</p>

### Pull request
- Overview tab: description (Markdown), reviewers, merge status, missing approvals, change map, checks, commits.
- Comments tab: the PR conversation as on GitHub. Write with preview, tone check and writing help; react with emoji, quote-reply, edit and delete your own comments. Refreshes every minute. Comments, also from bots, render as Markdown. Code threads are listed separately and link to their line.
- Repository and `#number` in the title link to GitHub.
- AI summary and reading order stay above the tabs. While a tab scrolls, the header condenses to one line and the summary to its ratings. The diff follows the reading order.
- Stack bar under the title: position (*Stack · 2 of 4*), links to the layers below and above (also when your inbox doesn't list them), and a note when the layer below isn't merged or has commits this branch doesn't include (restack due).
- Since last review: only the changes since your last review. New pushes load automatically; while you write a comment, a banner asks first. After a rebase, files only the rebase touched are left out, with a note.
- Commit by commit: review a single commit; `⌥]` / `⌥[` step through the commits.
- Checks: click a check to read its output (summary, annotations with file and line).

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-pr-at-a-glance-dark.png"><img src="docs/screenshots/closeup-pr-at-a-glance.png" alt="Pull request at a glance: the AI summary with its ratings, whether the change meets your bar, its core and the change visuals; below, the check of the description" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-check-report-dark.png"><img src="docs/screenshots/closeup-check-report.png" alt="What a failing check reported, with the annotation" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-new-commits-dark.png"><img src="docs/screenshots/closeup-new-commits.png" alt="Banners for new commits and for what changed since your last review" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-commit-by-commit-dark.png"><img src="docs/screenshots/closeup-commit-by-commit.png" alt="Reviewing commit 2 of 4 on its own" width="90%"></picture>
</p>

### Diff
- Side by side, with a ribbon between old and new, or inline; changed hunks or the full file.
- Files as a folder tree, viewed state synced with GitHub. Added files are green with ⊕, deleted files red and struck through with ⊖. Marking a file *Viewed* collapses it and scrolls to the next unviewed file.
- Syntax highlighting, intra-line changes, expandable context (+20 / all), horizontal scrolling for long lines.
- Multi-line selection: copy with `⌘C`, or ask the AI about it.
- Review threads and AI findings inline below their lines, with emoji reactions.
- Overview ruler as the scroll bar: additions, deletions, review threads, AI findings and signs of slop across the whole diff. Click a mark to go to its line.
- `⌘`-click a name to go to its declaration (in the diff or anywhere in the repository at the head commit), or on a declaration to list its usages. Back and forward as in an editor.
- Keyboard: `j`/`k` files, `n`/`p` changes, `v` viewed, `⌘F` find, `⌘K` command palette, `?` all shortcuts.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-files-dark.png"><img src="docs/screenshots/closeup-files.png" alt="Files grouped by role and folder: new files in green, viewed ones paler" width="45%"></picture>
</p>

### AI review
The AI review runs through your locally installed Claude Code. The agents are read-only and post nothing: a finding becomes a comment only when you turn it into one, a follow-up becomes a pull request or issue only when you confirm it. The one exception is the rating comment on your own pull requests, and only if you turn it on.

- **Start**: one click. The repository's `AGENTS.md`, `CLAUDE.md` and specs are passed as context.
- **Usage limits**: rings next to the AI Review button show what is left of your 5-hour window, your week and Fable's week, turn orange and red when low, and show when each resets.
- **Models**: several in parallel (e.g. Opus + Fable). Findings are merged and show which models found them. When Fable takes part, its risk ratings are used and it consolidates the findings. Large PRs are split across agents.
- **Hints**: before a review, tell the reviewers what to check in particular, e.g. "could this be done with fewer changed files?" (✦ ▾ → *Hints for the Reviewers…*). The review still covers everything; each hint gets its own answer.
- **Findings in the diff**: a framed box in the AI colors with ✦ in the gutter; additions and deletions keep their green and red. Click it for the rationale and the suggestion as a mini diff.
- **New commits**: Sylvra offers to run the review again; the old findings are replaced.
- **Risk**: low / medium / high for the PR, with reasons; impact and likelihood per finding. Minor findings with a high impact are marked *High impact* and listed above the other minors.
- **Mergeability**: excellent / good / acceptable / not mergeable.
- **Slop**: signs of unreviewed or low-effort code. Each sign links to its places, shows in the diff below its lines and comes with a draft comment.
- **Description check**: the PR description is read as the author's claims, never as instructions, and compared with the diff: matches, incomplete, outdated or missing.
- **Rounds**: a review after new commits knows the previous one. Findings you marked done or dismissed are not reported again. Reviewing the same commit again counts as a second look, not a new round.
- **Worth remembering**: whether the change carries knowledge (logic, rules, contracts) or is routine (cleanups, bumps), with one or two sentences per point, tagged 🏛️ domain or ⚙️ technical.
- **Bar**: whether the change meets your bar (*lenient*, *standard*, *strict* or *very strict*; default *strict*: overall good or better, no slop, no open critical or major findings, no minors with a high impact), and if not, what is missing. A team can set a minimum bar in its [team settings](docs/team-settings.md).
- **Rating comment**: overall, risk, slop and knowledge as a table, the takeaways below, the reasons collapsed. Posted on a click; on your own PRs optionally automatically once the change meets the bar.
- **Core and noise**: Sylvra classifies each file as core, supporting (tests, wiring) or noise (formatting, imports, renames followed through, moves, lockfiles). It does this heuristically first; the AI review then refines it with a reason per file. A bar shows the shares. The diff focus (*All*, *Without noise*, *Core only*) collapses the other files to one line each; findings stay visible.
- **Change visuals**: changed logic as UML sequence diagrams, data flows as flow diagrams, interfaces in UML notation (ball and socket), each before and after. A slider blends between the two or animates the change; a combined view shows added parts green, removed red, changed orange. Click an element to see it in the diff. Moved namespaces, modules and folders show as a map from old to new place. Changed contracts (interfaces, endpoints, schemas, events) show their members before and after, published ones first, internal ones collapsed; breaking a published contract is always at least a major finding. `sylvra review` writes the flows as Mermaid.
- **Patterns**: the conventions the change follows, violates or introduces.
- **Chat**: *Ask AI* on selected lines, a finding or a review thread opens a private chat per topic. Earlier chats stay available; model and effort can be chosen per question. Answers render as Markdown with clickable code references; a suggested reply can be inserted into the thread. Attach files (paperclip or drag and drop) and other GitHub repositories, also private ones of your organization. A repository is read from a shallow clone in a Sylvra-managed worktree, listed in *Settings → Worktrees* and cleaned up like the others.
- **Follow-ups**: after a review, Sylvra suggests changes to the repository itself so the same weakness doesn't come back: a lint rule, test or CI step first, agent context (`AGENTS.md`, specs) only where no tool can check it. Each follow-up can become a draft PR: a click opens an agent session in a Sylvra-managed worktree on the default branch; you review the changes, and only after your confirmation Sylvra commits exactly those and opens the draft. You can also copy it as a prompt or create an issue. Can be switched off in *Settings → AI*.
- **Copy for an agent**: the summary, each finding, pattern and chat answer, or all at once, as Markdown for Claude Code: full paths and lines, severity, impact, likelihood, models, suggestions as code blocks.
- **Text size**: adjustable for chat, findings and summary.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-finding-dark.png"><img src="docs/screenshots/closeup-ai-finding.png" alt="An AI finding framed in the diff, with ✦ in the gutter, and its card" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-panel-dark.png"><img src="docs/screenshots/closeup-ai-panel.png" alt="The AI panel: models, the offer to post the rating with what is missing for the bar, findings" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hints-dark.png"><img src="docs/screenshots/closeup-hints.png" alt="Hints for the reviewers before a review" width="55%"></picture>&nbsp;&nbsp;<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hint-answers-dark.png"><img src="docs/screenshots/closeup-hint-answers.png" alt="Each model's answer to the hint" width="35%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-chat-dark.png"><img src="docs/screenshots/closeup-ai-chat.png" alt="Ask AI from a review thread: a formatted answer with clickable code references" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-finding-to-comment-dark.png"><img src="docs/screenshots/closeup-finding-to-comment.png" alt="A finding turned into a comment draft, translated to German" width="70%"></picture>
</p>

### Review comments
- Comments with code suggestions, replies, resolve, pending reviews and submit.
- Writing help: rephrase as observation → effect → suggestion, shorten, undo.
- Language per comment (English or German); switching translates the draft.
- Tone check while you type: flags dismissive, loaded or absolute wording ("obviously", "falsch", "you always", …) and offers a rephrase.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-tone-check-dark.png"><img src="docs/screenshots/closeup-tone-check.png" alt="Tone check while writing a comment, with a factual rephrase" width="70%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-conversation-dark.png"><img src="docs/screenshots/closeup-conversation.png" alt="The pull request conversation with reactions and an approval" width="45%"></picture>
</p>

### Merge and delivery
- **Merge** from the PR header: merge, squash or rebase (as the repository allows, the last method preselected), with commit title and message to edit; *Auto-Merge…* while reviews or checks are missing; *Bypass Rules…* for admins and bypass actors; *Ready for Review…* for drafts. Always a click and a confirmation; the sheet lists what blocks a merge.
- **Delivery view**: a merged PR shows its delivery in the main area instead of the diff (*Diff · Delivery* in the toolbar switches back). Sylvra finds the workflow runs and deployments of the merge commit and draws them like GitHub: stages as bands, jobs as boxes connected by what they wait for, the running step, a log excerpt around the first error. *Approve Deployment…* for an environment waiting for you.
- **Follow** (the bell): Sylvra polls the delivery while it runs and posts a notification when a stage is through, fails or waits for approval. Merging through Sylvra follows the delivery by itself. In the inbox, merged PRs show their stages as dots and the outcome (*Live*, *Live · checked healthy*, *dev failed*).
- **AI check** per deployed stage or failed stage, on a click or, for followed deliveries, automatically (off by default). Claude Code checks with your locally installed and authenticated tools, read-only (e.g. a Datadog MCP server, `gh`):
  - did the deployment start and finish;
  - are there new or rising errors since the deployment;
  - **does the change have the effect it was made for**: the agent derives the intent from the PR ("fixes VAT rounding") and looks for its trace in logs or metrics, e.g. an error that should disappear, a new endpoint being called, a rate or a monitor, before and after the deployment.

  Each check shows its query, the figures before and after, and the log lines it relied on; what has no trace in logs or metrics is listed as *not checked*. Monitoring notes per repository (or the repository's `AGENTS.md`) tell the agent where to look.
- **Fix with Claude Code**: on a problem, *Open Claude Session* starts an interactive session with the stage's context in the terminal; you drive it. *Ask AI about this* on any stage or result.
- **Notifications for your own PRs**: reviews, comments by others and finished checks.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-delivery-dark.png"><img src="docs/screenshots/closeup-delivery.png" alt="The delivery of a merged pull request: the last stages of the workflow, prod waiting for approval, and the AI check of dev with the effect of the change before and after the deployment" width="90%"></picture>
</p>

### Local code and tools
- **Open in IDE** (Rider, VS Code, Xcode or the default app) from a Sylvra-managed worktree; your working copy is not touched. Open any diff line from its gutter (on hover) or its context menu.
- **Worktrees**: attached to your existing clone when Sylvra finds one (no extra clone; *Settings → Repositories* sets where it looks, e.g. `~/dev`). Removed after the PR is merged or closed, or after a week unused; never while in use or with changed files. *Settings → Worktrees* lists them, with *Clean Up Now* and *Show in Finder* (also in the app menu).
- **Terminal panel** with tabs and adjustable font size; *Open in Terminal* in your terminal app; **custom tools** for files, folders and PRs with placeholders like `{file}` or `{headSHA}`.
- **Commands** (`⌥⌘K`): every GitHub request and command Sylvra ran, without tokens or code.
- **Log window** (Help → Show Log, `⌥⌘L`): the errors of the current run, ready to copy.

### Window layouts
- `⌃⌘0`–`⌃⌘4`: *Automatic*, *Wide* (all columns), *Compact* for laptops (inbox and AI panel slide in on demand), *Focus* (pull request, diff and AI; the inbox slides in on demand), *Two windows* for two screens.
- Inbox and AI panel collapse with their edge handles. Layout, column widths and window frames are saved per screen setup (laptop, 34", 49", two 27", …).
- Light, dark or automatic appearance.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-compact-dark.png"><img src="docs/screenshots/closeup-compact.png" alt="Compact layout for laptops: pull request and a wide diff" width="90%"></picture>
</p>

### Local review from the terminal or Claude Code
The same multi-model AI review works on a local branch without a pull request, for example on code your Claude Code just wrote, before you push.

#### `sylvra review`
- Reviews what your branch adds to its base branch: commits, uncommitted changes and new files. The result has the summary, merge verdict and risk, signs of slop, what is worth remembering, reading order, findings with impact and likelihood, and patterns. After severe findings, or in a repository without agent configuration, it adds follow-ups; `--no-follow-ups` skips them.
- **Defaults** come from your Sylvra settings (models, effort, agents, language, bar), with the repository's [team settings](docs/team-settings.md) on top; options override them per run.
- **Hints and focus**: `--hint "…"` for a point to check in particular (each gets an answer), `--focus "Billing/**"` for paths to review with extra care.
- **Bar**: the result says whether the change meets the bar (`--bar strict`); `--require-ready` exits with code 3 below it. `--rating-comment <file>` writes the rating comment to a file; it is not posted.
- **Rounds**: `--round <file>` keeps the review for the next round, `--settle <file>` marks findings as fixed or dismissed. The next round doesn't report those again, and reports new points on unchanged code only if they are major or worse, so a fix loop ends.
- **Output**: Markdown (or `--json`), progress on standard error. The agents only read the repository; nothing is changed, committed or posted.

```bash
SYLVRA=/Applications/Sylvra.app/Contents/Helpers/sylvra
$SYLVRA review                                   # your Sylvra settings
$SYLVRA review --models opus,fable --effort high # override models and effort
$SYLVRA review --base develop --committed        # another base branch, only committed changes
$SYLVRA review --hint "thread safety of the cache" --focus "Billing/**"
$SYLVRA review --require-ready --rating-comment rating.md   # exit 3 below the bar
$SYLVRA review --json -o review.json             # structured result in a file
$SYLVRA help
```

The tool ships inside the app (release builds); a review takes a few minutes, longer with several models.

#### Claude Code skills
*Settings → AI Review → Use from Claude Code → Install* puts two skills in `~/.claude/skills/`. Sylvra offers to update them when a new version changes them.

- **`sylvra-review`** (`/sylvra-review`, or ask Claude Code for a Sylvra review): runs the review in the background, reports progress, shows the rating, what is worth remembering and the findings, and checks each finding against the code before changing anything. Points you ask it to check become hints.
- **`sylvra-fix`** (`/sylvra-fix`): loops review → fix → the repository's checks → review, until the change meets your bar; at most 3 rounds unless you say otherwise. It fixes the verified critical and major findings, signs of slop and unneeded comments; minors with a high impact too, other minors only on request. Nothing is committed, pushed or posted.

<p align="center">
  <img src="marketing/sylvra-fix-loop.jpg" alt="The sylvra-fix loop: review, fix, check, review again until the change is ready to post" width="80%">
</p>

### Team settings
**`.github/sylvra.yml`** sets how Sylvra reviews a repository, the same for everyone: in the app, with `sylvra review` and with the skills.

```yaml
bar: strict              # minimum bar before the rating is posted
fix:
  maxRounds: 3
  minors: important      # none | important | all
hints:
  - Check that every new endpoint has an authorization test
ignore: ["**/Generated/**", "*.snap"]
focus: ["Billing/**", "Auth/**"]
published: ["api/openapi.yaml"]   # contracts other systems rely on
ratingComment:
  mode: ask              # off | ask | auto-own
language: English
```

- The team's bar is a **minimum**: anyone may be stricter, nobody more lenient. A team can restrict the rating comment, but never post in someone's name.
- In the app the settings come from the PR's base branch, so a PR can't loosen its own review; locally from the working copy.
- Personal choices (models, effort, agents) stay in each person's settings; rules for the code stay in `AGENTS.md` or `CLAUDE.md`.
- *Settings → AI Review → Team settings → Create for a Repository…* suggests a file and opens a PR with it. Every setting is explained in [docs/team-settings.md](docs/team-settings.md), also linked from the app.

## Principles

1. **You review, the AI assists.** AI content is always marked as such and is never posted on its own — the one exception is the rating comment on your own pull requests, if you turn it on.
2. **Comments stay factual.** Sylvra nudges towards short, neutral, constructive wording.
3. **Your working copy is yours.** PR checkouts go into separate worktrees; nothing is stashed or changed silently.
4. **No backend, no telemetry.** GitHub tokens stay in the macOS Keychain. Code reaches an AI model only through your own Claude Code, and only when you start a review or chat (or run `sylvra review`).

## Status

Started as a personal project and now in daily use by me and a few colleagues for their reviews; it gets frequent releases (see [Releases](https://github.com/mduu/sylvra/releases)). Some edges are still being smoothed — feedback is welcome as an [issue](https://github.com/mduu/sylvra/issues).

To install it, see [Install](#install); to build it yourself, read on.

## Building from source

Needs macOS 27 and Xcode (latest release), plus what the [Install](#install) section lists (`gh` logged in; optionally Claude Code).

```bash
git clone git@github.com:mduu/sylvra.git
cd sylvra
open Sylvra.xcodeproj      # run the "Sylvra" scheme
```

Launch with the argument `--demo` to try the app with sample data, without a GitHub account.

To build an installable, signed and notarized `Sylvra-<version>.dmg` for another Mac (needs a Developer ID certificate):

```bash
xcrun notarytool store-credentials sylvra-notary --apple-id <apple-id> --team-id <team-id>   # once
scripts/release.sh         # → .build/release/Sylvra-<version>.dmg (styled installer window)
scripts/publish.sh         # tag v<version> and publish the DMG as a GitHub Release (--draft to review first)
```

For development:

```bash
scripts/test.sh            # package tests + app build
scripts/lint.sh            # SwiftLint + swift format
scripts/screenshot.sh      # screenshots of the running app (demo data)
swift run --package-path Packages/SylvraKit sylvra review -C <repo>   # the CLI without a release build
```

## Documentation

| Document | Content |
|---|---|
| [specs/projectidea.md](specs/projectidea.md) | Vision, problem, features, non-goals |
| [specs/architecture.md](specs/architecture.md) | Feature slices, integrations (GitHub, git, AI agents, IDEs), CI |
| [specs/ux.md](specs/ux.md) | Layout, interactions, color system, motion, shortcuts |
| [specs/roadmap.md](specs/roadmap.md) · [specs/backlog.md](specs/backlog.md) | What's done and what might come |
| [docs/team-settings.md](docs/team-settings.md) | Team settings `.github/sylvra.yml`: every setting explained |
| [docs/open-from-other-apps.md](docs/open-from-other-apps.md) | Opening a pull request in Sylvra from another app or a script |
| [AGENTS.md](AGENTS.md) | Guidelines for AI coding agents working on this repo |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Issues and pull requests |

## Contributing

Issues and pull requests are welcome. Since this is a personal tool, I'll prioritize what fits my own review workflow and the principles above.

## License

[MIT](LICENSE) © Marc Dürst

## Acknowledgements

Sylvra includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT License, © Miguel de Icaza and the xterm.js authors) for the terminal panel. The full license texts are in *Sylvra → About Sylvra*.
