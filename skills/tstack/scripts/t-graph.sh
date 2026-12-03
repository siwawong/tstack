#!/usr/bin/env bash
set -euo pipefail

REPOS=()
CHECK_ONLY=false
FORCE=false
NO_CLUSTER=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo|-r)
      IFS=',' read -ra PARTS <<< "$2"
      for p in "${PARTS[@]}"; do
        p="${p#"${p%%[![:space:]]*}"}"
        p="${p%"${p##*[![:space:]]}"}"
        [[ -n "$p" ]] && REPOS+=("$p")
      done
      shift 2
      ;;
    --check-only) CHECK_ONLY=true; shift ;;
    --force)      FORCE=true; shift ;;
    --no-cluster) NO_CLUSTER=true; shift ;;
    *)
      echo "[ERROR] Unknown option: $1"
      echo "Usage: $0 [--repo <path>]... [--check-only] [--force] [--no-cluster]"
      exit 1
      ;;
  esac
done

[[ ${#REPOS[@]} -eq 0 ]] && REPOS=(".")

find_graphify_bin() {
  if command -v graphify >/dev/null 2>&1; then
    GRAPHIFY_BIN="$(command -v graphify)"
    GRAPHIFY_STATUS="INSTALLED"
    return
  fi
  for cand in "$HOME/.local/bin/graphify" "/opt/homebrew/bin/graphify"; do
    if [[ -x "$cand" ]]; then
      GRAPHIFY_BIN="$cand"
      GRAPHIFY_STATUS="INSTALLED (Unlinked)"
      return
    fi
  done
  GRAPHIFY_BIN=""
  GRAPHIFY_STATUS="MISSING"
}

file_mtime_epoch() {
  local f="$1"
  if stat -c %Y "$f" >/dev/null 2>&1; then
    stat -c %Y "$f"
  else
    stat -f %m "$f"
  fi
}

find_graphify_bin
HAD_ERROR=0

for rp in "${REPOS[@]}"; do
  if [[ ! -e "$rp" ]]; then
    echo "[ERROR] RepoPath not found: '$rp'"
    HAD_ERROR=1
    continue
  fi

  TARGET_DIR="$rp"
  [[ -f "$TARGET_DIR" ]] && TARGET_DIR="$(dirname "$TARGET_DIR")"
  TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"

  IS_GIT=false
  MAIN_ROOT="$TARGET_DIR"
  GIT_COMMON=""
  FROM_WT=false
  HEAD_SHA=""
  HEAD_EPOCH=0

  if git -C "$TARGET_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    IS_GIT=true
    TOP_DIR="$(git -C "$TARGET_DIR" rev-parse --show-toplevel)"
    GIT_DIR_RAW="$(git -C "$TARGET_DIR" rev-parse --git-dir)"
    COMMON_RAW="$(git -C "$TARGET_DIR" rev-parse --git-common-dir)"
    GIT_DIR_ABS="$(cd "$TARGET_DIR" && cd "$GIT_DIR_RAW" && pwd)"
    GIT_COMMON="$(cd "$TARGET_DIR" && cd "$COMMON_RAW" && pwd)"
    MAIN_ROOT="$TOP_DIR"
    if [[ "$GIT_DIR_ABS" != "$GIT_COMMON" && "$(basename "$GIT_COMMON")" == ".git" ]]; then
      MAIN_ROOT="$(dirname "$GIT_COMMON")"
      FROM_WT=true
    fi
    HEAD_SHA="$(git -C "$MAIN_ROOT" rev-parse HEAD 2>/dev/null || true)"
    HEAD_EPOCH="$(git -C "$MAIN_ROOT" log -1 --format=%ct 2>/dev/null || echo 0)"
  fi

  REPO_NAME="$(basename "$MAIN_ROOT")"
  OUT_DIR="$MAIN_ROOT/graphify-out"
  GRAPH_JSON="$OUT_DIR/graph.json"
  REV_FILE="$OUT_DIR/.tstack_graph_rev"

  # Freshness check
  FRESH_STATE="FRESH"
  FRESH_REASON="up-to-date"

  if [[ ! -f "$GRAPH_JSON" ]]; then
    FRESH_STATE="MISSING"
    FRESH_REASON="graphify-out/graph.json not found"
  elif [[ "$IS_GIT" == true ]]; then
    GRAPH_EPOCH="$(file_mtime_epoch "$GRAPH_JSON")"
    if [[ -n "$HEAD_SHA" ]]; then
      if [[ -f "$REV_FILE" ]]; then
        SAVED_SHA="$(tr -d '[:space:]' < "$REV_FILE" 2>/dev/null || true)"
        if [[ -n "$SAVED_SHA" && "$SAVED_SHA" != "$HEAD_SHA" ]]; then
          FRESH_STATE="STALE"
          FRESH_REASON="HEAD moved since last AST sync"
        fi
      elif [[ "$HEAD_EPOCH" -gt $((GRAPH_EPOCH + 2)) ]]; then
        FRESH_STATE="STALE"
        FRESH_REASON="latest commit is newer than graph.json"
      fi
    fi

    if [[ "$FRESH_STATE" == "FRESH" ]]; then
      while IFS= read -r line; do
        [[ -z "$line" || ${#line} -lt 4 ]] && continue
        rel="${line:3}"
        [[ "$rel" == *" -> "* ]] && rel="${rel##* -> }"
        rel="${rel#\"}"
        rel="${rel%\"}"
        [[ "$rel" == graphify-out/* ]] && continue
        if printf '%s' "$rel" | grep -Eiq '\.(py|ts|tsx|js|jsx|mjs|cjs|cs|go|rs|java|kt|kts|rb|php|c|h|cpp|cc|cxx|hpp|swift|scala|lua)$'; then
          full="$MAIN_ROOT/$rel"
          if [[ ! -e "$full" ]]; then
            FRESH_STATE="STALE"
            FRESH_REASON="working tree deleted code file ($rel)"
            break
          fi
          f_epoch="$(file_mtime_epoch "$full")"
          if [[ "$f_epoch" -gt "$GRAPH_EPOCH" ]]; then
            FRESH_STATE="STALE"
            FRESH_REASON="working tree code modified ($rel)"
            break
          fi
        fi
      done < <(git -C "$MAIN_ROOT" status --porcelain)
    fi
  fi

  # Ignore guard
  IGNORE_STATUS="N/A (non-git directory)"
  if [[ "$IS_GIT" == true ]]; then
    if git -C "$MAIN_ROOT" check-ignore -q graphify-out 2>/dev/null; then
      IGNORE_STATUS="Ignored"
    elif [[ "$CHECK_ONLY" == true ]]; then
      IGNORE_STATUS="NOT IGNORED (will auto-exclude via .git/info/exclude on sync)"
    else
      EXCLUDE_FILE="$GIT_COMMON/info/exclude"
      mkdir -p "$(dirname "$EXCLUDE_FILE")"
      if ! grep -Eq '^graphify-out/?$' "$EXCLUDE_FILE" 2>/dev/null; then
        printf '\ngraphify-out/\n' >> "$EXCLUDE_FILE"
      fi
      IGNORE_STATUS="Auto-excluded (.git/info/exclude)"
    fi
  fi

  MODE_LABEL="AUTO-SYNC"
  [[ "$CHECK_ONLY" == true ]] && MODE_LABEL="CHECK-ONLY"
  [[ "$FORCE" == true && "$CHECK_ONLY" != true ]] && MODE_LABEL="SYNC-FORCE"
  WT_NOTE=""
  [[ "$FROM_WT" == true ]] && WT_NOTE=" (resolved from worktree -> main root)"

  echo "=== TSTACK GRAPHIFY ($REPO_NAME | $MODE_LABEL) ==="
  echo "Repo     : ${MAIN_ROOT}${WT_NOTE}"
  echo "Tool     : $GRAPHIFY_STATUS"
  echo "GitIgnore: $IGNORE_STATUS"

  if [[ "$CHECK_ONLY" == true ]]; then
    echo "Graph    : $FRESH_STATE ($FRESH_REASON)"
    if [[ "$FRESH_STATE" != "FRESH" ]]; then
      echo "Hint     : Run scripts/t-graph.sh (auto-run in Phase 1 Step 0 & Phase 4 local merge)"
    fi
    continue
  fi

  if [[ -z "$GRAPHIFY_BIN" ]]; then
    echo "Graph    : $FRESH_STATE ($FRESH_REASON)"
    echo "Result   : FALLBACK (graphify binary missing; use targeted rg / symbol search)"
    continue
  fi

  if [[ "$FRESH_STATE" == "FRESH" && "$FORCE" != true ]]; then
    echo "Graph    : FRESH (up-to-date)"
    echo "Result   : PASS (skipped rebuild)"
    continue
  fi

  UPDATE_ARGS=(update .)
  [[ "$FORCE" == true ]] && UPDATE_ARGS+=(--force)
  [[ "$NO_CLUSTER" == true ]] && UPDATE_ARGS+=(--no-cluster)

  set +e
  OUT="$(cd "$MAIN_ROOT" && GRAPHIFY_NO_TIPS=1 "$GRAPHIFY_BIN" "${UPDATE_ARGS[@]}" 2>&1)"
  RC=$?
  set -e

  if [[ "$RC" -eq 0 && -f "$GRAPH_JSON" ]]; then
    if [[ "$IS_GIT" == true && -n "$HEAD_SHA" ]]; then
      printf '%s' "$HEAD_SHA" > "$REV_FILE"
    fi
    SUMMARY="$(printf '%s\n' "$OUT" | grep 'Rebuilt:' | tail -n 1 || true)"
    [[ -z "$SUMMARY" ]] && SUMMARY="AST code graph updated"
    echo "Graph    : UPDATED ($SUMMARY)"
    echo "Result   : PASS (0 LLM tokens — AST only)"
  elif printf '%s' "$OUT" | grep -Eiq '(no code files|nothing to update|graph is empty)'; then
    echo "Graph    : SKIPPED (no AST-supported code files to index)"
    echo "Result   : FALLBACK (use targeted rg / symbol search)"
  else
    echo "Graph    : WARN (graphify update exited $RC)"
    printf '%s\n' "$OUT" | grep -v '^[[:space:]]*$' | tail -n 6 | sed 's/^/  /'
    echo "Result   : FALLBACK (proceed with targeted rg / symbol search; retry with --force if files were deleted)"
  fi
done

exit $HAD_ERROR
