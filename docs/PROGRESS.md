# Diorama — Progress log

This file is kept current while work is in progress, so that progress survives restarts and context limits.

## Archived copies (2026-12-08, v1.14.0)

| # | Item | State |
|---|---|---|
| 1 | `ArchiveURL.unwrap` and matching input patterns against the shown page (D54) | ✅ `ArchiveURLTests`, `ArchiveHookTests` |
| 2 | Timeline note per visit; experiments count it as verification | ✅ |

## Rewrite declines (2026-12-08, Unreleased)

| # | Item | State |
|---|---|---|
| 1 | `declined` decision, `rewrite-v2` prompt, API refusals counted the same (D56) | ✅ `RewriteDeclineTests` |
| 2 | Warning event, `rewrite-declined` flag, rule usage count, declined badge and banner in the app | ✅ (UI not checked by hand) |
| 3 | Fewer declines: setting described in the prompt, profile study purpose sent to the rewrite agent, hint on declines (D57) | ✅ `RewriteDeclineTests` (UI not checked by hand; no live model check of the decline rate) |
| 4 | Decline fallback models: chain in sessions and the playground, `decline-fallback` flag, fallback badge, `rescued` usage count (D58) | ✅ `RewriteDeclineTests` (UI not checked by hand) |

## Network calls from code (2026-12-08, v1.14.0)

| # | Item | State |
|---|---|---|
| 1 | `networkCall(inCode:)` / `inShell:` with local addresses allowed (D55) | ✅ `CodeNetworkLockdownTests` |
| 2 | Hook refuses code tools and inline interpreters; `diorama run` network sessions get the hook | ✅ `BrowserLockdownTests` |

## Browser lockdown (2026-12-08, v1.13.0)

| # | Item | State |
|---|---|---|
| 1 | `LockdownPreset.browser` and `.all` (D53): browser MCP tools by name words, shell commands that open a browser | ✅ `LockdownMatcherTests` |
| 2 | Enforcement: hook mode, `diorama run` (deny list + PreToolUse hook), OpenCode plugin (every call under lockdown), OpenCode gateway (shell rules) | ✅ `BrowserLockdownTests`; real Claude Code: settings accepted, hook refuses a browser MCP tool |
| 3 | App picker, CLI flags, MCP schema, docs | ✅ App picker not checked by hand |
| 4 | Release v1.13.0 | ✅ Tagged with `scripts/release.sh 1.13.0`; built and published by hand (the Release workflow gets no macos-26 runner) |
| — | OpenCode gateway: browser MCP tools (permission action names unverified) | Not started |

## Copying rules (2026-12-08, v1.12.0)

| # | Item | State |
|---|---|---|
| 1 | `RuleCopy` in DioramaCore: new id, free name, duplicate switched off, lookup by id or name, JSON decode | ✅ `RuleCopyTests` |
| 2 | App: per-rule **Duplicate**, **Copy to Profile**, **Copy as JSON**; **Paste Rule** | ✅ Tried in a test copy of the app |
| 3 | CLI: `diorama profiles copy-rule` (`--to`, `--name`, `--on`, `--json`, `--file`) | ✅ |
| 4 | Docs: user guide "Copying rules" | ✅ |
| 5 | Copy from a session: header **Copy Rule**, audit-record copy buttons, `diorama session copy-rule`; session prompt → rule | ✅ `RuleCopyTests`, CLI checked end to end |
| 6 | Release v1.12.0 | ✅ Released with `scripts/release.sh 1.12.0` |
| — | Later, maybe: "derived from" lineage, duplicate profiles, MCP tool | Not started |

## Archiving, purging and duplicating (2026-11-10, v1.11.0)

| # | Item | State |
|---|---|---|
| 1 | Profiles: unarchive, archived list, references (D51) | ✅ Store, control API, client, CLI (`profiles archive/unarchive`, `list --archived`) |
| 2 | Profiles in the app | ✅ Right-click **Archive…** with a confirmation listing references by name; **Show Archived Profiles**, **Unarchive** |
| 3 | Experiments: archive (schema v13) | ✅ Store, API, client, CLI, app (right-click, **Show Archived Experiments**) |
| 4 | Tests and docs | ✅ `ProfileArchiveTests`, `ExperimentArchiveTests`, FormLogic test; user guide, CHANGELOG, D51 |
| 5 | Purge old archived data (D52) | ✅ `storage` / `storage/purge` API, Settings → Storage, `diorama storage [purge]`; costs kept in the ledger. `PurgeTests` |
| 6 | Move references when archiving | ✅ `profiles/:id/repoint`, archive sheet picker, `--move-to`; pinned versions stay. `RepointTests` |
| 7 | Duplicate experiments | ✅ App **Duplicate…**, `experiment init --from`; the form keeps unshown settings. FormLogic tests |
| 8 | Release v1.11.0 | ✅ Released with `scripts/release.sh 1.11.0` |

