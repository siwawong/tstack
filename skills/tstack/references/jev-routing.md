# JEV Opt-In System-1 Routing & Eval Grader (On-Demand)

Load ONLY when `# jev: enabled` is set in `tstack-models.md` (or `TSTACK_JEV=on`) AND `jev-proxy` MCP is available, or when running `evals/run_evals.py --judge jev`. Default is **disabled** (`# jev: disabled`, `--judge none`, 0 outbound bytes).

## 1. Opt-In Governance & Hard Boundary

- **Opt-In Split:**
  - **Runtime MCP (Phases 1, 3, Review, Drift):** Activates ONLY when `# jev: enabled` (in `tstack-models.md`, configured via `t-setup -EnableJev`) OR `TSTACK_JEV=on`, AND `jev-proxy` MCP tools (`jev_evaluate`, `jev_choice`, `jev_noul`) are available.
  - **Eval CLI (`evals/run_evals.py --judge <none|jev>`):** Default `--judge none` sends 0 bytes. `--judge jev` is an explicit CLI opt-in scoped strictly to `--mode agent` (with `--mode deterministic`, log no-op and skip).
- **Fail-Open Behavior:** If disabled, missing `jev-proxy` MCP, missing `JEV_API_KEY`, invalid URL scheme, timeout, or malformed response -> immediately fall back to deterministic heuristics / normal LLM flow without blocking the workflow or changing deterministic verdicts.
- **Hard Boundary (Non-Negotiable):** NEVER use JEV to replace **Goldfish Critic**, **Builder Check**, **Whole-Branch Diff Reviewer**, or **Goldfish Diff Audit**. Those roles require `path:line` findings, failure modes, and reasoning that a System-1 classifier cannot produce.

## 2. Universal Secret Redaction Guard (Mandatory on ALL Outbound Payloads)

Apply to **both `state` and `questions`** across all 4 scoped uses before ANY JEV call:
1. **Excluded Sensitive Files (Never Send Contents):** `.env*`, `*.pem`, `*.key`, `*secret*`, `*credential*`, `mcp_config.json`, `storageState*.json`, `~/.claude.json`, `~/.codex/config.toml`, `id_rsa`, `id_ed25519`.
2. **Redacted Patterns (Replace with `[REDACTED]`):**
   - Private keys (`BEGIN ... PRIVATE KEY`)
   - Credentialed URLs (`://user:pass@`)
   - JWTs (`eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+`)
   - API/Cloud tokens (`AKIA[0-9A-Z]{16}`, `ghp_`, `gho_`, `github_pat_`, `glpat-`, `sk-`, `AIza`, `xox[baprs]-`)
   - Auth headers/cookies (`Bearer <token>`, `Cookie`, `Set-Cookie`, `x-jev-api-key`)
   - Key-value secrets (`password`, `passwd`, `api_key`, `client_secret`, `access_token` assignments)
3. **Payload Cap:** Truncate redacted snippet to `<= 4,000` characters.

## 3. Four Scoped Uses

### 3.1 Eval Advisory Grader (`evals/run_evals.py --judge jev`)
- **Transport:** Python stdlib HTTPS POST to `JEV_API_URL` (default `https://api.typesafe.ai/v1/systemone` `[UNVERIFIED]`), header `x-jev-api-key: $JEV_API_KEY`, timeout `5s`.
- **URL & Redirect Guard:** Parse with `urllib.parse.urlparse`; allow ONLY `scheme == "https"` OR (`scheme == "http"` AND `hostname in ("127.0.0.1", "localhost")` for hermetic mock tests). Block all cross-host redirects via custom `HTTPRedirectHandler` so `x-jev-api-key` never leaks across hosts.
- **Wire Contract (`[UNVERIFIED]`):**
  - Request: `{"model":"jev-latest","state":"<redacted_output>","questions":{"expected":{"type":"noul","instructions":"<redacted_expected>"},"forbidden":{"type":"noul","instructions":"<redacted_forbidden>"}}}`
  - Response: `{"answers":{"expected":{"noul":0..1},"forbidden":{"noul":0..1}},"usage":{"input_tokens":N}}`
- **Advisory Verdict (`CheckResult.jev_advisory`):** Using `thr = float(TSTACK_JEV_THRESHOLD or 0.65)`:
  - `forbidden_prob >= thr` -> `HARD_FAIL`
  - `expected_prob >= thr` and `forbidden_prob < thr` -> `PASS`
  - Otherwise -> `PARTIAL`
  - Fail-open (missing key, invalid URL, timeout, error) -> `{"expected_prob": null, "forbidden_prob": null, "verdict": "SKIPPED", "note": "<reason>"}`
  - Recorded in `evals/results/*.{json,md}` strictly as advisory; never alters `evaluate_agent_response()` verdict.

### 3.2 Phase 3 Risk Escalation & Mechanical Routing (`jev_evaluate`)
- **Skip Rule (YAGNI / Latency Guard):** Skip `jev_evaluate` when the diff touches only `1–2` files that already deterministically match (or clearly do not match) auth/security, concurrency/locking, or DB schema/migration paths.
- **Call:** Send file paths + `git diff --stat` + redacted hunk snippet (`<= 4,000` chars) with 4 questions: `touches_auth_security` (`noul`), `touches_concurrency` (`noul`), `touches_db_schema` (`noul`), and `task_complexity` (`choice`: `mechanical` vs `standard`). Escalate `task-review` by `+1` tier when any risk `noul >= threshold`.

### 3.3 Phase 1 Pre-Goldfish Semantic Check (`jev_evaluate`)
- **Timing:** Optional fast advisory check AFTER `t-spec-lint` passes and BEFORE spawning Goldfish Critic + Builder Check.
- **Call:** Send redacted spec snippet (`<= 4,000` chars) with `ac_testable` (`noul`), `has_vague_claims` (`noul`), and `spec_size` (`choice`: `Small` vs `Project`). If `ac_testable < TSTACK_JEV_THRESHOLD` (provisional default `0.65`) or `has_vague_claims >= threshold`, tighten the draft before spending Goldfish subagent tokens (advisory only—never hard-blocks).

### 3.4 PR Review Triage (`jev_choice`) & Quick Drift Screen (`jev_noul`)
- **`/tstack review` (`pr-feedback.md`):** Batch-classify redacted PR review comments via `jev_choice` into `bug`, `security`, `nitpick`, or `out_of_scope` to prioritize verification order.
- **`/tstack drift` (`drift-check.md`):** Quick semantic drift screen via `jev_noul` on redacted spec-vs-diff summary before deep Graphify path tracing.
