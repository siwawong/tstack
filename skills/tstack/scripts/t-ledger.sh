#!/usr/bin/env bash
set -euo pipefail

ACTION=""
PLAN_FILE=""
REPO_PATH="."
TASK_NUMBER=0
BASE_SHA=""
SUMMARY=""
NOTE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --action|-a) ACTION="$2"; shift 2 ;;
    --plan|-p)   PLAN_FILE="$2"; shift 2 ;;
    --repo|-r)   REPO_PATH="$2"; shift 2 ;;
    --task|-t)   TASK_NUMBER="$2"; shift 2 ;;
    --base|-b)   BASE_SHA="$2"; shift 2 ;;
    --summary|-s) SUMMARY="$2"; shift 2 ;;
    --note|-n)   NOTE="$2"; shift 2 ;;
    *)
      echo "Usage: $0 --action <init|status|done|ruling|minor|review|clean> --plan <path> [--repo <dir>] [--task <N>] [--base <sha>] [--summary <text>] [--note <text>]" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$ACTION" || -z "$PLAN_FILE" ]]; then
  echo "ERROR: --action and --plan are required." >&2
  exit 2
fi

if [[ ! -d "$REPO_PATH" ]]; then
  echo "ERROR: Repository path not found: '$REPO_PATH'" >&2
  exit 1
fi

cd "$REPO_PATH"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ERROR: '$REPO_PATH' is not a Git repository." >&2
  exit 1
fi

REPO_TOP="$(git rev-parse --show-toplevel)"
GIT_DIR="$(cd "$(git rev-parse --git-dir)" && pwd -P)"
GIT_COMMON="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)"
SUPERPROJECT="$(git rev-parse --show-superproject-working-tree 2>/dev/null || true)"
COMMON_ROOT="$REPO_TOP"
if [[ "$GIT_DIR" != "$GIT_COMMON" && -z "$SUPERPROJECT" ]]; then
  COMMON_ROOT="$(dirname "$GIT_COMMON")"
fi

PLAN_LEAF="$(basename "$PLAN_FILE")"
PLAN_LEAF="${PLAN_LEAF%.*}"
SLUG="${PLAN_LEAF%-plan}"
SLUG="$(printf '%s' "$SLUG" | sed 's/[^a-zA-Z0-9._-]/-/g')"
if [[ -z "$SLUG" ]]; then
  echo "ERROR: Could not derive slug from --plan '$PLAN_FILE'." >&2
  exit 2
fi

PLAN_NORM="${PLAN_FILE//\\//}"
HEADER_LINE="# tstack ledger - plan: $PLAN_NORM"

if ! git check-ignore -q .tstack 2>/dev/null; then
  EXCLUDE_FILE="$GIT_COMMON/info/exclude"
  mkdir -p "$(dirname "$EXCLUDE_FILE")"
  if ! grep -Eq '^\.tstack/?$' "$EXCLUDE_FILE" 2>/dev/null; then
    printf '\n.tstack/\n' >> "$EXCLUDE_FILE"
  fi
fi

TSTACK_DIR="$COMMON_ROOT/.tstack"
LEDGER_PATH="$TSTACK_DIR/$SLUG-progress.md"

assert_identity() {
  [[ -f "$LEDGER_PATH" ]] || return 1
  local first_line
  first_line="$(head -n 1 "$LEDGER_PATH")"
  if [[ "$first_line" != "$HEADER_LINE" ]]; then
    echo "ERROR: Ledger plan mismatch at '$LEDGER_PATH'." >&2
    echo "  Expected: $HEADER_LINE" >&2
    echo "  Found   : $first_line" >&2
    exit 3
  fi
}

ensure_ledger() {
  mkdir -p "$TSTACK_DIR"
  if [[ ! -f "$LEDGER_PATH" ]]; then
    printf '%s\n' "$HEADER_LINE" > "$LEDGER_PATH"
  else
    assert_identity
  fi
}

