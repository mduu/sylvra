<p align="center">
  <img src="assets/AppIcon-preview.png" alt="Sylvra app icon" width="160">
</p>

<h1 align="center">Sylvra</h1>

Sylvra is a native macOS app to review GitHub pull requests (PRs). It shows the diff, the discussion and an AI review in one window. The AI review and the chat use the Claude Code that is installed on your Mac.

Sylvra is not a Git client and does not generate code. You decide what to comment and whether to approve.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/app-30-overview-dark.png"><img src="docs/screenshots/app-30-overview.png" alt="Sylvra: inbox, pull request with AI summary and change map, diff with a review thread and an AI finding, AI panel" width="100%"></picture>
</p>

The name comes from the Latin word *silva* and the English word *sylvan* (forest).

## Install

**Requirements**

- A Mac with Apple silicon and macOS 27 or later
- [Git](https://git-scm.com)
- A github.com account
- The [GitHub CLI](https://cli.github.com) (`gh`), logged in. Sylvra uses its token.
- Optional, for the AI review and the chat: [Claude Code](https://docs.claude.com/en/docs/claude-code), logged in

**Steps**

1. Download `Sylvra-<version>.dmg` from the [latest release](https://github.com/mduu/sylvra/releases/latest). Apple notarized the file.
2. Open the DMG and drag **Sylvra** into **Applications**.
3. Install the GitHub CLI and log in:
   ```bash
   brew install gh
   gh auth login
   ```
4. Start Sylvra.
5. Optional: to review local changes from Claude Code, install the [Claude Code skills](#claude-code-skills).

Sylvra looks for new releases at launch and every few hours. You start the installation of an update with a click. To check manually, use *Sylvra → Check for Updates…*.

To use sample data without a GitHub account, run `open -a Sylvra --args --demo`.

## Compared to reviewing on github.com

Sylvra reads and writes the same data as the GitHub web UI: reviews, comments, threads, viewed files and merges. The table shows the differences.

| | GitHub web UI | Sylvra |
|---|---|---|
| **Find PRs** | Notifications and PR lists | One inbox for all your repositories, grouped by the reason you are involved. A to-do list. |
| **Stacked PRs** | GitHub stacks | GitHub stacks and stacks from other tools. A note shows when a restack is necessary. |
| **Review again** | Changes since your last review | Changes since your last review, without the files that only a rebase changed |
| **File order** | By path | By the reading order from the AI review. You can hide files that are noise, such as lockfiles. |
| **Diff** | In the browser | Native view with keyboard navigation, go to declaration and find usages |
| **AI review** | Copilot posts its review on the PR | Claude Code runs on your Mac, with one or more models. Findings stay private until you make a comment from them. |
| **Comments** | Markdown editor | Markdown editor with tone check, rephrase, and translation between English and German |
| **After the merge** | Actions pages and logs | The PR shows each deployment stage. An AI check reads logs and monitoring. It looks for new errors and for the intended effect of the change. |
| **Local code** | — | Opens the PR in an IDE or a terminal, in a separate worktree |
| **Before the PR** | — | `sylvra review` and the skill `sylvra-review` review a local branch |
| **Fix findings** | — | The skill `sylvra-fix` repeats review, fix and checks until the change meets your bar. The default maximum is 3 rounds. It does not commit or post. |

## Features

### Inbox
- **Sections**: review requests to you and your teams, PRs you are involved in, your own PRs, and recently closed PRs.
- **To-do list**: add PRs from the context menu, drag them into order, and check them off.
- **Repositories**: the list shows the number of open PRs. Open a repository to see all its open PRs. Sylvra loads more PRs while you scroll.
- **Filters**: hide bots, specific authors, or drafts of other people. Chips filter by author, *needs review*, *CI failing* and small PRs.
- **Involvement**: shows where someone mentioned you, and what is new since your last comment or review.
- **Stacks**: the PRs of a stack are together, bottom layer first, with their position (`2/4`). Sylvra supports `gh stack`. It finds stacks from other tools by their branches.
- **Waiting on others**: Sylvra dims and groups the PRs where you acted last. A reply to you shows as *New activity* and as a macOS notification.
- **Links**: paste or drop a message with PR links on the inbox. Sylvra adds these PRs to the to-do list. Microsoft Safe Links also work.
- **Open from other apps**: `open -a Sylvra https://github.com/owner/repo/pull/12` selects that PR. See [Opening Sylvra from other apps](docs/open-from-other-apps.md).
- **Search**: enter text, `#1234`, `owner/repo#1234` or a PR link. A number or a link finds a PR in any state. The *State* chip searches closed and merged PRs.
- **Offline**: the PRs that Sylvra loaded last stay available.
- **Large organizations**: you select the repositories to search. Sylvra repeats requests after a GitHub timeout and explains SSO restrictions.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-inbox-dark.png"><img src="docs/screenshots/closeup-inbox.png" alt="The inbox with its sections, and all open pull requests of one repository" width="55%"></picture>
</p>

### Pull request
- **Overview**: description, reviewers, merge status, missing approvals, labels and linked issues.
- **Comments**: the PR conversation, updated every minute. You can write, edit and delete comments, quote a comment, and react with emoji. Code threads are in a separate list and link to their line.
- **AI summary**: stays above the tabs. When you scroll, the header becomes one line and the summary shows only its ratings.
- **Stack bar**: shows the position and links to the layers below and above. A note shows when the layer below is not merged, or when a restack is necessary.
- **Since last review**: shows only the changes since your last review. It leaves out files that only a rebase changed, and a note tells you so.
- **New pushes**: Sylvra loads them automatically. If you are writing a comment, a banner asks you first.
- **Commits**: review one commit at a time. `⌥]` and `⌥[` go to the next and the previous commit.
- **Checks**: click a check to read its summary and its annotations with file and line.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-pr-at-a-glance-dark.png"><img src="docs/screenshots/closeup-pr-at-a-glance.png" alt="Pull request at a glance: the AI summary with its ratings, whether the change meets your bar, its core and the change visuals; below, the check of the description" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-check-report-dark.png"><img src="docs/screenshots/closeup-check-report.png" alt="What a failing check reported, with the annotation" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-new-commits-dark.png"><img src="docs/screenshots/closeup-new-commits.png" alt="Banners for new commits and for what changed since your last review" width="75%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-commit-by-commit-dark.png"><img src="docs/screenshots/closeup-commit-by-commit.png" alt="Reviewing commit 2 of 4 on its own" width="90%"></picture>
</p>

### Diff
- **Layout**: side by side with a ribbon between old and new, or inline. Show the changed hunks or the full file.
- **Files**: a folder tree. New files are green with ⊕. Deleted files are red and struck through with ⊖.
- **Viewed**: the state syncs with GitHub. When you mark a file as *Viewed*, Sylvra collapses it and scrolls to the next file.
- **Code**: syntax highlighting and changes within a line. You can expand the context by 20 lines or completely.
- **Selection**: select lines to copy them or to ask the AI about them.
- **Threads and findings**: shown below the lines they refer to.
- **Overview ruler**: shows additions, deletions, threads, AI findings and signs of slop for the whole diff. Click a mark to go to its line.
- **Navigation**: `⌘`-click a name to go to its declaration. `⌘`-click a declaration to list its usages. Sylvra searches the repository at the head commit.
- **Keyboard**: `j`/`k` files, `n`/`p` changes, `v` viewed, `⌘F` find, `⌘K` command palette, `?` all shortcuts.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-files-dark.png"><img src="docs/screenshots/closeup-files.png" alt="Files grouped by role and folder: new files in green, viewed ones paler" width="45%"></picture>
</p>

### AI review
The agents run in your local Claude Code. They only read, and they do not post. Sylvra posts a finding only when you make a comment from it. There is one exception, which is off by default: Sylvra can post the rating comment on your own PRs automatically.

**Run a review**
- **Context**: the agents get the `AGENTS.md`, the `CLAUDE.md` and the specs of the repository.
- **Models**: you can use more than one model at the same time, for example Opus and Fable. Sylvra merges the findings and shows which model found each one. If Fable takes part, Sylvra uses its risk ratings. Sylvra splits large PRs across agents.
- **Hints**: tell the reviewers what to examine, for example "Is the cache thread-safe?". Each hint gets an answer. The review still covers the full change.
- **Rounds**: after new commits, you can run the review again. The agents know the previous review. They do not report findings again that you marked as done or dismissed.
- **Usage limits**: rings next to the review button show how much of your Claude limits remains, and when each limit resets.

**Result**
- **Findings**: shown in the diff with severity, impact, likelihood, reason and suggestion.
- **Mergeability**: excellent, good, acceptable or not mergeable.
- **Risk**: low, medium or high, with reasons.
- **Slop**: signs of code that nobody reviewed. Each sign links to its location and has a draft comment.
- **Description check**: compares the PR description with the diff. The result is: matches, incomplete, outdated or missing.
- **Worth remembering**: logic, rules and contracts that the change adds or modifies. Each point has the tag *domain* or *technical*.
- **Patterns**: conventions that the change follows, violates or introduces.
- **Core and noise**: Sylvra classifies each file as core, supporting (tests, wiring) or noise (formatting, imports, moves, lockfiles). Rules make the first classification, and the AI review refines it. The diff can collapse the files that are not core. Findings stay visible.
- **Change visuals**: diagrams of the state before and after the change. There are sequence diagrams for logic, flow diagrams for data, and UML diagrams for interfaces. Click an element to see it in the diff.
- **Moves and contracts**: a map shows moved namespaces, modules and folders. Changed contracts (interfaces, endpoints, schemas, events) show their members before and after. A breaking change of a published contract is always a major finding or worse.

**Use the result**
- **Bar**: the minimum quality before you post the rating: *lenient*, *standard*, *strict* (default) or *very strict*. *Strict* means: rated good or better, no slop, no open critical or major findings, and no minor findings with a high impact. A team can set a minimum in the [team settings](docs/team-settings.md).
- **Rating comment**: a table with mergeability, risk, slop and knowledge. You post it with a click.
- **Chat**: ask about selected lines, a finding or a thread. Each topic has its own private chat. You can attach files and other GitHub repositories as context.
- **Follow-ups**: suggestions to change the repository so that the same problem does not occur again, for example a lint rule or a test. An agent can build a follow-up in a separate worktree. Sylvra opens a draft PR only after you confirm the changes. You can also create an issue or copy a prompt.
- **Copy for an agent**: copies findings, summary or chat answers as Markdown, with paths and lines.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-finding-dark.png"><img src="docs/screenshots/closeup-ai-finding.png" alt="An AI finding framed in the diff, with ✦ in the gutter, and its card" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-panel-dark.png"><img src="docs/screenshots/closeup-ai-panel.png" alt="The AI panel: models, the offer to post the rating with what is missing for the bar, findings" width="45%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hints-dark.png"><img src="docs/screenshots/closeup-hints.png" alt="Hints for the reviewers before a review" width="55%"></picture>&nbsp;&nbsp;<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-hint-answers-dark.png"><img src="docs/screenshots/closeup-hint-answers.png" alt="Each model's answer to the hint" width="35%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-ai-chat-dark.png"><img src="docs/screenshots/closeup-ai-chat.png" alt="Ask AI from a review thread: a formatted answer with clickable code references" width="90%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-finding-to-comment-dark.png"><img src="docs/screenshots/closeup-finding-to-comment.png" alt="A finding turned into a comment draft, translated to German" width="70%"></picture>
</p>

### Review comments
- Comments with code suggestions, replies, resolved threads and pending reviews.
- **Rephrase**: changes a draft to the form observation, effect, suggestion. You can also shorten a draft, and undo each change.
- **Language**: English or German for each comment. If you change the language, Sylvra translates the draft.
- **Tone check**: marks dismissive, loaded or absolute words while you type, for example "obviously" or "you always". It offers a different text.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-tone-check-dark.png"><img src="docs/screenshots/closeup-tone-check.png" alt="Tone check while writing a comment, with a factual rephrase" width="70%"></picture><br><br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-conversation-dark.png"><img src="docs/screenshots/closeup-conversation.png" alt="The pull request conversation with reactions and an approval" width="45%"></picture>
</p>

### Merge and delivery
- **Merge**: merge, squash or rebase, as the repository permits. You can edit the commit title and message. *Auto-Merge…*, *Bypass Rules…* and *Ready for Review…* are available when GitHub permits them. You must confirm each action.
- **Delivery view**: after the merge, Sylvra shows the workflow runs and deployments of the merge commit. The graph shows stages, jobs and their dependencies. For a failed job, Sylvra shows the log around the first error. You can approve a deployment that waits for you.
- **Follow**: Sylvra polls the delivery while the app runs. You get a notification when a stage succeeds, fails or waits for approval. If you merge in Sylvra, it follows the delivery automatically.
- **AI check**: examines a deployed or a failed stage. You start it with a click. For deliveries that you follow, it can also start automatically (off by default). Claude Code uses the tools on your Mac, for example `gh` or a Datadog MCP server, and only reads. It answers these questions:
  - Did the deployment start and finish?
  - Are there new errors, or more errors, since the deployment?
  - Does the change have the intended effect? The agent gets the intent from the PR. Then it compares logs and metrics before and after the deployment. Example: the error that the PR fixes does not occur again.

  Each answer shows the query, the values and the log lines. If logs and metrics have no data for a point, the result is *not checked*. To tell the agent where to look, add monitoring notes in Sylvra or in `AGENTS.md`.
- **Fix a problem**: start an interactive Claude Code session in the terminal. It gets the context of the stage.
- **Notifications for your own PRs**: reviews, comments from other people, and finished checks.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-delivery-dark.png"><img src="docs/screenshots/closeup-delivery.png" alt="The delivery of a merged pull request: the last stages of the workflow, prod waiting for approval, and the AI check of dev with the effect of the change before and after the deployment" width="90%"></picture>
</p>

### Local code and tools
- **Open in IDE**: opens a file or a line in Rider, VS Code, Xcode or the default app. Sylvra uses a separate worktree and does not change your working copy.
- **Worktrees**: Sylvra attaches them to your existing clone if it finds one. *Settings → Repositories* sets where it looks. Sylvra removes a worktree when the PR is closed, or after one week without use. It does not remove a worktree that is in use or has changed files.
- **Terminal**: a panel with tabs. You can also open the worktree in your terminal app.
- **Custom tools**: your own commands for files, folders and PRs, with placeholders such as `{file}` and `{headSHA}`.
- **Commands** (`⌥⌘K`): lists each GitHub request and each command that Sylvra ran. The list contains no tokens and no code.
- **Log** (`⌥⌘L`): shows the errors since the last start.

### Window layouts
- `⌃⌘0` to `⌃⌘4` select a layout: *Automatic*, *Wide*, *Compact* (laptops), *Focus* (no inbox) or *Two windows*.
- Sylvra saves the layout, the column widths and the window frames for each screen setup.
- The appearance is light, dark or automatic.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/closeup-compact-dark.png"><img src="docs/screenshots/closeup-compact.png" alt="Compact layout for laptops: pull request and a wide diff" width="90%"></picture>
</p>

### Local review from the terminal or Claude Code
You can run the same AI review on a local branch. A PR is not necessary.

#### `sylvra review`
The command reviews the difference between your branch and its base branch. This includes uncommitted changes and new files. The agents only read the repository. The command does not change, commit or post anything.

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

| Option | Function |
|---|---|
| `--hint "…"` | Tells the reviewers what to examine. Each hint gets an answer. |
| `--focus "Billing/**"` | Sets paths that need a more careful review |
| `--bar strict` | Sets the bar for this run |
| `--require-ready` | Exits with code 3 if the change does not meet the bar |
| `--rating-comment <file>` | Writes the rating comment to a file |
| `--round <file>` | Keeps the review for the next round |
| `--settle <file>` | Reads which findings are fixed or dismissed. The next round does not report them again. |
| `--no-follow-ups` | Does not suggest follow-ups |
| `--json` | Writes JSON. The default is Markdown. |

The defaults come from your Sylvra settings and the [team settings](docs/team-settings.md). Progress goes to standard error. The command is part of the app. A review takes a few minutes, and more time with several models.

#### Claude Code skills
*Settings → AI Review → Use from Claude Code → Install* copies two skills to `~/.claude/skills/`. Sylvra offers an update when a new version changes them.

- **`/sylvra-review`** runs a review in the background and shows the result. Claude Code compares each finding with the code before it changes anything.
- **`/sylvra-fix`** does a review, fixes the findings, runs the checks of the repository, and starts again. It stops when the change meets your bar, or after 3 rounds. You can set a different number. It fixes critical and major findings, minor findings with a high impact, signs of slop, and unnecessary comments. It does not commit, push or post.

<p align="center">
  <img src="marketing/sylvra-fix-loop.jpg" alt="The sylvra-fix loop: review, fix, check, review again until the change is ready to post" width="80%">
</p>

### Team settings
The file `.github/sylvra.yml` sets how Sylvra reviews a repository. The settings apply to the app, to `sylvra review` and to the skills.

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

- The bar is a minimum. Each person can use a stricter bar, but not a more lenient one.
- The app reads the file from the base branch of the PR. Thus a PR cannot change the rules for its own review. `sylvra review` reads the file from the working copy.
- Models, effort and number of agents are personal settings. Rules for the code belong in `AGENTS.md` or `CLAUDE.md`.
- *Settings → AI Review → Team settings → Create for a Repository…* opens a PR with a suggested file.

[docs/team-settings.md](docs/team-settings.md) describes each setting.

## Privacy and security

- Sylvra has no backend and no telemetry.
- Sylvra gets the GitHub token from `gh` when it needs it, and does not store it.
- Code goes to an AI model only through your own Claude Code. This occurs when you start an AI function, or when you switch on an automatic one.
- Sylvra always marks AI content.
- Sylvra checks out PRs in separate worktrees. It does not stash or change your working copy.

## Status

Sylvra started as a personal project. I use it each day, and some colleagues use it too. There are frequent [releases](https://github.com/mduu/sylvra/releases). Report problems as an [issue](https://github.com/mduu/sylvra/issues).

## Build from source

You need macOS 27, the latest Xcode release, and the items in [Install](#install).

```bash
git clone git@github.com:mduu/sylvra.git
cd sylvra
open Sylvra.xcodeproj      # run the "Sylvra" scheme
```

To use sample data, start the app with the argument `--demo`.

To build a signed and notarized DMG, you need a Developer ID certificate:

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
| [specs/projectidea.md](specs/projectidea.md) | Purpose, features, non-goals |
| [specs/architecture.md](specs/architecture.md) | Feature slices, integrations (GitHub, git, AI agents, IDEs), CI |
| [specs/ux.md](specs/ux.md) | Layout, interactions, color system, motion, shortcuts |
| [specs/roadmap.md](specs/roadmap.md) · [specs/backlog.md](specs/backlog.md) | Completed and possible work |
| [docs/team-settings.md](docs/team-settings.md) | Team settings `.github/sylvra.yml`: every setting explained |
| [docs/open-from-other-apps.md](docs/open-from-other-apps.md) | Opening a pull request in Sylvra from another app or a script |
| [AGENTS.md](AGENTS.md) | Guidelines for AI coding agents working on this repo |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Issues and pull requests |

## Contributing

Issues and pull requests are welcome. Sylvra is a personal tool, so I give priority to changes that fit my own review workflow. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © Marc Dürst

## Acknowledgements

Sylvra includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT License, © Miguel de Icaza and the xterm.js authors) for the terminal panel. The full license texts are in *Sylvra → About Sylvra*.
