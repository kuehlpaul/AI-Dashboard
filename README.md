<div align="center">

<img src="docs/assets/icon.png" width="128" height="128" alt="Odo app icon">

# Odo

**Your Claude Code usage, one click away in the menu bar.**

Odo is a small macOS menu bar app that shows how much of your [Claude Code](https://code.claude.com/docs) limits you have used and what your usage would cost at API prices, by day, week and month. It reads the logs Claude Code already writes on your Mac and sends nothing anywhere.

[![Latest release](https://img.shields.io/github/v/release/kuehlpaul/AI-Dashboard?label=release)](https://github.com/kuehlpaul/AI-Dashboard/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#install)
[![Swift](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![Homebrew](https://img.shields.io/badge/Homebrew-kuehlpaul%2Ftap%2Fodo-FBB040?logo=homebrew&logoColor=white)](#install)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](#contributing)

[Install](#install) · [What you see](#what-you-see) · [Where the numbers come from](#where-the-numbers-come-from) · [Build from source](#build-from-source) · [Contributing](#contributing)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/popover-dark.png">
  <img src="docs/assets/popover-light.png" width="300" alt="The Odo popover: weekly limit and 5-hour window at the top, the month's API equivalent with one bar per day, tiles for plan multiple, tokens and runtime, and a breakdown by model">
</picture>

</div>

---

## Why

In the middle of a session it is easy to lose track of how close you are to your limits, and a subscription hides what the work would cost at API prices. Odo keeps both in sight without opening a terminal.

- **Limits at a glance.** The menu bar shows how much of the 5-hour window is used. The popover adds the weekly limit and when each one resets.
- **What your usage is worth.** Spend per day, week and month at API list prices, with the multiple of your subscription price.
- **Per model.** Tokens and spend broken down by model.
- **Local and private.** Odo only reads `~/.claude/projects` on your Mac. No account, no network, no telemetry.
- **Small.** A native Swift app, about 23 MB of memory once it has read the logs.

## Install

Needs macOS 14 or later, on Apple Silicon or Intel.

### 1. Install Odo

**With [Homebrew](https://brew.sh)** (recommended, easy to update):

```sh
brew install --cask kuehlpaul/tap/odo
```

Update later with `brew upgrade --cask odo`, remove with `brew uninstall --cask odo`.

**Or by hand:** download `Odo-<version>.dmg` from the [latest release](https://github.com/kuehlpaul/AI-Dashboard/releases/latest), open it and drag Odo onto the Applications folder.

<img src="docs/assets/dmg-window.png" width="480" alt="The DMG window: drag Odo to Applications, with a note on the first launch">

### 2. Open it the first time

Open Odo from the Applications folder. Odo is not signed with an Apple developer certificate yet, so the first time macOS says it cannot check the app for malicious software. Click "Done", open System Settings → Privacy & Security, scroll down to "Odo was blocked…" and click "Open Anyway". This is needed only once.

Or in the terminal: `xattr -dr com.apple.quarantine /Applications/Odo.app`

### 3. Connect the limits (optional)

For the 5-hour window and the weekly limit, set up the status line bridge as described [below](#the-5-hour-window-and-the-weekly-limit). Without it, Odo shows only what it reads from the logs.

## What you see

- **Menu bar:** the share of the 5-hour window that is used up.
- **Popover:** at the top, always the weekly limit and the 5-hour window with their reset time; values older than 30 minutes appear gray, with their age. Below that the "Day | Week | Month" switcher: for the chosen period the API equivalent in $ as the big number, one bar per hour (day) or per day (week Mon–Sun, month) with a labelled peak, tiles for tokens and runtime (in the month view also the multiple of the subscription price), and the breakdown by model as a collapsible list: closed, it names the most expensive model; a click on "Models" opens it. At the bottom the menu commands "Settings…" (⌘,) and "Quit Odo" (⌘Q).
- **Settings:** "Launch at login" and the subscription price for the monthly comparison.

The interface is in English whatever the system language. Numbers and times follow the region set in System Settings (decimal separator, 24-hour clock).

## Where the numbers come from

### Tokens, spend and runtime

These come from the transcripts under `~/.claude/projects/**/*.jsonl`. The app reads them locally and sends nothing over the network.

- At launch it reads every file changed in the last 35 days, after that only what gets appended. With 2 GB this takes 5 to 10 seconds in the background and briefly needs around 80 MB of memory (as much as the longest log line, here 42 MB, times two); after that it is around 23 MB. There is deliberately no cache on disk: the logs are the only source, so nothing can go stale.
- A message appears several times in the log (one line per content block) and is copied into new files when a session is resumed. It is counted once, by `message.id` + `requestId`.
- **Spend** is the API equivalent: tokens × the model's list price (`Sources/OdoCore/Pricing.swift`, as of 11/2026). On a subscription this is not a real amount of money. Add new models there; unknown ones are estimated from their model family and marked with `*`.
- **Runtime** (agent runtime) is measured per turn, from your message to the last event before the next one. If Claude Code writes a `turn_duration` entry for the turn, that value is used. It does so for only about a third of the turns (mostly in the terminal; VS Code, the SDK and aborted turns have none); for the rest the measured span counts. Pauses of more than 10 minutes within a turn do not count, time spent waiting for an approval does. Subagents run in parallel and are not included; only `--dump` shows their time.

### The 5-hour window and the weekly limit

These are not in the logs. Claude Code passes them to its status line command ([docs](https://code.claude.com/docs/en/statusline.md)). A small bridge takes care of that:

- `scripts/odo-statusline.sh` writes the status line data to `~/Library/Application Support/Odo/statusline.json` and prints nothing itself. It ignores input without `rate_limits`.
- When several sessions are running, the app keeps the newest state per window: the later reset wins, and with the same reset the higher value.

Set up (once per machine):

```sh
curl -fsSL https://raw.githubusercontent.com/kuehlpaul/AI-Dashboard/main/scripts/odo-statusline.sh -o ~/.claude/odo-statusline.sh
```

(From a clone: `cp scripts/odo-statusline.sh ~/.claude/odo-statusline.sh`.)

Then add this to `~/.claude/settings.json`. There is only one status line slot; if you already have a command of your own there, you have to combine it with this one.

```json
"statusLine": {
  "type": "command",
  "command": "sh \"$HOME/.claude/odo-statusline.sh\""
}
```

That is why the value only changes when Claude Code answers. Usage through claude.ai or another device shows up only with the next Claude Code answer. Without the bridge the menu bar shows the local API equivalent of the last five hours.

## Build from source

Needs only the Command Line Tools (no Xcode), macOS 14 or later.

```sh
git clone https://github.com/kuehlpaul/AI-Dashboard.git
cd AI-Dashboard
./scripts/bundle.sh --install   # builds, replaces ~/Applications/Odo.app and starts it
```

`--install` quits the running app first. Without the option the bundle stays in `build/Odo.app` and is not started. Set "Launch at login" in the settings of the installed app, not in a copy from `build/`.

| Script | What it does |
|---|---|
| `./scripts/bundle.sh [--install] [--universal]` | Builds `build/Odo.app`; `--install` moves it to `~/Applications` and starts it |
| `./scripts/test.sh` | Runs the tests |
| `./scripts/release.sh` | The download: `build/Odo-<version>.dmg`, for Apple Silicon and Intel |
| `./scripts/make-icon.sh` | Redraws `Resources/AppIcon.icns` from `scripts/make-icon.swift` |

The DMG window is drawn by `scripts/make-dmg-background.swift`; `scripts/make-dmg.sh` lays it out through Finder, so the first release build may ask to let the terminal control Finder.

To check without the menu bar:

```sh
~/Applications/Odo.app/Contents/MacOS/Odo --dump              # numbers in the terminal
~/Applications/Odo.app/Contents/MacOS/Odo --render out.png    # the popover as an image
~/Applications/Odo.app/Contents/MacOS/Odo --login-item status # "Launch at login": status, on or off
```

`--render` takes `--period day|week|month`, `--scheme light|dark` and `--models open|closed`.

### Project layout

```
Sources/OdoCore/   Reading the logs, pricing, limits, formatting (no UI, tested)
Sources/Odo/       The menu bar app: status item, popover, settings window
Tests/             Tests for OdoCore
Resources/         Info.plist and the app icon
scripts/           Build, release, DMG, icon and the status line bridge
```

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the details.

1. Fork the repo and create a branch from `main`.
2. Run `./scripts/test.sh` and `./scripts/bundle.sh --install` before opening a PR.
3. New models go into `Sources/OdoCore/Pricing.swift`, with the list price and the date.
4. Never commit your own logs, `statusline.json` or anything from `~/.claude`.

For larger changes, open an issue first so we can discuss the approach.

## License

[MIT](LICENSE) © 2026 Paul Kühl

Odo is an independent project and is not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.
