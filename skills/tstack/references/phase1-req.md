# Phase 1: Requirement Analysis, Brainstorming & Spec Audit (EGM + Superpowers + p-stack)

## Step 0: Graphify-First Recon & Multi-Repo Check (Look Before You Ask)
1. **Graphify Auto-Sync (Zero-Token AST):** Run `scripts/t-graph.ps1` (Windows) or `scripts/t-graph.sh` (Unix) from the `tstack` skill dir (multi-repo: `-RepoPath <r1>,<r2>` / `--repo <r1> --repo <r2>`). Targets each repo's main root, excludes `graphify-out/` via `.git/info/exclude`, skips when `FRESH`, and runs incremental AST-only `graphify update .` (0 LLM tokens) when `MISSING` or `STALE`.
2. **AST Graph & Optional Semantic Contract Recon:** Query **Graphify** MCP/CLI first to map affected modules, symbols, schemas, and callers—no broad `grep` or full-file dumps (fall back to targeted `rg` only if `t-graph` reports `FALLBACK`). If a targeted module already has a contract `README.md` (`Interface` / `Invariants` / `Side Effects`), read those sections alongside AST output—never generate them unasked.
3. **Repo Topology, Ownership Mode & Spec Location (Multi-Repo Guard):**
   - *Single repo:* Save spec at `<repo>/docs/designs/<slug>-spec.md`.
   - *Multi-repo (>1 `.git` repo):* **ALWAYS ask** two things before drafting: (a) **Ownership Mode** — `Same-Owner` (one dev builds all repos) vs. `Distributed` (central team authors specs/plans; separate per-repo devs implement), and (b) **Master Spec Location** (central docs repo, primary repo, or workspace dir). Never duplicate the Master Spec into target repos' `main` branches in Phase 1; Phase 2 distills self-contained English Per-Repo Handoff Specs inside each `feat/<slug>` worktree.
4. **Respect Existing Facts:** Never ask what the codebase or prompt already answers.
5. **Existing PR / Competing Work Check (Read-Only, Fail-Closed):** Check recent `<base>` commits (`git log -n 10 --oneline`) and open PRs/MRs (when Forge CLI is authenticated) for overlapping work. If an open PR or recent merge already addresses the issue, **STOP** and ask whether to verify/review it instead of authoring a competing branch.
6. **Fast-Path Sizing & Task-Type Fast-Track Alignment:** Match the orchestrator's **Task-Type Fast-Track**: (a) for a small, clear single-repo feature or `Bugfix with clear repro`, skip multi-turn discovery and draft a Short Spec (`<= 60` lines) directly (or confirm jumping to Phase 2/3 TDD + `references/test-and-debug.md` for pure bugfixes); (b) for `Investigate / Read-Only`, finish at recon with `path:line` evidence—no spec or worktree.

## Step 1: Adaptive Discovery & Approaches (EGM + Superpowers + p-stack)
1. **Non-Sycophantic Socratic Posture & Precedence:**
   - **User Instructions Precedence:** Project/user instructions (`GEMINI.md`, `AGENTS.md`, `CLAUDE.md`, direct constraints) override Phase 1 defaults.
   - Lead with risks, constraints, conflicts, or cheaper paths from recon (`"No is an acceptable answer"`). Zero flattery (`great`, `brilliant`, `smart`, `perfect`, `excellent`, `spot-on`) or polite apologies.
   - **Implicit How Delegation & Irreversible Architecture Boundary:** When the user speaks in outcomes, own mechanical *how* choices—state each in 1 line as an explicit **Agent Call** (never record as an Author Decision). Exception: **Irreversible Architectural Choices** (DB schema, storage engine, external API/protocol, auth boundary) MUST be confirmed by the author—never decide silently even if asked to `"just pick one"`.