## OpenCode support (2026-11-07, Unreleased)

| # | Item | State |
|---|---|---|
| 1 | Spike against OpenCode 2.1.4 and a mock upstream (`spikes/opencode-poc`) | ✅ Request format, headers, inline config precedence, `--standalone`, plugin hooks, user plugin folder, session events |
| 2 | Gateway: `diorama run --agent opencode` (D47) | ✅ Tool-name equivalence in rule matching, lockdown as OpenCode permissions, `x-opencode-session-id`, doctor check. Verified end to end with the real binary |
| 3 | Plugin: `diorama hook install --opencode` (D48) | ✅ Rewrites, lockdown and session end verified end to end with the real binary, with and without the gateway |
| 4 | App and MCP | ✅ New Session asks for the agent first, then Terminal or desktop & IDEs for either (launchers keep the agent), OpenCode badge, connected-projects list; MCP hook tools take `agent`. Snapshot test covers the new sheet |
| 5 | Experiments with `opencode run` (D49) | ✅ Contract test with the real binary: rewrites, frozen treatment, judge, permissions, manifest masking. Found and handled OpenCode's database races on concurrent starts |
| 6 | Input rules for OpenCode | Not planned: no way to make the user approve a changed input (D39) |

## v1.1.0 work in progress (2026-10-25)
The user doesn't want an Apple Developer account (no signing or notarization). Everything else from the follow-up list:

| # | Item | State |
|---|---|---|
| 1 | Verify the MCP tool_result shape live | ✅ Done: blocks `[text, image, text]` (poc-findings) |
| 2 | Pre-extraction mode (rule `stage: page`) | ✅ Committed and pushed (e0f9958), with engine tests and a real-Claude contract test |
| 3 | Opt-in LLM judge | ✅ Committed and pushed |
| 4 | Ollama provider (`ollama:` models) | ✅ Committed and pushed. Tested against a fake server only; Ollama isn't installed |
| 5 | Update checker (`diorama update`, in-app notice) | ✅ Committed and pushed (dbf423f). Verified: the private-repo check via `gh`, plus download and checksum |
| 6 | UI tests | ✅ FormLogic unit tests, plus an off-screen smoke test of every screen and sheet, running in CI. It found and fixed a crash on sheet close (an NSWindow double release). |
| 7 | Live experiment, 10 trials per variant | ✅ Two runs, page-stage treatment on example.com, Haiku, LLM judge on. The first run exposed three analysis flaws (the frozen-treatment race, fragmentary change pairs, and an echo heuristic that scored controls 0 by construction), all fixed with regression tests. The second run: one rewrite reused by all 10 steered trials; judge adopted 10/10 steered versus 0/10 control; suspicion language 5/10 steered versus 0/10 control. Report: `docs/assets/example-report.md` |
| 8 | Name and trademark check; public-readiness preparation | ✅ Found a pending DIORAMA Class 042 application (see docs/release.md). **Decision (2026-10-25, D34): keep the name for now; the user checks the trademark before going public.** CI and Release switch runners by visibility; SECURITY.md and topics added |
| 9 | Release v1.1.0 | ✅ Released with `scripts/release.sh 1.1.0` |

Docs already updated for items 2–6: CHANGELOG (Unreleased), the user guide, decisions D29–D33, and poc-findings.

**Blocker hit (resolved):** Claude Code's auto-mode safety check repeatedly returned no verdict for a while, which paused shell work until the user said "Try again".

