# Contributing to Belowdeck

Thanks for helping! Useful contributions right now:

1. **Parser fixes**, with the command output that broke them.
2. **New sources**, for example Podman, Tart or UTM, following the existing pattern.
3. **Design fixes**, with a screenshot in light and dark.

For anything larger than a small fix, open an issue first so we can agree on the approach.

## Before you share output or screenshots

Remove hostnames, IP addresses, user names, home paths, project names and secrets. Use `example.com`, `192.0.2.x`
(documentation range), `my-server` and `/Users/dev`. Take screenshots with `--demo`.

## Build and test

Needs macOS 15+ and Swift 6.

```bash
swift build
swift test
scripts/bundle.sh      # builds build/Belowdeck.app
```

See the README for building with the Command Line Tools only, and for the development flags.

## Pull requests

Fork, branch from `main`, keep one change per pull request, and say what you checked. `swift test` must pass.

## Adding a source

1. Add a section to the poll script in `Sources/BelowdeckCore/Runner/Script.swift`. It must only read: a test checks
   that the script contains no start, stop, kill or delete commands.
2. Parse its output in `Sources/BelowdeckCore/Parsers/`, with a test on sanitised output in
   `Tests/BelowdeckCoreTests/Fixtures/`.
3. Fill the snapshot in `Collector.swift`, then add a page in `Sources/Belowdeck/Entries.swift`.

## Rules of thumb

- Read only, unless the user turned actions on for that machine. Actions go through `ActionPolicy`, never around it.
- One SSH round trip per poll. Don't add commands that prompt or need a TTY.
- No labels over icons, no wrapped text, and check both appearances.
- A new product mark needs its source and licence in `Resources/Brands/NOTICE.md`.

Contributions are licensed under the project's [license](LICENSE).
