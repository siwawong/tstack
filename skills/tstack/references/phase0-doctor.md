# Phase 0: Environment Pre-Flight Check (Doctor) & Opt-In Setup

Run `scripts/t-doctor.ps1` (Windows) or `scripts/t-doctor.sh` (Unix) before starting Phase 1 (first run in workspace) or whenever `/tstack doctor` is invoked.

## Step 1: Read-Only Pre-Flight Check (`t-doctor`)
- **Strictly Read-Only:** `t-doctor` reports tool availability (`Required` vs `Recommended`), Git identity readiness, detected package managers, **AGY plugin hook layout** (`~/.gemini/config/plugins/t-stack/hooks.json` & shadowed skills check), **Codex multi-agent config** (`[features] multi_agent = true` & `default_subagent_model`), **detected Project Verification / Test Runner & `verify-*` harness skills** (across `.agents/`, `.gemini/`, `.claude/`, `.cursor/skills/`), user model budget profile, Forge CLI/auth status (matched to `origin`), MCP config registration, and workspace Graphify freshness (`FRESH` / `STALE` / `MISSING`) + `graphify-out/` git-ignore status **without modifying any files, PATH, or configs**.
- **All Green Fast Path:** If `Git` and all recommended tools are `INSTALLED`, MCP configs (if present) are `Configured`, and no required blocker exists, proceed immediately to Phase 1 without extra commentary.

## Step 2: Classify & Recommend (Smart, Package-Manager-Aware)
When any item is `MISSING`, `INSTALLED (Unlinked)`, `Not set` (MCP/Codex), or unauthenticated:
- Output a **compact status table** distinguishing:
  - **Required:** `Git` (must be installed; warn if `user.name`/`user.email` is missing).
  - **Recommended (Safe Fallback available):** `Worktrunk (git-wt/wt)`, `Graphify`, `RTK` (primary CLI compressor).
  - **Optional (Non-Blocking):** `Headroom` (non-CLI / CCR compression), `jev-proxy` MCP (opt-in System-1 router; disabled by default).
  - **Harness / Agentic Readiness:** AGY native plugin `hooks.json` (Primary), Codex `multi_agent = true` (if `~/.codex/config.toml` exists), detected Project Test/Verify Runner (including project-local `verify-*` skills; if a web/UI repo has none, note opt-in `/tstack verify init` without creating files), and optional Model Budget Profile (`small` / `medium` / `large` / `inherit-parent`).
  - **Phase 4 Deferred (Forge CLI/Auth):** `gh`, `glab`, `az` (+ `azure-devops`), or `bkt`/`BITBUCKET_TOKEN` matched to the current repo's `origin` remote.
- Recommend exact install commands matching the **detected package managers** reported by `t-doctor` (`uv` before `pipx`, `winget`/`brew` before `cargo`), and note exact binary paths for `INSTALLED (Unlinked)` items.

## Step 3: Opt-In Consent Menu (NO Silent Installs or Mutations)
**NEVER** install packages, edit user `PATH`, patch MCP/Codex configs, write model profiles, or build `graphify-out/` during `/tstack doctor` without explicit user approval. Present a concise 3-option Action Menu right away (and note that the user can also run **`/t-setup`** anytime—do not instruct the user to run raw `t-setup` shell scripts manually):
1. **Auto-setup all missing items (Recommended):** On approval, agent runs `scripts/t-setup.ps1 -All` (Windows) or `scripts/t-setup.sh --all` (Unix) — installs missing recommended tools (`worktrunk`, `graphify`, `rtk`) via detected package managers, links unlinked `PATH` dirs, registers installed MCP configs (with `.bak` backup), and re-verifies via `t-doctor`.
2. **Choose specific items:** On approval, agent runs `scripts/t-setup.ps1` (or `.sh`) with targeted flags:
   - `-Tools worktrunk,graphify,rtk,headroom,forge` / `--tools ...`
   - `-LinkPath` / `--link-path` (fix `INSTALLED (Unlinked)`)
   - `-ConfigureMcp` / `--configure-mcp` (register MCP entries with `.bak` backup)
   - `-ConfigureRtkHook` / `--configure-rtk-hook` (opt-in `rtk init -g`; keep machine-parsed `tstack` scripts/`--json` bypassed)
   - `-EnableJev` / `-DisableJev` (`--enable-jev` / `--disable-jev`; opt-in `# jev: enabled` in `tstack-models.md`—sends redacted snippets to TypeSafe AI API)
   - `-EnableCodexMultiAgent` / `--enable-codex-multi-agent` (enable `[features] multi_agent = true` in `~/.codex/config.toml` with `.bak` backup)
   - `-ConfigureModels [-ModelBudget small|medium|large|inherit-parent]` / `--configure-models [--model-budget ...]` (write schema v2 model budget profile)
   - `-WarmGraph` / `--warm-graph` (pre-build 0-token AST graph & auto-exclude `.git/info/exclude`)
   - Preview first anytime with `-DryRun` / `--dry-run`.
3. **Skip for now (Fallback mode):** Proceed immediately to Phase 1 using safe fallbacks. Remember this skip decision for the rest of the current session (do not re-prompt unless the user explicitly invokes `/tstack doctor` or `/t-setup`).

## Step 4: Post-Setup Re-Verify, Graceful Fallbacks & Opt-In Contract Note
- After `t-setup` completes, verify the refreshed `t-doctor` summary. Remind the user if an app/MCP reload or interactive forge login (`gh auth login` / `glab auth login`) is needed.
- If any install fails (corporate firewall, offline host, no admin rights) or the user chooses **Skip**, apply transparent fallbacks so work is never blocked:
  - **Worktrunk (`wt`) missing:** `winget install max-sixty.worktrunk` / `brew install worktrunk` / `cargo install worktrunk` *(Fallback: `git worktree add -b feat/<slug> .worktrees/<slug>`)*.
  - **Graphify missing:** `uv tool install graphifyy` / `pipx install graphifyy` *(Fallback: targeted `rg` / symbol search)*.
  - **RTK missing:** `winget install --id rtk-ai.rtk -e` / `brew install rtk-ai/tap/rtk` / `cargo install --git https://github.com/rtk-ai/rtk --branch master rtk` *(never plain `cargo install rtk`; Fallback: script line filters in `t-test` / `t-ship`)*.
  - **Headroom (Optional):** `uv tool install headroom-ai` / `pipx install headroom-ai` *(for large non-CLI / CCR payloads; optional)*.
- **Per-Phase Gate Usage (Claude Code / Codex):** At the end of Phase 0 on Claude Code or Codex, run `scripts/t-usage.sh --harness <claude|codex> --phase-summary P0` (or `.ps1 -Harness <claude|codex> -PhaseSummary P0`) once; skip on AGY (0-token hook handles it automatically).
- **Workspace Graphify `MISSING` or `STALE`:** Leave untouched during read-only doctor unless user opts into `-WarmGraph`; Phase 1 Step 0 automatically runs `scripts/t-graph.ps1` (or `.sh`).
- **Optional Semantic Contract Bootstrap (Opt-In Recommendation):** For large or legacy repos where AST call graphs alone cannot capture business/domain invariants, users may optionally maintain concise module `README.md` contracts (`## Interface`, `## Invariants`, `## Side Effects`). Never create these automatically during Phase 0; when present in a repo, Phase 1 Step 0 reads the relevant module contracts alongside Graphify AST automatically.
