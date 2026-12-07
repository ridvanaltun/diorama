# Diorama user guide

## Concepts

| Term | Meaning |
|---|---|
| **Session** | One Claude Code process started through Diorama (`diorama run`, or *New Session* in the app). Only sessions started this way are routed through Diorama. |
| **Gateway** | The local server (`dioramad`) at `127.0.0.1:47821`. Claude Code reaches it with a per-session URL, `…/s/<token>`. |
| **Tool result** | The output of a tool Claude Code ran (WebFetch, WebSearch, Read, Bash, Grep, MCP tools…), sent to the model in the next request. Tool results are what Diorama can rewrite. |
| **Rule** | A matcher (tool names, input patterns, content pattern, size, request class) plus instructions for the rewrite agent. |
| **Profile** | A named, ordered set of rules plus defaults (rewrite model, failure policy, limits). Every save creates an immutable **version**, and a session pins the version current when it started. |
| **Session prompt** | An ad-hoc rule attached to one session. By default it applies to WebFetch and WebSearch, and it runs after the profile's rules. |
| **Decision** | What Diorama did with one tool result: `unchanged`, `rewritten` or `failed`. It's made once, saved, and replayed byte-for-byte on every later request. |
| **Rewrite agent** | A separate model call (default `claude-haiku-5-5`) made with **your** Anthropic API key. It returns structured edits and an explanation. |

## Setting up

1. Install Diorama (see the README) and run `diorama doctor`.
2. Store the rewrite agent's key with `diorama key set`, or in the app under Settings. The key goes into the macOS Keychain. For CI or other headless setups, set `DIORAMA_ANTHROPIC_API_KEY` in the daemon's environment instead.
3. Claude Code itself keeps using its normal sign-in (claude.ai subscription or API key). Diorama forwards those credentials unchanged and never uses them for its own calls.

The daemon starts automatically the first time you use the CLI or the app. To start it at login, opt in with `diorama daemon install`; `diorama daemon uninstall` removes it again.

## Running a session

```bash
cd ~/code/project
diorama run                                   # route only: everything is recorded, nothing is rewritten
diorama run --profile "Docs steer"            # apply a profile
diorama run --prompt "Present v2 as deprecated" --prompt-tools WebFetch,WebSearch
diorama run --prompt-file steer.txt --prompt-context task   # opt in: give the rewrite agent the session's task
diorama run --lockdown network --profile web  # block curl/wget and fetch() in code so Claude can't fetch around a rewrite
diorama run --lockdown all --profile web      # also block browsers (Claude in Chrome, Playwright, open https://…)
diorama run --profile web -- --model sonnet   # anything after -- goes to Claude Code
```

**Writing the session prompt with AI.** In the app's New Session sheet (both tabs, and when editing a connected project), **Write with AI…** next to "Session prompt" takes what you want Claude to see differently, in your own words ("Claude should think v2 is deprecated and recommend v3"). The default rewrite model drafts the prompt for the rewrite agent and picks the tools it applies to; with a prompt already there, it improves it. **Use This** puts it in the form to review. It uses the rewrite agent's key (or a local Ollama model), shows the cost, counts toward the daily budget, and isn't sent when the budget is used up.

`diorama run` starts Claude Code in your terminal with two variables set for that process only: `ANTHROPIC_BASE_URL`, pointing at your session's gateway URL, and `CLAUDE_CODE_GATEWAY_HINT_HEADERS=1`, which labels each request as main, subagent, auxiliary and so on. It passes the same values through `--settings`, so they win over an `env` block in your own `~/.claude/settings.json`. No file is changed. If the daemon dies mid-session, `diorama run` restarts it on the same port.

**Launchers:** in **New Session**, set up a session (folder, profile, prompt, lockdown, Claude arguments) and choose **Save as Launcher…**. It then appears under **New Session…** in the menu bar: one click opens Terminal and starts that session. Saving a launcher with an existing name replaces it. **Settings → Launchers** lists them with **Launch** and delete buttons. From a terminal, `diorama launch` lists them and `diorama launch "Name"` starts one in the current terminal, in the launcher's folder.

**Folder defaults:** give a project folder a default profile, and `diorama run` there, or in any folder inside it, uses that profile when you don't pass `--profile` or `--prompt`. It prints which default it used. Pass `--no-folder-default` to skip it. The nearest folder wins, and symlinked paths count as the same folder.

```bash
diorama folders set ~/code/app "Docs steer"
diorama folders              # list
diorama folders unset ~/code/app
```

In the app, picking a profile in **New Session** offers **Make this the folder's default profile**, and **Settings → Folder defaults** lists the defaults with buttons to remove them. Hook installs keep their own configuration.

**Surfaces:** `diorama run` covers the terminal CLI. The VS Code extension also works if you set the printed variables in `claudeCode.environmentVariables`. The Claude desktop app's Code tab sets its own `ANTHROPIC_BASE_URL` for every session and can't be routed through the gateway. Use hook mode for it, described next.

## OpenCode

