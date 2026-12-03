# Doc-vs-Code Drift Check (`/tstack drift`, On-Demand)

Load ONLY when the user invokes `/tstack drift [path|slug] [--en|--th|--vi]` or asks to check consistency between design specs / module `README.md` contracts and live code. Honor `--en` (default), `--th`, or `--vi` for prose while keeping paths, symbols, and tags verbatim in English.

## Rule 0: Strict Read-Only Protocol
Never modify source code, specs, READMEs, worktrees, or git state during a drift check. Output the report directly in chat (write `<YYYY-MM-DD>_DRIFT_REPORT.md` ONLY if the user explicitly asks to save a file).

## Step 1: Graphify AST Sync & Target Discovery
1. **Sync AST Graph (Zero-Token):** Run `scripts/t-graph.ps1` (Windows) or `scripts/t-graph.sh` (Unix) from the `tstack` skill dir (multi-repo: pass `-RepoPath <r1>,<r2>` / `--repo <r1> --repo <r2>`). Fall back to targeted `rg` only if `t-graph` reports `FALLBACK`.
2. **Resolve Targets:**
   - If `[path|slug]` is specified: inspect that file, directory, or `docs/designs/<slug>-spec.md`.
   - If omitted: scan `docs/designs/*-spec.md` (and any module `README.md` containing `Interface` / `Invariants` / `Side Effects` sections if requested). If no target docs exist, say so in 1 line and stop.

## Step 2: 2-Way Drift Analysis (Graphify-First, Sequential)
Process one target document at a time to protect the context window. For each document:
1. **Extract Claims & Symbols:** List concrete endpoints, DB tables/columns, types/DTOs, file paths, invariants, and `AC-*` behaviors stated in the document. *(If `# jev: enabled`, optionally run a quick `jev_noul` semantic screen on redacted summaries per `references/jev-routing.md` before deep path tracing.)*
2. **Locate Live Code via Graphify:** Query **Graphify** MCP/CLI first to resolve referenced symbols, callers, and files; read ONLY targeted line ranges from current source files (never rely on memory).
3. **Compare 2 Ways:**
   - **Doc -> Code:** Flag *Missing Features* (described in doc, absent in code), *Incomplete Models/Schemas* (missing fields/endpoints/status codes), *Logic Shortcuts* (hardcoded values where dynamic logic was specified), and *Architectural Divergence* (different pattern/library/boundary than approved).
   - **Code -> Doc:** Flag significant public contracts, endpoints, schema fields, or invariants added/changed in live code that are missing or stale in the spec/contract `README.md`.

## Step 3: Severity & Diff-Only Report
Report **ONLY divergences**—never summarize what matches or works. If a document matches live code, output `No drift detected` under its heading.

Group findings per document (`## <doc-path>`) using 3 severity tags with exact `file:line` citations:
- **`[Breaking Contract Drift]`:** Mismatched API/DTO/DB schema, auth boundary, or `[FROZEN Contract-Rev]` violation between doc and code.
- **`[Stale Doc]`:** Outdated paths, renamed symbols, or superseded decisions that no longer match current implementation.
- **`[Undocumented Behavior]`:** Material behavior, side effect, or invariant present in code but absent from the design/contract doc.

End with at most 3 concrete next actions (e.g., missing doc-to-code file links that make future drift checks cheaper, or running `/tstack-phase2 <slug> --resync-from <repo>` when an upstream contract drifted).
