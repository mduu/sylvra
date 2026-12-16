# Opening Sylvra from other apps

Another app opens a pull request in Sylvra by opening its ordinary GitHub link **with Sylvra**. Sylvra comes to the front with that pull request selected, as if picked in the inbox. Available from Sylvra 1.4.4.

There is no custom URL scheme (no `sylvra://`): the link is the pull request's own web address.

## How to call it

Open the link with Sylvra instead of the browser. Sylvra's bundle identifier is `com.marcduerst.sylvra`.

From the terminal or a script:

```bash
open -a Sylvra https://github.com/owner/repo/pull/12
open -b com.marcduerst.sylvra https://github.com/owner/repo/pull/12
```

From a macOS app (Swift):

```swift
import AppKit

/// Opens the pull request in Sylvra; `false` when Sylvra isn't installed.
func openInSylvra(_ pullRequest: URL) -> Bool {
    guard let sylvra = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.marcduerst.sylvra") else {
        return false
    }
    NSWorkspace.shared.open([pullRequest], withApplicationAt: sylvra, configuration: NSWorkspace.OpenConfiguration())
    return true
}
```

When it returns `false`, open the link in the browser as usual. A plain `NSWorkspace.shared.open(url)` always goes to the browser, since Sylvra does not register itself for web links.

From an Electron app (main process): `shell.openExternal` always uses the default browser, so run macOS's `open` with Sylvra's bundle identifier. It fails when Sylvra isn't installed, and the link then goes to the browser:

```js
const { execFile } = require('node:child_process')
const { shell } = require('electron')

function openInSylvra(pullRequestURL) {
  // Argument array, no shell: the link is passed as it is.
  execFile('open', ['-b', 'com.marcduerst.sylvra', pullRequestURL], (error) => {
    if (error) shell.openExternal(pullRequestURL)
  })
}
```

To show a *Review in Sylvra* action only when Sylvra is there, check once with `mdfind "kMDItemCFBundleIdentifier == 'com.marcduerst.sylvra'"` (non-empty output: installed). A sandboxed app (Mac App Store) may not run `open`; it needs a native call to `NSWorkspace` as above.

An app that offers *Review in Sylvra* can show the action only when `urlForApplication(withBundleIdentifier:)` finds Sylvra.

## What Sylvra does with the link

1. It takes the first pull request link in the URL.
2. A pull request the inbox doesn't list is looked up on GitHub first, whatever its state (open, closed, merged) or repository.
3. Sylvra comes to the front and selects the pull request, with its AI panel open. In the two-window layout either window takes the link.
   Only one Sylvra runs at a time: if macOS starts another copy of the app for the link (an Xcode build, a mounted DMG), that copy hands the link to the running Sylvra and quits (from Sylvra 1.5.3). The calling app doesn't need to pick a particular copy. Only when the very same copy is started twice (`open -n`) is the link lost: the running Sylvra just comes to the front.
4. If GitHub doesn't find the pull request, or the lookup fails (for example because the GitHub CLI token isn't authorized for the organization's single sign-on), the inbox says so and nothing is selected.

A link that names no pull request (an issue, a repository) is ignored.

## Links Sylvra understands

| Link | Example |
|---|---|
| Pull request | `https://github.com/owner/repo/pull/12` |
| With a tab or anchor | `https://github.com/owner/repo/pull/12/files`, `…/pull/12#discussion_r123` |
| GitHub Enterprise (any host) | `https://github.example.com/owner/repo/pull/12` |
| Microsoft Defender Safe Links (Teams, Outlook) | `https://…safelinks.protection.outlook.com/?url=https%3A%2F%2Fgithub.com%2Fowner%2Frepo%2Fpull%2F12&…` |

Owner and repository may be in any case; Sylvra uses the names GitHub returns.

## Limits

- **It only selects the pull request.** Starting an AI review, jumping to a file or line, or adding it to the to-do list isn't possible through the link.
- **No answer back.** The calling app doesn't learn whether the pull request was found.
- **Not a browser replacement.** Sylvra can't be made the default app for GitHub links; the calling app has to name Sylvra.
- The user needs Sylvra set up with a GitHub account (`gh auth login`) that can see the repository.
