#!/usr/bin/env bash
set -euo pipefail

REPO_PATH="."
BASE_BRANCH=""
FORGE="auto"
SYNC_BASE=false
SKIP_FETCH=false
VERIFY_ONLY=false
DRY_RUN=false
TITLE=""
BODY_FILE=""
DRAFT=false
LINT_CMD=""
BUILD_CMD=""
TEST_CMD=""
SKIP_LINT=false
SKIP_BUILD=false
SKIP_TESTS=false
TAIL_LINES=35

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo|-r)        REPO_PATH="$2"; shift 2 ;;
    --base|-b)        BASE_BRANCH="$2"; shift 2 ;;
    --forge)          FORGE="$(echo "$2" | tr '[:upper:]' '[:lower:]')"; shift 2 ;;
    --sync-base)      SYNC_BASE=true; shift ;;
    --skip-fetch)     SKIP_FETCH=true; shift ;;
    --verify-only)    VERIFY_ONLY=true; shift ;;
    --dry-run)        DRY_RUN=true; shift ;;
    --title|-t)       TITLE="$2"; shift 2 ;;
    --body-file|-f)   BODY_FILE="$2"; shift 2 ;;
    --draft)          DRAFT=true; shift ;;
    --lint-cmd)       LINT_CMD="$2"; shift 2 ;;
    --build-cmd)      BUILD_CMD="$2"; shift 2 ;;
    --test-cmd)       TEST_CMD="$2"; shift 2 ;;
    --skip-lint)      SKIP_LINT=true; shift ;;
    --skip-build)     SKIP_BUILD=true; shift ;;
    --skip-tests)     SKIP_TESTS=true; shift ;;
    --tail|-n)        TAIL_LINES="$2"; shift 2 ;;
    *)
      echo "[ERROR] Unknown option: $1"
      echo "Usage: $0 [--repo <path>] [--base <branch>] [--forge auto|github|gitlab|azure|bitbucket] [--sync-base] [--skip-fetch] [--verify-only] [--dry-run] [--title \"<title>\"] [--body-file <file>] [--draft] [--lint-cmd \"<cmd>\"] [--build-cmd \"<cmd>\"] [--test-cmd \"<cmd>\"] [--skip-lint] [--skip-build] [--skip-tests] [--tail <N>]"
      exit 1
      ;;
  esac
done

case "$FORGE" in
  auto|github|gitlab|azure|bitbucket) ;;
  *) echo "[ERROR] Invalid --forge '$FORGE'. Use: auto|github|gitlab|azure|bitbucket"; exit 1 ;;
esac

[[ "$TAIL_LINES" -lt 5 ]] && TAIL_LINES=5

if [[ ! -d "$REPO_PATH" ]]; then
  echo "[ERROR] RepoPath not found: '$REPO_PATH'"
  exit 1
fi

RESOLVED_BODY_FILE=""
if [[ -n "$BODY_FILE" ]]; then
  if [[ ! -f "$BODY_FILE" ]]; then
    echo "[ERROR] BodyFile not found: '$BODY_FILE'"
    exit 1
  fi
  RESOLVED_BODY_FILE="$(cd "$(dirname "$BODY_FILE")" && pwd)/$(basename "$BODY_FILE")"
fi

cd "$REPO_PATH"
RESOLVED_REPO="$(pwd)"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "[ERROR] '$RESOLVED_REPO' is not a Git repository."
  exit 1
fi

REPO_TOP="$(git rev-parse --show-toplevel)"
REPO_NAME="$(basename "$REPO_TOP")"
BRANCH="$(git branch --show-current 2>/dev/null || true)"

if [[ -z "$BRANCH" ]]; then
  echo "[ERROR] Detached HEAD in '$REPO_NAME'. Checkout a named feat/<slug> branch before shipping."
  exit 1
fi

if [[ "$BRANCH" == "main" || "$BRANCH" == "master" ]]; then
  echo "[ERROR] Refusing to ship from protected branch '$BRANCH' in '$REPO_NAME'. Use an isolated feat/<slug> worktree."
  exit 1
fi

DIRTY_OUT="$(git status --porcelain)"
if [[ -n "$DIRTY_OUT" ]]; then
  DIRTY_COUNT="$(printf '%s\n' "$DIRTY_OUT" | wc -l | tr -d ' ')"
  echo "[ERROR] Dirty working tree in '$REPO_NAME' ($DIRTY_COUNT uncommitted item(s)). Commit or clean before shipping:"
  printf '%s\n' "$DIRTY_OUT" | head -n 15 | sed 's/^/  /'
  exit 1
fi

