<p align="center">
  <img src="docs/assets/icon-256.png" alt="HIVE's Harness app icon" width="112" height="112">
</p>

[English](README.en.md) | [中文](README.md)

<h1 align="center">HIVE's Harness</h1>

<p align="center">
  <strong>A local-first, auditable native Swift macOS agent.</strong><br>
  Model configuration and keys, memory, run ledgers and artifacts stay on this Mac. From conversation and planning to controlled execution, every step leaves evidence you can inspect.
</p>

<p align="center">
  <a href="https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1"><img src="https://img.shields.io/badge/release-v0.1.0--beta.1-f59e0b?style=flat-square" alt="Release: v0.1.0-beta.1"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-1f2937?style=flat-square&amp;logo=apple&amp;logoColor=white" alt="Platform: macOS 14+">
  <img src="https://img.shields.io/badge/language-Swift-F05138?style=flat-square&amp;logo=swift&amp;logoColor=white" alt="Language: Swift">
  <img src="https://img.shields.io/badge/tests-408%20tests%20%2F%2083%20suites-2ea44f?style=flat-square" alt="Tests: 408 tests in 83 suites">
  <img src="https://img.shields.io/badge/privacy-local--first-0b7285?style=flat-square" alt="Privacy: local-first">
  <img src="https://img.shields.io/badge/license-GPL--3.0-3b82f6?style=flat-square" alt="License: GPL-3.0">
</p>

<p align="center">
  <a href="https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html">HTML Help (English)</a> ｜
  <a href="https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html">HTML 帮助（中文）</a>
</p>

