# ClaudeUsageBar

A tiny, native macOS menu bar app that shows who you're logged in as with
[Claude Code](https://claude.com/claude-code), how much of your usage window
you've burned through — session (5h) and weekly — and a local breakdown of
where your tokens went, without opening a terminal or the Claude Console.

No Electron, no background daemon, no third-party dependencies. A small
Swift Package (`swift build`), running as a plain `NSStatusItem`.

<p align="center">
  <img src="docs/menu-mockup.svg" width="680" alt="Full ClaudeUsageBar dropdown: account, session/weekly bars, by-model breakdown, today/month/throughput, 30-day heatmap with legend, and the language/alerts/heatmap toggles">
  <br>
  <sub>Illustrative mockup with sample data — not a live screenshot.</sub>
</p>

## Why

Claude Code CLI already tracks your usage internally, but the only way to see
it is to ask the assistant or dig through the CLI. This app surfaces the same
data — account identity, 5h/7d rate-limit usage, and a local breakdown of
where your tokens went — as a glanceable menu bar icon that updates on its
own.

## Features

| Feature | What it shows | Configurable? |
|---|---|---|
| Menu bar icon | SF Symbol gauge (`gauge.with.needle`), needle tracks 5h usage %, turns red ≥ 90% | — |
| Account identity | Display name, email, organization, plan (`Pro`, `Max 5x`, `Max 20x`, ...) | — |
| Session (5h) | Real % from Anthropic's own API + countdown to reset | — |
| Weekly (7d) | Real % from Anthropic's own API + countdown to reset | — |
| Activity status | `● editing` / `reading` / `running` / `researching` / `delegating` / `planning` / `waiting` / `idle` / `sleeping` — inferred from your most recent tool call | — |
| By-model breakdown | Token totals per model (Opus/Sonnet/Haiku/...) over the last 7 days, from local logs | — |
| Today / month totals | Token totals for today and the trailing 30 days, from local logs | — |
| Throughput | Tokens/minute, averaged over the last 5 minutes | — |
| 30-day heatmap | Colored grid, one cell per day (green = light, red = heavy) + a color legend | On/off, from the dropdown |
| Alerts | Native macOS notification when session or weekly usage crosses 80%/95%, re-arms after a reset | On/off, from the dropdown (thresholds fixed) |
| Language | English / Português (BR), independent of the macOS system language | *Language* submenu, persisted |
| Auto-refresh | Live data every 60 seconds | Manual "Refresh now" item too |
| Autostart at login | Runs as a per-user `LaunchAgent`, no Dock icon | `./install-agent.sh` |

Everything above the heatmap comes straight from Anthropic's live API (the
official %); everything from the by-model breakdown down is derived locally
from `~/.claude/projects` session logs — see [How it works](#how-it-works).

## How it works

The app reads three things that are already on your Mac, all **read-only**:

1. **Account identity** — `~/.claude.json` → the `oauthAccount` object that
   the Claude Code CLI writes after you log in (`displayName`, `emailAddress`,
   `organizationName`, `organizationType`).
2. **OAuth access token** — the macOS login Keychain, generic-password item
   named `Claude Code-credentials`, which is exactly what `claude` itself
   reads and writes. Retrieved via the built-in `/usr/bin/security` tool —
   no third-party Keychain library.
3. **Session logs** — `~/.claude/projects/**/*.jsonl`, the same logs
   `claude` itself writes as you work. Parsed line-by-line (results cached
   by file mtime/size, so a 60s poll doesn't re-read everything every time)
   to derive the by-model breakdown, today/month totals, throughput, the
   30-day heatmap, and the current-activity status line — none of which the
   live API reports.

With that access token, it calls the same (undocumented, but stable) endpoint
the official CLI uses:

```
GET https://api.anthropic.com/api/oauth/usage
Authorization: Bearer <access_token>
anthropic-beta: oauth-2025-04-20
User-Agent: claude-code/<version>
```

...and renders `five_hour` / `seven_day` utilization as the menu bar icon and
dropdown bars.

**The app never writes anything back** — not to the Keychain, not to
`~/.claude.json`, not to disk anywhere. If the access token has expired and a
refresh token is available, it refreshes in memory just for that one request;
the rotated token is *not* persisted, so it can never interfere with the
Claude Code CLI's own credential state.

## Project structure

A standard Swift Package, no Xcode project file needed:

```
ClaudeUsageBar/
├── Package.swift
└── Sources/ClaudeUsageBar/
    ├── App.swift                    # @main entry point (NSApplicationDelegate)
    ├── Models/
    │   ├── ClaudeAccount.swift      # ~/.claude.json → oauthAccount
    │   ├── OAuthCredentials.swift   # Keychain credential shape + plan label
    │   ├── UsageResponse.swift      # /api/oauth/usage response shape
    │   ├── LocalLogEntry.swift      # session-log line shapes (Decodable)
    │   └── LocalUsageSnapshot.swift # aggregated local-analytics result
    ├── Credentials/
    │   ├── CredentialsStore.swift   # read-only Keychain + ~/.claude.json access
    │   └── ClaudeCLI.swift          # shells out to `claude --version`
    ├── Networking/
    │   └── AnthropicUsageAPI.swift  # usage fetch + token refresh
    ├── LocalLogs/
    │   ├── JSONLScanner.swift       # actor: parses + caches session logs
    │   └── ActivityDetector.swift   # pure: last tool_use -> current activity
    ├── Formatting/
    │   ├── UsageFormatter.swift     # pure percent/date/text-bar formatting
    │   └── ModelLabel.swift         # pure: raw model id -> friendly label
    ├── Localization/
    │   ├── AppLanguage.swift        # EN / PT-BR toggle, persisted in UserDefaults
    │   └── L10n.swift               # every user-facing string, in one place
    ├── Notifications/
    │   ├── AlertCenter.swift        # fires notifications via osascript
    │   ├── AlertSettings.swift      # on/off toggle, persisted in UserDefaults
    │   └── AlertEvaluator.swift     # pure: which thresholds are newly due
    └── UI/
        ├── MenuBarIcon.swift        # SF Symbol gauge rendering
        ├── HeatmapView.swift        # hand-drawn 30-day usage grid
        ├── UsageMenuBuilder.swift   # NSMenu construction (pure function of state)
        └── StatusBarController.swift # NSStatusItem owner, timer, orchestration
```

Each layer has one job: `Models` only decode JSON, `Credentials`/
`Networking`/`LocalLogs` only do I/O, `Formatting` is pure functions,
`Localization` is a dictionary lookup, `Notifications` fires alerts (and
decides which ones, purely), and `UI` is the only layer allowed to touch
AppKit state. `StatusBarController` is the sole piece that mutates anything
— everything else is a value type or a stateless `enum` namespace.

## Requirements

- macOS 12+ (Monterey or later). The animated gauge needle requires macOS 13+;
  on older versions the icon is still shown, just static.
- Xcode Command Line Tools, for the Swift toolchain (`xcode-select --install`).
- The [`claude`](https://claude.com/claude-code) CLI, run at least once so
  your OAuth credentials exist in the Keychain and `~/.claude.json` has your
  account info.

## Build & run

```bash
git clone https://github.com/andersonzeroone/ClaudeUsageBar.git
cd ClaudeUsageBar
./build.sh          # swift build -c release -> ./claude-usagebar
./claude-usagebar &  # appears in the menu bar, no Dock icon
```

On first launch, macOS will likely ask for permission to access the
`Claude Code-credentials` Keychain item — click **Allow** (or **Always
Allow**). Since the binary isn't code-signed, this can reappear after each
rebuild; if Gatekeeper complains, right-click the binary in Finder → **Open**
once.

## Start automatically at login (optional)

```bash
./install-agent.sh   # installs a per-user LaunchAgent (RunAtLoad)
./uninstall-agent.sh # removes it
```

`install-agent.sh` copies the built binary to
`~/Library/Application Support/ClaudeUsageBar/` and points the LaunchAgent
there — **not** at this repo checkout. That means you can delete this
cloned/built folder afterwards and the menu bar app keeps running and
restarting at every login. To deploy a change, rebuild (`./build.sh`) and
re-run `./install-agent.sh` from a checkout; `./uninstall-agent.sh` removes
both the LaunchAgent and the installed copy.

Only touches `~/Library/Application Support` and `~/Library/LaunchAgents` —
no `sudo`, no system-wide changes, fully reversible.

## Privacy & security

- **Nothing is sent anywhere except Anthropic's own API**, using your own
  existing OAuth token — the same one the `claude` CLI already uses.
- **Nothing is written to disk.** No cache, no log file, no local database.
  The only exceptions are a handful of on/off toggles (alerts, the 30-day
  heatmap) and the language choice, kept in the standard macOS preferences
  store (`UserDefaults`/`defaults`), not a file this app manages itself.
- Alerts fire via `osascript -e 'display notification'` (a built-in macOS
  tool), not a third-party library — see `CLAUDE.md` for why.
- **Nothing is hardcoded or embedded per-user.** The OAuth `client_id` in the
  source is Anthropic's public Claude Code CLI client ID (not a secret — it's
  the same one the official CLI ships with, used with the standard OAuth
  authorization-code + PKCE flow).
- Cloning and running this on a different Mac just shows *that* Mac's own
  logged-in Claude account — there's no way to read someone else's
  credentials or usage through this app.

## Troubleshooting

**The app shows the wrong account, or a % that doesn't match what you're
using.** The app only ever shows the profile currently active in the
**Contas** (Accounts) submenu — by default that's the `claude` CLI's own
default login (`~/.claude`), which may not be the account you actually work
in day to day (e.g. a work login on the CLI vs. a personal account you use
elsewhere). Switch profiles from that submenu, or add the right one via
**Contas → Adicionar conta…** if it isn't set up yet. The app reads exactly
what's logged in — if the number looks wrong, check which account is
actually authenticated for the active profile (`claude` in Terminal, or
`CLAUDE_CONFIG_DIR=<profile dir> claude` for a custom one).

**A newly added account has no "By model" section, throughput, or heatmap.**
Those come from local session logs (`<profile dir>/projects/**/*.jsonl`),
which only get created the first time you actually *use* Claude Code inside
that profile — logging in alone doesn't write any. Run
`CLAUDE_CONFIG_DIR=<profile dir> claude` in any folder, send at least one
message, then hit **Refresh now**. The live session/weekly % isn't affected
by this — that always comes straight from the API.

**"Login not found" when clicking Verify login.** Make sure the `claude`
process in Terminal actually finished the OAuth flow (opened the browser
link, logged in there, and returned to a normal prompt) before verifying —
a process still sitting at the login step hasn't written a credential yet.
The dialog lets you retry as many times as needed.

**Rebuilt from source but the running app still behaves like the old
version.** `./install-agent.sh` always deploys whatever's in
`./claude-usagebar` at the repo root — and only `./build.sh` refreshes that
file. Running `swift build -c release` directly updates
`.build/release/ClaudeUsageBar` but leaves the deployed copy untouched, so
`install-agent.sh` silently redeploys stale code with no error. Always run
`./build.sh` (not a bare `swift build`) before `./install-agent.sh`.

**"Session expired" or "Couldn't read credentials from the Keychain."** The
OAuth token expired, or `claude` was never logged in for that profile. Run
`claude` (or `CLAUDE_CONFIG_DIR=<profile dir> claude` for a custom profile)
in Terminal to (re-)authenticate, then hit **Refresh now** — this app never
tries to refresh the token itself, on purpose (see
[Privacy & security](#privacy--security)).

**macOS keeps asking for Keychain access.** Expected for an unsigned binary
— click **Allow** (or **Always Allow**). It can reappear after every
rebuild, since a new build is technically a different binary as far as
Gatekeeper is concerned.

**(Maintainers) Pushed a new `docs/*.svg` but the README still shows the old
one on GitHub.** `raw.githubusercontent.com` caches by file path for up to 5
minutes and can serve stale content from a different CDN edge than the one
that already refreshed — a cache-busting query string doesn't help, since
the cache key ignores it. The fix that actually works: give the file a new
name (new cache key everywhere) rather than waiting out the cache.

## Limitations

- Anthropic/Claude only — for other providers (OpenAI, Z.AI, OpenRouter,
  etc.) see the multi-vendor project this was inspired by.
- If your access token is expired and the CLI left an empty refresh token
  (the newer "trusted device" flow), the app shows "session expired" until
  you run `claude` again.
- Not code-signed / notarized. This is a small local utility you build
  yourself, not a distributed binary.

## Acknowledgements

Architecture (Keychain access pattern, the `/api/oauth/usage` endpoint, the
refresh-token flow) is based on
[akitaonrails/ai-usagebar](https://github.com/akitaonrails/ai-usagebar), a
much more complete multi-vendor (Claude, OpenAI, Z.AI, OpenRouter, DeepSeek,
Kimi, and more) usage bar for Waybar, GNOME Shell, and macOS. This project is
a deliberately minimal, single-vendor reimplementation in native Swift with
no external dependencies.

## License

No license has been chosen yet — all rights reserved by default until one is
added. Open an issue if you'd like this under MIT/Apache-2.0.
