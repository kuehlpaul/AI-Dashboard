# Contributing

Issues and pull requests are welcome.

- **Bugs and ideas:** open an issue. For wrong numbers, include the output of `Odo --dump` and your macOS version. Do not paste transcripts from `~/.claude/projects`: they contain your conversations.
- **New models and prices:** add them to `Sources/OdoCore/Pricing.swift` with the list price and the date you took it from. Unknown models are estimated from their family until then.
- **Code:** logic that does not need the UI belongs in `Sources/OdoCore` and gets a test in `Tests/OdoCoreTests`. The app in `Sources/Odo` only shows what OdoCore computes.
- **Privacy:** Odo reads local files only. Pull requests that add network access, telemetry or a cache of the logs on disk will not be merged.
- **Before a PR:**
  ```sh
  ./scripts/test.sh
  ./scripts/bundle.sh --install
  ```
- **Never commit** your own logs, `statusline.json` or anything from `~/.claude`.