> [!NOTE]
> **First public Beta `v0.1.0-beta.1`.** M1 “trusted coding loop” (N1–N5) and M2 “automation and observability” (N6–N12) are delivered, together with UX-1, OBS-1 and COST-2. The local baseline is **408 tests in 83 suites passed**. Beta interfaces, configuration formats and UI may still change; high-risk capabilities are off by default. Try HIVE in a separate workspace first and read [Known limitations (Beta)](#known-limitations-beta).

**HIVE's Harness** is a local agent workbench that runs natively on macOS: multi-model chat, tool calls, a workspace command sandbox, task plans, parallel worktree teams, long-term memory, private evaluation and run auditing all live in one Swift app. It does not hand data or keys to the cloud by default, and it does not open host execution by default — high-risk capabilities must be enabled explicitly in Settings and remain subject to approval, policy and sandboxing.

The project began as the Python [ShizukuAgent](https://github.com/windbreake/ShizukuAgent); this repository is a native Swift rewrite with the internal code name `HiveHarness`.

## Why HIVE

- **Local-first, not cloud-first.** Conversations, memory, run ledgers, artifact snapshots and the cost ledger stay on this Mac; API keys go to macOS Keychain. Ollama local models are supported alongside OpenAI-compatible, Responses and Anthropic Messages protocols.
- **Auditable, not a black box.** Every run records model, tool, approval, diagnostic and cost events, with replay, a Context Bill source breakdown and OTLP / JSONL trace export. Cost has its own ledger and CI gate.
- **Controlled execution by design.** Three work modes, approval leases, a workspace command sandbox (Seatbelt + policy allowlist), a controlled browser, SSRF / DNS pinning and a taint egress guard. High-risk capabilities are off by default.
- **Built for long tasks and a coding loop.** A forecast task panel, file-level Checkpoint / Rewind, Git / PR workflows, repository maps with SourceKit-LSP diagnostics, an artifact ledger and worktree-based parallel Agent teams.
- **Open extension, deliberately bounded.** MCP, Skills self-evolution and version rollback, 43 built-in plugin cards with GitHub / ModelScope sources, and a declarative plugin workshop. HIVE does not execute third-party plugin code, keeping the extension boundary reviewable.

## Screenshots

| Screenshot | Description |
|:---:|---|
| ![Chat workspace](docs/assets/screenshots/01-chat.png) | **Chat workspace**: streaming replies, tool-call trace, reasoning effort and the bottom usage bar. |
| ![Task entry and popover board](docs/assets/screenshots/02-task-capsule.png) | **Task entry**: the Header “Tasks” button shows completion progress when work exists; clicking opens a compact 336 pt popover board that scrolls when there are many tasks. |
| ![Forecast task board](docs/assets/screenshots/03-task-board.png) | **Task board**: tasks grouped into This round / Next round / Later; cancelled items hidden; low-frequency actions live in the More menu; Agent writes use revision merging. |
| ![Model settings](docs/assets/screenshots/04-models.png) | **Model settings**: multiple providers and protocols, Keychain API keys and local Ollama discovery. |
| ![Team panel](docs/assets/screenshots/05-team.png) | **Team panel**: worktree-based parallel Agent tasks with branches, state, review and merge. |
| ![Cost panel](docs/assets/screenshots/06-cost.png) | **Cost panel**: period budget, per-model breakdown, unpriced warning and recent records. |
| ![First-run onboarding](docs/assets/screenshots/07-onboarding.png) | **First-run onboarding**: three steps — feature overview → optional local account → Terms / Privacy confirmation; the local account can be skipped. |
| ![Local account](docs/assets/screenshots/08-local-account.png) | **Local account (this Mac)**: display name plus a non-sensitive settings snapshot; recoverable after reinstall; API keys are not included. |
| ![Tools settings](docs/assets/screenshots/09-tools.png) | **Tools**: six local utility switches plus optional, off-by-default online enhancements (Jina / Tavily). |
| ![English UI](docs/assets/screenshots/12-chat-en.png) | **English (default)**: choose English or 中文 in onboarding; the main UI, task board, settings navigation, tools, local account and Help entry are bilingual. |
| ![HTML Help](docs/assets/screenshots/13-help-en.png) | **Help and documentation**: concise built-in help, a full HTML manual entry and topic deep links; the `?` beside settings jumps to the matching HTML anchor. |
| ![HTML help in Safari](docs/assets/screenshots/15-html-help.png) | **Bundled HTML help (tested in Safari)**: offline, fully styled with images/video; `?` deep-links to `index.html#tools` via a same-directory anchor page. |
| ![Collapsed sidebar](docs/assets/screenshots/14-sidebar-collapsed.png) | **Collapsed sidebar**: session icons hide the default arrow; the bottom avatar and the 40×36 icons share one centre line (alignment fix). |

> Captures 01–09 and the demo video come from an isolated QA build made before the English rollout; some labels are Chinese. Captures 12–14 show the English Beta UI. All show the same product flows.

## Demo video

[![HIVE's Harness Beta demo video](docs/assets/media/hive-beta-demo-poster.png)](docs/assets/media/hive-beta-demo.mp4)

<video controls poster="docs/assets/media/hive-beta-demo-poster.png" width="100%">
  <source src="docs/assets/media/hive-beta-demo.mp4" type="video/mp4">
</video>

If the embedded video does not render, [open or download the demo (MP4)](docs/assets/media/hive-beta-demo.mp4). The silent 17.7 s / 1600 × 900 tour reflects the Beta build; use the text and linked documentation for exact behaviour.

## Core features

For the full feature list, status and per-module boundaries, see **[docs/FEATURES.md](docs/FEATURES.md)**. The main Beta capabilities are grouped below.

### First run, local account, language and tools

- **Three-step onboarding**: feature overview → recommended but **skippable** local account → Terms / Privacy confirmation (must be ticked). The local account is not a cloud account — no password, email or phone number, no network — and stores only a display name and a non-sensitive settings snapshot at `~/Documents/HiveHarness/.hive/local-account/account.json`. Reinstalling can restore it in one step. **API keys never enter the snapshot** and stay in Keychain. See [USER_GUIDE §16](docs/USER_GUIDE.md#onboarding-local).
- **Full English / 中文 UI — English by default**: choose English or 中文 in onboarding; change it later under **Settings → Appearance → Language**. Switching applies immediately without a restart. **Every app surface is localized**: all settings pages (Appearance/theme, Models, Agent, Cost, Team, Developer options, …), security/work-mode control, model picker, approvals, task board, menus, placeholders, errors and tooltips. Exceptions are model-instruction content (bodies of bundled personas), third-party marketplace data and user/model-generated content. READMEs and HTML help have EN ↔ 中文 switches.
- **Tool settings (Common → Tools)**: six new local utilities (`calc`, `json_query`, `datetime`, `hash_text`, `diff_text`, `regex`) with a master switch, per-tool switches and relevance-aware exposure.
- **Optional online enhancements (off by default)**: `web_extract` (Jina Reader can run without a key / Tavily needs one) and `online_search` (Tavily). Keys are stored per provider in Keychain; only the official fixed HTTPS endpoints are used; external-execution approval and taint re-approval apply. Read the privacy notice before enabling. Research and limits: [TOOLS_RESEARCH.md](docs/TOOLS_RESEARCH.md).
- **Settings**: Developer options are collapsed by default; **Local account** manages create / restore / rename / delete. The collapsed-sidebar alignment fix hides the session menu's default arrow and keeps 40×36 icons on one centre line, including the bottom avatar.
- **HTML help and `?` deep links**: `docs/help/{en,zh}/index.html` ships offline with the app and is mirrored on GitHub Pages. **Settings → Help** offers “Open full help” and topic links; the `?` beside Tools, Online tools, Local account, Language, Appearance, Models, Team, Cost and onboarding jumps to the matching anchor (for example `#online-tools`, `#team`, `#limitations`).

### Chat and interaction

- Streaming replies, multiple sessions, branching, undo, SSE and tool-call traces; Markdown, copyable code blocks, pipe tables and attachment cards.
- `ask_user` active clarification: genuinely pauses the tool loop; a 2–4 question wizard with recommendations, optional free text and a skip action; Off / Balanced / Active preference.
- Adaptive context and Context Bill: matched to the model window, with a source breakdown for the latest request; the bottom status bar shows tokens, cache hits, model rounds and tool calls.
- Turn rail, resizable sidebar (200–360 pt), session rename / archive / restore / delete; an empty session is persisted only after its first message is sent.
- Artifact preview: HTML in WKWebView; PDF / Office / images in QuickLook; text and code in a built-in viewer. Open in the right sidebar, a separate window or the system default app.

### Agent tools and controlled execution

- Built-in tools cover file read/write and precise edit, `glob` / `grep`, PDF, Microsoft Office, web search, task plans, memory, skills, subagents and MCP.
- Three work modes (Chat read-only / Safety writes inside the workspace / Full control) with approval leases and an approval event ledger. External writes and external execution need explicit approval.
- `run_command` runs allowlisted `.hive/policy.json` commands in a macOS Seatbelt sandbox: network denied by default, credential paths denied, out-of-workspace writes refused. `shell` is available only in Full control.
- Project-rule layers (`HIVE.md`, `AGENTS.md`, `CLAUDE.md`, `.hive/rules/`) with a repository map / symbol search; real SourceKit-LSP diagnostics feed back after Swift writes.
- File-level Checkpoint / Rewind and Git / PR workflows: workspace text is snapshotted per round; run logs show line-level diffs and can restore a single file or the whole round (conflicts are refused by default). Branch, stage, commit, worktree, push and PR are all approved and audited; HIVE never force-pushes and never commits or pushes automatically.
- Controlled browser (Chrome headless + CDP): domain allowlist, per-action approval, Fetch interception of every request, isolated profiles, downloads forbidden, declarative multi-step interaction.

### Tasks and teams

- Forecast task board: the Agent uses `todowrite` for This round / Next round / Later; users can edit live, set priority, move up/down, batch-operate and merge by revision.
- UX-1 task entry: the Header **Tasks** button shows done/total progress when unfinished (or still-running) tasks exist; it opens a 336 pt popover board that scrolls above two visible tasks. With no work, or when all work is complete and idle, only a light entry remains.
- Subagents and background tasks: one read-only subagent, a 2–4 parallel read-only cluster, or background long-running tasks. After restart, unfinished tasks are marked interrupted and can be retried manually; they do not resume and spend API budget on their own.
- Worktree parallel team: each task has an independent worktree / branch, concurrency 2–4, pause / resume / cancel, a soft budget, auto-commit, pre-merge review and conflict policies, and writeback to TaskPlan.
- Artifact ledger and Handoff Capsule: artifacts are versioned by hash / blob and can be restored; DSH-compatible Capsules can be exported and imported with `hive capsule`.

### Models and cost

- Multiple providers, model fallback and a model management UI; three API protocols: Chat Completions (default), Responses and Anthropic Messages.
- Local Ollama auto-discovery and one-click connect-and-prefer; local and cloud models switch in the same panel; context windows are automatic or manually overridden.
- Five reasoning-effort levels (Off / Low / Medium / High / Max) mapped to real request fields such as DeepSeek `thinking` / `reasoning_effort`; stable-prefix and cache-aware token accounting.
- Cost Governor: local price table, JSONL ledger, daily / monthly / total reports, a pre-run budget gate and in-run pause when over budget; COST-2 can optionally switch to a fallback model once, with actual accumulated cost recorded.
- Eval 2.0: real reruns, pass@k / pass^k, A/B model comparison, an LLM judge, failure→regression cases and CI gates; OBS-1 adds the `hive cost report | gate` cost gate.

### Knowledge and memory

- Memory v2: automatic captures enter a pending-review inbox first; accept or ignore, normalised de-duplication, and auditable source, confidence and retrieval count.
- Hybrid retrieval: FTS5 trigram lexical matches + character-vector cosine + confidence / time-decay / usage weighting; `search_memory` supports paging; injection receipts go into the Context Bill.
- Memories can be archived, restored or deleted; unreviewed automatic memories archive after 30 days; deleting a session cleans up its unreviewed memories while active / manual / archived memories remain.
- Project rules override by directory proximity; `repo_map` / `symbol_search` provide an incremental repository map and symbol lookup; Context Bill breaks down system prompt, memory, skill index, task plan, rules, repo map, history, tool results and tool definitions.

### Extensions and automation

- MCP: stdio and Streamable HTTP, managed in `servers.json`; tools register as `mcp__<server>__<tool>` and are callable only in Full control with approval.
- Skills self-evolution: trajectory reflection, patch-first edits, risk scanning, usage telemetry and 30-day archiving; history is backed up before overwrite, with one-click rollback and an `_ledger.jsonl` audit trail.
- Plugin marketplace: 43 built-in cards, GitHub / ModelScope sources, link import, batch install, verification and updates; compatible with Claude / DSH declarative manifests and repository layouts.
- Declarative plugin workshop: compose a skill pack or MCP connector from `plugin.json` + `SKILL.md`; validate, install and export `.hiveplugin.json`. HIVE does not execute third-party code, hooks or commands.
- Local Hooks and Automations (off by default): Hooks run controlled commands on run / tool / file / git events; Automations trigger read-only Agents from cron, file changes or Git HEAD.
- `hive` CLI and gateway: `hive run` (chat / sandbox, `--json` / `--jsonl`), `hive serve` (JSON / NDJSON bridge on `127.0.0.1` only) and the in-app OpenAI-compatible read-only gateway with a Bearer token and read-only tool allowlist.

### Observability and security

- A run ledger records model, tool, approval, context, diagnostic and cost events; it supports replay, Q&A review, JSON export, failed-turn recovery and persisted tool traces.
- OBS-1: `hive trace export | list` exports OTLP JSON / JSONL (redacted and truncated); `hive cost report | gate` and Eval gates can feed CI.
- Credentials: provider API keys, gateway tokens, online-tool keys and supply-chain signing keys live in macOS Keychain — never in `config.json` or the repository. No repository file contains a real API key.
- Approvals: 10-minute leases scoped to tool + target; invalidated by a mode / session change or restart. Browser actions and network requests after reading untrusted web content require a fresh prompt.
- Supply chain: `.hive-supplychain.json` hash / permission manifests, local Ed25519 signing and a trust store, tamper detection, quarantine and restore; declarative plugins do not execute third-party code.
- Secret hygiene: `./scripts/check_secrets.sh` and `--history` scan the current tree and full history; GitHub Actions runs the scan. `scripts/install_git_hooks.sh` installs local pre-commit / pre-push scanning.

## Quick start

### Requirements

- **macOS 14 or later.** Beta prebuilt artifacts target **Apple Silicon (arm64)** only; there is no Intel prebuild.
- Building from source requires Xcode 27.1 (or a complete toolchain that can compile Swift 6.2); `Package.swift` uses Swift tools 6.2.
- Zero third-party package dependencies: only system frameworks such as Foundation, Swift Concurrency, SQLite3, Security and CryptoKit.

### Download the Beta Release

At [Releases · v0.1.0-beta.1](https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1), choose `HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip` or `HIVE-Harness-0.1.0-beta.1-macOS-arm64.dmg` (macOS 14+ · Apple Silicon). Filenames and the SHA-256 are defined by the Release page; compare your download with `SHA256SUMS.txt` before opening it.

- Beta builds are **not notarized by Apple**. The first launch may be blocked by Gatekeeper. After confirming the source and matching the SHA-256, right-click the app in Finder and choose **Open**, or use **System Settings → Privacy & Security → Open Anyway**.
- If you trust the build and it carries the quarantine attribute, you may remove it:

  ```bash
  xattr -dr com.apple.quarantine /Applications/HiveHarness.app
  ```

  Apply this only to a verified build from this repository. Do not disable system protections for an unknown app.
- If the Release has no build artifact yet, build from source below. Never install a copy from an unofficial mirror.

### Build from source

```bash
git clone https://github.com/JohnWick6999/HIVEs-Harness.git
cd HIVEs-Harness
./scripts/setup_signing.sh     # optional but recommended: stable local signing for TCC / Keychain
./scripts/build.sh
./scripts/make_app.sh          # -> build/HiveHarness.app (includes the resource bundle)
open build/HiveHarness.app
```

`make_app.sh` prefers a local signing identity; `setup_signing.sh` creates the self-signed `HIVE's Harness Local Signing` certificate. It is not a Developer ID and does not mean notarisation, but it lets Documents-folder and Keychain “Always Allow” grants survive local rebuilds.

### Command line

```bash
swift build
.build/debug/hive version
.build/debug/hive run --workspace . --message "Summarise the repository" --json
```

`hive run` defaults to a sandboxed workspace; `--mode chat` is read-only; `--mode full` is refused (headless mode has no interactive approval). `hive serve` listens on `127.0.0.1` only, and its sandbox mode requires a Bearer token of at least 16 characters (`--token` or `HIVE_SERVE_TOKEN`). For every flag, event format and boundary, see [docs/HEADLESS.md](docs/HEADLESS.md). CLI subcommands include `run`, `serve`, `team`, `trace`, `cost`, `capsule` and `supplychain`.

### First use

1. Open the app. Choose **English** or **中文** at the top of onboarding, then complete the three steps: feature overview → optional local account → Terms / Privacy confirmation (required).
2. Open **Settings → Models**. Add a provider (endpoint type, Base URL, API key, API protocol) and a model; add it to the **Agent fallback chain** and click **Save**. Or scan and connect a local Ollama model, which needs no key.
3. Choose a persona and work mode. Start in **Chat** or **Safety**, confirm the workspace and inspect the mode boundary before enabling **Full control** or other high-risk capabilities.
4. Ask a question in Chat. Approve external writes or commands when prompted. **Settings → Help** opens the built-in documentation; the full manual is at [English HTML help](docs/help/en/index.html) or [中文 HTML 帮助](docs/help/zh/index.html).

Data defaults to `~/Library/Application Support/HiveHarness/` (database, configuration, run ledger, cost ledger, artifacts and checkpoints) and `~/Documents/HiveHarness/` (workspace, personas, skills and plugins). The CLI can isolate data with `--data-dir`. See [Security and privacy](#security-and-privacy) and [Backup & recovery in the manual](docs/help/en/index.html#backup).

## Security and privacy

- **Local data by default.** Conversations, memory, run ledgers, artifacts and cost data live on this Mac. Provider keys, online-tool keys, gateway tokens and supply-chain signing keys go to macOS Keychain, never to `config.json` or the local-account snapshot. No telemetry, analytics or crash-reporting SDK is included.
- **Controlled execution.** Workspace commands use `.hive/policy.json` allowlists + macOS Seatbelt, deny network access by default and refuse credential-path reads and out-of-workspace writes. `run_command` accepts one simple command; arbitrary shell exists only in Full control with approval.
- **Least privilege and approvals.** Three work modes, 10-minute approval leases scoped to tool + target; browser actions and post-taint network requests require a fresh approval. The browser, Hooks, Automations and cost budget protection are off by default.
- **Network boundary.** `http_get` pins public IPs with DNS pinning and re-validates each redirect, rejecting private-network and IP-literal bypasses. Reading untrusted web content forces fresh approval for later network calls; the browser intercepts all requests via CDP Fetch.
- **Extension safety.** Supply chain provides SHA-256 permission / hash manifests, Ed25519 local signing and a trust store, tamper detection, quarantine and recovery. HIVE does not execute plugin TypeScript / handler / hooks / commands.
- **Secret hygiene.** `./scripts/check_secrets.sh` and `--history` scan the current tree and complete Git history; GitHub Actions runs the scan on pushes / PRs. CLI traces and Capsule exports use heuristic redaction and truncate detail.
- **Local account and QA material.** The local account is optional and local-only; it never includes passwords, email, keys, chats or workspace files. Screenshots and video come from an isolated QA bundle, empty Keychain, temporary data and local Ollama; the cost screenshot contains three QA demo fixture records and is not a real bill.

**Explicitly not done in `v0.1.0-beta.1`:** Mac Computer Use, Developer ID signing / Apple notarisation / automatic updates, a third-party security audit, supply-chain PKI / revocation / online verification, and Linux or container execution backends. See [Known limitations (Beta)](#known-limitations-beta) and [docs/PRIVACY.md](docs/PRIVACY.md).

## Known limitations (Beta)

- **Release and platform:** no automatic update channel; Beta builds are not Apple-notarized. Local self-signing only stabilises TCC / Keychain grants and is not a trusted release signature. No third-party security audit or penetration test has been performed.
- **Mac CUA and browser:** Computer Use for controlling Mac apps is not implemented. The controlled browser is Chrome headless only, with no cross-call cookies / sessions, no downloads, and Chrome runs outside Seatbelt. QA's “CUA” was a test method, not a product feature.
- **Validation:** no real paid-cloud end-to-end run was executed in QA; the real model path used local Ollama. Real paid Eval / A-B needs your own model, key and budget. Live Jina timed out on the QA network (about 35 s); Tavily was mock-covered without a real key. Live dependency smokes are skipped by default; SwiftUI has no automated UI tests; QA systematically covered only dark system appearance and the default window.
- **Sandbox and execution:** the command sandbox covers only a single simple command under macOS Seatbelt; `shell` is still host execution (Full control + approval). Linux / container backends are not supported.
- **Supply chain and automation:** supply chain uses local TOFU trust with no PKI, revocation or online verification; install / update is not auto-stamped. Automations poll only while the app is open and do not replay missed cron runs. Hooks run synchronously and do not support variable interpolation. SearXNG, automatic online-provider fallback and per-tool online switches are not implemented; `online_endpoint` is ignored.
- **Teams and evaluation:** the team feature requires a Git workspace. Merges do not run tests / CI, worktrees are not cleaned up automatically, and running teams do not resume after an app restart. Real paid-model Eval / A-B needs your own model and budget; there are no parallel trials.
- **Observability and cost:** trace export is offline only with no automatic OTLP push / collector or UI viewer. Costs are estimates from a local price table; failed / cancelled runs are not charged; COST-2 is a single switch with no multi-level fallback or automatic switch-back. Team spend is not merged into the app cost report.
- **Quality and localisation:** CI currently runs secret scanning only; builds and tests are validated locally. The app UI is fully bilingual (English default) including every settings page, security control, model picker, approval and error surface; exceptions are model-instruction bundled persona bodies, third-party marketplace data and user/model-generated content. Screenshots 01–03 and the video predate the English rollout; 04–15 show the English UI / HTML help. No cloud sync, multi-user mode, built-in editor or stop-generation button; image attachments are not vision input.

Per-module limits are collected in **[docs/FEATURES.md](docs/FEATURES.md#13-已知限制beta)**.

## Architecture

HIVE's Harness is a single Swift Package with zero third-party dependencies. The app, CLI and evaluation runner share the `HiveHarnessCore` engine.

```text
.
├── Package.swift
├── Sources/
│   ├── HiveHarnessCore/      # shared engine and domain modules
│   ├── HiveHarness/          # macOS SwiftUI app (Views/: chat, settings, tasks, teams, artifacts…)
│   ├── HiveHarnessCLI/       # hive entry point (run / serve / team / trace / cost / capsule / supplychain)
│   └── HiveHarnessEval/      # private replay evaluation and Eval 2.0 runner
├── Tests/HiveHarnessCoreTests/
├── docs/                     # module design, acceptance records, examples and the bilingual HTML help
├── scripts/                  # build / test / make_app / eval / check_secrets / signing
└── .github/workflows/        # secret-scan CI
```

- `HiveHarnessCore` depends only on Apple system frameworks (Foundation, Swift Concurrency, SQLite3, Security, CryptoKit, Network, LocalAuthentication, etc.); `HiveHarness` handles only SwiftUI and system integration.
- The core is split by domain: `Agent/` (AgentLoop, context, task plans, approvals, Hooks / Automations, diagnostics, repository index, run ledger), `Tools/` (built-in tools, policy and sandbox), `Workbench/` (files and Git), `LLM/` and `Gateway/`, `Storage/`, `Cost/`, `Eval/`, `Observability/`, `Artifacts/`, `SupplyChain/`, `Team/`, `Browser/`, `MCP/`, `Skills/`, `Marketplace/`, `Plugin/`, `Persona/` and `Config/`.
- Runtime data is written to local SQLite and JSON / JSONL under `~/Library/Application Support/HiveHarness/`; the CLI and Eval can point at an isolated directory with `--data-dir`.

More on data locations, storage formats and module ownership is in [docs/FEATURES.md](docs/FEATURES.md).

## Testing & QA

```bash
./scripts/test.sh
# 408 tests in 83 suites passed
```

- **Build:** `./scripts/build.sh` (selects the complete Xcode toolchain automatically).
- **Secret scan:** `./scripts/check_secrets.sh` and `./scripts/check_secrets.sh --history`; GitHub Actions runs the full-history scan on push / PR.
- **Real-environment smokes (skipped by default, opt in explicitly):**
  - `HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests`: runs `swift test` in a temporary Swift package through Seatbelt with network denied.
  - `HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests`: default `http_get` reaches `https://example.com` through a pinned public IP.
  - `HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser`: real Chrome headless acceptance (DOM / screenshot and httpbin form submission).
  - `HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests`: requires local Ollama and a local model.
  - `HIVE_ONLINE_TOOLS_LIVE=1`: optional live Jina Reader test; it timed out after about 35 s on the QA network. Tavily needs a real key and was not live-verified. Protocol, auth, SSRF, key-slot and taint coverage is unit / mock based.
- **Other acceptance:** SourceKit-LSP real diagnostics run when the local tool is available; CLI smoke covers `hive run --json / --jsonl`, `hive serve`, auth and `--mode full` refusal; Eval, capsule, supplychain and team CLI paths have acceptance records in [docs/M2_ACCEPTANCE.md](docs/M2_ACCEPTANCE.md).
- **Pre-Beta Computer Use QA:** an isolated QA bundle with a local Ollama model simulated real clicks, typing and restarts, found and fixed 12 classes of issues — including a P0 crash in Settings → Team, tool-history rendering after restart, task-board layout, entry-icon visibility, default settings-page Keychain blocking, and sidebar alignment. See [docs/BETA_QA_REPORT.md](docs/BETA_QA_REPORT.md).
- **Quality boundary:** CI currently contains only the secret scan; builds and tests are local. Chrome / Ollama / live dependency tests are skipped by default. Real paid-model reruns and A-B need your own model and budget. SwiftUI has no automated UI tests; no third-party security audit exists.

## Docs

| Document | What it covers |
|---|---|
| [English HTML help](https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html) · [中文 HTML 帮助](https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html) | The full bilingual static manual: [local English](docs/help/en/index.html) · [local 中文](docs/help/zh/index.html). Covers setup, tools, teams, cost, privacy, troubleshooting and limits. The GitHub Pages URLs are the published entry points; the same files open from `docs/help/`. |
| [User Guide (Chinese)](docs/USER_GUIDE.md) | Install, onboarding / local account, configuration, UI operations, Terms / Privacy and troubleshooting. |
| [README (Chinese)](README.md) | The Chinese project README, with the same materials and EN / 中文 switch. |
| [Terms](docs/TERMS.md) · [Privacy](docs/PRIVACY.md) | Beta terms, data boundaries, local account and third-party services. |
| [Tools research](docs/TOOLS_RESEARCH.md) | Mainstream Agent tool comparison, online-tool API research, recommendations and gaps. |
| [Feature matrix](docs/FEATURES.md) | Complete capability list, status, data locations and Beta limitations. |
| [Roadmap](ROADMAP.md) | Completed baseline, next steps and explicit non-goals. |
| [M2 acceptance](docs/M2_ACCEPTANCE.md) · [Beta QA report](docs/BETA_QA_REPORT.md) · [Daily-use readiness](docs/DAILY_USE_READINESS.md) | N6–N12, UX-1, OBS-1 and COST-2 acceptance; CUA QA and fixes; an assessment of daily-use readiness. |
| [Developer options](docs/DEVELOPER_OPTIONS.md) · [Release notes](docs/RELEASE_NOTES_v0.1.0-beta.1.md) | Settings grouping and isolated QA variables; download, highlights and Beta limits. |
| [Command sandbox](docs/COMMAND_SANDBOX.md) · [Project rules](docs/PROJECT_RULES.md) · [File checkpoints](docs/FILE_CHECKPOINTS.md) · [Git / PR workflow](docs/GIT_WORKFLOW.md) · [Security N5](docs/SECURITY_N5.md) | M1 trusted coding loop details and boundaries. |
| [Hooks](docs/HOOKS.md) · [Automations](docs/AUTOMATIONS.md) · [Repo index](docs/REPO_INDEX.md) · [Diagnostics](docs/DIAGNOSTICS.md) · [Browser](docs/BROWSER.md) · [CLI / Headless](docs/HEADLESS.md) | M2 automation, code understanding, browser and CLI references. |
| [Cost Governor](docs/COST_GOVERNOR.md) · [Eval 2.0](docs/EVAL_V2.md) · [Artifacts & Handoff](docs/ARTIFACTS_HANDOFF.md) · [Supply chain](docs/SUPPLY_CHAIN.md) · [Team worktrees](docs/TEAM_WORKTREES.md) · [Task panel UX](docs/TASK_PANEL_UX.md) · [Observability](docs/OBSERVABILITY.md) | Cost, evaluation, artifacts, supply chain, teams, task board and trace / CI internals. |
| [Icon and brand](docs/DESIGN_ICON.md) · [Agent gap analysis](docs/AGENT_GAP_ANALYSIS.md) | The Hive Gate icon system and a comparison with mainstream Agents. |
| Example configs | [policy](docs/policy.example.json) · [hooks](docs/hooks.example.json) · [automations](docs/automations.example.json) · [browser](docs/browser.example.json) |

## Roadmap

- **Delivered:** M1 “trusted coding loop” N1–N5; M2 “automation and observability” N6–N12; UX-1 task entry / popover board; OBS-1 trace export and cost CI gates; COST-2 over-budget fallback switching.
- **Current:** the first public Beta `v0.1.0-beta.1`, focused on validating real workflows, documentation and stability.
- **Next directions (exploratory, no dates promised):** Mac Computer Use and consent boundaries; OTLP push / collector and OTel metrics / logs; multi-level cost fallback and task routing; DSH Handoff auto-discovery; automatic team resume / cleanup / CI gates; optional remote executors and channel connectors; multimodality.

See [ROADMAP.md](ROADMAP.md) for details and [docs/FEATURES.md](docs/FEATURES.md) for planned / not-done work.

## Contributing

HIVE's Harness is an early public Beta; feedback and bug reports matter more than large refactors right now.

- **Feedback and bugs:** use [GitHub Issues](https://github.com/JohnWick6999/HIVEs-Harness/issues) and include your macOS version, reproduction steps and relevant logs (sanitised first). Include the Beta version and whether Ollama, a team, the browser or online tools were in use.
- **Pull requests:** focused changes are welcome. Before submitting, run `./scripts/build.sh`, `./scripts/test.sh` and `./scripts/check_secrets.sh` (including `--history`). If a change touches security boundaries or permissions, explain the threat model and tests.
- **Security reports:** do not publish exploitable details, real API keys or private data in a public Issue; contact the maintainer privately first.
- **Never commit:** real API keys / tokens, personal email addresses or private paths, private workspace content, or credentials visible in screenshots and logs.

## License

This project is released under **GPL-3.0**. See [LICENSE](LICENSE) for the full terms; read it before redistributing or using it commercially. If you have licensing questions, contact the maintainer through an Issue.

HIVE's Harness (internal code name `HiveHarness`) is a native Swift rewrite of the Python [ShizukuAgent](https://github.com/windbreake/ShizukuAgent); the current repository is [JohnWick6999/HIVEs-Harness](https://github.com/JohnWick6999/HIVEs-Harness).
