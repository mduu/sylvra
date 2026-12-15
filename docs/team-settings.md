# Team settings: `.github/sylvra.yml`

A team writes down once how Sylvra reviews its repository, and everyone who reviews there, in the app, with `sylvra review` or with the Claude Code skills, works with the same rules. Put the file at **`.github/sylvra.yml`** in the repository. `.github/` already holds the repository's tooling (`CODEOWNERS`, `dependabot.yml`, `copilot-instructions.md`), so no new file lands in the root.

Rules in prose, such as "migrations must stay backwards compatible" or "money is never a `Double`", belong in `AGENTS.md`, `CLAUDE.md` or `.github/copilot-instructions.md`. Sylvra's reviewers read these files with every review, and so does every other coding agent. `sylvra.yml` holds what Sylvra needs as settings.

Personal choices stay in each person's Sylvra settings: the models, the effort and how many agents run in parallel. These cost that person's tokens and depend on their plan.

## Example

```yaml
# Sylvra team settings: the same for everyone reviewing this repository.
bar: strict

fix:
  maxRounds: 3
  minors: important

hints:
  - Check that every new endpoint has an authorization test
  - Point out public API changes that need a changelog entry

ignore:
  - "**/Generated/**"
  - "*.snap"
  - Vendor/

focus:
  - Billing/**
  - Auth/**

published:
  - api/openapi.yaml
  - Events/Schemas/**

ratingComment:
  mode: ask

language: English
```

Every setting is optional; leave out what the team doesn't want to decide.

Sylvra reads a small part of YAML: keys, nested keys, lists (`- item` lines, indented or not, or `[a, b]`), plain or quoted values and `#` comments. Multi-line strings, anchors and flow maps are not supported. A line Sylvra can't read is reported with its number, and then **nothing** from the file applies until it is fixed. An unknown key or an invalid value only drops that one setting.

## Settings

### `bar`

How good a change must be before its rating is posted to the pull request for the human reviewers. Below the bar, the author keeps working.

| Value | Overall | Slop | Open findings that keep a change below the bar |
|---|---|---|---|
| `lenient` | acceptable or better | some or less | critical |
| `standard` | good or better | some or less | critical, major |
| `strict` | good or better | none | critical, major, and minors or nits important by their impact |
| `very-strict` | excellent | none | critical, major, minor, and nits with medium impact at medium likelihood or more |

A minor is **important by its impact** when its impact is high at medium or high likelihood, or medium at high likelihood. Risk is no part of the bar: it says how carefully to review, and working on a change doesn't lower it.

The team's bar is a **minimum**: anyone may choose a stricter one in their settings (*Settings › AI review › Ready to post*), but not a more lenient one. Findings a reviewer marked done or dismissed don't count. In a fix loop, the same goes for findings an earlier round dismissed.

### `fix`

How the Claude Code skill `sylvra-fix` works on a change: review, fix, check, review again.

| Key | Values | Default |
|---|---|---|
| `maxRounds` | 1 to 10 | 3 |
| `minors` | `none`, `important` (minors important by their impact), `all` | `important` |

What the person asks for in the session wins, for example "at most 5 rounds" or "all minors too". The loop always works on the verified critical and major findings, the signs of slop and needless comments in the changed lines.

### `hints`

Points every review pays particular attention to, on top of the usual review: checks for the reviewers, not rules for the code (those belong in `AGENTS.md`). Each hint gets an answer in the result, shown as *Team hints* next to the reviewer's own. They are passed on like `sylvra review --hint "…"`. Keep each one short and give one point per hint.

### `ignore`

Paths that are not reviewed, in addition to what Sylvra already recognizes as generated or noise (lock files, minified files). Typical entries are generated code, snapshots and vendored code. Ignored paths save tokens and noise for everyone.

### `focus`

Paths that need extra care: authentication, payments, migrations, public interfaces. The reviewers are told to review changes there with extra care. The rest of the review stays as usual.

### `published`

Paths of contracts other systems rely on: API specifications, event and message schemas, a client package other teams use. A contract the review finds changed there counts as **external**, whatever the reviewers judged. Without the setting, the reviewers decide from the code (an endpoint other services call, events on a shared bus, a shared database); when they can't tell, a contract counts as external.

External contracts come first in *Change visuals › Contracts*, internal ones are folded below. Breaking an external contract is always at least a **major** finding: a finding about it is raised to major, and without one Sylvra adds one, unless a reviewer dismissed it in an earlier round. This needs the contract's place in the changed files; one the reviewers name without it is only listed under *Contracts*. An internal interface this pull request already adapts everywhere is no finding.

### Globs in `ignore`, `focus` and `published`

| Pattern | Matches |
|---|---|
| `*.snap` | a file name anywhere (a pattern without `/`) |
| `Billing/*.swift` | files directly in `Billing/` |
| `Billing/**` | everything below `Billing/` |
| `**/Generated/**` | everything in any folder named `Generated` |
| `Vendor/` | everything in `Vendor/` at the root |

Paths are relative to the repository's root. `*` and `?` stay within one folder, `**` spans folders.

### `ratingComment`

Whether the review's rating is posted to pull requests as a comment.

| `mode` | Meaning |
|---|---|
| `off` | Never offered; `sylvra review --rating-comment` writes no file. |
| `ask` | Always a click; nobody posts automatically, even with *Post the rating on my own pull requests* turned on. |
| `auto-own` | Each person may turn on posting automatically on their own pull requests once a review meets the bar (*Settings › AI review*). This is the same as leaving `mode` out. |

A team can restrict posting but never post in someone's name: turning on automatic posting stays each person's choice.

### `language`

The language of the review's text: summary, findings, knowledge and the rating comment. It applies to everyone, whatever their personal *Agent language*, so the comments in the team's pull requests read the same. `sylvra review --language` still overrides it for one run.

## Where the settings come from

- **App**: from GitHub, on the branch the pull request goes into. These are the rules the team agreed on, not what the pull request under review says about itself: a pull request can't ignore its own files, lower its own bar or steer its own review. A pull request that changes `sylvra.yml` is reviewed like any other change, and the new version applies once it is merged.
- **`sylvra review` and the skills**: from the working copy. There you review your own work.
- The result says which settings applied: section *Team settings* in the command line tool's result, `team` in its JSON. Anything Sylvra couldn't read is listed there and shown in the app; it never stops a review. If `ignore` leaves none of the changed files, the review stops and says so instead of passing with nothing reviewed.
- When the file can't be loaded at all (no network, no access), the review runs with the personal settings only.

## Creating the file

In Sylvra go to *Settings › AI review › Team settings* and choose *Create for a Repository…*. Pick the repository and adjust the suggested file. Sylvra opens a pull request with it on a new branch (`sylvra/team-settings`), so the team decides in a review like any other change. You can also commit the file by hand.

## Not in this file

- **Rules for the code**: in `AGENTS.md` or `CLAUDE.md`, read by all agents.
- **Monitoring and operations**, such as dashboards, logs and alerting for each environment: in `AGENTS.md` (for example a section *Operations*). Sylvra's delivery checks and every other agent read them there.