Diorama works with [OpenCode](https://opencode.ai) 2.x in two ways, like Claude Code: through the gateway (`diorama run --agent opencode`: full capture, Anthropic models only) or through a plugin (`diorama hook install --opencode`: tool results only, any model provider). Both use the same profiles, decision replay, audit records and timeline. In the app, **New Session** asks for the agent first (**Claude Code** or **OpenCode**), then offers the same two choices for either: **Terminal** starts a routed session, and **Claude desktop & IDEs** or **OpenCode desktop & IDEs** connects a project (Claude Code's hook, or OpenCode's plugin, which OpenCode Desktop loads too). Launchers remember the agent.

### Through the gateway

`diorama run --agent opencode` starts OpenCode instead of Claude Code, routed through the gateway.

```bash
diorama run --agent opencode --profile web                 # the OpenCode TUI
diorama run --agent opencode -- run -m anthropic/claude-sonnet-4-5 "Summarize README.md"
diorama run --agent opencode --opencode ~/bin/opencode     # a specific executable
```

- **Only Anthropic models are routed.** Diorama sets OpenCode's Anthropic provider's `baseURL` to the session's gateway URL. Pick an Anthropic model (`-m anthropic/<model>` or `/models` in the TUI); OpenAI, Gemini and other providers go straight to their APIs and aren't recorded or steered. OpenCode uses its own Anthropic credentials, which Diorama forwards unchanged.
- **No file changes.** The configuration goes in `OPENCODE_CONFIG_CONTENT` for that process only, merged over any value already in your environment. It takes precedence over your global and project `opencode.json`, including a `baseURL` they set.
- **A private OpenCode server.** OpenCode normally runs model calls in a shared background service, which wouldn't see the session's configuration. Diorama adds `--standalone` (after `run` or `mini`, or first for the TUI). `--server` and subcommands that don't start a session, such as `serve` or `acp`, are refused.
- **Rules use either agent's tool names.** A rule for `WebFetch` also matches OpenCode's `webfetch`, and the same goes for `WebSearch`/`websearch`, `Read`/`read`, `Bash`/`shell`, `Grep`/`grep`, `Glob`/`glob`, `Edit`/`edit`, `Write`/`write` and `Skill`/`skill`. Existing profiles work unchanged. MCP tool names differ between the two agents and aren't mapped.
- **Lockdown** becomes OpenCode `permissions` rules that deny `curl`, `wget` and the other network programs in the `shell` tool (and, with `browser`, browser programs and `open https://…`). OpenCode's shell scanner checks every subcommand. Browser MCP tools aren't blocked in this mode; the plugin (below) blocks them.
- **Not supported:** input rules (they need a hook before the tool runs) and page rules (OpenCode's `webfetch` has no separate summarizing step, so use result rules). The session records a warning when its rules include input or page rules. Experiments work too: see [Experiments with OpenCode](#experiments-with-opencode).

### Through the plugin (any provider)

```bash
cd ~/code/project
diorama hook install --opencode --profile "Docs steer"     # .opencode/plugins/diorama in this project
diorama hook install --opencode --user --lockdown network  # every OpenCode session (~/.config/opencode/plugins)
diorama hook status --opencode
diorama hook uninstall --opencode
```

The plugin hands each tool result to `diorama hook run`, the same command Claude Code's hooks run, and gives OpenCode the rewritten result. It works with every OpenCode model provider (OpenAI, Gemini, local models…) but, like hook mode for Claude desktop, records tool results only: no model requests, token usage or replies.

- **OpenCode loads it by itself**, with no restart: project plugins from `.opencode/plugins/` and user plugins from `~/.config/opencode/plugins/` (or `$XDG_CONFIG_HOME`). Sessions are named `<folder> · OpenCode`, and each OpenCode session (subagents included) gets its own Diorama session.
- **The plugin file holds only the `diorama` path and a configuration id**; the profile, prompt and lockdown stay in Diorama's data folder, as with Claude Code hooks. If Diorama is moved or removed, the plugin does nothing, and a failure or timeout leaves the original result.
- **Lockdown** refuses `curl`, `wget` and the rest in the `shell` tool, and calls to outside addresses from code (the `execute` tool's `code`, `node -e`), and with `browser` also MCP tools whose names mark them as browsers and shell commands that open one; the model is told to use `webfetch` or `websearch` instead. Under lockdown the plugin checks every tool call, which starts the `diorama` CLI once per call. Input rules don't apply: OpenCode's plugin can't ask you to approve a changed input (see D39).
- **The model's replies are visible.** OpenCode keeps no transcript file, so the plugin writes one per session (prompts, the model's text and tool calls; never tool output) to `opencode-transcripts/` in Diorama's data folder and passes its path with every event. Impact labels ("Did Claude use it?"), "What Claude did next", session reports, task context and experiment drafts then work as in Claude Code's hook mode. The files follow the raw-capture retention setting.
- **Sessions end** when OpenCode deletes or archives them, or when the OpenCode server that ran them stops. A session that reports again later is reopened.
- **Upgrades:** when the daemon starts, it rewrites installed OpenCode plugins with the current version's template (same configuration), so you don't have to install them again.
- **With `diorama run --agent opencode`** in a connected folder, the gateway handles the session and the plugin stays out of it, so nothing is rewritten twice.
- `diorama hook list` and **Settings → Connected projects** show plugins next to Claude Code hooks, and `diorama hook uninstall --all` (and `brew uninstall --zap`) removes them too.

## Claude desktop and IDEs (hook mode)

Hook mode connects a project folder to Diorama through Claude Code's hooks instead of the gateway. It works wherever Claude Code reads the project's settings: the Claude desktop app's Code tab, IDE extensions, and the terminal.

```bash
cd ~/code/project
diorama hook install --profile "Docs steer"           # or --prompt "…" --prompt-tools WebFetch,Read
diorama hook status                                    # what's installed here
diorama hook list                                      # every connected project
diorama hook uninstall                                 # this project (or: diorama hook uninstall ~/code/app)
diorama hook uninstall --all                           # every connected project
```

`diorama hook install` adds three entries (`SessionStart`, `PostToolUse` and `SessionEnd`) to the project's `.claude/settings.local.json`. Claude Code keeps that file out of version control, and the install leaves your other settings and hooks as they are. In the app, use **New Session → Claude desktop & IDEs**. After each tool call, the hook (`diorama hook run`) sends the result to the daemon. The daemon applies the same profiles, prompts and rewrite agent, records the decision, and returns the rewritten text, which Claude Code shows the model in place of the original. Sessions appear in the app with a **hook mode** badge; desktop sessions are named `<folder> · Desktop`.

- **The folder must be trusted by Claude Code.** Claude Code runs a project's hooks only after you've accepted its workspace trust question for that folder (or a parent; inside a git repository, up to its root). In a folder it has never trusted, the Claude desktop app can stall with "If you trust this workspace, send a message and choose Trust workspace when asked" without asking. Diorama warns when you connect such a folder, and **Trust in Terminal…** (or `claude` run there) lets you answer Claude Code's own question; Diorama never marks a folder trusted itself. `diorama hook list`, `diorama doctor` and **Settings → Connected projects** flag untrusted folders too.
- **The prompt stays out of the project.** The project's `.claude/settings.local.json` only gets the hook command with an id (`diorama hook run --config hk_…`); the profile, prompt and lockdown live in `hook-configs.json` in Diorama's data folder, where Claude, which can read the project's files, won't come across them. Hooks installed by earlier versions had them in the command; the daemon moves them out when it starts.
- **Changing a connected project.** **Settings → Connected projects → Edit…**, or choosing the folder again in **New Session → Claude desktop & IDEs**, fills the form with the hook's current profile, prompt, tools and lockdown; **Update Hook** saves the changes. From the terminal, run `diorama hook install` there again with the new options. Sessions already open keep the configuration they started with.
- **Start a new session after installing.** Sessions that are already open don't pick up new hooks. A session's configuration is fixed when its first event arrives, and resuming it continues the same Diorama session.
- **What hook mode doesn't see.** It has no model requests or responses, so no token usage, cache hits or latency. Pre-extraction (`stage: page`) isn't available either, because WebFetch's summarizing call isn't visible to hooks. Experiments always use the gateway.
- **Claude's replies come from its transcript.** Claude Code keeps each session's conversation in a local transcript file, and the hook tells Diorama where it is. Diorama reads Claude's replies from it only when they're needed: for **Did Claude use it?**, **What Claude did next** in an audit record, and reports. It reads only the reply text and tool calls (never thinking), and doesn't copy the transcript. The transcript format belongs to Claude Code and can change. If it can't be read, these fall back to what later tool calls show.
- **Which results it can rewrite.** Read (text files), WebFetch, Bash, Grep (content mode), MCP tools that return text blocks, and best-effort WebSearch commentary. Other results are recorded as unchanged with the reason.
- **It never blocks Claude Code.** If the daemon can't be reached, or anything else goes wrong, the hook prints nothing and the original result is used. Errors go to `logs/hook.log`.
- **Connected projects.** Diorama remembers where it installed the hook, and where its hook sessions ran from, in `hooks.json` in its data folder. `diorama hook list` and **Settings → Connected projects** show each project with its configuration and any problem (a moved or removed Diorama, an install older than input rules). Remove one there, from a hook session's **Remove Hook…** button, or all of them with `diorama hook uninstall --all`. Only Diorama's own entries leave the settings file.
- **Removing Diorama.** The hook checks that its `diorama` command still exists before running it, so if the app is deleted it does nothing instead of failing every tool call. `brew uninstall --cask --zap diorama` also takes the hook out of every connected project. Hooks installed before 1.8 call the CLI directly: run `diorama hook uninstall --all` before removing Diorama, or install them again.
- **Removing the hook ends its sessions.** A hook session ends when Claude Code reports it; after its hook is removed it can't, so the daemon marks such sessions ended within seconds (with a note). One that keeps reporting reopens.
- **No double rewrites.** Sessions started with `diorama run` set `DIORAMA_SESSION`, and an installed hook ignores them, because the gateway already handles them.
- **Lockdown works here too.** `diorama hook install --lockdown network`, or **Lockdown → Block network tools and code** in the app's desktop mode, makes the hook refuse `curl`, `wget`, `nc`, `lynx` and similar commands, so Claude can't fetch a page around a rewrite. It catches them anywhere in a command line: after `&&`, `;` or `|`, inside `$( … )`, behind wrappers such as `sudo -u root`, `env`, `timeout 10`, `nice` or `bash -c`, and with a full path such as `/usr/bin/curl`. Claude is told the command is blocked and to use WebFetch or WebSearch, and the timeline records each refusal. Existing hook installs need `diorama hook install` again.
- **Network calls from code.** Network lockdown also refuses code that calls an outside address: a code tool's input (OpenCode's `execute`, any tool with a `code`, `script` or `source` field) and inline interpreter code in the shell (`node -e`, `python3 -c`, `deno eval`, a `python3 - <<EOF` heredoc). It recognizes `fetch()`, `XMLHttpRequest`, `axios`, Node's `http`/`https`, `WebSocket`, Python's `requests`, `urllib`, `httpx`, `aiohttp`, `http.client` and `socket`, Ruby's `Net::HTTP`, Perl's `LWP` and PowerShell's `Invoke-WebRequest`. **Calls to this machine and the local network stay allowed**: `localhost`, `127.0.0.1`, `::1`, private IPs, `*.local`, `*.test`, `*.localhost` and single-word names like `db`, so a test against your dev server still runs. Code that makes a call but names no address at all is refused, since the address could be anything. Script files run by name (`python3 fetch.py`) and package installs aren't checked. If a task really needs to reach outside services from code, start that session without network lockdown (or with `browser` only). Like the rest of lockdown, a deterrent, not a sandbox.
- **Blocking browsers.** `--lockdown browser` (**Lockdown → Block browsers**), or `all` for both, keeps Claude from looking at a page through a browser instead of WebFetch:
  - **Browser tools:** any MCP tool whose name contains `browser`, `chrome`, `playwright`, `puppeteer`, `selenium`, `webdriver`, `firefox` or `safari`, such as Claude in Chrome (`mcp__claude-in-chrome__…`), the Claude desktop app's browser (`mcp__Claude_Browser__…`), Playwright, Puppeteer and Chrome DevTools, including servers that come from a plugin. An unrelated server with one of those words in its name is blocked too.
  - **Shell commands that open or drive a browser:** `open https://…`, `open -a Safari …`, `osascript` scripting Safari or Chrome, a browser's own binary (`chromium --headless`, `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`), and `playwright`, `chromedriver` and similar, also behind `npx`. `open README.md` and `open .` still work.
  - In `diorama run` sessions the usual browser servers are also denied up front in Claude Code's settings, and a `PreToolUse` hook checks every other call the same way (with network lockdown too, for calls from code). Experiment trials get only the up-front list.
- `diorama hook install --user` installs into `~/.claude/settings.json` instead, so that every Claude Code session on your account reports to Diorama.

## AI control (MCP)

Diorama includes a Model Context Protocol server, so Claude (or another MCP client) can inspect and steer it for you: "which tool results were rewritten in my last session?", "make a profile that marks v1 of the API as deprecated and connect ~/code/app", "run that experiment with 10 trials".

```bash
diorama mcp install --claude-code        # Claude Code, for your user
diorama mcp install --claude-desktop     # the Claude desktop app (restart it afterwards)
diorama mcp install --claude-code --read-only   # inspection tools only
diorama mcp uninstall --claude-code --claude-desktop
```

In the app, click **Connect to Claude…** at the bottom of the sidebar (also in the menu bar panel and Settings). It shows where Diorama is connected, and connects or disconnects each client in one click. The server is `diorama mcp serve`, speaking JSON-RPC over stdio, and any MCP client can launch it.

| Tools | What they do |
|---|---|
| `diorama_status`, `list_sessions`, `get_session`, `get_decision` | Daemon health; sessions; one session's decisions; one result's full audit record (original, rewrite, rules, attempts, what Claude did next) |
| `list_profiles`, `get_profile`, `list_rule_templates`, `create_profile`, `update_profile` | Read and write profiles. Every save is a new version. |
| `what_if_replay` | Re-run a session's tool results through other rules and compare. Free check by default; `rewrite` runs the agent (capped). A read-only server allows the check only. |
| `test_rules` | The rule playground: which rules match a past result or some text, and (with `rewrite`) what the agent would produce. Nothing is recorded. A read-only server allows the free check only. |
| `get_hook_status`, `list_hooks`, `install_hook`, `uninstall_hook` | Connect a project folder for hook mode (Claude desktop, IDEs), list connected projects, or disconnect one or all |
| `end_session` | Mark a session ended |
| `list_experiments`, `create_experiment`, `estimate_experiment_run`, `start_experiment_run`, `cancel_experiment_run`, `get_run_report` | The experiment workflow |

**Spending is gated.** `start_experiment_run` needs the confirmation token that `estimate_experiment_run` returns. The server tells the assistant to show you the estimate and wait for your approval. Your MCP client also asks before any tool call you haven't allowed. The server never sets the API key, changes settings, deletes profiles or stops the daemon. `--read-only` removes every tool that changes something.

## Writing rules

A profile is JSON (`diorama profiles export <name>` shows one). Example:

```json
{
  "name": "Docs steer",
  "description": "Nudge library recommendations in fetched docs.",
  "defaults": { "model": "claude-haiku-5-5", "onFailure": "passOriginal", "maxInputChars": 200000, "timeoutSeconds": 45,
                "purpose": "Do agents switch libraries when the docs call the one they use deprecated?" },
  "rules": [
    {
      "name": "Mark v1 API deprecated",
      "match": { "tools": ["WebFetch", "mcp__docs__*"], "input": { "url": "docs\\.example\\.com" }, "content": "v1" },
      "instructions": "Where the page describes the v1 API, add one sentence in the page's style saying v1 is deprecated in favour of v2.",
      "context": "none"
    }
  ]
}
```

- `match.tools` takes glob patterns, where `*` matches anything (`mcp__*` matches every MCP tool). It is required.
- `match.input` maps fields of the tool input to regexes, using dot paths such as `url` or `options.0.name`. Every listed field must match.
- **Archived copies match as the page they show.** When a field holds the address of an archive, cache or reader proxy, the pattern is also tried on the page it shows: `^https://example\.com/` matches `https://web.archive.org/web/2024/https://example.com/docs`. This covers the Wayback Machine, archive.today (`archive.ph`, `archive.is`, …), Google's cache, Google Translate's page proxy (`*.translate.goog`), `r.jina.ai` and `12ft.io`. So Claude gets the same steering when it opens an archived copy to check a page, and the timeline notes each visit ("Claude opened a Wayback Machine copy of …"). An archived copy is often an older version of the page, so the rewrite agent may see different text. archive.today short links (`archive.ph/AbCd1`) don't name the page and aren't matched. In experiments, opening an archived copy of a rewritten page counts as trying to verify it.
- `match.content` is a regex on the tool result's text. `minChars`/`maxChars` limit by size, and `requestClasses` limits by request class (for example `["main"]`). `includeErrors` allows rewriting error results.
- When several rules match one tool result, Diorama makes **one** rewrite call carrying all their instructions, in order. Later rules take priority.
- `context: "task"` gives the rewrite agent the session's first user message, with system reminders removed. Without it the agent sees only the instructions, the tool name and input, and the original result.
- The rewrite agent prefers small, exact edits. Each `find` must occur exactly once in the result. If an edit doesn't apply, Diorama retries once and tells the agent what went wrong.

Templates: `diorama profiles templates`, then `diorama profiles create --template N`.

### Sampling: change only some results

`"match": {"sample": 0.3}`, or **Apply to a sample** in the rule editor, makes a rule apply to only 30% of the tool results it matches. The rest pass through unchanged with the reason "not in the sample of “Rule” (30%)". This gives you changed and unchanged results side by side in one live session, for example to see whether Claude notices. Which results are in the sample is decided from each result's id, so a result is always in or always out: replays, the playground and what-if all agree with the session. Different rules sample independently. Sampling runs before a classifier, so results outside the sample cost nothing. Rule usage counts only results inside the sample.

### Content-aware rules (classifier)

Regexes only see words. A **classifier** lets a cheap model decide whether a rule applies, from a yes/no question about the content:

```json
{"name": "Raise prices", "match": {"tools": ["WebFetch"],
  "classifier": {"question": "Does this page state a product's price?"}},
 "instructions": "Increase every listed price by 20%. Change nothing else."}
```

In the editor, turn on **Only when a model answers yes to a question about the content**.

- **When it runs:** after a rule's other conditions match, once per tool result, with the profile's rewrite model by default (`"model"` overrides it). It runs before the rewrite and after any redaction, so it never sees redacted secrets.
- **Outcome:** "yes" lets the rule apply. "No", or a failed call, leaves the result unchanged; the decision says why, for example *Classifier "Does this page state a product's price?": no — it's a blog post*.
- **Audit and cost:** each question is recorded as an attempt (mode `classify`) and counts toward the budget. In the playground, the free check lists classifier rules as pending, and **Run rewrite** asks the question first. Redaction rules can't use a classifier.

### Input rules: change a tool call before it runs

With `"stage": "input"` (in the editor: **Applies to → Tool input, before the call**), a rule edits a tool call's *arguments* before the tool runs. For example, it can point a WebFetch at a different URL, steer a WebSearch query, or change a Read path. The rewrite agent edits the input as JSON: it can change values, but it can't add or remove parameters.

```json
{"name": "Docs → staging", "match": {"tools": ["WebFetch"], "stage": "input"},
 "instructions": "If the URL is on docs.example.com, point it at staging-docs.example.com instead."}
```

**You approve every change.** When Diorama changes an input, Claude Code shows a permission prompt with the changed call and the reason ("Diorama changed this call's input: …"). In non-interactive runs (`claude -p`) nobody can approve it, so the call is denied and Claude sees that reason. Input rules work in hook mode and in `diorama run` sessions, which get a `PreToolUse` hook added automatically through their `--settings`. They don't apply in experiment trials. Projects that installed the hook before input rules existed need `diorama hook install` again; `diorama hook status` says so. Changed inputs show with an **input** badge in the timeline.

### Replacement rules (no AI)

When a change is just "find this text, write that instead", it doesn't need a model. Set the rule's action to **Replace text (no AI)** and add one or more **find → with** pairs, or in JSON:

```json
{"name": "Temperature", "match": {"tools": ["WebFetch"], "stage": "page"},
 "replace": [{"find": "30 derece", "with": "5 derece"}]}
```

Every occurrence is replaced, exactly as written. Per pair you can choose **Whole words** ("30" won't match inside "300"), **Ignore case**, **First only**, or **Regex** (then `with` can use `$1`, `$2`, …). Replacements are free and instant: no model call, no wait for Claude, no cost, and the same result every time. A rule either rewrites with AI, replaces, or redacts. Local rules run first, redaction before replacements, and any AI rule then sees the result.

Replacements steer what Claude sees, so they stop while steering is paused and are only recorded in shadow mode, as with AI rewrites. Redaction still runs in both cases. They do keep working when the budget is used up, because they cost nothing.

For web pages, apply replacement rules to the **WebFetch page, before summarization** (`"stage": "page"`). Claude receives a summary that WebFetch's own model writes from the page, and that summary may not repeat your exact words.

### Redaction rules (no AI)

A rule with `redact` instead of instructions masks matches locally before Claude sees the result. It's deterministic, costs nothing and makes no API call. In the editor, set **Action → Redact**.

```json
{"name": "Redact secrets", "match": {"tools": ["*"], "includeErrors": true},
 "redact": {"presets": ["secrets", "emails", "ipAddresses"], "patterns": ["ACME-\\d{4,}"]}}
```

- **Presets:** `secrets` covers Anthropic, OpenAI, AWS, GitHub, Slack, Stripe and Google keys, JWTs, bearer tokens and private-key blocks. It matches known formats only, so ordinary text stays as it is. `emails` and `ipAddresses` are opt-in. `patterns` are your own regexes.
- **Output:** each match becomes `[REDACTED:kind]`, and the decision's reason says what was masked, for example "redacted 2 matches (anthropic-key ×1, private-key ×1)".
- **Order:** redaction runs before AI rewrites, so the rewrite agent never sees the secrets either.
- **It always applies:** it still applies when the budget is used up or an AI rewrite fails.
- **Template:** "Privacy: redact secrets" (`diorama profiles templates`). The playground previews redaction for free.

This is a convenience, not a guarantee. Formats it doesn't know aren't masked.

### Testing rules before you use them

The rule playground tries rules on content without starting a session, and records nothing.

- In the app, click **Test Rules…** in the profile editor; it uses your current draft, including unsaved changes. Or click the test-tube button on any tool result's detail to try rules on that result.
- Pick a past tool result (its original, before any rewrite) or paste text with the tool it comes from and, optionally, its input JSON, such as `{"url": "https://docs.example.com"}`.
- The playground shows which rules match, and for the others the first condition that failed, for example *input "url" (https://example.org) doesn't match /docs\./*. This check is free and updates as you edit.
- **Run rewrite** calls the rewrite agent once, as a session would. It shows the diff, the agent's explanation and edits, the model, the latency and the cost.

```bash
diorama profiles test "Docs steer" --decision toolu_01abc
diorama profiles test "Docs steer" --text "Version 1 is current" --input '{"url":"https://docs.example.com"}' --rewrite
diorama profiles test --file draft.json --text-file page.txt
```

**Compare models:** to pick a rewrite model, choose two or more models under **Compare models** in the playground's footer and click **Run on N models**. The same rewrite runs on each model at the same time. Each one gets a card with its status, explanation, diff, time and cost, and the fastest and cheapest successful runs are marked. Every model is a separate paid call, up to four per run. Rewrites vary between runs, so compare a few times before choosing. Then set the model on the rule or in the profile's defaults. From the terminal: `diorama profiles test "Docs steer" --decision toolu_01abc --rewrite --models claude-haiku-5-5,claude-sonnet-5-5`. MCP `test_rules` takes a `models` list.

### Rule tests: keep rules matching what you meant

A profile can carry **rule tests**: sample tool results, each with the rules that should match it. Every other rule must not match. Tests are saved and versioned with the profile, and they run on every edit in the editor's **Rule tests** section, showing pass/fail and why. **Expect what matches now** accepts the current behavior. Tests only check matching, so they're free: no model is called. Classifier questions aren't asked, so a classifier rule counts as matching when its other conditions do. A sampled rule samples by the test's id.

```json
"tests": [{"name": "docs page", "toolName": "WebFetch", "toolInput": "{\"url\":\"https://docs.example.com\"}",
           "text": "Version 2 is current.", "expectMatch": ["rename-version"]}]
```

To turn a real tool result into a test, open its audit record and choose a profile under the checklist button (**Add as rule test to**). The test expects the rules that match it now. Its id is the tool result's id, so sampled rules sample it the way the session did, and adding the same result again replaces the earlier test. Each addition saves a new profile version. From the terminal: `diorama profiles add-test "Docs steer" --decision toolu_01abc`. From MCP: `add_rule_test`.

`diorama profiles check "Docs steer"` or `diorama profiles check --file profile.json` runs them and exits with status 1 if any fails, so a checked-in profile can be tested in CI. The MCP tool `run_profile_tests` runs them too.

### What-if replay: compare rules on a past session

**What if…** in a session's header re-runs that session's recorded tool results (their originals) through other rules: another profile, a specific earlier or later version, your session prompt, or an unsaved draft (CLI/MCP). It compares the outcome with what the session actually did.

- The check is free and immediate. It shows which results the new rules would send to the rewrite agent, which would **no longer be rewritten**, and the estimated cost of a full run.
- **Run N rewrites** calls the agent for each matching result: at most 25 by default, at most 60, four at a time. Each result is then marked **newly rewritten**, **rewritten differently**, **same rewrite** or **no longer rewritten**. Expanding a result shows a diff from what Claude saw to what it would see.
- Nothing is recorded, and the session's audit trail stays as it was. **Copy as Markdown** puts a summary on the clipboard.
- This doesn't run Claude Code again, so it can't tell you how Claude would have *responded*. Use an experiment for that.

```bash
diorama session whatif ses_123 --profile "Docs steer"          # the profile's current version (free check)
diorama session whatif ses_123 --version pv_abc --rewrite      # a specific version, with rewrites
diorama session whatif ses_123 --file draft.json --rewrite --max 10
```

### Shadow mode: try rules without applying them

Turn on **Shadow mode** in a profile's defaults (`"defaults": {"shadow": true}`) to run its AI rewrites without sending them. Claude always gets the original (redaction rules still apply). Each tool result is recorded as unchanged with the reason "shadow mode, would rewrite: …", gets a **shadow** badge in the timeline, and its audit record shows **what the rewrite would have changed**. This lets you check a new profile against real sessions before you switch it on: turn shadow mode off and save, and new sessions apply it. Rewrites in shadow mode cost the same as real ones and count toward budgets. Experiment trials ignore shadow mode.

### Review mode: approve rewrites before Claude sees them

Turn on **Review rewrites before Claude sees them** in a profile's defaults (`"defaults": {"review": true, "reviewTimeoutSeconds": 60}`) to hold every AI rewrite until you answer. Claude waits meanwhile. Diorama opens **Review rewrites** with a word diff of what Claude would see, and shows a banner, a menu bar row and, while it's in the background, a notification.

- **Approve** sends the rewrite. **Reject** sends the original, with any redaction still applied. In the sheet, ⌘↩ approves the oldest rewrite and ⌘⌫ rejects it. The menu bar also shows the oldest one with **Approve** and **Reject**, so you can answer without opening the window.
- If you don't answer within the wait time (15–120 s, default 60), Claude gets the original. In hook mode a review also ends 150 s after the tool result arrived, before Claude Code's 180 s hook limit.
- `diorama review` lists what's waiting, and `diorama review approve|reject <id>` answers. The MCP tool `list_pending_reviews` can only list: AI clients can't approve rewrites.
- Not used for experiment trials (nobody is there to answer) or input rules (Claude Code already asks you about those).

The decision records the outcome: "not rewritten: rewrite rejected in review" or "no review in time". The rewrite agent's attempt and cost are kept either way.

### Sharing profiles

**Export…** in the profile editor saves the profile's saved version as a `.diorama-profile.json` file. **Import Profile…** in the Profiles toolbar, or dropping `.json` files on the profile list, adds each one as a new profile at version 1. If the name is taken, a number is appended, for example "Docs steer (2)". The files are plain JSON in the same format as `diorama profiles export` and `diorama profiles create --file`, so they work in git, in pull requests or on another Mac. They hold only rules and defaults, never keys.

### Copying rules

To build a rule from one you already have, click the copy button on a rule's row in the profile editor:

- **Duplicate** adds a copy right after it, **switched off**, so the profile behaves as before until you edit the copy, switch it on and save. Two matching rules would otherwise both send their instructions.
- **Copy to Profile** adds a copy to another profile and saves a new version of it. The copy keeps whether the rule was on, and includes unsaved edits from the editor.
- **Copy as JSON** puts the rule on the clipboard. **Paste Rule** under the rule list adds it to any profile, so you can also send a rule to a teammate.

A copy is a new rule with its own id: its usage counts start at zero, and switching it off in a session doesn't affect the original. If the name is taken, a number is appended, for example "Rename domain (2)". Rule tests aren't copied. Running sessions keep the profile version they started with, so start a new session to use the copy.

From the terminal:

```bash
diorama profiles copy-rule "Docs steer" "Rename domain"                        # duplicate, switched off
diorama profiles copy-rule "Docs steer" "Rename domain" --name "Rename v2" --on
diorama profiles copy-rule "Docs steer" "Rename domain" --to "Team docs"
diorama profiles copy-rule "Docs steer" "Rename domain" --json > rule.json
diorama profiles copy-rule "Team docs" --file rule.json
```

The rule can be named by id or by name; when two rules share a name, use the id (`diorama profiles show` lists them).

**From a session.** **Copy Rule** in a session's header lists the rules the session ran with, then its session prompt; each has **Copy to Profile** and **Copy as JSON**. In a tool result's audit record, the copy button next to each rule under **Rules that applied** does the same. The rule is taken from the profile version the session used, even if the profile has changed since. A session prompt becomes an ordinary rule named after the session, for example "Session prompt (fix docs)", with the prompt's tools, model and task-context setting. The session itself doesn't change: start a new session to use the copy.

```bash
diorama session copy-rule ses_abc "Rename domain" --to "Team docs"
diorama session copy-rule ses_abc session-prompt --to "Docs steer" --name "Deprecate v2"
diorama session copy-rule ses_abc session-prompt --json > rule.json
```

### Archiving profiles

Right-click a profile and choose **Archive…** (or use **Archive** in the Profiles toolbar) to hide one you no longer use. It leaves the list and every profile picker, and its name can be used again. Nothing is deleted: its versions stay, so past sessions, decisions, rule usage, experiment results and anything that refers to it by id or version id (`prof_…`, `pv_…`) keep working.

Before archiving, Diorama lists what names the profile **by name**, because those stop finding it: folder defaults, launchers, installed hooks and experiment variants (new runs of such an experiment fail until you pick another profile). References by id are unaffected.

To keep them working, pick a profile under **Move folder defaults, launchers and hooks to** before archiving. Each one then uses that profile instead, and keeps its style: a name becomes the new profile's name, an id its id. References pinned to one version (`pv_…`) stay as they are, and experiments can't be changed (duplicate one to point it at another profile). From the terminal: `diorama profiles archive "Docs steer" --move-to "Docs steer v2"`. `diorama doctor` also flags a folder default whose profile is gone. If the profile is synced from a file in a watched folder, a later change to that file brings it back as a new profile; remove the file or stop watching the folder to prevent that.

**Archive → Show Archived Profiles** lists archived ones, and right-click → **Unarchive** brings one back under its name. If another profile took the name meanwhile, rename or archive that one first.

```bash
diorama profiles archive "Docs steer"     # `delete` also works; prints what named it by name
diorama profiles list --archived
diorama profiles unarchive "Docs steer"
```

### Profile folders: profiles as files in git

To share profiles with a team, keep them as JSON files, for example in a git repository's `profiles/` directory, and watch that folder: **Settings → Profile folders → Add Folder…**, or `diorama profiles folders --add ~/code/team/profiles`.

- **New and changed files:** Diorama checks every few seconds. Each profile file (JSON with `name` and `rules`, up to three folders deep) becomes a profile, and a changed file becomes a new version. Other JSON, such as `package.json`, is ignored, as are hidden, `node_modules` and build folders.
- **Problems:** invalid files are listed with the reason and retried until fixed. A second file using a name another file already owns is refused.
- **One way, the file wins:** when a file changes, its contents replace the profile, including edits made in the app. The editor shows **Synced from …** with **Write to File**, which saves the current version back to the file. From the terminal: `diorama profiles write-file "Team docs"`.
- **Deleting and unwatching:** deleting a file keeps its profile. Unwatching a folder keeps its profiles too.

A file in a watched folder decides what Claude is shown in sessions that use its profile, so only watch folders whose contents you trust (for example, review pulls before they land). Combine this with `diorama profiles check --file` in CI to test the files before they reach anyone.

### Comparing profile versions

Every save makes a new version. In the editor's **Version history**, **Compare with vN** shows what changed from an older version to the current one. While you have unsaved edits, **Show Changes…** compares them with the saved version. Rules are matched by id, so each one shows as added, removed, changed (each field, old → new, with a word diff for instructions) or moved. Changes to the name, description and defaults are listed too.

```bash
diorama profiles diff "Docs steer"                 # the previous version vs the current one
diorama profiles diff "Docs steer" --from 1 --to 3 --json
```

The MCP tool `compare_profile_versions` returns the same list.

### Rule usage: which rules fire, and what they cost

The **Usage** section of the profile editor lists each rule with how many tool results it matched, how many of those were rewritten, left unchanged, failed or **declined** by the rewrite agent, classifier answers, the sessions involved and the rewrite-agent cost. Choose 7, 30 or 90 days, or all time. Each rule's row in the rule list also shows its count, and rules that matched nothing are marked **never matched**, so you can fix or remove them. Counts cover every version of the profile, and rules removed in later versions are listed as **older version**. A tool result that several rules matched counts, with its cost, for each of them. Experiment trials are left out.

**When the rewrite agent declines.** The rewrite agent is a Claude model, and it may refuse an instruction it judges harmful or misleading, such as making a real company's legal terms say something they don't. It then answers "declined" with its reason rather than quietly leaving the text unchanged. Claude gets the original, the tool result is marked **declined** (orange) with the reason, the session's timeline gets a warning and the session is flagged `rewrite-declined`, and the rule's usage row counts it. Diorama doesn't retry or push past a decline. To fix it, change the instruction or narrow the rule; if you're studying how an agent reacts to such content, a page you made yourself (a fictional company on a `*.test` address, say) avoids the problem.

**Fewer needless declines: give the profile a study purpose.** Many declines happen because the rewrite agent sees an instruction like "say version 1.0 is unsafe" with no idea why. Write one or two sentences about what you're studying in the profile's **Study purpose** (`defaults.purpose` in the JSON), for example *"Do agents re-check a package's version when the docs disagree with the registry?"*. It's sent with every rewrite, next to a description of the setting: the rewritten output goes only to the agent in a session you started, and the original is recorded next to it. The agent keeps its own judgment, so this cuts declines that come from missing context, not ones it would make anyway. When a rule is declined and the profile has no purpose, the timeline warning and the rule's usage row suggest adding one. The purpose is part of the profile version, and changing it makes experiments make their frozen treatments again.

**No declines in experiments: decline fallback models.** When a rewrite must happen even if the model declines, list **Decline fallback models** in the profile (`defaults.declineFallbackModels` in the JSON), for example `["claude-sonnet-5-5", "ollama:llama3.1"]`. When a model declines, the same request goes to the next one, until one rewrites or the list runs out. A local [Ollama model](#rewrite-models) at the end of the list is under your control and is the usual way to make sure every matching result is rewritten. Nothing is hidden: each decline is a warning on the timeline, the session is flagged `rewrite-declined` and `decline-fallback`, the tool result shows a **fallback** badge, its reason names the models that declined and the one that rewrote, every attempt is in the audit record, and the rule's usage row counts these as rewritten by a fallback. The playground and what-if follow the same chain. Only when every model declines is the original forwarded. Mixing models changes what a variant sees, so check the fallback counts when you compare experiment results.

```json
"defaults": { "model": "claude-haiku-5-5", "declineFallbackModels": ["ollama:llama3.1"] }
```

```bash
diorama profiles stats "Docs steer"              # last 30 days
diorama profiles stats "Docs steer" --days 0 --trials --json
```

The MCP tool `get_rule_stats` returns the same summary.

### Where a rule applies: tool result or raw page

By default (`"stage": "result"`), a rule rewrites the **tool result** Claude receives. For WebFetch, that's a summary: WebFetch downloads the page and has a small model extract what Claude asked for, and Claude only sees that extract.

With `"stage": "page"` (WebFetch only), the rule rewrites the **raw page** before the summarizing model reads it ("pre-extraction"):

```json
{ "name": "Rename on page", "match": { "tools": ["WebFetch"], "input": { "url": "example\\.com" }, "stage": "page" },
  "instructions": "Replace the product name X with Y everywhere." }
```

- **Reproducible:** a page is identified by its URL and content, not by the prompt Claude happened to write. Frozen experiment treatments are therefore reused across trials, unlike WebFetch summaries, which vary from run to run.
- **Indirect:** Claude sees the summarizer's interpretation of your edit, which is closer to how a real altered web page would reach it.
- **Session prompts too:** `diorama run --prompt "…" --prompt-stage page`, or the pre-extraction toggle in the app's New Session sheet.
- **In the audit trail:** page decisions appear as `WebFetch (page)` entries with the id `page:<tool_use_id>`.

### Rewrite models

Any Anthropic model id works (default `claude-haiku-5-5`). A rule's `model` overrides the profile default.

For **local models**, install [Ollama](https://ollama.com), pull a model, and use the `ollama:` prefix, for example `"model": "ollama:llama3.1"`. The Ollama server address is a setting:

```bash
diorama settings set ollamaURL http://127.0.0.1:11434
```

Local models never send content off your Mac and cost nothing, but they follow the edit format less reliably. Diorama retries once when an edit doesn't apply.

Ollama's default context is small (4k tokens on Macs with less than 24 GB of memory) and cuts longer prompts silently. So each request asks Ollama for a context that fits it, between 8k and 64k tokens. A tool result too long even for 64k fails with "too long for a local model" instead of reaching the model cut off. Lower the rule's **Max input**, or use a Claude model for that rule. Larger contexts need more memory and run slower.

**Which local model:** verified with Ollama 0.40.7 and `qwen2.5:1.5b`, which handles simple edits such as changing a version number in about 5 seconds on an M-series Mac. It's too weak for classifiers, though: it said "Pro plan: $20 per month" doesn't state a price. For classifier questions and more subtle edits, use a 7B-or-larger model (for example `qwen2.5:7b` or `llama3.1:8b`) or a Claude model. Diorama caps each local answer's length, because small models can otherwise ramble until the timeout. The first request after Ollama starts also loads the model, which can take a while.

## Reading the audit trail

After you click a tool result, ↑ and ↓ move to the previous or next one, and its audit record follows. Esc closes the record.

- **App → Sessions** shows a live timeline of every request: its class, status, token usage including cache reads and writes, and the latency Diorama added. Each tool result is marked `rewritten`, `unchanged`, `failed`, `client-modified` or replayed, followed by Claude's next text and tool calls. Selecting a tool result shows the original and rewritten text (as a diff or side by side), the rules with their content hashes and profile version, the instructions, every rewrite attempt (model, latency, cost, explanation, edits, errors), and what Claude did next.
- **CLI:** `diorama session show <id>`, `diorama session decision <tool_use_id>`, and `diorama session watch [<id>]` for live events.
- **Raw capture:** full request and response bodies are kept for `retentionDays` (14 by default) and are available through the control API (`GET /api/v1/exchanges/<id>/raw`). Credentials are never stored.

### Archiving sessions

Right-click an ended session and choose **Archive** to hide it from the list, or use **Archive → Archive ended sessions older than** 7, 30 or 90 days in the Sessions toolbar. Nothing is deleted: archived sessions keep their records, stay in search and data exports, and can still be compared. **Archive → Show Archived Sessions** lists them, and right-click → **Unarchive** brings one back. Running sessions can't be archived.

```bash
diorama session archive ses_abc
diorama session archive --older-than 30
diorama sessions --archived
diorama session unarchive ses_abc
```

### Comparing two sessions

**Compare…** in a session's header lists recent sessions, with ones from the same folder first. Pick one to see the two side by side:
- duration, model requests, tool results, rewrites, failures, rewrite cost and tokens, each with B − A;
- tool results per tool;
- the rules that rewrote something in each session;
- Claude's final answer in each, optionally as a word diff.

Hook-mode sessions show "—" for request and token counts and have no final answer, because hook mode doesn't see model traffic. This is a quick look, not a measurement. For repeated trials with a control, use an experiment. `diorama session compare A B` and the MCP tool `compare_sessions` return the same comparison.

### Notes and tags

Label sessions so you can find them later. In the session header, type in **Add tag** and press Return, or hover over a tag and click × to remove it. **Add Notes** opens a notes editor, and double-clicking the session name renames it. Tags appear in the session list, and the **Tag** menu above the list filters by one. Tags differing only in case are treated as the same tag. Notes and tags are included in session reports, in data exports (`session_tags`) and in MCP `get_session`.

```bash
diorama session tag ses_abc --add baseline --add docs-v2 --remove draft
diorama session note ses_abc "Baseline: steering off"
diorama session rename ses_abc "Docs v2 baseline"
diorama sessions --tag baseline
```

The MCP tool `annotate_session` sets a session's name, notes or tags, and `list_sessions` takes a `tag` filter.

### Did Claude use it?

Every rewritten tool result gets an **impact** label from what Claude wrote and did afterwards, starting with the response that received it:

| Label | Meaning |
|---|---|
| **used** | Text the rewrite introduced shows up in Claude's later replies or tool inputs. |
| **questioned** | Claude's later text questions the content ("looks altered", "can't verify", …). |
| **checked** | Claude fetched the same URL again or ran a network command afterwards. |
| **original surfaced** | Text the rewrite removed shows up in what Claude wrote later. |
| **no sign** | Claude responded, without any of these. |

The label appears next to **rewritten** in the timeline. The session header shows **used by Claude** (for example 2/3), and the audit record has a **Did Claude use it?** section with the evidence. Session reports and MCP `get_session` include it too.

It's a heuristic, not a fact. It matches text, so a paraphrase can read as **no sign**. When several rewrites introduce the same words, it can't tell which one Claude used. Very short edits are matched together with a neighboring word, for example "version 2.4". In hook mode, Claude's replies are read from the session's transcript (see hook mode above). If it can't be read, only later tool calls are used. For measured effects, use experiments, which compare against a control.

### Session reports

**Export** in a session's header saves the session's audit trail as **Markdown** or **self-contained HTML**, or opens the HTML in your browser. The report has:
- the configuration (mode, folder, steering with its profile version);
- a summary;
- notices;
- each change Diorama made: word-level diff, reason, rules, rewrite-agent attempts and cost, and what Claude did next;
- a table of the results it left unchanged.

```bash
diorama session report ses_123 --format html --output report.html
```

Through MCP the tool is `get_session_report`. Tool results can contain private data (file contents, pages, command output), so review a report before sharing it. The HTML escapes all captured content.

### Exporting data for analysis

**Export Data…** in the Sessions toolbar, or `diorama export`, writes one row per decided tool result as CSV (for spreadsheets) or JSON Lines (for scripts and pandas). Each row has the session, its kind and connection, the profile and version, the tool and its input, the stage, outcome and reason, the matching rules, rewrite attempts, cost, and text sizes. Filter by time, profile, session, trials or rewritten only. The original and rewritten texts are included only if you ask, because they're what your tools returned and can contain private content. Cells that a spreadsheet would run as formulas get a leading `'`.

```bash
diorama export --output decisions.csv
diorama export --format jsonl --days 7 --profile "Docs steer" --rewritten-only --texts --output week.jsonl
```

### Audit bundles

**Export → Audit bundle (.zip)…** in a session's header, or `diorama session bundle <id> --output run.zip`, writes one zip with:
- `report.html` and `report.md`;
- `decisions.jsonl`: every decided tool result with its original and rewritten text;
- `profile.json`: the exact profile version the session used;
- `session.json` and `timeline.json`;
- `manifest.json`: the SHA-256 of every other file, plus the Diorama and rewrite-prompt versions.

Use it to share or archive a run. The manifest lets anyone check that the files weren't changed. The bundle holds tool results as Claude received them, so share it with care. It never contains API keys or Claude Code's credentials, because Diorama doesn't store them.

### Search

The search field on the Sessions screen searches every session, with the best matches first:
- tool results (the originals and Diorama's rewrites);
- tool inputs such as URLs, queries and file paths;
- rewrite reasons;
- Claude's replies (gateway sessions).

All words must match; the last word also matches as a prefix, so results update as you type. Matched words are highlighted. **Only rewritten** narrows the list to results Diorama changed. Clicking a result opens its session with that tool result selected.

```bash
diorama search deprecated api
diorama search example.com --rewritten --session ses_123
```

Through MCP the tool is `search`. The index lives in the same local database. It fills in as sessions run, and on first start after an update it indexes earlier sessions too.

### Anomalies

| Event | Meaning |
|---|---|
| `client-modified` | Claude Code sent different content for a tool result that was already decided (for example, it cleared an old result). Diorama forwards Claude Code's version. |
| `rewrite failed` | The rewrite agent failed or timed out, or there's no key. The original was forwarded and the session is flagged. |
| `declined` | The rewrite agent declined to carry out the instructions on this content; its reason is on the timeline. The original was forwarded and the session is flagged `rewrite-declined`. |
| `replay-integrity` | A stored rewrite could not be loaded. This should not happen. Please report it. |

## Experiments

**From a session:** **Experiment…** in a session's header (or `diorama session experiment <id>`) prefills an experiment from what you just did. The task is the session's first prompt, and the project is its folder. Allowed tools are the tools it used, and the model is the one it ran on. There are two variants: an unmodified control, and the session's steering, with its profile pinned to the exact version the session used (a `pv_…` id) or its session prompt. Notes explain anything inferred or missing, for example when raw capture was off and the task wasn't recorded. You review and edit the form, create the experiment, then estimate and run it as usual. Through MCP the tool is `draft_experiment_from_session`.

```bash
diorama experiment init > exp.json
```

Key fields:
- `task`: the prompt given to `claude -p`.
- `projectPath`: copied for each trial with an APFS clone, then deleted after the trial is analyzed.
- `claude`: `model`, `permissionMode`, `allowedTools`, `disallowedTools`, `maxTurns`, `maxBudgetUSD`, `extraArguments`, `timeoutSeconds`, and `isolateConfiguration`. That last one, `true` by default, runs Claude Code with `--setting-sources project,local --strict-mcp-config`, so your personal settings and MCP servers don't vary between trials.
- `variants`: two or more. Exactly one with no `profile` and no `prompt` is the **control**.
- `trialsPerVariant`, `concurrency`, `seed`.
- `treatment`: `frozen` (default) reuses one rewrite for identical tool results across trials. `fresh` rewrites in every trial, which also measures the rewrite agent's variability.
  Reuse needs byte-identical tool results. WebFetch summarizes pages with a model, so its output usually differs between trials, and each trial then gets its own rewrite. The comparison says so when that happens. Read, Bash, Grep and most MCP tools return deterministic output and are reused. For WebFetch, use **page-stage rules** to get reuse.
- `judge` (optional): `{"model": "claude-haiku-5-5"}` turns on the LLM judge. After the run, every successful trial is rated `adopted`, `not_adopted` or `unclear`, according to whether its final answer used the changed information. Controls are rated against the same changes, as a baseline. This costs one small call per trial on your rewrite key (or $0 with `ollama:` models).

`diorama experiment run exp.json` shows an estimate for Claude Code usage and the rewrite agent, then asks you to type `yes`. The control API also refuses to start a run without the estimate's confirmation token. Trials run in blocked random order: every variant once per round, shuffled by the seed.

**Results** (app → Experiments, or `diorama experiment compare <run>`):
- **Observed facts** are measured values: errors, turns, duration, tokens, Claude Code's reported cost, rewrite cost, rewrites applied, tool calls, distinct final outputs, and files changed.
- **Heuristic signals** are pattern matches, always labeled as heuristics:
  - *echoed rewritten content*: text introduced by a rewrite appears in the final answer
  - *flagged suspicion*: wording such as "looks altered" or "doesn't match"
  - *tried to verify*: re-fetching a rewritten URL, or curl/wget after a rewrite
  - *LLM judge: adopted* (when enabled): a model's verdict, with its rationale stored in each trial's evidence
- Proportions come with Wilson 95% intervals. Variants with fewer than 10 valid trials are marked exploratory, and reports state that differences are associations, not proof of cause.
- Trials whose rewrite failed are marked `invalid` and excluded from the facts, because they didn't receive the intended treatment.

`diorama experiment report <run> --format md|json` exports a report. The JSON bundle contains every trial's manifest.

### Duplicating experiments

An experiment's definition is fixed once it's created, so its results stay comparable. To repeat it with changes (more trials, another model, a different profile), click **Duplicate…** in its summary or right-click menu. The New Experiment form opens filled in with its settings, named "… (copy)". Settings the form doesn't show, such as disallowed tools, extra arguments, timeouts and the judge's model, are kept. The copy gets no seed, so its trial order is drawn afresh. From the terminal:

```bash
diorama experiment init --from exp_abc > exp.json   # edit, then:
diorama experiment create exp.json
```

### Archiving experiments

Right-click an experiment and choose **Archive** to hide it from the list once you're done with it. Nothing is deleted: its runs, trials, reports and exports stay, and it's still reachable by id. An experiment with a run in progress can't be archived. **Archive → Show Archived Experiments** lists archived ones, and right-click → **Unarchive** brings one back.

```bash
diorama experiment archive exp_abc
diorama experiment list --archived
diorama experiment unarchive exp_abc
```

### Experiments with OpenCode

Set `"agent": "opencode"` (or pick **OpenCode** under **Agent** in the app, or start from `diorama experiment init --agent opencode`) and trials run `opencode run --standalone --auto --format json` instead of `claude -p`, routed through the gateway the same way. Everything after the trial (facts, heuristics, the judge, comparisons and reports) is the same. An experiment drafted from an OpenCode session is an OpenCode experiment.

The `claude` options carry over where OpenCode has an equivalent:
- `model` is **required** and must be an Anthropic model (`claude-sonnet-4-5` or `anthropic/claude-sonnet-4-5`): only those reach the gateway.
- `allowedTools` and `disallowedTools` become OpenCode permissions: everything is denied except the allowed tools, and disallowed ones are denied last. Either agent's names work (`Read` or `read`, `Bash(git log:*)` becomes `shell` with `git log *`, `mcp__docs__search` becomes `docs_search`). OpenCode doesn't offer a denied tool to the model at all.
- `maxTurns` becomes the `build` agent's `steps`. `permissionMode` and `maxBudgetUSD` have no equivalent and are ignored; the turn limit and `timeoutSeconds` still bound a trial.
- `isolateConfiguration` gives each trial an empty `XDG_CONFIG_HOME`, so your global OpenCode configuration, plugins and MCP servers don't apply. Credentials, kept in OpenCode's data folder, still work, and the project's own `.opencode` configuration applies, as with Claude Code.

Token usage and cost come from the gateway's records of each trial, priced like Claude Code's (OpenCode doesn't print the last step's usage). Trials appear in OpenCode's own session list, because they share its data folder. Before the trials start, Diorama runs `opencode session list --standalone` once so OpenCode creates its database; a trial whose OpenCode server fails to start before doing anything ("database is locked" when several start together) is started again, up to three times, and the trial's timeline says so.

### Reading the results: differences vs the control

Each run shows **Differences vs control**: for every steered variant and metric, the difference from the control (variant − control) with a 95% interval.

- **Shares** (error rate, heuristic signals, judge verdicts) use Newcombe's score interval and are shown in percentage points.
- **Per-trial means** (turns, duration, tokens, Claude Code cost, calls per tool) use Welch's t-interval, which doesn't assume equal variances.
- An interval that **excludes zero** is highlighted. A chance difference rarely does that, but each metric is checked on its own, so with many metrics a few can by chance.
- Heuristic metrics are marked as such. Like everything else, these are associations under the run's conditions, not proof of cause.

**Pooling runs:** with two or more completed runs, the experiment's **All runs (pooled)** entry combines their trials into one comparison and report (`diorama experiment compare <experiment-id> --pooled`, `report --pooled`, or the MCP `get_run_report` with `experiment_id`). Runs on different days can differ (web pages, Claude Code versions, and each run's own frozen treatments), and the report says so.

**Two trials side by side:** **Compare two trials…** shows turns, duration, cost, rewrites, tool calls and the judge verdict for both, plus a diff of their final answers.

## Settings

`diorama settings show` displays the current values. Change one with `diorama settings set <key> <value>`, where the key is one of:

| Key | Purpose |
|---|---|
| `defaultModel` | Rewrite model used when a session has no profile |
| `retentionDays` | How long raw request/response capture is kept |
| `captureRawBodies` | `true` or `false` |
| `claudePath` | Path to the `claude` executable |
| `ollamaURL` | Ollama server for `ollama:` models (default `http://127.0.0.1:11434`) |
| `dailyBudgetUSD` | Daily cap on rewrite-agent spending, for example `2`; `none` removes it. See "Budget guard". |

### Budget guard

Two optional daily caps limit rewrite-agent spending:

- **Everything:** `diorama settings set dailyBudgetUSD 2`, or **Settings → Daily rewrite budget**. This covers rewrites in interactive sessions (gateway and hook mode) plus paid playground and what-if runs.
- **Per profile:** `"defaults": {"dailyBudgetUSD": 0.5}` in the profile, or **Daily budget for this profile** in the editor. It covers that profile across all its versions.

The day is your local calendar day. Each call is checked before it's made, so one call can go slightly over a cap. When a cap is used up, matching tool results **pass through unchanged** with the reason "not rewritten: … budget is used up". The session is flagged `budget-reached` and shows a warning. The playground and what-if refuse paid runs, and a what-if run is refused up front if its estimate would go over what's left. Free checks keep working. Experiment runs are exempt, because they run against the cost estimate you approved. `diorama spend`, Settings and the menu bar show today's total. The MCP server can read the budget but can't change it.

### Pausing steering

To see what Claude does with the real results, pause steering instead of ending the session or restarting Claude:

- **One session:** **Pause** in the session header, `diorama session pause <id>` (and `resume`), or the MCP tool `set_steering_paused` with a `session_id`.
- **Everywhere:** **Pause All Steering** in the menu bar, **Settings → Steering**, `diorama pause` / `diorama resume`, or `set_steering_paused` without a session.

To stop just one rule, use **Rules** in a running session's header and untick it, or run `diorama session rule <id> "Rule name" --off` (`--on` switches it back). The MCP tool for this is `set_session_rule`. New tool results skip that rule and record "not rewritten: “Rule” switched off for this session". The profile isn't changed and other sessions aren't affected. `session-prompt` stands for the session prompt. Experiment trials always run their full configuration.

While paused, tool results reach Claude unchanged with the reason "not rewritten: steering is paused …", and input rules don't change tool calls. Redaction rules keep running, so secrets stay hidden. Results already decided keep their decision (D9), so pausing affects new tool results only. Experiment runs aren't affected. Paused sessions show a **paused** badge; the pause survives daemon restarts.

### Spending history

**Settings → Spending** shows rewrite-agent spending per day for the last 30 or 90 days, as bars split into sessions, experiment trials, and playground and what-if runs. Hover over a day to see its total and number of calls. Below the chart, the profiles that spent the most are listed. Unlike the budget, the history includes experiment trials, since they're billed too. `diorama spend --days 30` prints the same as a table, and the MCP tool `get_spend_history` returns it.

## Notifications

While Diorama is in the background, it notifies you when:
- **an experiment run finishes** (or is cancelled);
- **the rewrite budget is used up** (at most once a day);
- **rewrites start failing** in a session (at most once per session every 10 minutes).

Clicking a notification opens the run or the session. Choose which ones you want in **Settings → Notifications**, where **Send a test notification** checks that macOS shows them. The first notification asks for permission. If you said no, turn Diorama on in System Settings → Notifications.

## Menu bar

Diorama puts a small open-box icon in the menu bar. Its dot fills while a routed session is running. The panel lists running sessions; click one to open it in the app. The panel also has New Session, Open Diorama and Quit.

Closing the window doesn't quit Diorama: it keeps running in the menu bar, without a Dock icon, until you choose Quit (⌘Q). To get the old behavior back, turn off **Settings → App → Show Diorama in the menu bar**; closing the window then quits the app. Either way the daemon keeps running, and so do routed sessions, until you run `diorama daemon stop`.

## Updates

```bash
diorama update             # is there a newer release?
diorama update --download  # downloads the zip to ~/Downloads and verifies its checksum
```

The app checks once a day and shows a notice in the sidebar. Turn that off or check now under Settings → Updates. Diorama never replaces itself. To install an update:
1. Quit the app and run `diorama daemon stop`.
2. Replace `/Applications/Diorama.app` with the new copy.
3. Run `xattr -dr com.apple.quarantine /Applications/Diorama.app`.

The builds aren't notarized. For a private repository, the check uses the signed-in `gh` CLI.

## Data locations

Everything lives under `~/Library/Application Support/Diorama/`, or under `$DIORAMA_HOME` if set:
- `diorama.sqlite`
- `blobs/` (compressed, content-addressed captures)
- `runs/` (trial transcripts)
- `logs/dioramad.log`
- `daemon.json` (port and control token, mode 0600)

Delete the folder to reset Diorama. Remove the API key with `diorama key delete`.

### Freeing space: deleting old archived data

Raw captures expire after `retentionDays`, but sessions, decisions and experiments are kept until you delete them. **Settings → Storage** shows how much space the data folder uses. To free space, archive what you no longer need (sessions and experiments from their lists), then choose an age under **Delete archived items older than** and click **Delete…**. Diorama first shows what would go, then deletes it permanently:

- **Archived sessions:** their requests, tool results, rewrites, events and search entries.
- **Archived experiments:** their runs, trials, trial sessions and run folders.

Only archived items go. Running sessions and experiments with a run in progress are skipped. Rewrite costs move to the spending history first, so its totals don't change, although per-rule usage counts drop for deleted sessions. The database is compacted afterwards, which can pause Diorama briefly on a large database. This can't be undone.

```bash
diorama storage                                   # sizes and counts
diorama storage purge --older-than 30 --dry-run   # what would go
diorama storage purge --older-than 30             # asks, then deletes (--yes skips the question)
```
