#!/usr/bin/env bash
set -euo pipefail

REPO_PATH="."
BASE_REF=""
HEAD_REF="HEAD"
OUT_FILE=""
PREV_AUDITED_REF=""
CONTEXT_LINES="3"
INCLUDE_ALL=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo|-r)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      REPO_PATH="$2"; shift 2 ;;
    --base|-b)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      BASE_REF="$2"; shift 2 ;;
    --head)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      HEAD_REF="$2"; shift 2 ;;
    --out|-o)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      OUT_FILE="$2"; shift 2 ;;
    --prev-audited)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      PREV_AUDITED_REF="$2"; shift 2 ;;
    --context)
      [[ $# -ge 2 ]] || { echo "ERROR: Missing value for $1." >&2; exit 2; }
      CONTEXT_LINES="$2"; shift 2 ;;
    --include-all)
      INCLUDE_ALL=true; shift ;;
    *)
      echo "Usage: $0 [--repo <path>] [--base <sha|branch>] [--head <ref>] [--out <file>] [--prev-audited <sha>] [--context <N>] [--include-all]" >&2
      exit 2
      ;;
  esac
done

if ! [[ "$CONTEXT_LINES" =~ ^[0-9]+$ ]]; then
  echo "ERROR: Invalid --context '$CONTEXT_LINES'. Must be a non-negative integer." >&2
  exit 2
fi

if [[ ! -d "$REPO_PATH" ]]; then
  echo "ERROR: Repository path not found: '$REPO_PATH'" >&2
  exit 1
fi

