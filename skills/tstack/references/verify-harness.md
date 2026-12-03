# Runtime Verification Harness & Authenticated UI Proof (`/tstack verify`, On-Demand)

Load ONLY when the user invokes `/tstack verify [init|maintain|run <target>]`, OR when Phase 4 Step 1 verifies a live UI/app using a project `verify-*` harness. Keep proof artifacts outside tracked source (e.g. `.tstack/evidence/<slug>/`, auto-excluded in `.git/info/exclude`). *(For authoring/auditing Playwright or Cypress test suites against 24 E2E anti-patterns, use `/tstack qa e2e-review` via `references/qa-e2e.md`.)*

## Command Routing & Harness Skill Folder
- **`/tstack verify init [app-name]`** -> Interview the repo and generate a project-local `verify-<app>` skill + feature map, lint it via `scripts/t-spec-lint -Mode Verify`, and prove it end-to-end once before handoff.
- **`/tstack verify maintain [verify-<app>]`** -> Audit an existing `verify-*` skill and its feature map against live code + 1 live coordinator run; fix doc/harness drift only (never edit product code).
- **`/tstack verify run [feature|all]`** -> Execute `Doctor -> Drive -> Evidence -> Cleanup` via the project's `verify-*` skill and return an AC Evidence Matrix for Phase 4.
- **Target Skill Path (`<skills>/verify-<app>/`):** Reuse the repo's existing skill folder if one already exists (`.agents/skills/`, `.gemini/skills/`, `.claude/skills/`, `.cursor/skills/`); otherwise default to **`.agents/skills/verify-<app>/`** for cross-harness portability.

