#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# t-stack Clean Docker Eval Runner (Linux & macOS)
# =============================================================================
# Compatible with macOS default bash 3.2+ and Linux bash.
# Supports testing a SINGLE CLI (e.g. --runner agy) or ALL CLIs in fresh --rm containers.
# =============================================================================

PROFILE="bare"             # bare | full
MODE="deterministic"       # deterministic | agent
RUNNER="local-scripts"     # local-scripts | agy | claude | codex | all
CLIS=""                    # optional build subset: e.g. agy | claude | codex | agy,claude,codex
MODEL=""
SCENARIOS="all"
TIMEOUT="180"
INSTALL_SCOPE="global"     # global | workspace
ENV_FILE=""
USE_AUTH_VOLUME=false
AUTH_VOLUME="tstack-eval-auth"
LOGIN_CLI=""
OPEN_SHELL=false
REBUILD=false
NO_REPORT=false
INSTALL_WORKTRUNK="0"

usage() {
  cat <<'EOF'
Usage: ./evals/docker/run-docker-eval.sh [OPTIONS]

Run t-stack skill tests in a clean ephemeral Docker container (--rm).

Options:
  --profile <bare|full>         Container profile (default: bare)
  --mode <deterministic|agent>  Eval mode (default: deterministic)
  --runner <name>               Target runner: local-scripts | agy | claude | codex | all
                                (default: local-scripts for deterministic, required for agent)
  --clis <csv>                  CLIs to install in image build (default: matches single --runner,
                                or "agy,claude,codex" for all/deterministic)
  --scenarios <csv|all>         Scenario IDs, e.g. P1-01,P1-03,P4-02 or all (default: all)
  --model <name>                Optional model override passed to the CLI
  --timeout <sec>               Per-scenario timeout in seconds (default: 180)
  --scope <global|workspace>    Skill install scope inside container (default: global)
  --env-file <path>             Path to .env file with API keys (default: evals/docker/.env.eval if present)
  --use-auth-volume             Mount persistent OAuth credential volume (copies auth files only)
  --login <agy|claude|codex>    Interactive one-time login into the OAuth credential volume
  --shell                       Open an interactive bash shell in a clean sandbox repo
  --rebuild                     Force docker image rebuild
  --with-worktrunk              Include Worktrunk (cargo build) when building --profile full
  --no-report                   Skip writing JSON/Markdown reports to evals/results/
  -h, --help                    Show this help message

Examples:
  # 1. Zero-token deterministic suite (install.sh + scripts) in clean bare Linux
  ./evals/docker/run-docker-eval.sh --profile bare --mode deterministic

  # 2. Test ONLY AGY CLI (builds lightweight agy-only image automatically)
  ./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner agy --scenarios P1-01,P1-03,P4-02

  # 3. Test ONLY Claude CLI or ONLY Codex CLI
  ./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner claude --scenarios P1-01
  ./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner codex  --scenarios P1-01

  # 4. Test ALL 3 CLIs sequentially (each in its own fresh --rm container)
  ./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner all --scenarios P1-01,P4-02

  # 5. Open an interactive clean sandbox shell for manual testing with AGY only
  ./evals/docker/run-docker-eval.sh --profile bare --runner agy --shell

  # 6. One-time OAuth login into auth volume, then run with --use-auth-volume
  ./evals/docker/run-docker-eval.sh --login agy
  ./evals/docker/run-docker-eval.sh --mode agent --runner agy --use-auth-volume --scenarios P1-01
EOF
}

to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)       PROFILE="$(to_lower "${2:-}")"; shift 2 ;;
    --mode)          MODE="$(to_lower "${2:-}")"; shift 2 ;;
    --runner)        RUNNER="$(to_lower "${2:-}")"; shift 2 ;;
    --clis)          CLIS="$(to_lower "${2:-}")"; shift 2 ;;
    --model)         MODEL="${2:-}"; shift 2 ;;
    --scenarios)     SCENARIOS="${2:-}"; shift 2 ;;
    --timeout)       TIMEOUT="${2:-}"; shift 2 ;;
    --scope)         INSTALL_SCOPE="$(to_lower "${2:-}")"; shift 2 ;;
    --env-file)      ENV_FILE="${2:-}"; shift 2 ;;
    --use-auth-volume) USE_AUTH_VOLUME=true; shift ;;
    --login)         LOGIN_CLI="$(to_lower "${2:-}")"; shift 2 ;;
    --shell)         OPEN_SHELL=true; shift ;;
    --rebuild)       REBUILD=true; shift ;;
    --with-worktrunk) INSTALL_WORKTRUNK="1"; shift ;;
    --no-report)     NO_REPORT=true; shift ;;
    -h|--help)       usage; exit 0 ;;
    *)
      echo "[ERROR] Unknown option: $1" >&2
      usage
      exit 2
      ;;
  esac
