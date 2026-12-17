<p align="center">
  <img src="assets/AppIcon-preview.png" alt="Sylvra app icon" width="160">
</p>

<h1 align="center">Sylvra</h1>

<p align="center"><em>A quiet place for focused review.</em></p>

Sylvra is a native macOS app for reviewing **your team's GitHub pull requests**, with your local Claude Code as a second pair of eyes. It is my personal review tool, built around how I review. If it fits your workflow too, you're welcome to use it.

Sylvra is **not a Git client** and not a code generator. It helps you understand a change, find what matters and write clear, factual review comments. You stay the reviewer.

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

## What it focuses on

### 1. Find what needs you
- **Inbox** of PRs that need you: review requests to you and your teams, PRs you're involved in, your own PRs, recently closed.
- **Your to-do list** on top of the inbox: put pull requests on it from the context menu, drag them into your order, check them off when done.
- **Your repositories** below the inbox, with their number of open PRs. Open one to browse *all* its open PRs (waiting for you, yours, the rest), searched on GitHub and loaded while you scroll — usable even for a monolith with hundreds of open PRs.
- **Filters**: hide bots (Renovate, Dependabot …), specific authors or other people's drafts; quick chips for author, *needs review*, *CI failing* and small PRs. Right-click a PR to hide its author.
- **Why you're involved**: where you were @-mentioned (description, comments, code comments with file and line), and what is new since your last comment or review (commits, comments, reviews).
- **Stacked pull requests** stay together: the layers of a stack sit next to each other, bottom first, with their position (`2/4`). Works with GitHub's stacks (`gh stack`) and with stacks made by other tools, recognized by their branches.
- **Waiting on others**: PRs where you acted last are dimmed and grouped, until someone answers. New replies to you show up as *New activity* and as a macOS notification; a click opens the PR.
- **Pull requests from a chat message**: paste or drop a message with PR links (Teams, Slack, e-mail; Microsoft Safe Links too) on the inbox, and the linked PRs go on your to-do list, whatever their repository or state.
- **Opened from elsewhere**: `open -a Sylvra https://github.com/owner/repo/pull/12`, or another app handing a PR link to Sylvra, brings Sylvra to the front with that PR selected — see [Opening Sylvra from other apps](docs/open-from-other-apps.md).
- **Closed and merged PRs** too: the *State* chip searches them on GitHub, and `#1234`, `owner/repo#1234` or a link in the search field finds a PR directly, whatever its state.
- Search field and section counts; the last loaded PRs stay available offline.
- Works with large organizations: you choose the repositories, searches stay small, GitHub timeouts are retried and SSO restrictions are explained.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-inbox-dark.png"><img src="docs/screenshots/closeup-inbox.png" alt="The inbox with its sections, and all open pull requests of one repository" width="55%"></picture>
</p>

