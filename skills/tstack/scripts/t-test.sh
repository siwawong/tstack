#!/usr/bin/env bash
set -euo pipefail

REPO_PATH="."
CMD=""
EXPECT_FAIL=false
REVERT_VERIFY=false
USE_RTK=false
BASE_REF=""
REVERT_FILES=""
TAIL_LINES=35

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo|-r)
      REPO_PATH="$2"
      shift 2
      ;;
    --cmd|-c)
      CMD="$2"
      shift 2
      ;;
    --expect-fail|--red)
      EXPECT_FAIL=true
      shift
      ;;
    --revert-verify)
      REVERT_VERIFY=true
      shift
      ;;
    --use-rtk)
      USE_RTK=true
      shift
      ;;
    --base|-b)
      BASE_REF="$2"
      shift 2
      ;;
    --revert-files)
      REVERT_FILES="$2"
      shift 2
      ;;
    --tail|-n)
      TAIL_LINES="$2"
      shift 2
      ;;
    *)
      echo "[ERROR] Unknown option: $1"
      echo "Usage: $0 [--repo <path>] [--cmd \"<test command>\"] [--expect-fail | --revert-verify [--base <ref>] [--revert-files \"a,b\"]] [--tail <N>]"
      exit 1
      ;;
  esac
done

if [[ "$EXPECT_FAIL" == true && "$REVERT_VERIFY" == true ]]; then
  echo "[ERROR] --expect-fail and --revert-verify are mutually exclusive."
  exit 2
fi

if [[ "$TAIL_LINES" -lt 5 ]]; then
  TAIL_LINES=5
fi

if [[ ! -d "$REPO_PATH" ]]; then
  echo "[ERROR] RepoPath not found: '$REPO_PATH'"
  exit 1
fi

cd "$REPO_PATH"
RESOLVED_REPO="$(pwd)"
REPO_NAME="$(basename "$RESOLVED_REPO")"
BRANCH="(non-git)"

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  BRANCH="$(git branch --show-current 2>/dev/null || true)"
  [[ -z "$BRANCH" ]] && BRANCH="(detached)"
  REPO_TOP="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$REPO_TOP" ]] && REPO_NAME="$(basename "$REPO_TOP")"
fi

