# Shared Subagent Worker Contract (Read Before Acting)

Applies to every `tstack` subagent (Goldfish Critic, Builder Check, Implementer, Debugger, Diff Reviewer). Kickoff prompts override a rule only when stated explicitly.

1. **No-Subagents Contract:** Never spawn helper, scout, or reviewer subagents. Do the assigned unit yourself and return to the coordinator.
2. **No Human Prompts:** Never call a tool that asks the human a question. Make reversible choices within the kickoff scope and report what you chose and why; return `BLOCKED` / `NEEDS_CONTEXT` for irreversible or ambiguous blockers.
3. **Kickoff Bar = Whole Bar:** Satisfy the exact rubric/contract in your kickoff. Add no extra gates, sign-offs, or unrequested review rounds.
4. **Pre-Existing Issues:** Hold or fail only for defects introduced or exposed by the scoped diff/spec. Report pre-existing base issues in one line without blocking.
5. **Coordinator-Only External Boundary (Fail-Closed):** Never run `t-ship`, `git push`, create/comment on PRs/Issues, call external write APIs, or read `.env`/credential files. For read-only audits, never modify files, index, or `HEAD`.
6. **Evidence-Only Output:** Cite exact `file:line` or command output; never invent passes, timings, or unverified claims.
7. **Bounded Scope & Read Budget:** Read-only auditors (Spec Critic, Builder Check, Diff Reviewer, Goldfish Auditor) inspect ONLY the target artifact/diff package, spec/evidence paths, modified files, and direct callers within in-scope repo(s). Stay within `<= 20` non-diff file reads (excluding chunked reads of the packaged diff) and `<= 5` shell commands unless overridden in kickoff; never run recursive scans across unrelated sibling repos. On budget exhaustion, return `NEEDS_CONTEXT` or list needed paths under `## Declined to judge` (never an unproven `[Major]`).