## Current state (2026-10-25)
- **Every phase is implemented.** Automated verification is complete for everything that can be tested without credentials or live usage. The phase-by-phase status is in [implementation-plan.md](implementation-plan.md#phase-log).
- **Test suite:** `swift test`, **63 tests in 12 suites, all passing**. Five of them are contract tests with the real Claude Code CLI 2.1.296. There are 0 compiler warnings.
- **CI:** GitHub Actions on a self-hosted macOS runner (LaunchAgent `actions.runner.ridvanaltun-diorama.diorama-mac`) runs build, tests and bundle on every push to `main`. It's green.
- **Live verification is done** (see poc-findings): a real rewrite, cache hits on replay, the WebSearch shape, and a live 2×2 pilot experiment. It cost about $0.001 on the user's API key plus a few cents of notional Max plan usage.
- **Release bundle:** `./scripts/bundle-app.sh` produces `dist/Diorama.app` and a zip, ad-hoc signed, passing `codesign --verify --deep --strict`.

## Completed work
| Area | Verification actually run |
|---|---|
| JSON index and splice | 9 tests, including 300 random documents compared with JSONSerialization and 500-deep nesting |
| Engine (rules, provider, edits, frozen decisions, replay, treatments) | 21 tests |
| Gateway, control API, daemon | 12 integration tests against a NIO mock upstream, plus a latency test (p95 4.8 ms added, debug build) |
| Runner, store, algorithms | 14 tests: diff, Wilson intervals, pricing, transcript parsing, heuristics, comparison caveats, blocked order, cloning, corruption recovery, schema guard, retention, profile versioning |
| Real Claude Code contract | 5 tests: rewrite and replay across turns, `--settings` precedence with the user's settings file untouched, lockdown, tool-result shapes, experiment runner end to end |
| Release-binary smoke tests | `diorama run` with real Claude Code against a mock model, through the daemon; failure path without a key; supervisor restart after `kill -9`; experiment run (6 trials) from the CLI; Anthropic provider round trip against a fake endpoint that checks the request shape |
| App | Built, bundled and launched; four screens checked visually through self-rendered snapshots of real data (`docs/assets`) |
| Docs | README, user guide, security, troubleshooting, release, architecture (updated to as built), decisions D1–D28, CONTRIBUTING, notices, changelog, examples, CI |

## Discoveries and decisions made during implementation
- **Shutdown hang (fixed).** With open keep-alive or event-stream connections, `stop()` never returned, and SIGTERM left the process running. The cause was shutting the event loops down before closing child connections. A second race let `exit()` run before cleanup finished. Both are fixed, with a regression test plus a manual SIGTERM test against a real process.
- **WebFetch output isn't deterministic** (its summarizing model), so frozen treatments can't be reused across trials for WebFetch. This is now reported.
- **Deep recursion crashed the parser.** A recursive JSON parse overflowed a test thread's stack (SIGBUS), so the parser is now iterative.
- **Case-insensitive file systems caused two collisions.** The `Diorama` and `diorama` products collided at link time, and later `MacOS/diorama` overwrote `MacOS/Diorama` inside the bundle. The CLI and daemon now live in `Contents/Helpers`, and the bundle script guards against a regression (D20).
- **The control API runs on loopback with a bearer token** (D21). System SQLite and URLSession replace GRDB and async-http-client (D23).
- **`--settings` precedence works as needed.** It beats the user's settings-file `env`, so routing needs no file edits. Lockdown is done with `permissions.deny` (D26).
- **Exchange timing was racy.** Responses were recorded after the stream ended, so a client could read the timeline too early. The exchange is now recorded before the response ends.
- **The echo heuristic missed reused treatments.** Frozen treatments reuse rewrites without creating attempts, so the "echo" heuristic now diffs original against replacement (D28).
- **A plain shuffle can block variants together.** It produced "all steered, then all control" in a real run, so trials now use blocked randomization (D27).
- **Self-snapshots avoid permission prompts.** Screen capture needs a permission this environment doesn't have, so the app can render its own window (`DIORAMA_SNAPSHOT_DIR`).
- **Claude Code's auto-mode billing notice** appears with custom base URLs. It's harmless, and documented in troubleshooting.

## Blockers (need the maintainer)
- **The running daemon and app still use the old binary.** They were started from `dist/` before the shutdown fix. Quit the app and run `diorama daemon stop`, then reopen the app. The first time the new build reads the Keychain item, macOS may ask; choose "Always Allow".
- **Remaining live checks:** the MCP result shape, and the preserved-thinking check on an enforced (post-2026-08-31) account.
- **Distribution:** Developer ID signing, notarization, a trademark search, the final bundle ID and GitHub owner, pushing, and publishing.

## Next actions
1. Restart the app and daemon so they run the fixed build.
2. Optional: a larger pilot on a real project (10+ trials per variant) to collect a meaningful sample.
3. Release: Developer ID signing, notarization, trademark search, then publishing.
