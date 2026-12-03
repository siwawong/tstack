#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_SCRIPT="$SCRIPT_DIR/t-usage-core.py"

if [[ ! -f "$CORE_SCRIPT" ]]; then
  echo "[ERROR] Missing core analyzer script: $CORE_SCRIPT" >&2
  exit 2
fi

PY_BIN=""
for cand in python3 python; do
  p="$(command -v "$cand" 2>/dev/null || true)"
  [[ -n "$p" ]] || continue
  case "$p" in
    *WindowsApps*) continue ;;
  esac
  PY_BIN="$p"
  break
done

if [[ -z "$PY_BIN" ]]; then
  echo "[ERROR] Python 3.9+ is required to run t-usage.sh." >&2
  exit 2
fi

exec "$PY_BIN" "$CORE_SCRIPT" "$@"