done

# Validate basic inputs
case "$PROFILE" in
  bare|full) ;;
  *) echo "[ERROR] --profile must be 'bare' or 'full'." >&2; exit 2 ;;
esac
case "$MODE" in
  deterministic|agent) ;;
  *) echo "[ERROR] --mode must be 'deterministic' or 'agent'." >&2; exit 2 ;;
esac
case "$RUNNER" in
  local-scripts|agy|claude|codex|all) ;;
  *) echo "[ERROR] --runner must be local-scripts|agy|claude|codex|all." >&2; exit 2 ;;
esac
case "$INSTALL_SCOPE" in
  global|workspace) ;;
  *) echo "[ERROR] --scope must be 'global' or 'workspace'." >&2; exit 2 ;;
esac

# Detect container engine (docker preferred, podman fallback)
ENGINE="${CONTAINER_ENGINE:-}"
if [[ -z "$ENGINE" ]]; then
  if command -v docker >/dev/null 2>&1; then
    ENGINE="docker"
  elif command -v podman >/dev/null 2>&1; then
    ENGINE="podman"
  else
    echo "[ERROR] Neither 'docker' nor 'podman' was found in PATH." >&2
    echo "        Install Docker Desktop (macOS) or Docker Engine / Podman (Linux) first." >&2
    exit 1
  fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DOCKERFILE="$SCRIPT_DIR/Dockerfile"
RESULTS_DIR="$REPO_ROOT/evals/results"
mkdir -p "$RESULTS_DIR"

if [[ -z "$ENV_FILE" && -f "$SCRIPT_DIR/.env.eval" ]]; then
  ENV_FILE="$SCRIPT_DIR/.env.eval"
fi

# Determine which CLIs to include in the Docker image build
if [[ -z "$CLIS" ]]; then
  if [[ -n "$LOGIN_CLI" ]]; then
    CLIS="$LOGIN_CLI"
  elif [[ "$RUNNER" == "agy" || "$RUNNER" == "claude" || "$RUNNER" == "codex" ]]; then
    CLIS="$RUNNER"
  elif [[ "$MODE" == "deterministic" && "$OPEN_SHELL" == false ]]; then
    CLIS="none"
  else
    CLIS="agy,claude,codex"
  fi
fi

# Build deterministic image tag per profile + CLI set
CLI_TAG="$(printf '%s' "$CLIS" | tr ',' '-')"
if [[ "$CLIS" == "agy,claude,codex" ]]; then
  IMAGE_TAG="tstack-eval:${PROFILE}"
else
  IMAGE_TAG="tstack-eval:${PROFILE}-${CLI_TAG}"
fi

ensure_image() {
  if [[ "$REBUILD" == true ]] || ! "$ENGINE" image inspect "$IMAGE_TAG" >/dev/null 2>&1; then
    echo "=== Building Docker image: $IMAGE_TAG (target=$PROFILE, CLIS=$CLIS) ==="
    "$ENGINE" build \
      --target "$PROFILE" \
      --build-arg "CLIS=$CLIS" \
      --build-arg "INSTALL_WORKTRUNK=$INSTALL_WORKTRUNK" \
      -t "$IMAGE_TAG" \
      -f "$DOCKERFILE" \
      "$REPO_ROOT"
  fi
}

# Read a single key from ENV_FILE or current host environment
resolve_env_var() {
  local key="$1"
  local val=""
  if [[ -n "$ENV_FILE" && -f "$ENV_FILE" ]]; then
    val="$(grep -E "^[[:space:]]*${key}=" "$ENV_FILE" | tail -n 1 | sed -E "s/^[[:space:]]*${key}=//; s/^[\"']//; s/[\"']$//; s/\r$//" || true)"
  fi
  if [[ -z "$val" ]]; then
    val="${!key:-}"
  fi
  printf '%s' "$val"
}

