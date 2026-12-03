#!/usr/bin/env bash
set -euo pipefail

SKILLS_ROOT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skills-root|-SkillsRoot)
      SKILLS_ROOT="${2:-}"
      shift 2
      ;;
    -h|--help)
      echo "Usage: t-skill-check.sh [--skills-root <path>]"
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown option: $1"
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -z "$SKILLS_ROOT" ]]; then
  TSTACK_DIR="$(dirname "$SCRIPT_DIR")"
  SKILLS_ROOT="$(dirname "$TSTACK_DIR")"
fi

if [[ ! -d "$SKILLS_ROOT" ]]; then
  echo "[ERROR] SkillsRoot not found: $SKILLS_ROOT"
  exit 1
fi

ERRORS=()
WARNINGS=()
add_err() { ERRORS+=("$1"); }
add_warn() { WARNINGS+=("$1"); }

TSTACK_ROOT="$SKILLS_ROOT/tstack"
SKILL_COUNT=0

check_bytes() {
  local label="$1"
  local file="$2"
  local size
  size="$(wc -c < "$file" | tr -d '[:space:]')"
  if [[ "$size" -gt 20480 ]]; then
    add_err "[ERROR] ByteBudget ($label): $size bytes exceeds 20 KB compaction hard limit."
  elif [[ "$size" -gt 16384 ]]; then
    add_warn "[WARN] ByteBudget ($label): $size bytes exceeds 16 KB soft warning threshold."
  fi
}

check_lines() {
  local label="$1"
  local file="$2"
  local max_lines="$3"
  local count
  count="$(wc -l < "$file" | tr -d '[:space:]')"
  if [[ "$count" -gt "$max_lines" ]]; then
    add_err "[ERROR] SizeBudget ($label): $count lines exceeds ${max_lines}-line budget."
  fi
}

check_pat() {
  local label="$1"
  local file="$2"
  local inv="$3"
  local pat="$4"
  if ! grep -Eiq -e "$pat" "$file"; then
    add_err "[ERROR] MissingInvariant ($label): Required invariant '$inv' missing."
  fi
}

