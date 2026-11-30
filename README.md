# Odo

A macOS menu bar app that summarizes your own Claude Code usage.

- **Menu bar:** the share of the 5-hour window that is used up.
- **Popover:** a system menu. At the top, always the weekly limit and the 5-hour window with their reset time; values older than 30 minutes appear gray, with their age. Below that the "Day | Week | Month" switcher: for the chosen period the API equivalent in $ as the big number (without a label), one bar per hour (day) or per day (week Mon–Sun, month) with a labelled peak, below it gray tiles for tokens and runtime (in the month view also the multiple of the subscription price), and the breakdown by model as a collapsible list: closed it names the most expensive model, a click on "Models" opens it. At the bottom the menu commands "Settings…" (⌘,) and "Quit Odo" (⌘Q).
- **Settings:** a window of its own with "Launch at login" and the subscription price for the monthly comparison.

The interface is English whatever the system language. Numbers and times follow the region set in System Settings (decimal separator, 24-hour clock).

## Install

Needs macOS 14 or later, on Apple Silicon or Intel.

1. Install Odo, either way:
   - **With [Homebrew](https://brew.sh)** (recommended, easy to update):
     ```sh
     brew install --cask kuehlpaul/tap/odo
     ```
     Update later with `brew upgrade --cask odo`, remove with `brew uninstall --cask odo`.
   - **By hand:** download `Odo-<version>.dmg` from the [latest release](https://github.com/kuehlpaul/AI-Dashboard/releases/latest), open it and drag Odo onto the Applications folder in the window that appears.
2. Open Odo from the Applications folder. The first time, macOS says it cannot check the app for malicious software: Odo is not signed with an Apple developer certificate. Click "Done", open System Settings → Privacy & Security, scroll down to "Odo was blocked…" and click "Open Anyway". This is needed only once.
   Or in the terminal: `xattr -dr com.apple.quarantine /Applications/Odo.app`
3. For the 5-hour window and the weekly limit, set up the status line bridge (see [below](#where-the-numbers-come-from)). Without it Odo shows only what it reads from the logs.

## Build and run

Needs only the Command Line Tools (no Xcode), macOS 14 or later.

```sh
./scripts/bundle.sh --install   # builds, replaces ~/Applications/Odo.app and starts it
./scripts/test.sh               # tests
./scripts/release.sh            # the download: build/Odo-<version>.dmg, for Apple Silicon and Intel
./scripts/make-icon.sh          # redraws Resources/AppIcon.icns from scripts/make-icon.swift
```

The DMG window (title, arrow to Applications, first-launch note) is drawn by `scripts/make-dmg-background.swift`; `scripts/make-dmg.sh` lays it out through Finder, so the first release build may ask to let the terminal control Finder.

`--install` quits the running app first. Without the option the bundle stays in `build/Odo.app` and is not started. Set "Launch at login" in the settings of the installed app, not in a copy from `build/`.

To check without the menu bar:

```sh
~/Applications/Odo.app/Contents/MacOS/Odo --dump             # numbers in the terminal
~/Applications/Odo.app/Contents/MacOS/Odo --render out.png   # popover content (without the menu commands) as an image; --period day|week|month, --scheme light|dark, --models open|closed
~/Applications/Odo.app/Contents/MacOS/Odo --login-item status # "Launch at login": status, on or off
```

## Where the numbers come from

**Tokens, spend, runtime** come from the transcripts under `~/.claude/projects/**/*.jsonl`. The app reads them locally and sends nothing over the network.

- At launch it reads every file changed in the last 35 days, after that only what gets appended. With 2 GB this takes 5 to 10 seconds in the background and briefly needs around 80 MB of memory (as much as the longest log line, here 42 MB, times two); after that it is around 23 MB. There is deliberately no cache on disk: the logs are the only source, so nothing can go stale.
- A message appears several times in the log (one line per content block) and is copied into new files when a session is resumed. It is counted once, by `message.id` + `requestId`.
- **Spend** is the API equivalent: tokens × the model's list price (`Sources/OdoCore/Pricing.swift`, as of 11/2026). On a subscription this is not a real amount of money. Add new models there; unknown ones are estimated from their model family and marked with `*`.
- **Runtime** (agent runtime) is measured per turn, from your message to the last event before the next one. If Claude Code writes a `turn_duration` entry for the turn, that value is used. It does so for only about a third of the turns (mostly in the terminal; VS Code, the SDK and aborted turns have none); for the rest the measured span counts. Pauses of more than 10 minutes within a turn do not count, time spent waiting for an approval does. Subagents run in parallel and are not included; only `--dump` shows their time.

**The 5-hour window and the weekly limit** are not in the logs. Claude Code passes them to its status line command ([docs](https://code.claude.com/docs/en/statusline.md)). A small bridge takes care of that:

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
