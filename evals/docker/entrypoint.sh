#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# t-stack Docker Clean Eval Entrypoint
# =============================================================================
# Runs inside a fresh --rm container:
#   - Copies mounted /src (read-only) to writable /work/tstack (or runs in place)
#   - Installs ONLY the target CLI's skills cleanly from /src/scripts/install.sh
#   - Optionally hydrates ONLY auth credential files from /auth-store (never skills/settings)
#   - Launches either:
#       * Interactive shell (--shell) in a clean git sandbox repo
#       * Login helper (--login <agy|claude|codex>) saving credentials into /auth-store
#       * evals/run_evals.py (deterministic or agent mode) writing reports to /results
# =============================================================================

SRC_MOUNT="${TSTACK_SRC:-/src}"
RESULTS_MOUNT="${TSTACK_RESULTS:-/results}"
AUTH_STORE="${TSTACK_AUTH_STORE:-/auth-store}"
TARGET_RUNNER="${TSTACK_RUNNER:-local-scripts}"
INSTALL_SCOPE="${TSTACK_INSTALL_SCOPE:-global}"

# Keep a pristine temporary copy of repo scripts/evals so /src stays read-only
WORK_REPO="/tmp/tstack-repo"

prepare_repo_copy() {
  if [[ ! -d "$SRC_MOUNT/skills" ]]; then
    echo "[ERROR] Expected TSTACK repo mounted at '$SRC_MOUNT' (missing skills/)." >&2
    exit 2
  fi
  rm -rf "$WORK_REPO"
  mkdir -p "$WORK_REPO"
  # Copy everything except evals/results and .git (fast, read-only safe)
  tar -C "$SRC_MOUNT" \
    --exclude='./.git' \
    --exclude='./evals/results' \
    --exclude='./backup' \
    -cf - . | tar -C "$WORK_REPO" -xf -
  mkdir -p "$WORK_REPO/evals/results"
  chmod +x "$WORK_REPO/scripts/"*.sh 2>/dev/null || true
  chmod +x "$WORK_REPO/skills/tstack/scripts/"*.sh 2>/dev/null || true
}

install_clean_skills() {
  local runner="$1"
  local ws_target="${2:-}"

  # Always start with completely clean CLI config dirs
  rm -rf "$HOME/.gemini/config" "$HOME/.claude" "$HOME/.codex" "$HOME/.agents"

  if [[ "$INSTALL_SCOPE" == "workspace" && -n "$ws_target" ]]; then
    bash "$WORK_REPO/scripts/install.sh" --scope workspace --target "$ws_target" >/dev/null
  else
    bash "$WORK_REPO/scripts/install.sh" --scope global >/dev/null
  fi

  # Prune other CLIs' installed skills when testing a single CLI for strict isolation
  case "$runner" in
    agy)
      rm -rf "$HOME/.claude" "$HOME/.codex"
      ;;
    claude)
      rm -rf "$HOME/.gemini/config" "$HOME/.codex"
      ;;
    codex)
      rm -rf "$HOME/.gemini/config" "$HOME/.claude"
      ;;
    all|local-scripts|openai-compat)
      # Keep all installed paths
      ;;
  esac
}

hydrate_auth_if_present() {
  local runner="$1"
  [[ -d "$AUTH_STORE" ]] || return 0

  # Copy ONLY credential files — NEVER copy skills/, plugins/, settings.json, or history
  if [[ "$runner" == "codex" || "$runner" == "all" ]]; then
    if [[ -f "$AUTH_STORE/codex/auth.json" ]]; then
      mkdir -p "$HOME/.codex"
      cp -f "$AUTH_STORE/codex/auth.json" "$HOME/.codex/auth.json"
      chmod 600 "$HOME/.codex/auth.json"
    fi
  fi

  if [[ "$runner" == "claude" || "$runner" == "all" ]]; then
    if [[ -f "$AUTH_STORE/claude/.credentials.json" ]]; then
      mkdir -p "$HOME/.claude"
      cp -f "$AUTH_STORE/claude/.credentials.json" "$HOME/.claude/.credentials.json"
      chmod 600 "$HOME/.claude/.credentials.json"
    fi
  fi

  if [[ "$runner" == "agy" || "$runner" == "all" ]]; then
    if [[ -d "$AUTH_STORE/agy" ]]; then
      mkdir -p "$HOME/.gemini/antigravity-cli"
      # Copy credential/token files only, skipping settings/skills/conversations
      find "$AUTH_STORE/agy" -maxdepth 1 -type f ! -name 'settings.json' -exec cp -f {} "$HOME/.gemini/antigravity-cli/" \;
    fi
  fi
}