REMOTE_URL="$(git remote get-url origin 2>/dev/null || true)"
HAS_ORIGIN=false
[[ -n "$REMOTE_URL" ]] && HAS_ORIGIN=true

detect_forge() {
  if [[ "$FORGE" != "auto" ]]; then echo "$FORGE"; return; fi
  if [[ -z "$REMOTE_URL" ]]; then echo "unknown"; return; fi
  if printf '%s' "$REMOTE_URL" | grep -Eiq 'github\.com'; then echo "github"; return; fi
  if printf '%s' "$REMOTE_URL" | grep -Eiq '(dev\.azure\.com|visualstudio\.com)'; then echo "azure"; return; fi
  if printf '%s' "$REMOTE_URL" | grep -Eiq '(gitlab\.com|gitlab\.)'; then echo "gitlab"; return; fi
  if printf '%s' "$REMOTE_URL" | grep -Eiq '(bitbucket\.org|bitbucket\.)'; then echo "bitbucket"; return; fi
  echo "unknown"
}
DETECTED_FORGE="$(detect_forge)"

BASE_NAME=""
BASE_REF=""
resolve_base_branch() {
  if [[ -n "$BASE_BRANCH" ]]; then
    local clean="${BASE_BRANCH#origin/}"
    if git rev-parse --verify --quiet "refs/remotes/origin/$clean" >/dev/null 2>&1; then
      BASE_NAME="$clean"; BASE_REF="origin/$clean"; return 0
    elif git rev-parse --verify --quiet "refs/heads/$clean" >/dev/null 2>&1; then
      BASE_NAME="$clean"; BASE_REF="$clean"; return 0
    fi
    return 1
  fi

  local origin_head
  origin_head="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  if [[ "$origin_head" == origin/* ]]; then
    BASE_NAME="${origin_head#origin/}"; BASE_REF="$origin_head"; return 0
  fi

  for cand in main master; do
    if git rev-parse --verify --quiet "refs/remotes/origin/$cand" >/dev/null 2>&1; then
      BASE_NAME="$cand"; BASE_REF="origin/$cand"; return 0
    elif git rev-parse --verify --quiet "refs/heads/$cand" >/dev/null 2>&1; then
      BASE_NAME="$cand"; BASE_REF="$cand"; return 0
    fi
  done
  return 1
}

if ! resolve_base_branch; then
  echo "[ERROR] Could not determine base branch in '$REPO_NAME'. Pass --base <branch>."
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Pre-Ship Base Sync (Claude /ship style)
SYNC_STATUS="SKIPPED (no origin remote)"
SYNC_CODE=0
DIFF_BASE_REF="$BASE_REF"
CONFLICT_LOG="$TMP_DIR/conflicts.txt"
: > "$CONFLICT_LOG"

if [[ "$HAS_ORIGIN" == true ]]; then
  REMOTE_BASE="origin/$BASE_NAME"
  FETCH_OK=true
  if [[ "$SKIP_FETCH" != true ]]; then
    if ! git fetch --quiet origin "$BASE_NAME" >"$CONFLICT_LOG" 2>&1; then
      FETCH_OK=false
      if [[ "$SYNC_BASE" == true ]]; then
        SYNC_CODE=1
        SYNC_STATUS="FAIL (git fetch origin $BASE_NAME failed; pass --skip-fetch to allow offline local refs)"
      else
        SYNC_STATUS="WARN (git fetch origin $BASE_NAME failed; using local refs)"
      fi
    fi
  fi

  if [[ "$FETCH_OK" == true ]] && git rev-parse --verify --quiet "refs/remotes/$REMOTE_BASE" >/dev/null 2>&1; then
    DIFF_BASE_REF="$REMOTE_BASE"
    BEHIND="$(git rev-list --count "HEAD..$REMOTE_BASE" 2>/dev/null || echo 0)"
    if [[ "$BEHIND" -le 0 ]]; then
      SYNC_STATUS="PASS (up-to-date with $REMOTE_BASE)"
    else
      set +e
      git merge-tree --write-tree --name-only HEAD "$REMOTE_BASE" >"$CONFLICT_LOG" 2>&1
      MT_CODE=$?
      set -e
      if [[ "$MT_CODE" -eq 1 ]]; then
        SYNC_CODE=1
        SYNC_STATUS="FAIL ($BEHIND behind $REMOTE_BASE; merge conflict detected)"
      elif [[ "$SYNC_BASE" == true ]]; then
        set +e
        git merge --no-edit "$REMOTE_BASE" >"$CONFLICT_LOG" 2>&1
        M_CODE=$?
        set -e
        if [[ "$M_CODE" -ne 0 ]]; then
          git merge --abort >/dev/null 2>&1 || true
          SYNC_CODE=1
          SYNC_STATUS="FAIL (merge $REMOTE_BASE conflicted; aborted cleanly)"
        else
          SYNC_STATUS="SYNCED (merged $BEHIND commit(s) from $REMOTE_BASE)"
        fi
      else
        SYNC_STATUS="WARN ($BEHIND commit(s) behind $REMOTE_BASE; clean merge — pass --sync-base to sync)"
      fi
    fi
  elif [[ "$FETCH_OK" == true ]]; then
    SYNC_STATUS="SKIPPED (no $REMOTE_BASE ref)"
  fi