detect_test_cmd() {
  if ls ./*.sln ./*.csproj >/dev/null 2>&1; then
    CMD="dotnet test --nologo --verbosity minimal"
    RUNNER_LABEL="dotnet test"
    return 0
  fi
  if [[ -f "package.json" ]] && grep -q '"test"' package.json && ! grep -q 'no test specified' package.json; then
    if [[ -f "pnpm-lock.yaml" ]]; then
      CMD="pnpm test"; RUNNER_LABEL="pnpm test"
    elif [[ -f "yarn.lock" ]]; then
      CMD="yarn test"; RUNNER_LABEL="yarn test"
    else
      CMD="npm test"; RUNNER_LABEL="npm test"
    fi
    return 0
  fi
  if [[ -f "pyproject.toml" || -f "pytest.ini" || -d "tests" ]] && command -v pytest >/dev/null 2>&1; then
    CMD="pytest -q"; RUNNER_LABEL="pytest"
    return 0
  fi
  if [[ -f "Cargo.toml" ]]; then
    CMD="cargo test --quiet"; RUNNER_LABEL="cargo test"
    return 0
  fi
  if [[ -f "go.mod" ]]; then
    CMD="go test ./..."; RUNNER_LABEL="go test"
    return 0
  fi
  return 1
}

RUNNER_LABEL="custom"
if [[ -z "$CMD" ]]; then
  if ! detect_test_cmd; then
    echo "[ERROR] No test runner detected in '$RESOLVED_REPO'. Pass --cmd \"<test command>\"."
    exit 1
  fi
fi

if [[ "$BRANCH" == "main" || "$BRANCH" == "master" ]]; then
  echo "[WARN] Running tests on protected branch '$BRANCH' in '$REPO_NAME'. Ensure edits stay in a feat/<slug> worktree."
fi

TMP_LOG="$(mktemp)"
TMP_WT_PARENT=""
TMP_WT=""
cleanup_tmp() {
  rm -f "$TMP_LOG"
  if [[ -n "$TMP_WT" ]]; then
    cd "$RESOLVED_REPO" 2>/dev/null || true
    git worktree remove --force "$TMP_WT" >/dev/null 2>&1 || true
    git worktree prune >/dev/null 2>&1 || true
  fi
  if [[ -n "$TMP_WT_PARENT" && -d "$TMP_WT_PARENT" ]]; then
    rm -rf "$TMP_WT_PARENT" >/dev/null 2>&1 || true
  fi
}
trap cleanup_tmp EXIT

print_actionable_lines() {
  local log_file="${1:-$TMP_LOG}"
  local total_l
  total_l="$(wc -l < "$log_file" | tr -d ' ')"
  if [[ "$total_l" -le "$TAIL_LINES" ]]; then
    cat "$log_file"
    return
  fi
  local matched
  matched="$(grep -Ei 'FAIL|FAILED|ERROR|EXCEPTION|ASSERT|EXPECTED|ACTUAL|PANIC|TRACEBACK|^[[:space:]]*at[[:space:]]+|^[[:space:]]*E[[:space:]]+' "$log_file" || true)"
  local matched_count=0
  if [[ -n "$matched" ]]; then
    matched_count="$(printf '%s\n' "$matched" | wc -l | tr -d ' ')"
  fi
  if [[ "$matched_count" -gt 0 && "$matched_count" -le "$TAIL_LINES" ]]; then
    local tail_budget=$(( TAIL_LINES - matched_count ))
    [[ "$tail_budget" -lt 5 ]] && tail_budget=5
    {
      printf '%s\n' "$matched"
      echo "--- tail ---"
      tail -n "$tail_budget" "$log_file"
    } | tail -n "$TAIL_LINES"
  else
    tail -n "$TAIL_LINES" "$log_file"
  fi
}

if [[ "$REVERT_VERIFY" == true ]]; then
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "[ERROR] --revert-verify requires a Git repository."
    exit 2
  fi
  HEAD_SHA="$(git rev-parse HEAD 2>/dev/null || true)"
  if [[ -z "$HEAD_SHA" ]]; then
    echo "[ERROR] --revert-verify requires at least one commit (HEAD)."
    exit 2
  fi

  RESOLVED_BASE=""
  if [[ -n "$BASE_REF" ]]; then
    if git rev-parse --verify --quiet "${BASE_REF}^{commit}" >/dev/null 2>&1; then
      RESOLVED_BASE="$BASE_REF"
    fi
  else
    for cand in origin/main origin/master main master HEAD~1; do
      cand_sha="$(git rev-parse --verify --quiet "${cand}^{commit}" 2>/dev/null || true)"
      if [[ -n "$cand_sha" && "$cand_sha" != "$HEAD_SHA" ]]; then
        RESOLVED_BASE="$cand"
        break
      fi
    done
  fi

  if [[ -z "$RESOLVED_BASE" ]]; then
    echo "[ERROR] Could not resolve a valid --base distinct from HEAD. Pass --base <ref>."
    exit 2
  fi

  TARGET_FILES=()
  if [[ -n "$REVERT_FILES" ]]; then
    IFS=',' read -r -a raw_files <<< "$REVERT_FILES"
    for rf in "${raw_files[@]}"; do
      rf_clean="$(echo "$rf" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' | tr '\\' '/')"
      [[ -n "$rf_clean" ]] && TARGET_FILES+=("$rf_clean")
    done
  else
    while IFS= read -r cf; do
      cf_clean="$(echo "$cf" | tr -d '\r' | tr '\\' '/')"
      [[ -z "$cf_clean" ]] && continue
      if ! echo "$cf_clean" | grep -qiE '(^|/)((tests?|__tests__|spec|specs|evals|docs)/|.*\.(test|spec)\.[^/]+$|test_[^/]+$|.*_test\.[^/]+$|.*\.md$)'; then
        TARGET_FILES+=("$cf_clean")
      fi
    done < <(git diff --name-only "$RESOLVED_BASE" 2>/dev/null || true)
  fi

  if [[ "${#TARGET_FILES[@]}" -eq 0 ]]; then
    echo "[ERROR] No production files found to revert against '$RESOLVED_BASE'. Pass --revert-files '<path1,path2>'."
    exit 2
  fi

  # Step A: Verify tests are currently GREEN
  set +e
  bash -c "$CMD" >"$TMP_LOG" 2>&1
  PRE_EXIT=$?
  set -e

  echo "=== TSTACK TEST RUN ($REPO_NAME | $BRANCH | REVERT VERIFY) ==="
  echo "Command : $CMD"
  echo "BaseRef : $RESOLVED_BASE"
  echo "Revert  : $(IFS=', '; echo "${TARGET_FILES[*]}")"

  if [[ "$PRE_EXIT" -ne 0 ]]; then
    echo "Result  : FAIL [REVERT PRECONDITION] Current tests failed before revert (exit $PRE_EXIT)."
    print_actionable_lines "$TMP_LOG"
    exit 1
  fi

  # Step B: Non-destructive disposable detached worktree revert check
  TMP_WT_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/tstack-revert-XXXXXX")"
  TMP_WT="$TMP_WT_PARENT/wt"
  if ! git worktree add --detach "$TMP_WT" HEAD >/dev/null 2>&1; then
    echo "[ERROR] Failed to create disposable temp worktree for --revert-verify."
    exit 1
  fi

  # Sync uncommitted non-reverted files (e.g. uncommitted new/edited tests) into temp worktree
  is_target_file() {
    local check="$1"
    for tf in "${TARGET_FILES[@]}"; do
      [[ "$tf" == "$check" ]] && return 0
    done
    return 1
  }
  while IFS= read -r pline; do
    [[ "${#pline}" -lt 4 ]] && continue
    st="${pline:0:2}"
    rel="${pline:3}"
    rel="${rel#\"}"
    rel="${rel%\"}"
    [[ "$rel" == *" -> "* ]] && rel="${rel##* -> }"
    rel="${rel#\"}"
    rel="${rel%\"}"
    rel="${rel//\\//}"
    is_target_file "$rel" && continue
    if [[ "$st" == *D* ]]; then
      rm -f "$TMP_WT/$rel" 2>/dev/null || true
    elif [[ -f "$RESOLVED_REPO/$rel" ]]; then
      mkdir -p "$(dirname "$TMP_WT/$rel")"
      cp -f "$RESOLVED_REPO/$rel" "$TMP_WT/$rel"
    fi
  done < <(git status --porcelain 2>/dev/null || true)

  # Revert ONLY target production files inside disposable temp worktree
  (
    cd "$TMP_WT"
    for tf in "${TARGET_FILES[@]}"; do
      if git cat-file -e "${RESOLVED_BASE}:${tf}" 2>/dev/null; then
        git checkout "$RESOLVED_BASE" -- "$tf" >/dev/null 2>&1 || true
      else
        rm -f "$TMP_WT/$tf" 2>/dev/null || true
      fi
    done
    bash -c "$CMD"
  ) >"$TMP_LOG" 2>&1 && REV_EXIT=0 || REV_EXIT=$?

  REV_LINES="$(wc -l < "$TMP_LOG" | tr -d ' ')"
  echo "Lines   : $REV_LINES total (reverted run)"
  if [[ "$REV_EXIT" -ne 0 ]]; then
    echo "Result  : PASS [REVERT VERIFIED] (exit $REV_EXIT)"
    echo "--- Reverted Failure Summary (max $TAIL_LINES lines) ---"
    print_actionable_lines "$TMP_LOG"
    exit 0
  else
    echo "Result  : FAIL [REVERT VIOLATION] Tests still passed after reverting production files (exit 0)."
    tail -n 10 "$TMP_LOG"
    exit 1
  fi
fi

can_wrap_with_rtk() {
  local raw="$1"
  local trimmed
  trimmed="$(printf '%s' "$raw" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  [[ -z "$trimmed" ]] && return 1
  # Reject newlines/CR, double-wrap, leading KEY=VAL, and shell metacharacters
  case "$raw" in
    *$'\n'*|*$'\r'*) return 1 ;;
  esac
  printf '%s' "$trimmed" | grep -Eiq '^rtk([[:space:]]|$)' && return 1
  printf '%s' "$trimmed" | grep -Eq '^[A-Za-z_][A-Za-z0-9_]*=' && return 1
  printf '%s' "$trimmed" | grep -Eq '(&&|\|\||[;|><&`]|[$][(])' && return 1
  printf '%s' "$trimmed" | grep -Eq '^(pytest|cargo test|go test|npm test|pnpm test|yarn test|dotnet test)([[:space:]]|$)' || return 1
  command -v rtk >/dev/null 2>&1 || return 1
  return 0
}

EXEC_CMD="$CMD"
if [[ "$USE_RTK" == true && "$REVERT_VERIFY" == false ]] && can_wrap_with_rtk "$CMD"; then
  EXEC_CMD="rtk $(printf '%s' "$CMD" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
fi

set +e
bash -c "$EXEC_CMD" >"$TMP_LOG" 2>&1
EXIT_CODE=$?
set -e

TOTAL_LINES="$(wc -l < "$TMP_LOG" | tr -d ' ')"
MODE_LABEL="GREEN/SUITE"
[[ "$EXPECT_FAIL" == true ]] && MODE_LABEL="RED (ExpectFail)"

echo "=== TSTACK TEST RUN ($REPO_NAME | $BRANCH | $MODE_LABEL) ==="
echo "Command : $EXEC_CMD"
echo "Lines   : $TOTAL_LINES total"

if [[ "$EXPECT_FAIL" == true ]]; then
  if [[ "$EXIT_CODE" -ne 0 ]]; then
    echo "Result  : PASS [RED VERIFIED] (exit $EXIT_CODE)"
    echo "--- Failure Summary (max $TAIL_LINES lines) ---"
    print_actionable_lines
    exit 0
  else
    echo "Result  : FAIL [RED VIOLATION] Test passed before implementation (exit 0)."
    tail -n 10 "$TMP_LOG"
    exit 1
  fi
fi

if [[ "$EXIT_CODE" -eq 0 ]]; then
  echo "Result  : PASS ($RUNNER_LABEL, exit 0)"
  if [[ "$TOTAL_LINES" -gt 0 ]]; then
    echo "--- Summary Tail ---"
    tail -n 8 "$TMP_LOG"
  fi
  exit 0
else
  echo "Result  : FAIL ($RUNNER_LABEL, exit $EXIT_CODE)"
  echo "--- Failure Summary (max $TAIL_LINES lines) ---"
  print_actionable_lines
  exit "$EXIT_CODE"
fi