build_key_args() {
  local target="$1"
  KEY_ARGS=()
  local v=""
  if [[ "$target" == "agy" || "$target" == "all" ]]; then
    v="$(resolve_env_var GEMINI_API_KEY)"
    if [[ -n "$v" ]]; then KEY_ARGS+=(-e "GEMINI_API_KEY=$v"); fi
  fi
  if [[ "$target" == "claude" || "$target" == "all" ]]; then
    v="$(resolve_env_var ANTHROPIC_API_KEY)"
    if [[ -n "$v" ]]; then KEY_ARGS+=(-e "ANTHROPIC_API_KEY=$v"); fi
  fi
  if [[ "$target" == "codex" || "$target" == "all" ]]; then
    v="$(resolve_env_var OPENAI_API_KEY)"
    if [[ -n "$v" ]]; then KEY_ARGS+=(-e "OPENAI_API_KEY=$v"); fi
  fi
}

ensure_image

# 1. Interactive one-time login helper
if [[ -n "$LOGIN_CLI" ]]; then
  echo "=== Interactive OAuth Login for '$LOGIN_CLI' (stored in volume '$AUTH_VOLUME') ==="
  "$ENGINE" run --rm -it \
    -v "${AUTH_VOLUME}:/auth-store" \
    "$IMAGE_TAG" \
    --login "$LOGIN_CLI"
  exit $?
fi

# 2. Interactive clean sandbox shell
if [[ "$OPEN_SHELL" == true ]]; then
  build_key_args "$RUNNER"
  AUTH_ARGS=()
  if [[ "$USE_AUTH_VOLUME" == true ]]; then
    AUTH_ARGS+=(-v "${AUTH_VOLUME}:/auth-store:ro")
  fi
  exec "$ENGINE" run --rm -it \
    -e "TSTACK_RUNNER=$RUNNER" \
    -e "TSTACK_INSTALL_SCOPE=$INSTALL_SCOPE" \
    "${KEY_ARGS[@]+"${KEY_ARGS[@]}"}" \
    -v "${REPO_ROOT}:/src:ro" \
    -v "${RESULTS_DIR}:/results" \
    "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}" \
    "$IMAGE_TAG" \
    --shell
fi

# 3. Run eval suite (single CLI or loop over all 3 in isolated containers)
run_one_container() {
  local current_runner="$1"
  local current_mode="$2"

  build_key_args "$current_runner"
  local auth_args=()
  if [[ "$USE_AUTH_VOLUME" == true ]]; then
    auth_args+=(-v "${AUTH_VOLUME}:/auth-store:ro")
  fi

  local py_args=(
    --mode "$current_mode"
    --runner "$current_runner"
    --scenarios "$SCENARIOS"
    --timeout "$TIMEOUT"
    --isolated
  )
  if [[ -n "$MODEL" ]]; then py_args+=(--model "$MODEL"); fi
  if [[ "$NO_REPORT" == true ]]; then py_args+=(--no-report); fi

  echo "=== Running Docker Eval (image=$IMAGE_TAG | mode=$current_mode | runner=$current_runner | scenarios=$SCENARIOS) ==="
  "$ENGINE" run --rm \
    -e "TSTACK_RUNNER=$current_runner" \
    -e "TSTACK_INSTALL_SCOPE=$INSTALL_SCOPE" \
    "${KEY_ARGS[@]+"${KEY_ARGS[@]}"}" \
    -v "${REPO_ROOT}:/src:ro" \
    -v "${RESULTS_DIR}:/results" \
    "${auth_args[@]+"${auth_args[@]}"}" \
    "$IMAGE_TAG" \
    "${py_args[@]}"
}

if [[ "$MODE" == "deterministic" ]]; then
  run_one_container "local-scripts" "deterministic"
  exit $?
fi

if [[ "$RUNNER" == "local-scripts" ]]; then
  echo "[ERROR] --mode agent requires --runner agy|claude|codex|all" >&2
  exit 2
fi

if [[ "$RUNNER" == "all" ]]; then
  OVERALL_RC=0
  for cli in agy claude codex; do
    if ! run_one_container "$cli" "agent"; then
      OVERALL_RC=1
    fi
  done
  exit "$OVERALL_RC"
else
  run_one_container "$RUNNER" "agent"
  exit $?
fi
