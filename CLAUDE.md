# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A native macOS menu bar app (Swift Package, no Xcode project) that shows the
logged-in Claude Code account, 5h/7d usage-window utilization (from
Anthropic's own API, the authoritative %), and local usage analytics (from
`~/.claude/projects` session logs — by-model breakdown, today/month totals,
throughput, a live activity status, and a 30-day heatmap) as an
`NSStatusItem`. No Electron, no third-party dependencies. Reads the Keychain,
`~/.claude.json`, and local session logs; writes only a handful of
`UserDefaults` preferences (`AppLanguage`, `AlertSettings`,
`HeatmapSettings`) — no cache file, no database.

## Commands

```bash
swift build                        # debug build
./build.sh                         # release build -> ./claude-usagebar
./claude-usagebar &                # run it (menu bar icon, no Dock icon)
./install-agent.sh                 # deploy release binary as a LaunchAgent (autostart at login)
./uninstall-agent.sh               # remove the LaunchAgent + installed copy
```

There is no test target and no linter configured — the package is
`.executableTarget(name: "ClaudeUsageBar")` only.

`install-agent.sh` copies `./claude-usagebar` to
`~/Library/Application Support/ClaudeUsageBar/` and points the LaunchAgent
there, not at the repo checkout — after installing, the checkout can be
deleted and the app keeps running. To ship a code change: `./build.sh` then
`./install-agent.sh` again (it reloads the LaunchAgent). The binary copy
uses a copy-then-rename instead of an in-place overwrite, because
overwriting an already-run ad-hoc-signed binary at the same inode on Apple
Silicon can leave the kernel's code-signing cache stale ("load code
signature error 2") and kill the process moments after launch.

**Always use `./build.sh`, never bare `swift build -c release`, before
`./install-agent.sh`.** `install-agent.sh`'s source is `./claude-usagebar`
(the repo-root copy), which only `build.sh` refreshes — `swift build -c
release` alone updates `.build/release/ClaudeUsageBar` but leaves the
root-level copy stale, so `install-agent.sh` silently redeploys old code
with no error.

## Architecture

Strict one-directional layering, each layer with exactly one job — this is
the thing to preserve when adding code, not just a description of what
exists today:

- **Models** (`Models/`) — only decode JSON / represent data. No I/O, no logic.
- **Credentials** (`Credentials/`) — the only place allowed to touch the
  Keychain (`CredentialsStore.readKeychainItem`, via `/usr/bin/security`,
  service name `Claude Code-credentials`) or `~/.claude.json`. Read-only,
  always; never writes back, even on token refresh.
- **Networking** (`AnthropicUsageAPI.swift`) — the only place allowed to hit
  the network. Calls `GET https://api.anthropic.com/api/oauth/usage` with
  the OAuth bearer token; a refresh-token flow rotates an expired access
  token in memory only (never persisted, so it can't desync from the
  `claude` CLI's own credential state).
- **LocalLogs** (`LocalLogs/`) — the only place allowed to touch
  `~/.claude/projects`. `JSONLScanner` is an `actor` (not a plain enum,
  unlike the other I/O layers) because it caches each file's parsed entries
  by path/mtime/size across calls — without that, a 60s poll over a large
  log directory would re-read everything every cycle — and being an actor
  means its blocking `FileManager`/`JSONDecoder` work runs off the caller's
  executor, so `StatusBarController` just `await`s it instead of stalling.
  `scan()` walks the last 30 days of `.jsonl` files once and derives
  everything from that single pass: the 7-day by-model breakdown, today/
  month totals, 5-minute throughput, and the 30-day day-bucket array.
  `ActivityDetector` is a pure function over already-read tail lines (the
  actual file read — last ~128KB — happens in `JSONLScanner`) that infers
  the current activity from the last `tool_use` in the most recently
  modified log, or plan mode if that's active. The tail window is wider
  than you'd guess (200 lines) because current Claude Code logs interleave
  a lot of non-tool chatter (`attachment`/`hook_success`, `queue-operation`,
  `last-prompt`, `custom-title`, `mode` pings) between actual tool calls.
- **Formatting** (`UsageFormatter.swift`) — pure functions only (percent,
  date, text-bar rendering). No AppKit, no I/O.
- **Localization** (`Localization/`) — `L10n` is every user-facing string in
  one enum namespace; `AppLanguage` is the EN/PT-BR toggle persisted in
  `UserDefaults`, independent of macOS system language.
- **Notifications** (`Notifications/`) — the only place allowed to fire a
  native alert. `AlertCenter` shells out to `/usr/bin/osascript` (`display
  notification`) rather than linking `UserNotifications` — that framework
  hard-crashes on a bare, unbundled executable like this one
  (`bundleProxyForCurrentProcess is nil`), and the legacy
  `NSUserNotificationCenter` doesn't crash but is silently dropped by
  `usernoted` on macOS 11+ for the same "no registered bundle" reason.
  `AlertSettings` persists the on/off toggle in `UserDefaults` (thresholds
  are fixed at 80%/95%, not user-editable — no window/text-input surface
  exists to edit them). `AlertEvaluator` is a pure function, same style as
  `Formatting`: given the armed-key set and this refresh's percentages, it
  returns which crossings are newly due and the updated armed set.
- **UI** (`UI/`) — the *only* layer allowed to touch AppKit state.
  `StatusBarController` is the sole class in the app that mutates anything;
  everything below it is a value type or a stateless enum namespace.
  `UsageMenuBuilder.build` is a pure function from state (`MenuContent`) to
  `NSMenu` — it never touches `StatusBarController`'s internals directly.
  `HeatmapView` is the one exception to "`NSMenu` is text/images only": a
  custom `NSView` (hand-drawn `draw(_:)`, not a control) embedded as a
  disabled `NSMenuItem`'s `view`, same trick `addLabel` in `UsageMenuBuilder`
  uses for the colored progress bars.

Control flow: `App.swift` (`@main`, `NSApplicationDelegate`) creates the one
`StatusBarController` on launch. `StatusBarController.refresh()` runs on a
60s `Timer` plus on-demand ("Refresh now" menu item / language switch). It
kicks off `JSONLScanner.shared.scan()` via `async let` right away — a local
file scan, independent of login state — then reads credentials and calls the
usage API, awaiting both before rendering so the local scan never adds
latency on top of the network round trip. `MenuContent.localUsage` carries
the result into every render path, including the "no Keychain credentials"
early return, since local analytics don't depend on being logged in.
`applyRender()` redraws from cached `currentIcon`/`currentTitle`/
`currentContent` state so a plain language switch (`selectLanguage`) redraws
instantly without a network round trip. `refresh()` guards against overlap
with `isRefreshing`. On a successful fetch it also calls `checkAlerts`, which
runs `AlertEvaluator` against the refresh-cycle `armedAlerts` set (kept in
`StatusBarController` for the same reason as `isRefreshing` — it's per-cycle
state, not a value type) and fires `AlertCenter.notify` for anything newly
due.

When adding a feature, put it in the layer that matches its job rather than
extending `StatusBarController` — e.g. a new formatted string goes in
`UsageFormatter` + `L10n`, not inline in the controller.