fi

COMMITS_AHEAD="$(git rev-list --count "$DIFF_BASE_REF..HEAD" 2>/dev/null || echo 0)"
if [[ "$COMMITS_AHEAD" -le 0 && "$SYNC_CODE" -eq 0 ]]; then
  echo "[ERROR] Branch '$BRANCH' has 0 commits ahead of '$DIFF_BASE_REF' in '$REPO_NAME'."
  exit 1
fi

# 2. Secret & Diff Hygiene Audit
SECRET_LOG="$TMP_DIR/secrets.txt"
: > "$SECRET_LOG"
SECRET_COUNT=0
SECRET_STATUS="SKIPPED (base conflict)"

if [[ "$SYNC_CODE" -eq 0 ]]; then
  while IFS= read -r file; do
    [[ -z "$file" ]] && continue
    if printf '%s' "$file" | grep -Eiq '(^|/)\.env(\.(local|prod|production|staging|dev|secret))?$' && ! printf '%s' "$file" | grep -Eiq '\.(example|sample|template|test)$'; then
      echo "${file}:0 [SensitiveFile] Committed environment secret file detected" >> "$SECRET_LOG"
    elif printf '%s' "$file" | grep -Eiq '\.(pem|key|p12|pfx|jks)$'; then
      echo "${file}:0 [SensitiveFile] Private key or certificate bundle detected" >> "$SECRET_LOG"
    elif printf '%s' "$file" | grep -Eiq '(^|/)(id_rsa|id_ed25519|id_dsa|credentials\.json|service-account.*\.json)$'; then
      echo "${file}:0 [SensitiveFile] Credential/key file detected" >> "$SECRET_LOG"
    elif printf '%s' "$file" | grep -Eiq '(^|/)(graphify-out|\.tstack)/'; then
      echo "${file}:0 [GeneratedArtifact] Committed graphify-out/ or .tstack/ artifact detected (add to .gitignore or .git/info/exclude)" >> "$SECRET_LOG"
    fi
  done < <(git diff --name-only --diff-filter=AM "$DIFF_BASE_REF..HEAD")

  CURRENT_FILE="(unknown)"
  CURRENT_LINE=0
  while IFS= read -r line; do
    if [[ "$line" == "+++ b/"* ]]; then
      CURRENT_FILE="${line#+++ b/}"
      continue
    fi
    if [[ "$line" =~ ^@@\ -[0-9]+(,[0-9]+)?\ \+([0-9]+)(,[0-9]+)?\ @@ ]]; then
      CURRENT_LINE="${BASH_REMATCH[2]}"
      continue
    fi
    if [[ "$line" == "+"* && "$line" != "+++"* ]]; then
      added="${line:1}"
      if printf '%s' "$added" | grep -Eq '-----BEGIN (RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [PrivateKey] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq '(^|[^A-Za-z0-9])AKIA[0-9A-Z]{16}([^A-Za-z0-9]|$)'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [AwsAccessKey] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq '(gh[pousr]_[A-Za-z0-9_]{36,}|github_pat_[A-Za-z0-9_]{22,})'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [GitHubToken] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq 'xox[baprs]-[A-Za-z0-9-]{10,}'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [SlackToken] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq 'sk-(proj-|ant-api|live_)[A-Za-z0-9_-]{20,}'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [ProviderApiKey] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq 'AIza[0-9A-Za-z_-]{35}'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [GoogleApiKey] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eiq '(mongodb(\+srv)?|postgres(ql)?|mysql|redis|amqp)://[^/[:space:]:@]+:[^/[:space:]@]{6,}@'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [CredentialedUrl] Potential secret (redacted)" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eq '^(<<<<<<< |=======$|>>>>>>> )'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [ConflictMarker] Merge conflict marker detected" >> "$SECRET_LOG"
      fi
      if printf '%s' "$added" | grep -Eiq '(api[_-]?key|secret[_-]?key|access[_-]?token|private[_-]?key|client[_-]?secret)[[:space:]]*[:=][[:space:]]*["'\''][A-Za-z0-9_\-/+=]{16,}["'\'']' && ! printf '%s' "$added" | grep -Eiq '(example|dummy|sample|fake|placeholder|changeme|your[_-]|xxxx|test[_-]?key|redacted)'; then
        echo "${CURRENT_FILE}:${CURRENT_LINE} [HardcodedSecret] Potential hardcoded secret assignment (redacted)" >> "$SECRET_LOG"
      fi
      CURRENT_LINE=$((CURRENT_LINE + 1))
    fi
  done < <(git diff --no-color -U0 "$DIFF_BASE_REF..HEAD")

  SECRET_COUNT="$(wc -l < "$SECRET_LOG" | tr -d ' ')"
  if [[ "$SECRET_COUNT" -eq 0 ]]; then SECRET_STATUS="PASS (0 findings)"; else SECRET_STATUS="FAIL ($SECRET_COUNT finding(s))"; fi
fi

# 3. Stack Auto-Detection & Quality Gates
DET_LINT=""; DET_BUILD=""; DET_TEST=""
if ls ./*.sln ./*.csproj >/dev/null 2>&1; then
  DET_BUILD="dotnet build --nologo --verbosity minimal"
  DET_TEST="dotnet test --nologo --verbosity minimal"
elif [[ -f "package.json" ]]; then
  PM="npm"; RUN_PREFIX="npm run"
  if [[ -f "pnpm-lock.yaml" ]]; then PM="pnpm"; RUN_PREFIX="pnpm";
  elif [[ -f "yarn.lock" ]]; then PM="yarn"; RUN_PREFIX="yarn"; fi
  grep -q '"lint"' package.json && DET_LINT="$RUN_PREFIX lint"
  grep -q '"build"' package.json && DET_BUILD="$RUN_PREFIX build"
  if grep -q '"test"' package.json && ! grep -q 'no test specified' package.json; then DET_TEST="$PM test"; fi
elif [[ -f "pyproject.toml" || -f "pytest.ini" || -d "tests" ]]; then
  command -v ruff >/dev/null 2>&1 && DET_LINT="ruff check ."
  command -v pytest >/dev/null 2>&1 && DET_TEST="pytest -q"
elif [[ -f "Cargo.toml" ]]; then
  DET_BUILD="cargo check --quiet"; DET_TEST="cargo test --quiet"
  command -v cargo-clippy >/dev/null 2>&1 && DET_LINT="cargo clippy -- -D warnings"
elif [[ -f "go.mod" ]]; then
  DET_LINT="go vet ./..."; DET_BUILD="go build ./..."; DET_TEST="go test ./..."
fi

EFF_LINT="${LINT_CMD:-$DET_LINT}"
EFF_BUILD="${BUILD_CMD:-$DET_BUILD}"
EFF_TEST="${TEST_CMD:-$DET_TEST}"

print_actionable_lines() {
  local logfile="$1"
  local total
  total="$(wc -l < "$logfile" | tr -d ' ')"
  if [[ "$total" -le "$TAIL_LINES" ]]; then cat "$logfile"; return; fi
  local matched
  matched="$(grep -Ei 'FAIL|FAILED|ERROR|EXCEPTION|ASSERT|EXPECTED|ACTUAL|PANIC|TRACEBACK|^[[:space:]]*at[[:space:]]+|^[[:space:]]*E[[:space:]]+' "$logfile" || true)"
  local matched_count=0
  [[ -n "$matched" ]] && matched_count="$(printf '%s\n' "$matched" | wc -l | tr -d ' ')"
  if [[ "$matched_count" -gt 0 && "$matched_count" -le "$TAIL_LINES" ]]; then
    local budget=$(( TAIL_LINES - matched_count ))
    [[ "$budget" -lt 5 ]] && budget=5
    { printf '%s\n' "$matched"; echo "--- tail ---"; tail -n "$budget" "$logfile"; } | tail -n "$TAIL_LINES"
  else
    tail -n "$TAIL_LINES" "$logfile"
  fi
}

run_step() {
  local cmd="$1" skip="$2" logfile="$3" status_var="$4" code_var="$5"
  if [[ "$skip" == true ]]; then eval "$status_var='SKIPPED (flag)'"; eval "$code_var=0"; return; fi
  if [[ -z "$cmd" ]]; then eval "$status_var='SKIPPED (none detected)'"; eval "$code_var=0"; return; fi
  set +e
  bash -c "$cmd" >"$logfile" 2>&1
  local rc=$?
  set -e
  eval "$code_var=$rc"
  if [[ "$rc" -eq 0 ]]; then eval "$status_var=\"PASS ($cmd)\""; else eval "$status_var=\"FAIL ($cmd, exit $rc)\""; fi
}

LINT_STATUS="SKIPPED (base conflict)"; LINT_CODE=0
BUILD_STATUS="SKIPPED (base conflict)"; BUILD_CODE=0
TEST_STATUS="SKIPPED (base conflict)"; TEST_CODE=0

if [[ "$SYNC_CODE" -eq 0 ]]; then
  run_step "$EFF_LINT"  "$SKIP_LINT"  "$TMP_DIR/lint.log"  LINT_STATUS  LINT_CODE
  run_step "$EFF_BUILD" "$SKIP_BUILD" "$TMP_DIR/build.log" BUILD_STATUS BUILD_CODE
  run_step "$EFF_TEST"  "$SKIP_TESTS" "$TMP_DIR/test.log"  TEST_STATUS  TEST_CODE
fi

MODE_LABEL="SHIP"
[[ "$VERIFY_ONLY" == true ]] && MODE_LABEL="VERIFY-ONLY"
[[ "$DRY_RUN" == true && "$VERIFY_ONLY" != true ]] && MODE_LABEL="DRY-RUN"

echo "=== TSTACK SHIP ($REPO_NAME | $BRANCH -> $BASE_NAME | $DETECTED_FORGE | $MODE_LABEL) ==="
echo "BaseSync: $SYNC_STATUS"
echo "Commits : $COMMITS_AHEAD ahead of $DIFF_BASE_REF"
echo "Secrets : $SECRET_STATUS"
echo "Lint    : $LINT_STATUS"
echo "Build   : $BUILD_STATUS"
echo "Tests   : $TEST_STATUS"

FAILED=false
if [[ "$SYNC_CODE" -ne 0 ]]; then FAILED=true; echo "--- Base Sync Conflict Details ---"; head -n 20 "$CONFLICT_LOG" | sed 's/^/  /'; fi
if [[ "$SECRET_COUNT" -gt 0 ]]; then FAILED=true; echo "--- Secret / Hygiene Findings ---"; head -n 20 "$SECRET_LOG" | sed 's/^/  /'; fi
if [[ "$LINT_CODE" -ne 0 ]]; then FAILED=true; echo "--- Lint Failure Tail ---"; print_actionable_lines "$TMP_DIR/lint.log"; fi
if [[ "$BUILD_CODE" -ne 0 ]]; then FAILED=true; echo "--- Build Failure Tail ---"; print_actionable_lines "$TMP_DIR/build.log"; fi
if [[ "$TEST_CODE" -ne 0 ]]; then FAILED=true; echo "--- Test Failure Tail ---"; print_actionable_lines "$TMP_DIR/test.log"; fi

if [[ "$FAILED" == true ]]; then
  echo "Result  : FAIL (pre-ship checks blocked push/PR)"
  exit 1
fi

if [[ "$VERIFY_ONLY" == true ]]; then
  echo "Result  : PASS (verified; no push or PR created)"
  exit 0
fi

PR_TITLE="$TITLE"
[[ -z "$PR_TITLE" ]] && PR_TITLE="$(git log -1 --pretty=%s 2>/dev/null || echo "feat: $BRANCH")"

if [[ -n "$RESOLVED_BODY_FILE" ]]; then
  PR_BODY="$(cat "$RESOLVED_BODY_FILE")"
else
  COMMIT_LIST="$(git log --oneline "$DIFF_BASE_REF..HEAD")"
  PR_BODY=$(cat <<EOF
## Why
Changes on branch \`$BRANCH\` targeting \`$BASE_NAME\`.

## What changed
$COMMIT_LIST

## Verification
- BaseSync: $SYNC_STATUS
- Secrets: $SECRET_STATUS
- Lint: $LINT_STATUS
- Build: $BUILD_STATUS
- Tests: $TEST_STATUS
EOF
)
fi

if [[ "$DRY_RUN" == true ]]; then
  echo "--- Dry-Run Plan ($DETECTED_FORGE) ---"
  echo "Would run: git push -u origin $BRANCH"
  DRAFT_FLAG=""
  [[ "$DRAFT" == true ]] && DRAFT_FLAG=" --draft"
  case "$DETECTED_FORGE" in
    github)    echo "Would run: gh pr create --base $BASE_NAME --head $BRANCH --title \"$PR_TITLE\"$DRAFT_FLAG" ;;
    gitlab)    echo "Would run: glab mr create --source-branch $BRANCH --target-branch $BASE_NAME --title \"$PR_TITLE\"$DRAFT_FLAG --yes" ;;
    azure)     AZ_D=""; [[ "$DRAFT" == true ]] && AZ_D=" --draft true"; echo "Would run: az repos pr create --source-branch $BRANCH --target-branch $BASE_NAME --title \"$PR_TITLE\"$AZ_D" ;;
    bitbucket) echo "Would run: Bitbucket PR create (bkt CLI or REST API) $BRANCH -> $BASE_NAME title=\"$PR_TITLE\"" ;;
    *)         echo "Would prompt: Manual PR creation (unrecognized forge)" ;;
  esac
  echo "Result  : PASS (dry-run complete; no remote changes made)"
  exit 0
fi

# 4. Push Branch Safely (never force-push)
if [[ "$HAS_ORIGIN" != true ]]; then
  echo "[ERROR] No 'origin' remote configured in '$REPO_NAME'."
  exit 1
fi

set +e
git push -u origin "$BRANCH" >"$TMP_DIR/push.log" 2>&1
PUSH_CODE=$?
set -e
if [[ "$PUSH_CODE" -ne 0 ]]; then
  echo "[ERROR] git push failed in '$REPO_NAME'. Never force-push automatically; inspect remote divergence."
  tail -n 15 "$TMP_DIR/push.log"
  exit "$PUSH_CODE"
fi
echo "Push    : PASS (origin/$BRANCH)"
FORGE_PUSH_URL="$(grep -Eo 'https?://[^[:space:]]+' "$TMP_DIR/push.log" | head -n 1 || true)"

json_escape() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'
  else
    sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s%s", (NR>1?"\\n":""), $0}' | awk '{print "\"" $0 "\""}'
  fi
}

# 5. Multi-Forge Pull/Merge Request Creation
case "$DETECTED_FORGE" in
  github)
    if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
      EXISTING_URL="$(gh pr view "$BRANCH" --json url --jq .url 2>/dev/null || true)"
      if [[ -n "$EXISTING_URL" ]]; then
        echo "PR URL  : $EXISTING_URL (existing)"
        echo "Result  : PASS (pushed & existing GitHub PR verified)"
        exit 0
      fi
      GH_ARGS=(pr create --base "$BASE_NAME" --head "$BRANCH" --title "$PR_TITLE")
      if [[ -n "$RESOLVED_BODY_FILE" ]]; then GH_ARGS+=(--body-file "$RESOLVED_BODY_FILE"); else GH_ARGS+=(--body "$PR_BODY"); fi
      [[ "$DRAFT" == true ]] && GH_ARGS+=(--draft)
      set +e; PR_OUT="$(gh "${GH_ARGS[@]}" 2>&1)"; PR_CODE=$?; set -e
      if [[ "$PR_CODE" -ne 0 ]]; then echo "[ERROR] gh pr create failed (branch already pushed):"; printf '%s\n' "$PR_OUT" | tail -n 15; exit "$PR_CODE"; fi
      PR_URL="$(printf '%s\n' "$PR_OUT" | grep -Eo 'https?://[^[:space:]]+' | tail -n 1 || true)"
      echo "PR URL  : ${PR_URL:-$PR_OUT}"
      echo "Result  : PASS (pushed & GitHub PR created)"
      exit 0
    fi
    echo "PR URL  : MANUAL (gh CLI missing or unauthenticated)"
    [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
    echo "Result  : PASS (branch pushed; open PR in GitHub UI)"
    exit 0
    ;;

  gitlab)
    if command -v glab >/dev/null 2>&1 && glab auth status >/dev/null 2>&1; then
      EX_OUT="$(glab mr view "$BRANCH" 2>/dev/null || true)"
      EX_URL="$(printf '%s\n' "$EX_OUT" | grep -Eo 'https?://[^[:space:]]+/merge_requests/[0-9]+' | head -n 1 || true)"
      if [[ -n "$EX_URL" ]]; then
        echo "PR URL  : $EX_URL (existing)"
        echo "Result  : PASS (pushed & existing GitLab MR verified)"
        exit 0
      fi
      GL_ARGS=(mr create --source-branch "$BRANCH" --target-branch "$BASE_NAME" --title "$PR_TITLE" --description "$PR_BODY" --yes)
      [[ "$DRAFT" == true ]] && GL_ARGS+=(--draft)
      set +e; MR_OUT="$(glab "${GL_ARGS[@]}" 2>&1)"; MR_CODE=$?; set -e
      if [[ "$MR_CODE" -ne 0 ]]; then echo "[ERROR] glab mr create failed (branch already pushed):"; printf '%s\n' "$MR_OUT" | tail -n 15; exit "$MR_CODE"; fi
      MR_URL="$(printf '%s\n' "$MR_OUT" | grep -Eo 'https?://[^[:space:]]+' | tail -n 1 || true)"
      echo "PR URL  : ${MR_URL:-$MR_OUT}"
      echo "Result  : PASS (pushed & GitLab MR created)"
      exit 0
    fi
    echo "PR URL  : MANUAL (glab CLI missing or unauthenticated)"
    [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
    echo "Result  : PASS (branch pushed; open MR in GitLab UI)"
    exit 0
    ;;

  azure)
    if command -v az >/dev/null 2>&1 && az account show >/dev/null 2>&1; then
      EX_ID="$(az repos pr list --source-branch "$BRANCH" --target-branch "$BASE_NAME" --status active --query "[0].pullRequestId" -o tsv 2>/dev/null || true)"
      if [[ -n "$EX_ID" ]]; then
        EX_WEB="$(az repos pr list --source-branch "$BRANCH" --target-branch "$BASE_NAME" --status active --query "[0].repository.webUrl" -o tsv 2>/dev/null || true)"
        echo "PR URL  : ${EX_WEB:+${EX_WEB}/pullrequest/${EX_ID}}${EX_WEB:-PR #${EX_ID}} (existing)"
        echo "Result  : PASS (pushed & existing Azure DevOps PR verified)"
        exit 0
      fi
      AZ_ARGS=(repos pr create --source-branch "$BRANCH" --target-branch "$BASE_NAME" --title "$PR_TITLE" --description "$PR_BODY" --output json)
      [[ "$DRAFT" == true ]] && AZ_ARGS+=(--draft true)
      set +e; AZ_OUT="$(az "${AZ_ARGS[@]}" 2>&1)"; AZ_CODE=$?; set -e
      if [[ "$AZ_CODE" -ne 0 ]]; then echo "[ERROR] az repos pr create failed (branch already pushed):"; printf '%s\n' "$AZ_OUT" | tail -n 15; exit "$AZ_CODE"; fi
      AZ_URL=""
      if command -v python3 >/dev/null 2>&1; then
        AZ_URL="$(printf '%s' "$AZ_OUT" | python3 -c 'import json,sys; d=json.load(sys.stdin); w=d.get("repository",{}).get("webUrl",""); i=d.get("pullRequestId",""); print(f"{w}/pullrequest/{i}" if w and i else f"PR #{i}")' 2>/dev/null || true)"
      fi
      echo "PR URL  : ${AZ_URL:-created}"
      echo "Result  : PASS (pushed & Azure DevOps PR created)"
      exit 0
    fi
    echo "PR URL  : MANUAL (az CLI / azure-devops extension missing or unauthenticated)"
    [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
    echo "Result  : PASS (branch pushed; open PR in Azure DevOps UI)"
    exit 0
    ;;

  bitbucket)
    if command -v bkt >/dev/null 2>&1; then
      set +e; BKT_OUT="$(bkt pr create --source "$BRANCH" --target "$BASE_NAME" --title "$PR_TITLE" --description "$PR_BODY" 2>&1)"; BKT_CODE=$?; set -e
      if [[ "$BKT_CODE" -ne 0 ]]; then echo "[ERROR] bkt pr create failed (branch already pushed):"; printf '%s\n' "$BKT_OUT" | tail -n 15; exit "$BKT_CODE"; fi
      BKT_URL="$(printf '%s\n' "$BKT_OUT" | grep -Eo 'https?://[^[:space:]]+' | tail -n 1 || true)"
      echo "PR URL  : ${BKT_URL:-$BKT_OUT}"
      echo "Result  : PASS (pushed & Bitbucket PR created via bkt)"
      exit 0
    fi

    AUTH_ARGS=()
    if [[ -n "${BITBUCKET_TOKEN:-}" ]]; then
      AUTH_ARGS=(-H "Authorization: Bearer $BITBUCKET_TOKEN")
    elif [[ -n "${BITBUCKET_USERNAME:-}" && ( -n "${BITBUCKET_APP_PASSWORD:-}" || -n "${BITBUCKET_PASSWORD:-}" ) ]]; then
      BB_PW="${BITBUCKET_APP_PASSWORD:-${BITBUCKET_PASSWORD:-}}"
      AUTH_ARGS=(-u "${BITBUCKET_USERNAME}:${BB_PW}")
    else
      echo "PR URL  : MANUAL (install 'bkt' CLI or set BITBUCKET_TOKEN / BITBUCKET_USERNAME + BITBUCKET_APP_PASSWORD)"
      [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
      echo "Result  : PASS (branch pushed; open PR in Bitbucket UI)"
      exit 0
    fi

    TITLE_JSON="$(printf '%s' "$PR_TITLE" | json_escape)"
    BODY_JSON="$(printf '%s' "$PR_BODY" | json_escape)"

    if [[ "$REMOTE_URL" =~ bitbucket\.org[:/]([^/]+)/([^/[:space:]]+?)(\.git)?$ ]]; then
      BB_WS="${BASH_REMATCH[1]}"; BB_REPO="${BASH_REMATCH[2]%.git}"
      API_URL="https://api.bitbucket.org/2.0/repositories/${BB_WS}/${BB_REPO}/pullrequests"
      DRAFT_JSON=""
      [[ "$DRAFT" == true ]] && DRAFT_JSON=', "draft": true'
      PAYLOAD="{\"title\":${TITLE_JSON},\"description\":${BODY_JSON},\"source\":{\"branch\":{\"name\":\"${BRANCH}\"}},\"destination\":{\"branch\":{\"name\":\"${BASE_NAME}\"}}"${DRAFT_JSON}"}"
      RESP="$(curl -sS -w "\n%{http_code}" "${AUTH_ARGS[@]}" -H "Content-Type: application/json" -d "$PAYLOAD" "$API_URL")"
      HTTP_CODE="$(printf '%s\n' "$RESP" | tail -n 1)"
      HTTP_BODY="$(printf '%s\n' "$RESP" | sed '$d')"
      if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
        BB_URL="$(printf '%s' "$HTTP_BODY" | grep -Eo 'https://bitbucket\.org/[^"]+/pull-requests/[0-9]+' | head -n 1 || true)"
        echo "PR URL  : ${BB_URL:-created}"
        echo "Result  : PASS (pushed & Bitbucket Cloud PR created)"
        exit 0
      fi
      echo "[ERROR] Bitbucket Cloud API failed (HTTP $HTTP_CODE; branch already pushed):"
      printf '%s\n' "$HTTP_BODY" | head -c 400; echo ""
      exit 1
    elif [[ "$REMOTE_URL" =~ ^(https?://([^@]+@)?([^/]+)(/scm)?|ssh://[^@]+@([^:/]+)(:[0-9]+)?)/([^/]+)/([^/[:space:]]+?)(\.git)?$ ]]; then
      BB_HOST="${BASH_REMATCH[3]:-${BASH_REMATCH[5]}}"
      BB_PROJ="${BASH_REMATCH[7]}"; BB_REPO="${BASH_REMATCH[8]%.git}"
      API_URL="https://${BB_HOST}/rest/api/1.0/projects/${BB_PROJ}/repos/${BB_REPO}/pull-requests"
      PAYLOAD="{\"title\":${TITLE_JSON},\"description\":${BODY_JSON},\"fromRef\":{\"id\":\"refs/heads/${BRANCH}\"},\"toRef\":{\"id\":\"refs/heads/${BASE_NAME}\"}}"
      RESP="$(curl -sS -w "\n%{http_code}" "${AUTH_ARGS[@]}" -H "Content-Type: application/json" -d "$PAYLOAD" "$API_URL")"
      HTTP_CODE="$(printf '%s\n' "$RESP" | tail -n 1)"
      HTTP_BODY="$(printf '%s\n' "$RESP" | sed '$d')"
      if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
        BB_URL="$(printf '%s' "$HTTP_BODY" | grep -Eo 'https?://[^"]+/pull-requests/[0-9]+' | head -n 1 || true)"
        echo "PR URL  : ${BB_URL:-created}"
        echo "Result  : PASS (pushed & Bitbucket Server PR created)"
        exit 0
      fi
      echo "[ERROR] Bitbucket Server API failed (HTTP $HTTP_CODE; branch already pushed):"
      printf '%s\n' "$HTTP_BODY" | head -c 400; echo ""
      exit 1
    fi

    echo "PR URL  : MANUAL (could not parse Bitbucket workspace/project from remote URL)"
    [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
    echo "Result  : PASS (branch pushed; open PR in Bitbucket UI)"
    exit 0
    ;;

  *)
    echo "PR URL  : MANUAL (unrecognized forge; pass --forge github|gitlab|azure|bitbucket)"
    [[ -n "$FORGE_PUSH_URL" ]] && echo "Create  : $FORGE_PUSH_URL"
    echo "Result  : PASS (branch pushed; open PR in forge UI)"
    exit 0
    ;;
esac