for dir in "$SKILLS_ROOT"/*; do
  [[ -d "$dir" ]] || continue
  SKILL_COUNT=$((SKILL_COUNT + 1))
  name="$(basename "$dir")"
  skill_md="$dir/SKILL.md"

  if [[ ! -f "$skill_md" ]]; then
    add_err "[ERROR] Missing SKILL.md in '$name'."
    continue
  fi

  check_bytes "$name/SKILL.md" "$skill_md"

  # 1. Frontmatter validation
  first_line="$(head -n 1 "$skill_md" | tr -d '\r')"
  if [[ "$first_line" != "---" ]]; then
    add_err "[ERROR] Frontmatter ($name/SKILL.md): Missing YAML frontmatter."
  else
    fm="$(awk 'NR==1{next} /^---\r?$/{exit} {print}' "$skill_md" | tr -d '\r')"
    fm_name="$(printf "%s\n" "$fm" | sed -n 's/^name:[[:space:]]*\([^[:space:]]*\)[[:space:]]*$/\1/p' | head -n 1)"
    if [[ -z "$fm_name" ]]; then
      add_err "[ERROR] Frontmatter ($name/SKILL.md): Missing 'name' field."
    elif [[ "$fm_name" != "$name" ]]; then
      add_err "[ERROR] Frontmatter ($name/SKILL.md): name '$fm_name' does not match folder '$name'."
    fi
    if ! printf "%s\n" "$fm" | grep -Eq '^description:[[:space:]]*[^[:space:]]'; then
      add_err "[ERROR] Frontmatter ($name/SKILL.md): Missing 'description' field."
    elif ! printf "%s\n" "$fm" | grep -Eq '^description:[[:space:]]*"?Use when\b'; then
      add_err "[ERROR] Frontmatter ($name/SKILL.md): description must start with 'Use when...' (SDO triggering condition)."
    fi
    if printf "%s\n" "$fm" | grep -Eq '^model:[[:space:]]*'; then
      add_err "[ERROR] ModelPinning ($name/SKILL.md): YAML frontmatter must not hardcode 'model:' (use references/model-routing.md + tstack-models.md instead)."
    fi
    case "$name" in
      tstack-phase1|tstack-phase2|tstack-phase3|tstack-phase4)
        if ! printf "%s\n" "$fm" | grep -Eq '^disable-model-invocation:[[:space:]]*true[[:space:]]*$'; then
          add_err "[ERROR] InvocationPolicy ($name/SKILL.md): Wrapper skill must declare 'disable-model-invocation: true'."
        fi
        if ! grep -Fq '.gemini/config/plugins/t-stack' "$skill_md"; then
          add_err "[ERROR] PathFallback ($name/SKILL.md): Wrapper skill missing AGY plugin fallback path resolution."
        fi
        ;;
    esac
  fi

  # 2. Referenced relative paths
  while IFS= read -r ref; do
    [[ -z "$ref" ]] && continue
    if [[ ! -f "$dir/$ref" ]] && ! { [[ "$name" != "tstack" ]] && [[ -f "$TSTACK_ROOT/$ref" ]]; }; then
      add_err "[ERROR] BrokenRef ($name/SKILL.md): Referenced path '$ref' does not exist."
    fi
  done < <(grep -Eo '`(\.\./tstack/)?(SKILL\.md|references/[a-zA-Z0-9._-]+\.md|scripts/[a-zA-Z0-9._-]+\.(ps1|sh))`' "$skill_md" 2>/dev/null | tr -d '`' | sort -u || true)

  # 3. Orchestrator invariants
  if [[ "$name" == "tstack" ]]; then
    check_lines "tstack/SKILL.md" "$skill_md" 80
    check_pat "tstack/SKILL.md" "$skill_md" "Artifact-Only Handoff" "Artifact-Only Handoff"
    check_pat "tstack/SKILL.md" "$skill_md" "Language --th" "--th"
    check_pat "tstack/SKILL.md" "$skill_md" "Language --vi" "--vi"
    check_pat "tstack/SKILL.md" "$skill_md" "harness-tools.md" "references/harness-tools\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "pr-feedback.md" "references/pr-feedback\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "diagnose-session.md" "references/diagnose-session\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "drift-check.md" "references/drift-check\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "verify-harness.md" "references/verify-harness\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "qa-e2e.md" "references/qa-e2e\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "SUBAGENT-STOP" "<SUBAGENT-STOP>"
    check_pat "tstack/SKILL.md" "$skill_md" "worker-contract.md" "references/worker-contract\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "multi-repo.md" "references/multi-repo\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "help-guide.md" "references/help-guide\.md"
    check_pat "tstack/SKILL.md" "$skill_md" "Precedence" "Precedence"
    check_pat "tstack/SKILL.md" "$skill_md" "Disk-State Recovery" "Disk-State Recovery"
  fi

  # 4. Runtime hygiene guard
  while IFS= read -r bad; do
    [[ -z "$bad" ]] && continue
    rel="${bad#"$dir"/}"
    add_err "[ERROR] HygieneViolation ($name/$rel): Offline eval/test artifacts must live under repo-root 'evals/', not inside runtime skills."
  done < <(find "$dir" \( -type d \( -name "evals" -o -name "tests" -o -name "__tests__" \) \) -o \( -type f \( -name "test_scenarios.yaml" -o -name "test_scenarios.yml" -o -name "EVAL_CHECKLIST.md" -o -name "*.eval.yaml" -o -name "*.eval.yml" \) \) 2>/dev/null || true)
done

if [[ "$SKILL_COUNT" -eq 0 ]]; then
  add_err "[ERROR] No skill directories found under '$SKILLS_ROOT'."
fi

# Byte-size gate across all references/*.md
if [[ -d "$TSTACK_ROOT/references" ]]; then
  for ref_file in "$TSTACK_ROOT/references/"*.md; do
    [[ -f "$ref_file" ]] || continue
    check_bytes "references/$(basename "$ref_file")" "$ref_file"
  done
fi

# Key reference files & invariants
require_ref() {
  local rel="$1"
  local max_lines="$2"
  shift 2
  local full="$TSTACK_ROOT/references/$rel"
  if [[ ! -f "$full" ]]; then
    add_err "[ERROR] MissingFile: '$full' not found."
    return 0
  fi
  check_lines "$rel" "$full" "$max_lines"
  while [[ $# -ge 2 ]]; do
    check_pat "$rel" "$full" "$1" "$2"
    shift 2
  done
}

require_ref "multi-repo.md" 60 \
  "Handoff Flag" "--handoff" \
  "Refine Flag" "--refine" \
  "Resync Flag" "--resync-from"

require_ref "worker-contract.md" 20 \
  "No-Subagents Contract" "No-Subagents Contract" \
  "Coordinator-Only External Boundary" "Coordinator-Only External Boundary" \
  "Bounded Scope & Read Budget" "Bounded Scope & Read Budget"

require_ref "help-guide.md" 80 \
  "Help != Execute" "Help != Execute" \
  "Troubleshooting Matrix" "Troubleshooting Matrix"

require_ref "model-routing.md" 120 \
  "Abstract Capability Tiers" "Abstract Capability Tiers" \
  "R2+ Re-Audit Cap" 'R2\+ Re-Audit Cap' \
  "Phase-to-Role Routing Matrix" "Phase-to-Role Routing Matrix" \
  "Next-Phase Model Hint" "Next-Phase Model Hint"

require_ref "jev-routing.md" 120 \
  "Universal Secret Redaction Guard" "Universal Secret Redaction Guard" \
  "Hard Boundary" "Hard Boundary" \
  "Eval Judge Flag" "--judge"

require_ref "harness-tools.md" 90 \
  "AGY Subagent" "invoke_subagent" \
  "Codex Zero-Context" 'fork_turns:[[:space:]]*"none"' \
  "Claude Worktree" "EnterWorktree" \
  "Detached HEAD" "Detached HEAD" \
  "Audit Model Policy" "Audit Model Policy" \
  "R2+ Re-Audit Rule" 'R2\+ Re-Audit Rule' \
  "R2 Delta Rubric" "R2 Delta Audit" \
  "Evidence Re-Check" "Evidence-Only Re-Check" \
  "Cross-Phase Delta" "Cross-Phase Delta Handoff"

require_ref "phase0-doctor.md" 90 \
  "Doctor PS1" "t-doctor\.ps1" \
  "Doctor SH" "t-doctor\.sh" \
  "Setup PS1" "t-setup\.ps1" \
  "Setup SH" "t-setup\.sh" \
  "Read-Only" "Read-Only" \
  "Opt-In Consent" "Opt-In Consent" \
  "Fallback" "Fallback"

require_ref "phase1-req.md" 120 \
  "Graphify" "Graphify" \
  "Spec Lint" "t-spec-lint\.ps1" \
  "Zero-Context Audit" "ZERO prior chat history" \
  "Worker Contract" "worker-contract\.md" \
  "Gate 1 Draft State" "DRAFT_PENDING_GATE1" \
  "Semantic Contract" "Semantic Contract" \
  "Fast-Track Align" "Task-Type Fast-Track" \
  "Paraphrase-First" "Paraphrase-First" \
  "4-Way Triage ESCALATE" "ESCALATE" \
  "Left to Builder" "Left to Builder" \
  "Failure Conditions" "Failure Conditions" \
  "Claim Calibration" "CALIBRATE" \
  "Predecessor Reconcile" "Predecessor Context Reconciliation" \
  "Deep Ideation Ref" "phase1-deep-ideation\.md" \
  "Hard Gate 1" "HARD GATE"

require_ref "phase1-deep-ideation.md" 90 \
  "Reframe Flag" "--reframe" \
  "Arena Flag" "--arena" \
  "TRIZ Catalog" "TRIZ" \
  "Cross-Vendor Judge" "Cross-Vendor"

require_ref "phase2-plan.md" 120 \
  "Init PS1" "t-init\.ps1" \
  "Init SH" "t-init\.sh" \
  "Upstream Resync" "--resync-from" \
  "Gate 2" "Gate 2"

require_ref "phase3-tdd.md" 120 \
  "Iron Law TDD" "NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST" \
  "Iron Law Evidence" "NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE" \
  "Ledger PS1" "t-ledger\.ps1" \
  "Audit Model Policy" "Audit Model Policy" \
  "Cross-Phase Delta" "Cross-Phase Delta Handoff" \
  "Gate 3" "Gate 3"

require_ref "phase3-subagent.md" 90 \
  "Model Selection" "Model Selection Tiers" \
  "Audit Model Policy" "Audit Model Policy"

require_ref "phase4-ship.md" 120 \
  "Prove It Works" "Prove It Works" \
  "Verify Harness Ref" "references/verify-harness\.md" \
  "Auth Unreachable Tag" "VERIFIED-UNREACHABLE" \
  "PR Body Lint" "t-spec-lint\.sh.*--mode pr" \
  "Audit Model Policy" "Audit Model Policy" \
  "2-Round Cap" "2-Round Cap" \
  "Evidence Re-Check" "Evidence-Only Re-Check" \
  "Post-Step-3 Audit" "Post-Step-3 Audit" \
  "Cross-Phase Delta" "Cross-Phase Delta Handoff" \
  "Ship PS1" "t-ship\.ps1" \
  "Ship SH" "t-ship\.sh" \
  "Gate 4" "Gate 4"

require_ref "drift-check.md" 70 \
  "Graphify-First" "Graphify" \
  "Read-Only Guard" "Read-Only" \
  "Diff-Only Clean Signal" "No drift detected" \
  "Breaking Drift Tag" "Breaking Contract Drift"

require_ref "verify-harness.md" 120 \
  "Doctor Check" "Doctor" \
  "Auth Unreachable Tag" "VERIFIED-UNREACHABLE" \
  "Evidence Contract" "Evidence" \
  "Scoped Cleanup" "Cleanup" \
  "Playwright StorageState" "storageState" \
  "Verify Lint Gate" "t-spec-lint"

require_ref "test-and-debug.md" 90 \
  "Name the Break" "Name the Break" \
  "No Mirror Assertions" "No Mirror Assertions" \
  "Mutation Check" "Mutation Check" \
  "Edge-Case Analysis" "Edge-Case Analysis" \
  "Revert Verification" "Revert Verification" \
  "Root-Cause Tracing" "Backward Root-Cause Tracing" \
  "Condition Waiting" "Condition-Based Waiting"

require_ref "qa-e2e.md" 120 \
  "Retrofit Mode" "retrofit" \
  "API Regression Mode" "api-regression" \
  "E2E Review Mode" "e2e-review" \
  "QA Plan Mode" "plan" \
  "24 E2E Anti-Patterns" "AP-24" \
  "ISTQB Alignment" "ISTQB" \
  "Revert Verify Flag" "RevertVerify" \
  "QA Lint Gate" "t-spec-lint"

# Repo-level hook manifests & scripts check
REPO_CANDIDATE="$(dirname "$SKILLS_ROOT")"
if [[ -f "$REPO_CANDIDATE/.antigravity-plugin/plugin.json" ]]; then
  for hf in ".antigravity-plugin/hooks.json" "hooks/hooks.json" "hooks/run-hook.cmd" "hooks/agy-session-resume" "hooks/agy-usage-summary" "hooks/post-compact"; do
    if [[ ! -f "$REPO_CANDIDATE/$hf" ]]; then
      add_err "[ERROR] MissingHook: '$hf' not found at plugin root."
    fi
  done
fi

for us in "scripts/t-usage-core.py" "scripts/t-usage.ps1" "scripts/t-usage.sh"; do
  if [[ ! -f "$TSTACK_ROOT/$us" ]]; then
    add_err "[ERROR] MissingScript: '$us' not found under skills/tstack/."
  fi
done

for w in "${WARNINGS[@]:-}"; do
  [[ -n "$w" ]] && echo "$w"
done

if [[ ${#ERRORS[@]} -gt 0 ]]; then
  echo "=== TSTACK SKILL CHECK: FAIL (${#ERRORS[@]} error(s)) ==="
  for e in "${ERRORS[@]}"; do
    echo "$e"
  done
  exit 1
fi

echo "PASS: Checked $SKILL_COUNT skills under '$SKILLS_ROOT' (0 errors, ${#WARNINGS[@]} warning(s))"
exit 0