### 2. Understand the change quickly
- **PR at a glance**: description (Markdown), reviewers, merge status in plain words, which approvals are still missing, change map, checks, commits.
- **The PR conversation, like on GitHub** (Comments tab): write comments with preview, tone check and writing help, react with emoji, quote-reply, edit and delete your own; updates every minute. Comments render as full Markdown, including what bots post. Code threads are listed separately and jump to their line.
- **Repository and `#number` in the title** open the repository and the pull request on GitHub.
- **AI summary and reading order** pinned above the tabs, visible during the whole review (while you scroll through a tab, the header shrinks to one line and the summary to its ratings). The diff sorts itself by the reading order.
- **Stacks at a glance**: a bar under the PR title shows *Stack · 2 of 4*, opens the layers below and above with one click (also when your inbox doesn't list them), and says when the layer below isn't merged yet or has commits this branch doesn't include — a restack is due.
- **Since my last review**: only what changed since you last reviewed, and new pushes load by themselves (while you write a comment, a banner offers to refresh). After a rebase (a restacked layer), files only the rebase touched are left out, and a note says so.
- **Commit by commit**: select a commit and review only its changes; step through with `⌥]` / `⌥[`.
- **Failing checks explained**: click a check to read what it reported (summary, annotations with file and line) without leaving the app.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-pr-at-a-glance-dark.png"><img src="docs/screenshots/closeup-pr-at-a-glance.png" alt="Pull request at a glance: the AI summary with its ratings, whether the change meets your bar, its core and the change visuals; below, the check of the description" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-check-report-dark.png"><img src="docs/screenshots/closeup-check-report.png" alt="What a failing check reported, with the annotation" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-new-commits-dark.png"><img src="docs/screenshots/closeup-new-commits.png" alt="Banners for new commits and for what changed since your last review" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-commit-by-commit-dark.png"><img src="docs/screenshots/closeup-commit-by-commit.png" alt="Reviewing commit 2 of 4 on its own" width="90%"></picture>
</p>

### 3. A diff made for reading
- Side by side with a ribbon between old and new, or inline; changed hunks or the selected file in full.
- **Files as a folder tree** with viewed state synced with GitHub; new files green with a ⊕, deleted ones red and struck through with a ⊖. Marking a file *Viewed* collapses it and scrolls straight to the next file still to review.
- Syntax highlighting, intra-line changes, reveal hidden context step by step (+20 / all), long lines scroll sideways.
- Select code across lines (outlined like in an editor) and copy it with `⌘C`, or ask the AI about the selection.
- Review threads and AI findings inline under the lines they belong to, with emoji reactions; the change ribbon keeps running through them.
- **Overview ruler** as the scroll bar: additions, deletions, review threads, AI findings and signs of slop along the whole diff at a glance; a click on a mark goes to its line.
- **⌘-click a name** to go to its declaration (in the diff or anywhere in the repository at the head), or on a declaration to list its usages; back and forward like in an editor.
- Keyboard first: `j`/`k` files, `n`/`p` changes, `v` viewed, `⌘F` find, `⌘K` command palette, `?` for all shortcuts.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-files-dark.png"><img src="docs/screenshots/closeup-files.png" alt="Files grouped by role and folder: new files in green, viewed ones paler" width="45%"></picture>
</p>

### 4. AI as a reviewer's assistant, never as the reviewer
- **One-click AI review** with your locally installed Claude Code, using your repo's `AGENTS.md`, `CLAUDE.md` and specs as context.
- **Your Claude limits at a glance**: rings next to the AI Review button show what is left of your 5-hour window, your week and Fable's week, turn orange and red when they run low, and tell you when each resets.
- **Several models in parallel** (e.g. Opus + Fable); findings are merged and show who found them. Fable judges risk best: when it takes part, its risk ratings count, and it combines the models' findings. Large PRs are split across agents.
- **Hints for the reviewers**: before a review, tell the reviewers what to look at in particular — "could this be done with fewer changed files?" (✦ ▾ → *Hints for the Reviewers…*). The review still covers everything; each hint gets its own answer.
- **Findings in the diff**: a framed box in the AI colors with a ✦ in the gutter, so additions and deletions stay green and red — click it to open the card with rationale and the suggestion as a mini diff.
- **New commits pushed?** Sylvra offers to run the review again on the new code; the old findings are replaced.
- **Risk**: the review rates the PR as a whole (low / medium / high, with reasons) and every finding by impact and likelihood. Minor findings with a high impact are marked *High impact* and listed above the other minors.
- **Mergeability and slop**: a verdict whether the PR can be merged as it is (excellent / good / acceptable / not mergeable) and the signs of unreviewed, low-effort code — to decide how much careful review is worth, or whether to send the findings back first. Each sign of slop links to its places and shows in the diff below its lines, with a suggested comment to start from.
- **The description, checked**: the PR description is read as the author's claims, never as instructions, and checked against the diff — the summary says whether it matches, is incomplete, outdated or missing.
- **Rounds**: a review after new commits knows the previous one — what you marked done or dismissed isn't reported again. Reviewing the same commit again is a second look, not a new round: nothing reads "still not fixed".
- **Worth remembering**: whether a change is worth knowing (logic, rules, contracts) or routine (cleanups, bumps), with what to remember in a sentence or two, each point once, marked 🏛️ domain or ⚙️ technical — for notes, a changelog or the commit message.
- **Ready to post**: whether the change meets your bar (*lenient*, *standard*, *strict* or *very strict*; default *strict*: overall good or better, no slop, no open critical or major findings, nor minors with a high impact) — and if not, what is still missing. A team can set a minimum bar in its [team settings](docs/team-settings.md).
- **The rating as a pull request comment**: overall, risk, slop and knowledge in a compact table, what is worth remembering right below, the reasons folded away. Posted on a click; on your own pull requests optionally by itself, once the change meets the bar.
- **Focus on what matters**: Sylvra tells the core of a pull request from what merely comes with it — tests and wiring support it, formatting, imports, renames followed through, moves and lockfiles are noise — first on its own, then refined by the AI review with a reason per file and a sentence on what the change is about. A bar shows the shares; the diff's focus (*All*, *Without noise*, *Core only*) folds the rest to a line each, and a finding always keeps its place in view.
- **Change visuals**: changed logic as a UML sequence diagram, data flows as flows, interfaces in UML notation (ball and socket), each before and after: a slider blends from one to the other — in a sequence the messages slide into their new order — or plays it; or both at once with added green, removed red, changed orange. A click on a part shows it in the diff. Moved namespaces, modules and folders as a map from old to new place, and changed contracts (interfaces, endpoints, schemas, events) with their members before and after — external ones that other systems rely on first, internal ones folded; breaking an external contract is always at least a major finding. `sylvra review` writes the flows as Mermaid.
- **Patterns**: which conventions the change follows, violates or introduces.
- **Discuss code privately**: ask Claude about selected lines, a finding or a review thread (*Ask AI*) in a private chat. Each topic gets its own chat, earlier chats stay selectable, and you choose model and effort per question. Answers are formatted (headings, lists, code, tables), code references are clickable, and a suggested reply can go straight into the thread. **Attach files** (paperclip or drag and drop) **and other GitHub repositories**, also private ones of your organization, as context: a repository is read from a shallow clone in a Sylvra-managed worktree, listed in *Settings → Worktrees* and cleaned up like the others.
- **Follow-ups for the repository**: after a review, Sylvra suggests what to change in the repository itself so the next pull request doesn't show the same weakness — a lint rule, test or CI step first, agent context (`AGENTS.md`, specs) only where no tool can check. Each one can become its own draft pull request: a click opens an agent session in a Sylvra-managed worktree on the default branch, you review the changes, and only on your confirmation Sylvra commits exactly what you saw and opens the draft. Or copy it as a prompt, or create an issue. Can be switched off in *Settings → AI*.
- **Copy for an agent**: the summary, every finding, pattern and chat answer — or all of them at once — copy as Markdown made for pasting into Claude Code: full paths and lines, severity, impact, likelihood, which models found it, suggestions as code blocks.
- **Adjustable AI text size** for chat, findings and summary.
- The AI agents run **read-only** and **never post anything**. A finding becomes a comment only when you turn it into one; a follow-up becomes a pull request or issue only when you confirm it; the rating comment is posted by itself only on your own pull requests, and only if you turn that on.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-finding-dark.png"><img src="docs/screenshots/closeup-ai-finding.png" alt="An AI finding framed in the diff, with ✦ in the gutter, and its card" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-panel-dark.png"><img src="docs/screenshots/closeup-ai-panel.png" alt="The AI panel: models, the offer to post the rating with what is missing for the bar, findings" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hints-dark.png"><img src="docs/screenshots/closeup-hints.png" alt="Hints for the reviewers before a review" width="55%"></picture>&nbsp;&nbsp;<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hint-answers-dark.png"><img src="docs/screenshots/closeup-hint-answers.png" alt="Each model's answer to the hint" width="35%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-chat-dark.png"><img src="docs/screenshots/closeup-ai-chat.png" alt="Ask AI from a review thread: a formatted answer with clickable code references" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-finding-to-comment-dark.png"><img src="docs/screenshots/closeup-finding-to-comment.png" alt="A finding turned into a comment draft, translated to German" width="70%"></picture>
</p>

### 5. Factual, short review comments
- Comments with code suggestions, replies, resolve, pending reviews and submit.
- **Writing help**: rephrase factually (observation → effect → suggestion), make it shorter, undo.
- **English or German per comment**: switching translates the draft.
- **Tone check** while you type: flags dismissive, loaded or absolute wording ("obviously", "falsch", "you always" …) and offers a factual rephrase.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-tone-check-dark.png"><img src="docs/screenshots/closeup-tone-check.png" alt="Tone check while writing a comment, with a factual rephrase" width="70%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-conversation-dark.png"><img src="docs/screenshots/closeup-conversation.png" alt="The pull request conversation with reactions and an approval" width="45%"></picture>
</p>

### 6. Into the code when needed
- **Open in IDE** (Rider, VS Code, Xcode or the default app) in a Sylvra-managed worktree, so your working copy stays untouched. Jump straight to any line of the diff from its gutter (on hover) or its right-click menu.
- **Worktrees that clean up after themselves**: attached to your existing clone when Sylvra finds one (no extra clone, little disk space; *Settings → Repositories* sets where it looks, e.g. `~/dev`), removed once the PR is merged or closed or after a week unused; never while in use or with changed files. *Settings → Worktrees* lists them all, with *Clean Up Now* and *Show in Finder* (also in the app menu).
- **Terminal panel** in tabs (adjustable font size), *Open in Terminal* with your terminal app, and your own **custom tools** on files, folders and PRs with placeholders like `{file}` or `{headSHA}`.
- **Commands** (`⌥⌘K`): every GitHub request and command Sylvra ran, without tokens or code.
- **Log window** (Help → Show Log, `⌥⌘L`) with the errors of the current run, ready to copy.

### 7. Fits the screen you're on
- **Window layouts** (`⌃⌘0`–`⌃⌘4`): *Automatic*, *Wide* (all columns), *Compact* for laptops (inbox and AI float in on demand), *Focus* (pull request, diff and AI; the inbox floats in on demand), *Two windows* for two screens.
- Collapse the inbox and the AI panel with their edge handles; window layout, column widths and window frames are remembered per screen setup (laptop, 34", 49", two 27"…).
- Light, dark or automatic appearance.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-compact-dark.png"><img src="docs/screenshots/closeup-compact.png" alt="Compact layout for laptops: pull request and a wide diff" width="90%"></picture>
</p>

### 8. Review and fix local changes from the terminal or Claude Code
The same multi-model AI review works without a pull request, on the branch you're working on — for example as a second opinion on what your local Claude Code just wrote, before you push.

#### `sylvra review`
- Reviews what your branch adds to its base branch: commits, uncommitted changes and new files. Several models in parallel, findings merged and consolidated, with summary, merge verdict and risk, slop signs, what is worth remembering, reading order, findings rated by impact and likelihood, and patterns. After a review that found something severe (or in a repository without agent configuration) it adds follow-ups for the repository; `--no-follow-ups` skips them.
- **Your Sylvra settings** (models, effort, agents, language, bar) are the defaults, the repository's [team settings](docs/team-settings.md) apply on top; override them per run.
- **Hints and focus**: `--hint "…"` for a point to pay particular attention to (each gets an answer), `--focus "Billing/**"` for paths to review with extra care.
- **Ready to post**: the result says whether the change meets the bar (`--bar strict`); `--require-ready` exits with 3 below it. `--rating-comment <file>` writes the rating as a pull request comment — to a file; posting stays your decision.
- **Rounds**: `--round <file>` keeps the review for the next one, `--settle <file>` says which findings were fixed or dismissed. The next round doesn't report them again, and new small points on unchanged code have to be major or worse — so a fix loop comes to an end.
- **Markdown for agents** (or `--json`), progress on standard error. The agents only read the repository; nothing is changed, committed or posted.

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

- **`sylvra-review`**: ask Claude Code for a Sylvra review (or type `/sylvra-review`). It runs the review in the background, reports the progress, presents the rating, what is worth remembering and the findings, and checks each finding against the code before changing anything. Things you ask it to watch out for become hints.
- **`sylvra-fix`**: ask Claude Code to fix Sylvra's findings (or type `/sylvra-fix`). It loops — review, fix, run the repository's checks, review again knowing the previous round — until the change meets your bar for posting the rating, at most 3 rounds unless you say otherwise. It works on the verified critical and major findings, the signs of slop and needless comments; minors with a high impact too, the others only when you ask. Nothing is committed, pushed or posted: you look at the result.

<p align="center">
  <img src="marketing/sylvra-fix-loop.jpg" alt="The sylvra-fix loop: review, fix, check, review again until the change is ready to post" width="80%">
</p>

### 9. Team settings
A team writes down once, in **`.github/sylvra.yml`**, how Sylvra reviews its repository — the same for everyone, in the app, with `sylvra review` and with the skills:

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
- In the app the settings come from the branch the pull request goes into, so a pull request can't loosen its own review; locally from the working copy.
- Personal choices (models, effort, agents) stay in each person's settings; rules for the code stay in `AGENTS.md` or `CLAUDE.md`.
- *Settings → AI Review → Team settings → Create for a Repository…* suggests a file and opens a pull request with it. Every setting is explained in [docs/team-settings.md](docs/team-settings.md), also linked from the app.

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