2. **Echo-Back, Clarifying Questions & Playback:**
   - *First-Turn Echo-Back (detailed prompt/spec):* Echo back shape (`what / who / why`, ~150–200 words) + recon findings + conflicts/cheaper paths before asking the highest-impact open question.
   - *Small / clear change:* Ask at most **3 concise numbered questions** in one message (only answers that change what gets built, plus Master Spec repo if multi-repo).
   - *Project / ambiguous idea:* Ask **1–2 open-ended questions per turn** in plain chat—no multiple-choice menus until *why*, hard constraints, and non-goals are clear. State what each answer changes. Alternate with short **Incremental Playback** chunks (distinguishing user statements from agent proposals) and close discovery with a 2–3 sentence **Readiness Summary** before drafting.
   - *Experiment vs. Preference Split:* When a technical choice can be settled by measurement or a probe, offer a quick experiment/spike and recommend from observed results. Ask the user only for product/preference or irreversible choices.
3. **Approaches Gate (Required when >1 viable path exists):**
   - Present **2–3 concrete approaches** grounded in the codebase, stating trade-offs and **Failure Conditions** (when each approach breaks), recommend one with rationale, and ask the user to choose (if they delegated reversible *how* choices, state your pick and proceed).
   - *Architecture Shape Rubric (`Project`):* Sketch concrete shapes (types, signatures, module boundaries) and compare on: (a) **Single State Owner**, (b) **Minimal Caller Surface & Boundary-Only Validation**, (c) **Invalid States Unrepresentable** (domain data model over scattered conditionals), (d) **Secondary Operational Trade-off**, and (e) 1 TRIZ check (*are we accepting a false compromise solvable by a proven pattern?*).
   - *Deep Ideation (Opt-In Only):* Load `references/phase1-deep-ideation.md` ONLY when `--reframe` / `--arena` is passed or for a novel/contested `Project` architecture with no codebase precedent—never load for `Small` specs.
4. **Size, Split & Step-Up:**
   - **Small** (1–2 files, single flow): Short spec (`<= 60` lines). **Project** (multi-component, cross-repo, schema/API/concurrency/auth): Full spec (`<= 150` lines).
   - *Multi-Project Split & Step-Up:* If discovery uncovers independent projects, agree on order and spec them one at a time. If a `Small` change grows mid-discovery, stop, say so, and step up to `Project`.
5. **Throwaway Spike & Visual Sketch Trigger:**
   - *Throwaway Spike:* When high uncertainty makes testing cheaper than guessing, offer a throwaway spike (no production branch edits; keeping spike output is a new request that must pass **Gate 1**).
   - *Visual Sketch (Tool, Not Mode):* Only when seeing beats reading (UI layout, screen comparison, state flow, architecture diagram), sketch concisely in text/Mermaid or offer the harness visual tool per `references/harness-tools.md` **just-in-time in its own 1-line message**. If declined, stay in text and do not offer again; decide per-question whether visuals actually help—keep scope, requirements, and tradeoffs in plain text.

## Step 2: Draft Spec Artifact (EN Default | --th | --vi + Technical Writing + Unslop)
Write `<target-repo>/docs/designs/<slug>-spec.md` directly via file tool (never dump full drafts in chat).

- **Language (`--en` default | `--th` | `--vi`):** Default to **English** (`--en` / `--lang en`). Write prose, rationale, trade-offs, edge cases, and ACs in **concise Thai** when `--th` / `--lang th` is passed or the prompt is in Thai, and in **concise Vietnamese (Tiếng Việt)** when `--vi` / `--lang vi` is passed/requested. Keep exact English H2 headings, code identifiers, endpoints, status codes, and standard tags (`AC-1`, `[FROZEN]`, `[UNVERIFIED]`) unchanged.
- **Required Header (immediately under `# <Title>`):**
  - `- **Status:** DRAFT_PENDING_GATE1` *(REQUIRED until explicit Gate 1 approval -> flip to `APPROVED`; enables AGY/Claude/Codex recovery hooks and `/tstack help`)*
  - `- **Author:** <git user.name> | **Date:** YYYY-MM-DD` *(recommended provenance metadata)*
  - *(Multi-Repo required when `> 1` repo):* `- **Spec Location:** ...`, `- **Ownership Mode:** Same-Owner | Distributed`, `- **Contract-Rev:** v1` *(required when `Distributed`; bump on contract changes)*, `- **Affected Repos:** <repo-a>, <repo-b>` (prefix cross-repo paths/symbols with `<repo-name>:`).
