# Phase 1 Deep Ideation: Reframe, TRIZ & Lite Arena (On-Demand)

Load ONLY when the user passes `--reframe` / `--arena` or when a `Project` spec involves a novel or contested architecture with no codebase precedent. Never load for `Small` specs, routine CRUD features, or clear bugfixes.

## Module A: Problem Reframing & Sharpening (`--reframe`)
Use when a raw requirement is ambiguous, misnamed, or under-specified before starting normal Phase 1 discovery:
1. **Disambiguate the Problem Frame:** If the request could name 2–3 different problems, list each with its standard term and the concrete signal that tells them apart. Pick the most likely frame and state why.
2. **Expert Vocabulary & Neighboring Analogies:** Surface 5–8 domain terms or architectural patterns (plus 1–2 neighboring fields solving the same shape, noting where each analogy breaks) ranked by how much each changes what gets built. Cite only concepts grounded in the codebase or verified sources—cut unverified citations.
3. **Deepen Without Bloating Scope (Sharpen):**
   - Name what a senior specialist would inspect or guard against that the prompt omitted.
   - Identify the rawest source material in the repo/data to start from instead of summaries.
   - Define what external/empirical check (besides human or AI opinion) will prove the design works.
   - Split open decisions into **Experiment-Settleable** (run a quick probe/spike and recommend from observed results) vs. **Product/Preference** (leave to the user).
4. **Restated Problem Brief:** Rewrite the requirement in 3–5 crisp lines using the clarified terms, then resume `references/phase1-req.md` Step 1.

## Module B: TRIZ Compact Software Pattern Catalog (False Compromises)
Use during `Project` Approaches Gate to test whether a design accepts an unnecessary trade-off ("higher throughput requires sacrificing durability").
- **Guard:** First verify a genuine technical contradiction exists. Theoretical bounds (e.g., CAP, physics) are immutable. If the architecture is already balanced, state `"No false compromise detected"`—never invent speculative layers.
- **Mandatory Liability Disclosure:** Every suggested pattern MUST declare its secondary operational trade-off:
  1. **Segmentation** *(sharding, worker pools, modular split)* — Trade-off: coordination & boundary serialization overhead.
  2. **Extraction / Taking Out** *(sidecars, interceptors, out-of-process isolation)* — Trade-off: IPC latency & extra operational unit.
  3. **Preliminary Action** *(memoization, cache warming, connection pooling, AOT)* — Trade-off: idle memory & startup latency.
  4. **Beforehand Cushioning** *(circuit breakers, stale-while-revalidate, bounded fallback queues)* — Trade-off: data staleness & fallback path maintenance.
  5. **Inversion** *(IoC, reactive streams, event-driven pull vs. push)* — Trade-off: indirection & harder stack-trace debugging.
  6. **Dynamics** *(adaptive batching, autoscaling, dynamic rate limits)* — Trade-off: boundary behavior unpredictability.
  7. **Intermediary** *(queues, event bus, mediator, API gateway)* — Trade-off: extra hop & redundancy requirement.
  8. **Cheap Dispensables** *(stateless/ephemeral workers & immutable runners)* — Trade-off: cold starts & no durable local disk state.

## Module C: Lite Architecture Arena (`--arena`, Opt-In Only)
Use ONLY when `--arena` is explicitly requested or two architectural shapes are closely contested on a high-stakes `Project` spec. Never enable by default.
1. **Frame (Coordinator):** Write a compact grounding brief (from Graphify recon + constraints) and **3–5 concrete gradeable rubric criteria** (e.g., invariant safety, boundary simplicity, migration risk, operational cost). Candidates see ONLY the grounding brief—never the rubric.
2. **Fan-Out (2 Isolated Candidates):** Spawn **2** zero-context subagents in parallel per `references/harness-tools.md` & `references/model-routing.md` (`arena-candidate`; passing `"Read <tstack-root>/references/worker-contract.md before acting."`, grounding brief, and isolated output paths `.tstack/arena-<slug>/candidate-1.md` and `candidate-2.md`—ensure `.tstack/` is excluded via `.git/info/exclude`). Ask each candidate for: concrete shape (types/signatures/boundaries), alternatives rejected, and secondary trade-offs. If one drops out, proceed with the remaining candidate and note it.
3. **Cross-Vendor Judge (When Available):** Dispatch **1** read-only judge per `references/model-routing.md` (`arena-judge`) using a model from a **different vendor** than the parent (when supported by the harness and user model profile) to score both candidates criterion-by-criterion against the rubric and recommend a base. On single-vendor harnesses, run a fresh zero-context judge on the `arena-judge` tier and explicitly note `Single-vendor judge`.
4. **Pick & Graft (Coordinator):**
   - Read both candidates end-to-end and compare your criterion-by-criterion scores with the judge. Pick the base a future maintainer can extend most easily without breaking invariants (tie-breaker: smaller API / cleaner boundary).
   - **Convergence / Divergence Signal:** If both candidates converge on one shape, adopt the consensus without grafting. If they diverge wildly, the problem framing was under-specified—run Module A (`--reframe`) before drafting.
   - **Graft:** Hand-integrate at most **1–2** stronger elements from the runner-up into the chosen base under one coherent mental model—never stitch conflicting designs together.
5. **Distill into Spec Section 2:** Summarize the chosen base, grafted improvements (with source), rejected alternatives, judge verdict, and secondary operational trade-offs directly inside `## 2. Approaches & Trade-offs` of `docs/designs/<slug>-spec.md`, then proceed to `references/phase1-req.md` Step 3 (`t-spec-lint` + Dual Goldfish Audit).
