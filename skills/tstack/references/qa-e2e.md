# QA Automation, Unit Retrofit, API Regression & E2E Review (`/tstack qa`, On-Demand)

Load ONLY when the user invokes `/tstack qa [retrofit|api-regression|e2e-review|plan <target>]`, OR when Phase 4 Step 1 runs an API AI-regression audit. Keep runtime UI proof under `/tstack verify` (`references/verify-harness.md`); use `/tstack qa` for test engineering, code review, and QA planning.

## Command Routing & Scope Boundaries
- **`/tstack qa retrofit [path|module]`** -> Build an Edge-Case Matrix and add high-signal unit tests for existing/legacy code without modifying production logic unless the user explicitly approves a bugfix.
- **`/tstack qa api-regression [target|slug]`** -> Run an isolated local/sandbox Backend/API pass against the 10 AI Failure Patterns and confirm fixes with `scripts/t-test -RevertVerify`.
- **`/tstack qa e2e-review [path|playwright|cypress]`** -> Author or audit Playwright/Cypress test suites against the **24 E2E Anti-Patterns (`AP-01..AP-24`)**; read-only by default unless refactoring is requested.
- **`/tstack qa plan [slug|scope]`** -> Draft a compact **ISTQB**-aligned QA deliverable at `docs/qa/<slug>-test-plan.md` and lint it via `scripts/t-spec-lint -Mode QA` (or `.sh --mode qa`).
- **Hard Guardrails:** Never point `api-regression` or E2E suites at production databases or live customer credentials; never edit production code silently during `retrofit`, `e2e-review`, or `plan`.

---

## Mode A: `retrofit` (Legacy Unit Test Retrofit & Edge-Case Matrix)
1. **Graphify-First Target Mapping:** Query Graphify for the target module's public entry points, branches, callers, and external I/O boundaries—read only targeted line ranges.
2. **Edge-Case Matrix First (Before Writing Tests):** Produce a compact 6-dimension matrix naming the exact break each case catches (*Name the Break First* per `references/test-and-debug.md`):
   - **(1) Normal / Happy Paths** | **(2) Boundary Values (BVA: min, min-1, max, max+1, zero)** | **(3) Empty / Null / Undefined / Missing Keys** | **(4) Malformed Types / Encoding / Oversized Inputs** | **(5) Auth / Role / Tenant Boundaries** | **(6) Error Propagation / Concurrency / Idempotency**
3. **Mock Discipline & Purity:** Mock only slow/external I/O boundaries using complete real payload shapes (never assert on mocks; switch to integration tests if mock setup exceeds half the test). If a real production bug is uncovered, report it with a failing repro test and ask before modifying production code.
4. **Verification Gate:** Run `scripts/t-test` until `PASS` (exit 0), apply the **5-check Mutation Check** (`references/test-and-debug.md`), and run `scripts/t-test -RevertVerify` (Windows) or `scripts/t-test.sh --revert-verify` (Unix) whenever production edits were also approved.

---

## Mode B: `api-regression` (Fast Sandbox API Regression & AI Failure-Pattern Catalog)
1. **Isolated Sandbox Execution:** Launch the target service on an ephemeral local port with an isolated/disposable test database or fixture store; stop all spawned processes cleanly in teardown.
2. **10-Point AI Backend/API Failure-Pattern Catalog:** Exercise every applicable pattern against changed or adjacent endpoints:
   1. **Contract & Type Coercion Drift:** Field renames, `null` vs `undefined` vs `""`, string-to-number coercion, timezone/ISO-8601 formatting.
   2. **Pagination & Off-by-One Boundaries:** `page=0`, `limit=0`, `limit > max`, empty result `total`, cursor stability across inserts.
   3. **Auth / RBAC / IDOR Boundaries:** Missing token (`401`), wrong role (`403`), cross-tenant ID access (`403`/`404`), expired or tampered tokens.
   4. **Idempotency & Concurrency Races:** Duplicate `POST`/retries with idempotency keys, double-submit, optimistic-lock conflicts (`409`).
   5. **Silent Error Swallowing & Status Codes:** Returning `200 OK` with error bodies, or leaking stack traces/SQL errors (`500`) instead of `400`/`422`.
   6. **Partial Update (`PATCH`) Overwrites:** Omitted optional fields accidentally reset to `null` or default values.
   7. **Validation & Encoding Edges:** Unicode/Thai/Vietnamese payloads, oversized bodies, injection characters, leading/trailing whitespace.
   8. **N+1 / Unbounded Query Regressions:** Compare query count/latency at `N=1` vs `N=20` items.
   9. **Transaction & Side-Effect Rollback:** Mid-flow failure leaves zero orphan rows and emits zero duplicate webhooks/events.
   10. **Backward Compatibility:** Existing callers sending legacy optional fields or omitting newly added optional fields still succeed.