run_login_helper() {
  local cli="$1"
  case "$cli" in
    codex)
      mkdir -p "$HOME/.codex" "$AUTH_STORE/codex"
      codex login
      if [[ -f "$HOME/.codex/auth.json" ]]; then
        cp -f "$HOME/.codex/auth.json" "$AUTH_STORE/codex/auth.json"
        chmod 600 "$AUTH_STORE/codex/auth.json"
        echo "[OK] Saved Codex auth to volume ($AUTH_STORE/codex/auth.json)"
      fi
      ;;
    claude)
      mkdir -p "$HOME/.claude" "$AUTH_STORE/claude"
      claude auth login || claude
      if [[ -f "$HOME/.claude/.credentials.json" ]]; then
        cp -f "$HOME/.claude/.credentials.json" "$AUTH_STORE/claude/.credentials.json"
        chmod 600 "$AUTH_STORE/claude/.credentials.json"
        echo "[OK] Saved Claude credentials to volume ($AUTH_STORE/claude/.credentials.json)"
      fi
      ;;
    agy)
      mkdir -p "$HOME/.gemini/antigravity-cli" "$AUTH_STORE/agy"
      echo "[INFO] Launching agy for interactive login. Exit with /exit after authenticating."
      agy
      find "$HOME/.gemini/antigravity-cli" -maxdepth 1 -type f ! -name 'settings.json' -exec cp -f {} "$AUTH_STORE/agy/" \;
      echo "[OK] Saved AGY auth files to volume ($AUTH_STORE/agy/)"
      ;;
    *)
      echo "[ERROR] Unsupported --login target: '$cli' (use agy|claude|codex)" >&2
      exit 2
      ;;
  esac
}

# Handle special subcommands first
case "${1:-}" in
  --login)
    shift
    run_login_helper "${1:-}"
    exit 0
    ;;
  --shell)
    shift
    prepare_repo_copy
    SANDBOX_DIR="/work/sandbox"
    rm -rf "$SANDBOX_DIR" && mkdir -p "$SANDBOX_DIR"
    git -C "$SANDBOX_DIR" init -q
    printf '# Clean Skill Sandbox\n' > "$SANDBOX_DIR/README.md"
    git -C "$SANDBOX_DIR" add README.md && git -C "$SANDBOX_DIR" commit -q -m "chore: init sandbox"
    install_clean_skills "$TARGET_RUNNER" "$SANDBOX_DIR"
    hydrate_auth_if_present "$TARGET_RUNNER"
    echo "============================================================"
    echo " Clean t-stack Sandbox Ready"
    echo "   Runner  : $TARGET_RUNNER"
    echo "   Scope   : $INSTALL_SCOPE"
    echo "   Workdir : $SANDBOX_DIR"
    echo "   CLIs    : $(for c in agy claude codex; do command -v $c >/dev/null 2>&1 && printf '%s ' "$c"; done)"
    echo "============================================================"
    cd "$SANDBOX_DIR"
    exec bash -l
    ;;
esac

# Standard eval execution mode
prepare_repo_copy
install_clean_skills "$TARGET_RUNNER"
hydrate_auth_if_present "$TARGET_RUNNER"

# Point eval results directly to /results if mounted and writable
if [[ -d "$RESULTS_MOUNT" && -w "$RESULTS_MOUNT" ]]; then
  rm -rf "$WORK_REPO/evals/results"
  ln -s "$RESULTS_MOUNT" "$WORK_REPO/evals/results"
fi

exec python3 "$WORK_REPO/evals/run_evals.py" "$@"
