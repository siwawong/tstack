# Session Post-Mortem Diagnostics (`/tstack diagnose`, On-Demand)

Load ONLY when the user invokes `/tstack diagnose [session-id|path|symptom]` to investigate why a `tstack` session went wrong (skipped gate/skill, repeated work, compaction drift, unexpected cost/turns) or to convert a real failure into an `evals/` regression scenario.

## Hard Rules (Evidence-Only & Context-Safe)
1. **Citation Law:** Every finding MUST cite an exact `path:line` from a transcript or actual command output. **No citation = drop the finding.** Never invent token counts, prices, or timelines from memory.
2. **Strict Read-Only:** Never modify, move, or delete session transcripts.
3. **Context Safety:** A single JSONL transcript line can exceed 1 MB. Never dump full transcripts into chat—inspect compact summaries first (`transcript.jsonl` before `transcript_full.jsonl`), search with targeted line-numbered filters, and read only small line slices around cited events.
4. **Human Prompts Only:** Distinguish real user messages from hook output, system reminders, and tool results (in subagent transcripts, `"user"` is the parent agent).
5. **Intake First:** Never sweep an entire session blindly before confirming what the user expected vs. what happened.

## 5-Step Diagnostic Workflow
1. **Problem Intake:** Confirm (a) target session ID/path (or current session), (b) expected `tstack` behavior/gate, (c) observed failure, and (d) primary observable (`gate skip`, `repeated work`, `compaction drift`, `cost/turns`, `tool error`). If the request already scopes one concrete event, proceed directly.
2. **Locate Transcripts:** Resolve verified absolute paths for the main session transcript and any child subagent transcripts (e.g., AGY `<appDataDir>/brain/<conversation-id>/.system_generated/logs/transcript.jsonl`, Claude `~/.claude/projects/...`, Codex `~/.codex/sessions/...`). Quote the first prompt and timestamp to confirm the right session.
3. **Focused Multi-Dimension Audit:** Inspect the failing turn range (or dispatch read-only analyst subagents in parallel for long transcripts, passing exact absolute paths) across 5 dimensions:
   - **Skill & Gate Timeline:** Which `tstack` phase/reference loaded, and which Gate or Iron Law was skipped or weakened.
   - **Plan Adherence & Compaction:** Did compaction occur? Were already-completed tasks re-implemented or unledgered deviations made?
   - **Repeated Work & Stumbles:** Redundant tool loops, polling storms, broken commands, or ignored error output.
   - **Verification Integrity:** Were completion claims backed by fresh command output, or fabricated (`"should pass"`)?
   - **Turn / Context Hotspots:** Which tool outputs or pasted diffs bloated context most.
4. **Evidence Report:** Present a concise report with:
   - Session metadata (path, harness, model, verified turn range)
   - Root failure sequence with exact `path:line` citations
   - Top 1–3 concrete protocol or tooling gaps observed (distinguishing agent non-compliance vs. missing guardrail)
5. **Optional TDD-for-Skills Eval Conversion (Approval Required):** Ask if the user wants to distill the confirmed failure into a minimal pressure scenario in `evals/test_scenarios.yaml` (and/or a deterministic fixture in `evals/run_evals.py`). Never edit `skills/` or `evals/` until the user approves.