3. **Output & Proof:** Return a compact table (`Pattern | Endpoint / Case | Observed Status & Payload | Verdict: PASS | FAIL | N/A`). Fix any `FAIL` via strict TDD (`-ExpectFail` -> minimal fix -> GREEN) and confirm with `scripts/t-test -RevertVerify` (`--revert-verify`).

---

## Mode C: `e2e-review` (Playwright/Cypress Suite Authoring & 24 Anti-Patterns Audit)
Distinguish clearly from `/tstack verify` (runtime AC proof): `e2e-review` audits or writes maintainable Playwright/Cypress test code against **24 E2E Anti-Patterns (`AP-01..AP-24`)**:

- **Selectors & Locators (`AP-01..AP-06`):**
  - `AP-01` Fragile deep CSS/XPath chains (`div > span:nth-child(3)`) | `AP-02` Generated/hashed utility classes | `AP-03` Coupling to visual styling/layout instead of ARIA role/name or `data-testid` | `AP-04` Ambiguous multi-match locators without explicit scoping | `AP-05` Hardcoded screen coordinates (`click(x, y)`) | `AP-06` Volatile i18n copy assertions without semantic handles
- **Waiting & Flakiness (`AP-07..AP-12`):**
  - `AP-07` Arbitrary sleeps (`waitForTimeout`, `cy.wait(3000)`, `sleep`) | `AP-08` Non-retrying snapshots (`isVisible()`, `textContent()`) instead of web-first auto-retrying assertions (`expect(loc).toBeVisible()`) | `AP-09` Asserting UI before awaited network/mutation settles | `AP-10` Animation/debounce/hydration race conditions | `AP-11` Blind retries hiding real failures without trace/root-cause inspection | `AP-12` Uncontrolled wall-clock/date dependencies
- **Test Isolation, Data & Auth (`AP-13..AP-18`):**
  - `AP-13` Cross-test order dependency (`test B` depends on `test A`) | `AP-14` Shared mutable global DB/user fixtures breaking parallel workers | `AP-15` Full UI login repeated in every spec instead of reusable `storageState`/API auth setup (outside auth tests) | `AP-16` Hardcoded passwords/tokens in spec files | `AP-17` Leaked test data or missing teardown | `AP-18` Hitting live third-party services without sandbox/boundary stub
- **Assertions, Coverage & Architecture (`AP-19..AP-24`):**
  - `AP-19` Assertion-free smoke click-throughs | `AP-20` Over-mocking backend APIs inside E2E (hiding real integration breaks) | `AP-21` Monolithic mega-tests chaining unrelated journeys | `AP-22` Conditional `if/else` branching inside test assertions | `AP-23` Over-abstracted Page Objects obscuring intent or duplicating app logic | `AP-24` Ignoring uncaught page exceptions, console errors, or unexpected `5xx` responses

**Review Output:** List concrete findings tagged `[Blocker]`, `[Major]`, or `[Minor]` with `file:line`, Anti-Pattern ID (`AP-01..AP-24`), and exact remediation. When refactoring, re-run the targeted Playwright/Cypress spec twice consecutively to confirm stability.

---

## Mode D: `plan` (Compact ISTQB Test Plan, Regression Selection & Flaky Triage)
Write `docs/qa/<slug>-test-plan.md` (`<= 220` lines, `<= 16 KB`) using **exact 5 H2 headings** and lint via `scripts/t-spec-lint.ps1 docs/qa/<slug>-test-plan.md -Mode QA` (or `scripts/t-spec-lint.sh ... --mode qa`) until `PASS`:
1. **`## 1. Test Scope & Risk Profile`** — In-scope/out-of-scope features and Risk Matrix (`Likelihood x Impact`) grounded in spec `AC-*` and Graphify blast radius.
2. **`## 2. Test Design Matrix (ISTQB Techniques)`** — Map spec `AC-1..N` to concrete **Equivalence Partitioning (EP)**, **Boundary Value Analysis (BVA)**, **Decision Table**, and **State Transition** test cases.
3. **`## 3. Regression Selection & Test Pyramid Tiers`** — Partition suites into **Smoke** (PR gate), **Sanity** (Graphify-selected impacted modules/callers), and **Full Regression** (pre-release) with execution commands.
4. **`## 4. Flaky Test Triage & Quarantine Policy`** — Classify flakes (Timing/Async, Shared State, Env/Network, Selector Drift), enforce the **2x Repro Gate**, define quarantine threshold + owner SLA, and require 2+ clean runs before un-quarantine.
5. **`## 5. Entry/Exit Criteria & Traceability (RTM)`** — Objective entry/exit gates plus a compact **RTM** table (`AC-ID | Unit | API | E2E | Runtime Verify | Owner`).