CALLER_PWD="$(pwd)"
if [[ -n "$OUT_FILE" && "$OUT_FILE" != /* && ! "$OUT_FILE" =~ ^[A-Za-z]:[/\\] ]]; then
  OUT_FILE="$CALLER_PWD/$OUT_FILE"
fi

cd "$REPO_PATH"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: '$REPO_PATH' is not a Git repository." >&2
  exit 1
fi

REPO_TOP="$(git rev-parse --show-toplevel)"
REPO_NAME="$(basename "$REPO_TOP")"
GIT_DIR="$(cd "$(git rev-parse --git-dir)" && pwd -P)"
GIT_COMMON="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)"
SUPERPROJECT="$(git rev-parse --show-superproject-working-tree 2>/dev/null || true)"
COMMON_ROOT="$REPO_TOP"
if [[ "$GIT_DIR" != "$GIT_COMMON" && -z "$SUPERPROJECT" ]]; then
  COMMON_ROOT="$(dirname "$GIT_COMMON")"
fi

# Always run git diff/log from REPO_TOP so pathspecs evaluate cleanly from repo root
cd "$REPO_TOP"

if ! HEAD_SHA="$(git rev-parse --verify --quiet "${HEAD_REF}^{commit}" 2>/dev/null)"; then
  echo "ERROR: Invalid HEAD ref '$HEAD_REF'." >&2
  exit 2
fi

BASE_SHA=""
if [[ -z "$BASE_REF" ]]; then
  for cand in origin/main main origin/master master; do
    if git rev-parse --verify --quiet "$cand" >/dev/null 2>&1; then
      if mb="$(git merge-base "$cand" "$HEAD_SHA" 2>/dev/null)"; then
        BASE_SHA="$mb"
        break
      fi
    fi
  done
  if [[ -z "$BASE_SHA" ]]; then
    echo "ERROR: Could not auto-detect base merge-base. Pass --base <sha|branch>." >&2
    exit 2
  fi
else
  if ! RESOLVED_BASE="$(git rev-parse --verify --quiet "${BASE_REF}^{commit}" 2>/dev/null)"; then
    echo "ERROR: Invalid --base ref '$BASE_REF'." >&2
    exit 2
  fi
  if git merge-base --is-ancestor "$RESOLVED_BASE" "$HEAD_SHA" 2>/dev/null; then
    BASE_SHA="$RESOLVED_BASE"
  elif git show-ref --verify --quiet "refs/heads/$BASE_REF" || git show-ref --verify --quiet "refs/remotes/$BASE_REF"; then
    if ! BASE_SHA="$(git merge-base "$RESOLVED_BASE" "$HEAD_SHA" 2>/dev/null)"; then
      echo "ERROR: HEAD ($HEAD_REF) has no common ancestor with '$BASE_REF'." >&2
      exit 3
    fi
  else
    echo "ERROR: HEAD ($HEAD_REF) is not a descendant of --base ($BASE_REF)." >&2
    exit 3
  fi
fi

if ! git merge-base --is-ancestor "$BASE_SHA" "$HEAD_SHA" 2>/dev/null; then
  echo "ERROR: HEAD is not a descendant of BASE: ${BASE_SHA}..${HEAD_SHA}" >&2
  exit 3
fi

BASE_SHORT="$(git rev-parse --short=7 "$BASE_SHA")"
HEAD_SHORT="$(git rev-parse --short=7 "$HEAD_SHA")"

MODE="full"
RANGE_START_SHA="$BASE_SHA"
RANGE_START_SHORT="$BASE_SHORT"

if [[ -n "$PREV_AUDITED_REF" ]]; then
  if ! PREV_SHA="$(git rev-parse --verify --quiet "${PREV_AUDITED_REF}^{commit}" 2>/dev/null)"; then
    echo "ERROR: Invalid --prev-audited ref '$PREV_AUDITED_REF'." >&2
    exit 2
  fi
  PREV_SHORT="$(git rev-parse --short=7 "$PREV_SHA")"

  if ! git merge-base --is-ancestor "$PREV_SHA" "$HEAD_SHA" 2>/dev/null; then
    echo "ERROR: --prev-audited ($PREV_SHORT) is not an ancestor of HEAD ($HEAD_SHORT). Re-run without --prev-audited for a full diff." >&2
    exit 3
  fi

  if ! git merge-base --is-ancestor "$BASE_SHA" "$PREV_SHA" 2>/dev/null; then
    echo "ERROR: Base ($BASE_SHORT) is not an ancestor of --prev-audited ($PREV_SHORT). Re-run without --prev-audited against origin/<base>." >&2
    exit 3
  fi

  if [[ "$PREV_SHA" == "$BASE_SHA" ]]; then
    echo "ERROR: --prev-audited equals --base ($BASE_SHORT). Omit --prev-audited to use full mode." >&2
    exit 3
  fi

  COMMIT_COUNT="$(git rev-list --count "${PREV_SHA}..${HEAD_SHA}")"
  if [[ "$COMMIT_COUNT" -le 0 ]]; then
    echo "ERROR: No new commits in delta range ${PREV_SHORT}..${HEAD_SHORT} (0 commits). If only evidence artifacts changed, run Evidence-Only Re-Check." >&2
    exit 3
  fi

  MODE="delta"
  RANGE_START_SHA="$PREV_SHA"
  RANGE_START_SHORT="$PREV_SHORT"
else
  COMMIT_COUNT="$(git rev-list --count "${BASE_SHA}..${HEAD_SHA}")"
  if [[ "$COMMIT_COUNT" -le 0 ]]; then
    echo "ERROR: Empty commit range: ${BASE_SHA}..${HEAD_SHA} (0 commits)." >&2
    exit 3
  fi
fi

if [[ -z "$OUT_FILE" ]]; then
  if ! git check-ignore -q .tstack 2>/dev/null; then
    EXCLUDE_FILE="$GIT_COMMON/info/exclude"
    mkdir -p "$(dirname "$EXCLUDE_FILE")"
    if ! grep -Eq '^\.tstack/?$' "$EXCLUDE_FILE" 2>/dev/null; then
      printf '\n.tstack/\n' >> "$EXCLUDE_FILE"
    fi
  fi
  PACK_DIR="$COMMON_ROOT/.tstack"
  mkdir -p "$PACK_DIR"
  PREFIX="review"
  [[ "$MODE" == "delta" ]] && PREFIX="review-delta"
  OUT_FILE="$PACK_DIR/${PREFIX}-${RANGE_START_SHORT}..${HEAD_SHORT}.diff"
else
  mkdir -p "$(dirname "$OUT_FILE")"
fi

EXCL_PATHSPECS=(
  ':/'
  ':(top,glob,exclude)**/docs/plans/*-plan.md'
  ':(top,glob,exclude)**/docs/designs/*-spec.md'
  ':(top,glob,exclude)**/package-lock.json'
  ':(top,glob,exclude)**/pnpm-lock.yaml'
  ':(top,glob,exclude)**/yarn.lock'
  ':(top,glob,exclude)**/*.map'
)

EXCLUDED_FILES=()
if [[ "$INCLUDE_ALL" == true ]]; then
  DIFF_BODY="$(git diff --no-color "-U${CONTEXT_LINES}" "${RANGE_START_SHA}..${HEAD_SHA}")"
else
  ALL_CHANGED="$(git diff --name-only "${RANGE_START_SHA}..${HEAD_SHA}")"
  INC_CHANGED="$(git diff --name-only "${RANGE_START_SHA}..${HEAD_SHA}" -- "${EXCL_PATHSPECS[@]}")"
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    if ! printf '%s\n' "$INC_CHANGED" | grep -Fxq -- "$f"; then
      EXCLUDED_FILES+=("$f")
    fi
  done <<< "$ALL_CHANGED"
  DIFF_BODY="$(git diff --no-color "-U${CONTEXT_LINES}" "${RANGE_START_SHA}..${HEAD_SHA}" -- "${EXCL_PATHSPECS[@]}")"
fi

EXCLUDED_COUNT="${#EXCLUDED_FILES[@]}"
if [[ -z "${DIFF_BODY//[[:space:]]/}" ]]; then
  if [[ "$EXCLUDED_COUNT" -gt 0 ]]; then
    DIFF_BODY="All changed files matched default exclusions; re-run with -IncludeAll / --include-all to inspect."
  else
    DIFF_BODY="Net diff is empty (0 effective line changes in range)."
  fi
fi

{
  if [[ "$MODE" == "delta" ]]; then
    printf '# Review package: %s..%s (%s) [DELTA]\n' "$RANGE_START_SHORT" "$HEAD_SHORT" "$REPO_NAME"
    printf 'Branch base: %s..%s\n\n' "$BASE_SHORT" "$HEAD_SHORT"
  else
    printf '# Review package: %s..%s (%s)\n\n' "$RANGE_START_SHORT" "$HEAD_SHORT" "$REPO_NAME"
  fi
  printf '## Commits\n'
  git log --oneline "${RANGE_START_SHA}..${HEAD_SHA}"
  printf '\n## Files changed\n'
  git diff --no-color --stat "${RANGE_START_SHA}..${HEAD_SHA}"
  if [[ "$EXCLUDED_COUNT" -gt 0 ]]; then
    printf '\nExcluded from body:\n'
    for ef in "${EXCLUDED_FILES[@]}"; do
      printf -- '- %s\n' "$ef"
    done
  fi
  printf '\n## Diff\n'
  printf '%s\n' "$DIFF_BODY"
} > "$OUT_FILE"

BYTES="$(wc -c < "$OUT_FILE" | tr -d ' ')"
echo "=== TSTACK DIFF PACKAGE READY ($REPO_NAME) ==="
echo "Range   : ${RANGE_START_SHORT}..${HEAD_SHORT} (${COMMIT_COUNT} commit(s))"
echo "Mode    : ${MODE}"
echo "Path    : $OUT_FILE"
echo "Bytes   : $BYTES"
if [[ "$EXCLUDED_COUNT" -gt 0 ]]; then
  echo "Excluded: ${EXCLUDED_COUNT} file(s)"
fi