- **Required Exact H2 Headings:**
  - `## 1. Objective & Scope` *(Explanation)* — Problem solved, In-scope Goals, Non-goals, Anti-goals (failures even if code works); for Multi-Repo add a compact table **Repo Ownership & Order** (`Repo | Role | Owner | Merge Order`).
  - `## 2. Approaches & Trade-offs` *(Explanation)* — 2–3 approaches, rejection reasons (`Rejected by author: <reason>` or technical constraint; never attribute a rejection to a maintainer without linking their issue/PR), selected approach, and explicit split of **Author Decisions**, **Agent Calls**, and **Left to Builder** (items intentionally delegated to implementation).
  - `## 3. Data & API Contracts` *(Reference)* — Exact DB tables/columns, DTOs, endpoints, symbol signatures, auth/cookie boundaries; tag cross-repo contracts **`[FROZEN Contract-Rev: v1]`** in `Distributed` mode and `[UNVERIFIED]` for unchecked external contracts.
  - `## 4. Edge Cases & Failure Modes` *(Reference)* — Concurrency, null/empty states, timeouts, migration/rollback, validation errors.
  - `## 5. Acceptance Criteria` *(Reference)* — Numbered, testable criteria (`AC-1`, `AC-2`, ...); for Multi-Repo tag repo owner: `- AC-1 [<repo-a>]: ...`, `- AC-2 [<repo-b>]: ...`, `- AC-3 [E2E]: ...`.

### Spec Writing Rules (p-stack Technical Writing + Selective Unslop + Claim Calibration)
1. **One Mode per Section (Diátaxis):** Reference sections state dry, complete facts; Explanation sections cover rationale and trade-offs only.
2. **STE & Global Prose:** One idea per sentence; active voice; place conditions before rules; reuse exact symbol/file/table/command names; ban vague pronouns/trailers (`it`, `this`, `etc.`, `ฯลฯ`, `เป็นต้น`).
3. **Specificity, Transferability & Zero Slop:** Name concrete failure mechanisms (`column rename breaks migration` not `may cause issues`) and cut any sentence that could appear unchanged in another project's docs. Use at most one hedge (`may`); ban trailing `-ing`/filler (`in order to`, `serves as`, `not just X, but Y`), redundant bold lead-ins, promotional slop (e.g., `seamless`, `robust`, `leverage`, `north star`, `อย่างราบรื่น`, `ครบวงจร`; enforced by `t-spec-lint`), decorative emojis, and chained em-dashes.
4. **Claim Calibration (`DROP | CALIBRATE | RELOCATE | KEEP`):** Every caveat must name a concrete operator/builder decision—`DROP` blanket disclaimers, `CALIBRATE` claims to verified evidence, and `RELOCATE` operational warnings directly before the step they guard.
5. **Predecessor Context Reconciliation:** When drafting from a predecessor document (PRD/RFC/ticket or `--reframe`/`--arena` brief), compare the finished draft against it before Step 3 (Goldfish cannot see predecessor docs). List every **Contradiction** (diverging due to codebase facts) and **Material Addition** (new architecture, external interface, or dependency choice) at Gate 1 for the user to decide—never silently revert the draft.