case "$ACTION" in
  init)
    mkdir -p "$TSTACK_DIR"
    if [[ -f "$LEDGER_PATH" ]]; then
      assert_identity
      echo "=== TSTACK LEDGER READY (RESUMED) ==="
    else
      printf '%s\n' "$HEADER_LINE" > "$LEDGER_PATH"
      echo "=== TSTACK LEDGER READY (CREATED) ==="
    fi
    echo "Ledger  : $LEDGER_PATH"
    echo "Plan    : $PLAN_NORM"
    ;;
  status)
    if [[ ! -f "$LEDGER_PATH" ]]; then
      echo "=== TSTACK LEDGER STATUS (NOT INITIALIZED) ==="
      echo "Ledger  : $LEDGER_PATH"
      echo "Completed: none"
      echo "Rulings  : 0"
      exit 0
    fi
    assert_identity
    done_list="$(grep -E '^Task [0-9]+: complete' "$LEDGER_PATH" | sed -E 's/^Task ([0-9]+):.*/\1/' | sort -nu || true)"
    ruling_count="$(grep -c 'Ruling:' "$LEDGER_PATH" || true)"
    minor_count="$(grep -c 'minor (deferred):' "$LEDGER_PATH" || true)"
    if [[ -n "$done_list" ]]; then
      done_str="$(printf '%s\n' "$done_list" | paste -sd ', ' -)"
      last_done="$(printf '%s\n' "$done_list" | tail -n 1)"
      next_task=$((last_done + 1))
    else
      done_str="none"
      next_task=1
    fi
    reviewed_line="$(grep -E '^Phase3-Review:[[:space:]]+sha=' "$LEDGER_PATH" | tail -n 1 || true)"
    reviewed_str="none"
    if [[ -n "$reviewed_line" ]]; then
      r_sha="$(printf '%s\n' "$reviewed_line" | sed -E 's/^Phase3-Review:[[:space:]]+sha=([^[:space:]]+).*/\1/')"
      r_verdict="$(printf '%s\n' "$reviewed_line" | sed -E 's/^Phase3-Review:[[:space:]]+sha=[^[:space:]]+[[:space:]]+verdict=([^[:space:]]+).*/\1/')"
      reviewed_str="${r_sha} (${r_verdict})"
    fi
    echo "=== TSTACK LEDGER STATUS ==="
    echo "Ledger   : $LEDGER_PATH"
    echo "Completed: $done_str"
    echo "NextTask : $next_task"
    echo "Rulings  : $ruling_count"
    echo "Minors   : $minor_count"
    echo "Reviewed : $reviewed_str"
    grep 'Ruling:' "$LEDGER_PATH" | sed 's/^/  - /' || true
    ;;
  done)
    if [[ "$TASK_NUMBER" -le 0 ]]; then
      echo "ERROR: --task (> 0) is required for --action done." >&2
      exit 2
    fi
    ensure_ledger
    head_short="$(git rev-parse --short=7 HEAD)"
    if [[ -n "$BASE_SHA" ]]; then
      base_short="$(git rev-parse --short=7 "$BASE_SHA")"
      range_str="${base_short}..${head_short}"
    else
      range_str="$head_short"
    fi
    detail="${SUMMARY:-verified}"
    entry="Task ${TASK_NUMBER}: complete (commits ${range_str}, ${detail})"
    printf '%s\n' "$entry" >> "$LEDGER_PATH"
    echo "ledger: $entry"
    ;;
  ruling)
    if [[ -z "$NOTE" ]]; then
      echo "ERROR: --note is required for --action ruling." >&2
      exit 2
    fi
    ensure_ledger
    prefix=""
    [[ "$TASK_NUMBER" -gt 0 ]] && prefix="Task ${TASK_NUMBER}: "
    entry="${prefix}Ruling: ${NOTE}"
    printf '%s\n' "$entry" >> "$LEDGER_PATH"
    echo "ledger: $entry"
    ;;
  minor)
    if [[ -z "$NOTE" ]]; then
      echo "ERROR: --note is required for --action minor." >&2
      exit 2
    fi
    ensure_ledger
    prefix="Final: "
    [[ "$TASK_NUMBER" -gt 0 ]] && prefix="Task ${TASK_NUMBER}: "
    entry="${prefix}minor (deferred): ${NOTE}"
    printf '%s\n' "$entry" >> "$LEDGER_PATH"
    echo "ledger: $entry"
    ;;
  review)
    target_ref="${BASE_SHA:-HEAD}"
    if ! rev_full="$(git rev-parse --verify --quiet "${target_ref}^{commit}" 2>/dev/null)"; then
      echo "ERROR: Invalid commit ref '$target_ref' for --action review." >&2
      exit 2
    fi
    rev_short="$(git rev-parse --short=7 "$rev_full")"
    ensure_ledger
    verdict="${SUMMARY:-reviewed}"
    verdict="$(printf '%s' "$verdict" | tr -s '[:space:]' '_')"
    findings_suffix=""
    [[ -n "$NOTE" ]] && findings_suffix=" findings=${NOTE}"
    entry="Phase3-Review: sha=${rev_short} verdict=${verdict}${findings_suffix}"
    printf '%s\n' "$entry" >> "$LEDGER_PATH"
    echo "ledger: $entry"
    ;;
  clean)
    if [[ -f "$LEDGER_PATH" ]]; then
      assert_identity
      rm -f "$LEDGER_PATH"
      echo "Removed ledger: $LEDGER_PATH"
    else
      echo "Ledger already absent: $LEDGER_PATH"
    fi
    ;;
  *)
    echo "ERROR: Unknown --action '$ACTION'." >&2
    exit 2
    ;;
esac