## Protected UI & 3-Tier Auth Strategy (Fail-Closed)
Every `verify-<app>` covering screens behind login MUST declare its auth tier in `## Launch` and verify session validity in `## Doctor`:
1. **Tier 1 — Deterministic Local Auth (Recommended):** Seed a disposable test user during `Launch` and sign in through the real login UI, OR generate a git-ignored Playwright `storageState` file (e.g., `.tstack/verify-state/auth.json`) via the real auth flow. `Doctor` confirms process health, build identity, and an authenticated `200` check.
2. **Tier 2 — Isolated Profile / Human-Assisted SSO:** For corporate SSO, OAuth, or MFA that cannot be automated, isolate a dedicated browser `user-data-dir` (never reuse the operator's personal browser profile). On **AGY Desktop**, delegate to the `browser` subagent (`Model: "flash"`), pause for the human to sign in inside the visible browser pane, then resume via `send_message` in the same tab. `Doctor` confirms the session is active (no redirect to `/login`) before driving features.
3. **Tier 3 — Fail-Closed (`VERIFIED-UNREACHABLE`):** When blocked by MFA, CAPTCHA, entitlement, or external IdP unavailability, report **`INCONCLUSIVE (VERIFIED-UNREACHABLE: <exact prerequisite> @ <route>)`**. Phase 4 automatically downgrades the PR to **Draft** (`-Draft` / `--draft`) rather than fabricating a pass.

### Hard Safety & Evidence Rules
- **No State/DOM Injection:** Exercise the real user path. Never inject DOM, call hidden internal setters, or write fake auth state to storage to bypass login or simulate UI results.
- **No Auth/CAPTCHA/MFA Bypass:** Never solve, script around, or defeat CAPTCHAs, anti-bot gates, or MFA checks.
- **Zero Secret Leakage:** Never hardcode passwords, API keys, JWTs, cookies, or bearer tokens in `verify-<app>/SKILL.md`, feature maps, logs, or PR descriptions. Reference env vars (`$TEST_USER_PASSWORD`, `${AUTH_TOKEN}`) or isolated git-ignored session state only, and confirm screenshots/traces omit sensitive overlays.
- **Scoped Cleanup & Proof Survival:** Stop only processes, ports, or disposable profiles started by this run (never kill by blanket process name). `Cleanup` removes scratch state only—never proof artifacts—and MUST verify evidence files still exist on disk after teardown.

---

## Mode A: `init` (Generate & Self-Prove `verify-<app>`)
1. **Interview the Repo (Graphify-First):** Query Graphify + targeted reads before asking the user anything. Determine: **Surface** (web UI, CLI/TUI, API, desktop), **Run** (dev command, ports, env vars, seed data, auth tier), **Drive** (existing Playwright/Cypress/CDP/CLI harness first, then generic browser/PTY/HTTP), **Observe** (screenshots, ARIA snapshots, console/network logs, DB reads), and **Isolate** (parallel-safe ports/data dirs/profiles; if not parallel-safe, state refusal to double-drive). Ask the user only what the repo cannot answer.
2. **Generate `<skills>/verify-<app>/SKILL.md`:** Include YAML frontmatter (`name: verify-<app>` and `description: Use when ...`) and 5 concrete H2 sections (zero placeholders, zero hardcoded secrets):
   - `## Launch`: Exact start command from clean state (migrations, seed data, test user or `storageState` generation) + readiness signal (usable state, not just open port).
   - `## Doctor`: Single read-only health check confirming process up, expected build/port, and **auth valid** before driving.
   - `## Drive`: Real selectors/commands from this repo preferring stable handles (ARIA roles/names, `data-testid`, route paths) over coordinates or generated CSS classes.
   - `## Evidence`: Exact artifact output path (e.g. `.tstack/evidence/<slug>/`) and proof standard (capture action + resulting state + side-effect cross-check, not only a final screen).
   - `## Cleanup`: Exact teardown for run-owned PIDs/profiles + post-cleanup evidence survival check. *(Add `## Helpers` if shipping executable helper scripts, showing exact invocation.)*
3. **Seed Feature Map (`<skills>/verify-<app>/features/`):** Create `README.md` (baseline preconditions, driving conventions, proof rules, feature index) plus 3–5 core user-facing `<feature>.md` files, each using exactly 4 H2s in order:
   - `## Sub-features` | `## How to get to it (user POV)` | `## Driving it with <harness>` *(starts with `Preconditions:`)* | `## Gotchas`
4. **Lint & End-to-End Self-Proof (Mandatory):**
   - Run `scripts/t-spec-lint.ps1 <verify-skill>/SKILL.md -Mode Verify` (or `.sh --mode verify`) until `PASS`.
   - Execute the generated skill end-to-end once on **1 mapped feature**: `Launch -> Doctor -> Drive -> Capture Evidence -> Cleanup`, then confirm evidence files still exist after `Cleanup`. Never hand over an unexecuted draft.

---

## Mode B: `maintain` (Keep `verify-<app>` & Feature Map Honest)
- **Strict Edit Scope:** Edit ONLY files inside `<skills>/verify-<app>/`. **Never edit product code** during a maintenance pass.
1. **Locate & Index Hygiene:** Find `<skills>/verify-*/SKILL.md` (if multiple, ask which; if none, stop and point at `/tstack verify init`). Reconcile `features/README.md` against sibling `features/*.md` files.
2. **Read-Only Source Wave:** For each feature file, trace live behavior via Graphify + targeted reads (parallel read-only subagents if `>= 3` features per `references/model-routing.md` secondary read-only source wave tier; children never drive the app or edit files). Return: feature summary, source entry points, likely drift or none, and 1 concise live recipe.
3. **Single Coordinator Live Pass:** Coordinator runs all driving serially on one long-lived app instance (or fresh isolated session per CLI command). Hold 3 invariants: (1) run `Doctor` before first drive and after every unexpected failure (relaunch/reset wedged UI state), (2) confirm captured evidence survives every cleanup, (3) clean failed-iteration residue before exiting. Mark unreachable features `VERIFIED-UNREACHABLE` with concrete prerequisite + attempted route (missing prerequisite in map = doc drift).
4. **Triage & Verdict:** Fix wrong user-POV docs (`doc drift`) and broken selectors/helpers (`harness gap`, re-driven live) inside `verify-<app>/`; re-run `scripts/t-spec-lint -Mode Verify`. Report broken app behavior as **`product gap`** without hiding it in docs. Conclude with exactly one outcome: **`clean`** | **`changed`** | **`blocked`**.

---

## Mode C: `run` (Execute Verification & Opt-In Visual Parity)
1. **Pre-Flight:** Locate `<skills>/verify-*/SKILL.md` and relevant `features/<feature>.md`. Run `## Launch` (if not already managed by this run) and `## Doctor`. Stop immediately if `Doctor` reports invalid auth/environment (classify Tier 3 `VERIFIED-UNREACHABLE` rather than guessing).
2. **Drive & Proof:** Execute mapped user actions and capture action + resulting state + console/network errors to `.tstack/evidence/<slug>/`. For UI/visual or flaky runtime bug fixes, verify **2 consecutive clean passes** (per `references/test-and-debug.md`).
3. **Opt-In Visual Parity (Pixel-Exact UI Migrations Only):** When the spec requires pixel-exact equivalence, capture frozen baseline screenshots before edits, never tamper with the baseline or harness, and compare via image diff after edits (nonzero diff = `FAIL`).
4. **Cleanup & Matrix:** Run `## Cleanup`, verify evidence files survived teardown, and return a compact table (`Feature | Auth Tier | Command / Flow | Evidence Path | Verdict`) for Phase 4 Step 1 (`AC Evidence Matrix`) and Step 2 (Goldfish read-only cross-check).