## Step 3: Automated Verification (Lint + Dual Goldfish Audit)
1. **Deterministic Spec Lint:** Run `scripts/t-spec-lint.ps1 <spec-path>` (Windows) or `scripts/t-spec-lint.sh <spec-path>` (Unix) from the `tstack` skill dir (pass `-Size Small` / `--size small` for Small specs). Fix all lint errors before spawning subagents. If JEV is opted in (`# jev: enabled`), optionally run the advisory Pre-Goldfish check per `references/jev-routing.md`.
2. **Zero-Context Goldfish Audit (Fresh Subagent Isolation):**
   Spawn fresh read-only subagent(s) with **ZERO prior chat history** per `references/harness-tools.md` & `references/model-routing.md` (`goldfish-critic`, `builder-check`, R2+ cap). Pass ONLY `"Read <tstack-root>/references/worker-contract.md before acting."` and `<spec-path>` (plus referenced workspace files). Never self-audit in the same context (unless no subagent tool exists).
   - **Small specs:** Spawn **1** subagent combining both rubrics below.
   - **Project specs:** Spawn **2** subagents in parallel:
     - **Role A — Adversarial Critic (EGM Lenses):**
       > "Read `<spec-path>`. Audit strictly for YAGNI/unneeded complexity, logic gaps, cross-repo contract mismatches, race conditions, N+1 queries, security flaws (auth bypass, direct DB exposure, leaked secrets), migration/backward-compatibility breaks, cost/quota/latency economics, observability/SRE debuggability, uncalibrated claims or defensive caveats (tag `DROP`/`CALIBRATE`/`RELOCATE`), and untagged external assumptions. If the architecture is already balanced, do not invent speculative complexity. Output ONLY a bullet list (in the same language as the spec) tagged `[Blocker]`, `[Major]`, or `[Nit]` with section references. If zero Blocker/Major exist, output `APPROVED`."
     - **Role B — Builder Check (Superpowers Self-Containment + Paraphrase-First):**
       > "You are a senior engineer handed `<spec-path>` to plan and build it without talking to the author. **Paraphrase-First (REQUIRED):** Start with 3–5 lines in the same language as the spec summarizing (1) *What this proposes* and (2) *How the existing flow works per this spec*. Then report ONLY questions where you would have to guess and a wrong guess would change the plan or implementation, ranked by importance with why each changes the plan. Skip wording nitpicks and items under `Left to Builder`. If no questions remain after the paraphrase, end with `APPROVED`."
3. **4-Way Audit Triage & Convergence Loop:**
   First verify Role B's **Paraphrase-First** against intent (any wrong paraphrase is an ambiguity `[Blocker]` to clarify in the spec). Then sort every finding from Role A and Role B into 4 buckets:
   - **`FIX`:** Valid gap/defect or already-answered question -> patch `<spec-path>` directly.
   - **`CONTEST`:** False positive -> reject ONLY with verifiable `path:line` or spec evidence (log briefly in Gate 1).
   - **`ESCALATE`:** Org policy, business rule, or irreversible trade-off only the user can decide -> ask in one concise message, most important first.
   - **`AGENT CALL`:** Minor default/detail -> settle, record under `Agent Calls` in Section 2, and surface at Gate 1.
   Re-run `t-spec-lint` and re-audit until a **Clean Round** (accurate paraphrase, 0 open Blocker/Major, Builder Check `APPROVED`), capped at **2 rounds (`Small`)** or **3 rounds (`Project`)**. List any unresolved items at the cap for Gate 1.

## Gate 1: User Approval (HARD GATE)
- Present `<spec-path>` (`Status: DRAFT_PENDING_GATE1`) per `references/harness-tools.md` with a compact summary: Spec path, Ownership Mode & Contract-Rev (if multi-repo), Affected Repos & Merge Order, Size tier, Lint result, Goldfish/Paraphrase/Builder Check status, explicit `Agent Calls` & `Left to Builder`, contested/accepted risks, 1-line `Next-Phase Model Hint (budget: <tier>)` per `references/model-routing.md`, and (on Claude Code/Codex only) `scripts/t-usage --harness <claude|codex> --phase-summary P1`.
- Stop and request explicit approval (`"Approve Gate 1 to proceed to Phase 2 (Worktree & Plan)"`). Flip `- **Status:** APPROVED` only after approval; if `docs/designs/SITEMAP.md` or `docs/designs/README.md` already exists, register the approved spec there (never create one unasked).
- **HARD GATE:** Do NOT create worktrees, install dependencies, scaffold files, or write production/test code until Gate 1 is approved.

### Red Flags — STOP (Anti-Rationalization)
| Excuse / Thought | Reality |
| :--- | :--- |
| `"User said 'sounds good' to the idea"` | Approval covers the written spec artifact, not a chat idea. Stop at Gate 1. |
| `"User is rushing—skip spec/audit and code"` | Gate 1 is a HARD GATE unless user explicitly cancels the workflow. |
| `"The spike works, I'll build on it directly"` | Keeping a spike is a new request—bring findings back through Gate 1. |
| `"I'll fill sensible defaults silently"` | Unstated defaults cannot be rejected. Mark every default as an explicit `Agent Call`. |
| `"Small spec, I'll self-audit in this chat"` | Same context = same blind spots. Always spawn a zero-context Goldfish subagent. |
