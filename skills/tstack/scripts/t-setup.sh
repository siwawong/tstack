#!/usr/bin/env bash
set -euo pipefail

TOOLS_CSV=""
DO_ALL=false
LINK_PATH=false
CONFIGURE_MCP=false
CONFIGURE_MODELS=false
MODEL_BUDGET="medium"
CONFIGURE_RTK_HOOK=false
ENABLE_JEV=false
DISABLE_JEV=false
ENABLE_CODEX_MULTI_AGENT=false
WARM_GRAPH=false
DRY_RUN=false
SKIP_VERIFY=false

usage() {
  cat <<'EOF'
Usage: t-setup.sh [OPTIONS]
  --tools <csv>              Comma-separated tools: worktrunk (wt), graphify, rtk, headroom, forge, all
  --all                      Install missing core tools (worktrunk, graphify, rtk) + link PATH + configure MCP
  --link-path                Add unlinked tool dirs (~/.local/bin, ~/.cargo/bin) to shell profile
  --configure-mcp            Register installed graphify/headroom in detected agent MCP configs (with .bak backup)
  --configure-models         Write opt-in schema v2 per-role model budget profile (respects TSTACK_MODELS_FILE)
  --model-budget <tier>      Budget tier for --configure-models: small | medium (default) | large | inherit-parent
  --configure-rtk-hook       Opt-in global RTK hook initialization (rtk init -g)
  --enable-jev               Opt-in JEV routing (# jev: enabled in tstack-models.md; sends redacted snippets to TypeSafe AI)
  --disable-jev              Set # jev: disabled in tstack-models.md (skips if profile missing)
  --enable-codex-multi-agent Enable [features] multi_agent = true in ~/.codex/config.toml (with .bak backup)
  --warm-graph               Run scripts/t-graph.sh to pre-build/refresh AST graph (0 LLM tokens)
  --dry-run                  Preview actions without making any changes (default when no flags given)
  --skip-verify              Skip post-setup t-doctor re-verification
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tools|-t)
      TOOLS_CSV="${2:-}"
      shift 2
      ;;
    --all)
      DO_ALL=true
      shift
      ;;
    --link-path)
      LINK_PATH=true
      shift
      ;;
    --configure-mcp)
      CONFIGURE_MCP=true
      shift
      ;;
    --configure-models)
      CONFIGURE_MODELS=true
      shift
      ;;
    --model-budget)
      MODEL_BUDGET="${2:-medium}"
      shift 2
      ;;
    --configure-rtk-hook)
      CONFIGURE_RTK_HOOK=true
      shift
      ;;
    --enable-jev)
      ENABLE_JEV=true
      shift
      ;;
    --disable-jev)
      DISABLE_JEV=true
      shift
      ;;
    --enable-codex-multi-agent)
      ENABLE_CODEX_MULTI_AGENT=true
      shift
      ;;
    --warm-graph)
      WARM_GRAPH=true
      shift
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --skip-verify)
      SKIP_VERIFY=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown option: $1"
      usage
      exit 1
      ;;
  esac
done

SELECTED_TOOLS=()
add_tool() {
  local item="$1"
  for existing in "${SELECTED_TOOLS[@]:-}"; do
    [[ "$existing" == "$item" ]] && return 0
  done
  SELECTED_TOOLS+=("$item")
}

if [[ "$ENABLE_JEV" == true && "$DISABLE_JEV" == true ]]; then
  echo "[ERROR] --enable-jev and --disable-jev are mutually exclusive."
  exit 2
fi

if [[ -n "$TOOLS_CSV" ]]; then
  IFS=',' read -r -a raw_parts <<< "$TOOLS_CSV"
  for part in "${raw_parts[@]}"; do
    norm="$(echo "$part" | tr '[:upper:]' '[:lower:]' | xargs)"
    [[ -z "$norm" ]] && continue
    case "$norm" in
      wt|git-wt|worktrunk) add_tool "worktrunk" ;;
      graphify) add_tool "graphify" ;;
      rtk) add_tool "rtk" ;;
      headroom) add_tool "headroom" ;;
      forge) add_tool "forge" ;;
      all) DO_ALL=true ;;
      *)
        echo "[ERROR] Unknown tool '$part'. Supported: worktrunk (wt), graphify, rtk, headroom, forge, all"
        exit 1
        ;;
    esac
  done
fi

# Safe default: preview mode if no action flags provided
if [[ "$DO_ALL" == false && ${#SELECTED_TOOLS[@]} -eq 0 && "$LINK_PATH" == false && "$CONFIGURE_MCP" == false && "$CONFIGURE_MODELS" == false && "$CONFIGURE_RTK_HOOK" == false && "$ENABLE_JEV" == false && "$DISABLE_JEV" == false && "$ENABLE_CODEX_MULTI_AGENT" == false && "$WARM_GRAPH" == false ]]; then
  DRY_RUN=true
  DO_ALL=true
fi

if [[ "$DO_ALL" == true ]]; then
  add_tool "worktrunk"
  add_tool "graphify"
  add_tool "rtk"
  LINK_PATH=true
  CONFIGURE_MCP=true
fi

has_cmd() { command -v "$1" >/dev/null 2>&1; }

find_bin() {
  local cmds="$1"
  local extras="$2"
  for c in $cmds; do
    if has_cmd "$c"; then
      echo "INSTALLED|$(command -v "$c")"
      return 0
    fi
  done
  for p in $extras; do
    if [[ -x "$p" ]]; then
      echo "UNLINKED|$p"
      return 0
    fi
  done
  echo "MISSING|"
}

run_or_preview() {
  local label="$1"
  local display="$2"
  local fallback="$3"
  shift 3

  if [[ "$DRY_RUN" == true ]]; then
    printf "[DRY-RUN] %-10s -> %s\n" "$label" "$display"
    return 0
  fi

  printf "[INSTALL] %-10s -> %s\n" "$label" "$display"
  if "$@"; then
    printf "[OK] %-15s -> Installed successfully\n" "$label"
    return 0
  else
    printf "[WARN] %-13s -> Install failed. Fallback: %s\n" "$label" "$fallback"
    return 1
  fi
}

install_tool() {
  local tool="$1"
  local state_pair status path
  case "$tool" in
    worktrunk)
      state_pair="$(find_bin "git-wt wt" "$HOME/.local/bin/git-wt $HOME/.local/bin/wt $HOME/.cargo/bin/wt /opt/homebrew/bin/wt")"
      status="${state_pair%%|*}"; path="${state_pair#*|}"
      if [[ "$status" != "MISSING" ]]; then
        printf "[SKIP] %-13s -> Already %s (%s)\n" "worktrunk" "$status" "$path"
        return 0
      fi
      if has_cmd brew; then
        run_or_preview "worktrunk" "brew install worktrunk" "git worktree add -b feat/<slug> .worktrees/<slug>" brew install worktrunk
      elif has_cmd cargo; then
        run_or_preview "worktrunk" "cargo install worktrunk" "git worktree add -b feat/<slug> .worktrees/<slug>" cargo install worktrunk
      else
        printf "[MANUAL] %-11s -> Install manually: brew install worktrunk OR cargo install worktrunk\n" "worktrunk"
        printf "         Fallback    : git worktree add -b feat/<slug> .worktrees/<slug>\n"
        return 1
      fi
      ;;
    graphify)
      state_pair="$(find_bin "graphify" "$HOME/.local/bin/graphify /opt/homebrew/bin/graphify")"
      status="${state_pair%%|*}"; path="${state_pair#*|}"
      if [[ "$status" != "MISSING" ]]; then
        printf "[SKIP] %-13s -> Already %s (%s)\n" "graphify" "$status" "$path"
        return 0
      fi
      if has_cmd uv; then
        run_or_preview "graphify" "uv tool install graphifyy" "targeted rg / symbol search" uv tool install graphifyy
      elif has_cmd pipx; then
        run_or_preview "graphify" "pipx install graphifyy" "targeted rg / symbol search" pipx install graphifyy
      else
        printf "[MANUAL] %-11s -> Install manually: uv tool install graphifyy OR pipx install graphifyy\n" "graphify"
        printf "         Fallback    : targeted rg / symbol search\n"
        return 1
      fi
      ;;
    rtk)
      state_pair="$(find_bin "rtk" "$HOME/.local/bin/rtk $HOME/.cargo/bin/rtk /opt/homebrew/bin/rtk")"
      status="${state_pair%%|*}"; path="${state_pair#*|}"
      if [[ "$status" != "MISSING" ]]; then
        printf "[SKIP] %-13s -> Already %s (%s)\n" "rtk" "$status" "$path"
        return 0
      fi
      if has_cmd brew; then
        run_or_preview "rtk" "brew install rtk-ai/tap/rtk" "script line filters in t-test / t-ship" brew install rtk-ai/tap/rtk
      elif has_cmd cargo; then
        run_or_preview "rtk" "cargo install --git https://github.com/rtk-ai/rtk --branch master rtk" "script line filters in t-test / t-ship" cargo install --git https://github.com/rtk-ai/rtk --branch master rtk
      else
        printf "[MANUAL] %-11s -> Install manually: brew install rtk-ai/tap/rtk OR cargo install --git https://github.com/rtk-ai/rtk --branch master rtk\n" "rtk"
        printf "         Fallback    : script line filters in t-test / t-ship\n"
        return 1
      fi
      ;;
    headroom)
      state_pair="$(find_bin "headroom" "$HOME/.local/bin/headroom /opt/homebrew/bin/headroom")"
      status="${state_pair%%|*}"; path="${state_pair#*|}"
      if [[ "$status" != "MISSING" ]]; then
        printf "[SKIP] %-13s -> Already %s (%s)\n" "headroom" "$status" "$path"
        return 0
      fi
      if has_cmd uv; then
        run_or_preview "headroom" "uv tool install headroom-ai" "script line filters in t-test / t-ship" uv tool install headroom-ai
      elif has_cmd pipx; then
        run_or_preview "headroom" "pipx install headroom-ai" "script line filters in t-test / t-ship" pipx install headroom-ai
      else
        printf "[MANUAL] %-11s -> Install manually: uv tool install headroom-ai OR pipx install headroom-ai\n" "headroom"
        printf "         Fallback    : script line filters in t-test / t-ship\n"
        return 1
      fi
      ;;
    forge)
      local remote_url
      remote_url="$(git remote get-url origin 2>/dev/null || true)"
      if [[ -z "$remote_url" ]]; then
        printf "[SKIP] %-13s -> No origin remote detected (local-only repo)\n" "forge"
        return 0
      elif echo "$remote_url" | grep -qi "github\.com"; then
        if has_cmd gh; then printf "[SKIP] %-13s -> gh already installed\n" "forge"; return 0; fi
        if has_cmd brew; then run_or_preview "forge(gh)" "brew install gh" "Open PR via GitHub web UI" brew install gh; return $?; fi
        printf "[MANUAL] %-11s -> Install GitHub CLI: https://cli.github.com\n" "forge(gh)"; return 1
      elif echo "$remote_url" | grep -qi "gitlab"; then
        if has_cmd glab; then printf "[SKIP] %-13s -> glab already installed\n" "forge"; return 0; fi
        if has_cmd brew; then run_or_preview "forge(glab)" "brew install glab" "Open MR via GitLab web UI" brew install glab; return $?; fi
        printf "[MANUAL] %-11s -> Install GitLab CLI: https://gitlab.com/gitlab-org/cli\n" "forge(glab)"; return 1
      elif echo "$remote_url" | grep -qiE "(dev\.azure\.com|visualstudio\.com)"; then
        if has_cmd az; then
          local ext
          ext="$(az extension list --query "[?name=='azure-devops'].name" -o tsv 2>/dev/null || true)"
          if [[ -n "$ext" ]]; then printf "[SKIP] %-13s -> az + azure-devops ext already installed\n" "forge"; return 0; fi
          run_or_preview "forge(az)" "az extension add --name azure-devops" "Open PR via Azure DevOps web UI" az extension add --name azure-devops
          return $?
        fi
        if has_cmd brew; then run_or_preview "forge(az)" "brew install azure-cli" "Open PR via Azure DevOps web UI" brew install azure-cli; return $?; fi
        printf "[MANUAL] %-11s -> Install Azure CLI + azure-devops extension\n" "forge(az)"; return 1
      elif echo "$remote_url" | grep -qi "bitbucket"; then
        if has_cmd bkt || [[ -n "${BITBUCKET_TOKEN:-}" ]]; then printf "[SKIP] %-13s -> Bitbucket CLI/token already configured\n" "forge"; return 0; fi
        printf "[MANUAL] %-11s -> Set BITBUCKET_TOKEN or install bkt (https://github.com/avivsinai/bitbucket-cli)\n" "forge(bkt)"; return 1
      fi
      ;;
  esac
}

patch_json_mcp() {
  local cfg="$1"
  local g_bin="$2"
  local h_bin="$3"
  [[ -f "$cfg" ]] || return 0

  if ! has_cmd python3; then
    printf "[MANUAL] %-11s -> python3 not found; register graphify/headroom manually in %s\n" "MCP" "$cfg"
    return 0
  fi

  python3 - "$cfg" "$g_bin" "$h_bin" "$DRY_RUN" <<'PY'
import datetime, json, shutil, sys
from pathlib import Path

cfg_path = Path(sys.argv[1])
g_bin = sys.argv[2]
h_bin = sys.argv[3]
dry_run = sys.argv[4] == "true"

try:
    data = json.loads(cfg_path.read_text(encoding="utf-8"))
except Exception:
    print(f"[WARN] MCP Config    -> Could not parse JSON in '{cfg_path}'; skipping.")
    sys.exit(0)

servers = data.setdefault("mcpServers", {})
added = []
if g_bin and "graphify" not in servers:
    servers["graphify"] = {"command": g_bin, "args": ["mcp"]}
    added.append("graphify")
if h_bin and "headroom" not in servers:
    servers["headroom"] = {"command": h_bin, "args": ["mcp", "serve"]}
    added.append("headroom")

if not added:
    print(f"[SKIP] MCP Config    -> {cfg_path.name} (already configured or binaries missing)")
    sys.exit(0)

if dry_run:
    print(f"[DRY-RUN] MCP        -> Would register [{', '.join(added)}] in {cfg_path} (with .bak backup)")
    sys.exit(0)

stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
backup = cfg_path.with_name(f"{cfg_path.name}.bak.{stamp}")
shutil.copy2(cfg_path, backup)
cfg_path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
print(f"[OK] MCP Config      -> Registered [{', '.join(added)}] in {cfg_path.name} (backup: {backup.name})")
PY
}

patch_toml_mcp() {
  local cfg="$1"
  local g_bin="$2"
  local h_bin="$3"
  [[ -f "$cfg" ]] || return 0

  local added=()
  local append_text=""
  if [[ -n "$g_bin" ]] && ! grep -q '^\[mcp_servers\.graphify\]' "$cfg" 2>/dev/null; then
    added+=("graphify")
    append_text+=$'\n[mcp_servers.graphify]\ncommand = "'"$g_bin"$'"\nargs = ["mcp"]\n'
  fi
  if [[ -n "$h_bin" ]] && ! grep -q '^\[mcp_servers\.headroom\]' "$cfg" 2>/dev/null; then
    added+=("headroom")
    append_text+=$'\n[mcp_servers.headroom]\ncommand = "'"$h_bin"$'"\nargs = ["mcp", "serve"]\n'
  fi

  if [[ ${#added[@]} -eq 0 ]]; then
    printf "[SKIP] MCP Config    -> %s (already configured or binaries missing)\n" "$(basename "$cfg")"
    return 0
  fi

  local joined
  joined="$(IFS=', '; echo "${added[*]}")"
  if [[ "$DRY_RUN" == true ]]; then
    printf "[DRY-RUN] MCP        -> Would append [%s] to %s (with .bak backup)\n" "$joined" "$cfg"
    return 0
  fi

  local stamp backup
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="${cfg}.bak.${stamp}"
  cp "$cfg" "$backup"
  printf "%s" "$append_text" >> "$cfg"
  printf "[OK] MCP Config      -> Appended [%s] to %s (backup: %s)\n" "$joined" "$(basename "$cfg")" "$(basename "$backup")"
}

MODE_LABEL="APPLY"
[[ "$DRY_RUN" == true ]] && MODE_LABEL="DRY-RUN (NO CHANGES)"
echo "=== TSTACK ENVIRONMENT SETUP ($MODE_LABEL) ==="

HAD_FAILURE=0
for tool in "${SELECTED_TOOLS[@]:-}"; do
  [[ -z "$tool" ]] && continue
  install_tool "$tool" || HAD_FAILURE=1
done

# Step 2: Link unlinked directories to shell profile
if [[ "$LINK_PATH" == true ]]; then
  profile_file="$HOME/.bashrc"
  [[ "${SHELL:-}" == *zsh ]] && profile_file="$HOME/.zshrc"
  linked_any=0
  for probe in \
    "$(find_bin "git-wt wt" "$HOME/.local/bin/git-wt $HOME/.local/bin/wt $HOME/.cargo/bin/wt /opt/homebrew/bin/wt")" \
    "$(find_bin "graphify" "$HOME/.local/bin/graphify /opt/homebrew/bin/graphify")" \
    "$(find_bin "rtk" "$HOME/.local/bin/rtk $HOME/.cargo/bin/rtk /opt/homebrew/bin/rtk")" \
    "$(find_bin "headroom" "$HOME/.local/bin/headroom /opt/homebrew/bin/headroom")"; do
    st="${probe%%|*}"; pth="${probe#*|}"
    if [[ "$st" == "UNLINKED" && -n "$pth" ]]; then
      dir="$(dirname "$pth")"
      export_line="export PATH=\"$dir:\$PATH\""
      if [[ "$DRY_RUN" == true ]]; then
        printf "[DRY-RUN] PATH       -> Would append '%s' to %s\n" "$export_line" "$profile_file"
      else
        if ! grep -Fq "$dir" "$profile_file" 2>/dev/null; then
          printf "\n# Added by tstack t-setup\n%s\n" "$export_line" >> "$profile_file"
        fi
        export PATH="$dir:$PATH"
        printf "[OK] PATH            -> Added '%s' to %s\n" "$dir" "$profile_file"
      fi
      linked_any=1
    fi
  done
  [[ $linked_any -eq 0 ]] && printf "[SKIP] PATH          -> No unlinked core tool directories detected\n"
fi

# Step 3: Configure MCP
if [[ "$CONFIGURE_MCP" == true ]]; then
  g_pair="$(find_bin "graphify" "$HOME/.local/bin/graphify /opt/homebrew/bin/graphify")"
  h_pair="$(find_bin "headroom" "$HOME/.local/bin/headroom /opt/homebrew/bin/headroom")"
  g_bin="${g_pair#*|}"
  h_bin="${h_pair#*|}"

  patch_json_mcp "$HOME/.gemini/antigravity/mcp_config.json" "$g_bin" "$h_bin"
  patch_json_mcp "$HOME/.claude.json" "$g_bin" "$h_bin"
  patch_toml_mcp "$HOME/.codex/config.toml" "$g_bin" "$h_bin"
fi

# Step 4: Optional AST Graph pre-warm
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$WARM_GRAPH" == true && -f "$SCRIPT_DIR/t-graph.sh" ]]; then
  if [[ "$DRY_RUN" == true ]]; then
    printf "[DRY-RUN] WarmGraph  -> Would run scripts/t-graph.sh (AST-only, 0 LLM tokens)\n"
  else
    bash "$SCRIPT_DIR/t-graph.sh"
  fi
fi

# Step 4b: Opt-in Codex multi_agent enablement
if [[ "$ENABLE_CODEX_MULTI_AGENT" == true ]]; then
  codex_cfg="$HOME/.codex/config.toml"
  if [[ ! -f "$codex_cfg" ]]; then
    printf "[SKIP] Codex         -> ~/.codex/config.toml not found\n"
  elif grep -Eq '^[[:space:]]*multi_agent[[:space:]]*=[[:space:]]*true\b' "$codex_cfg" 2>/dev/null; then
    printf "[SKIP] Codex         -> [features] multi_agent = true already set\n"
  elif [[ "$DRY_RUN" == true ]]; then
    printf "[DRY-RUN] Codex      -> Would enable [features] multi_agent = true in %s (with .bak backup)\n" "$codex_cfg"
  else
    stamp="$(date +%Y%m%d-%H%M%S)"
    backup="${codex_cfg}.bak.${stamp}"
    cp "$codex_cfg" "$backup"
    if grep -q '^\[features\]' "$codex_cfg" 2>/dev/null; then
      if has_cmd python3; then
        python3 - "$codex_cfg" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
text = re.sub(r'(?m)^(\[features\]\s*\n)', r'\1multi_agent = true\n', text, count=1)
p.write_text(text, encoding="utf-8")
PY
      else
        printf "\nmulti_agent = true\n" >> "$codex_cfg"
      fi
    else
      printf "\n[features]\nmulti_agent = true\n" >> "$codex_cfg"
    fi
    printf "[OK] Codex           -> Enabled [features] multi_agent = true (backup: %s)\n" "$(basename "$backup")"
  fi
fi

# Step 4b2: Opt-in global RTK hook configuration
if [[ "$CONFIGURE_RTK_HOOK" == true ]]; then
  rtk_pair="$(find_bin "rtk" "$HOME/.local/bin/rtk $HOME/.cargo/bin/rtk /opt/homebrew/bin/rtk")"
  rtk_status="${rtk_pair%%|*}"; rtk_path="${rtk_pair#*|}"
  if [[ "$rtk_status" == "MISSING" ]]; then
    printf "[WARN] RTK Hook      -> rtk binary not found; install via /t-setup --tools rtk first.\n"
    HAD_FAILURE=1
  elif [[ "$DRY_RUN" == true ]]; then
    printf "[DRY-RUN] RTK Hook   -> Would run '%s init -g' (keep machine-parsed tstack scripts/git --porcelain/--json excluded from RTK rewrite)\n" "$rtk_path"
  else
    printf "[INFO] RTK Hook      -> Running '%s init -g' (keep machine-parsed tstack scripts/--json excluded from global rewrite)\n" "$rtk_path"
    if "$rtk_path" init -g; then
      printf "[OK] RTK Hook        -> Global RTK hook initialized\n"
    else
      printf "[WARN] RTK Hook      -> rtk init -g failed\n"
      HAD_FAILURE=1
    fi
  fi
fi

resolve_models_profile_path() {
  if [[ -n "${TSTACK_MODELS_FILE:-}" ]]; then
    printf "%s" "$TSTACK_MODELS_FILE"
  elif [[ -d "$HOME/.gemini/config" ]]; then
    printf "%s" "$HOME/.gemini/config/tstack-models.md"
  else
    printf "%s" "$HOME/.agents/tstack-models.md"
  fi
}

read_existing_jev_state() {
  local p="$1"
  [[ -f "$p" ]] || { printf "disabled"; return 0; }
  local jv
  jv="$(tr -d '\r' < "$p" | sed $'1s/^\xef\xbb\xbf//' | sed -nE 's/^[[:space:]]*#[[:space:]]*[jJ][eE][vV]:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' | head -n 1 | tr '[:upper:]' '[:lower:]')"
  if [[ "$jv" == "enabled" || "$jv" == "disabled" ]]; then
    printf "%s" "$jv"
  else
    printf "disabled"
  fi
}

write_models_v2_file() {
  local target="$1" budget="$2" jev_state="$3"
  local p0 p1 p2 p3 p4 bc gc ac aj im is tr fe fr bv gd
  case "$budget" in
    small)
      p0=fast; p1=standard; p2=fast; p3=standard; p4=fast
      bc=lite; gc=fast; ac=fast; aj=standard
      im=lite; is=fast; tr=lite; fe=standard; fr=fast; bv=fast; gd=fast
      ;;
    medium)
      p0=fast; p1=high; p2=standard; p3=standard; p4=fast
      bc=fast; gc=standard; ac=standard; aj=high
      im=fast; is=standard; tr=fast; fe=high; fr=standard; bv=fast; gd=standard
      ;;
    large)
      p0=fast; p1=high; p2=standard; p3=standard; p4=standard
      bc=standard; gc=high; ac=standard; aj=high
      im=standard; is=standard; tr=standard; fe=high; fr=high; bv=fast; gd=high
      ;;
    inherit-parent)
      p0=inherit; p1=inherit; p2=inherit; p3=inherit; p4=inherit
      bc=inherit; gc=inherit; ac=inherit; aj=inherit
      im=inherit; is=inherit; tr=inherit; fe=inherit; fr=inherit; bv=inherit; gd=inherit
      ;;
    *)
      echo "[ERROR] Unknown --model-budget '$budget'. Supported: small, medium, large, inherit-parent"
      exit 1
      ;;
  esac
  mkdir -p "$(dirname "$target")"
  cat > "$target" <<EOF
# t-stack per-role model budget profile (opt-in; delete file to reset to defaults)
# Abstract tiers: lite | fast | standard | high | inherit (mapped via references/model-routing.md)
# schema: v2
# budget: $budget
# jev: $jev_state
phase0-main: $p0
phase1-main: $p1
phase2-main: $p2
phase3-main: $p3
phase4-main: $p4
builder-check: $bc
goldfish-critic: $gc
arena-candidate: $ac
arena-judge: $aj
task-implementer-mechanical: $im
task-implementer-standard: $is
task-review: $tr
fix-escalation: $fe
final-review: $fr
browser-verify: $bv
goldfish-diff-audit: $gd
EOF
}

patch_jev_in_place() {
  local target="$1" new_state="$2"
  local stamp backup
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="${target}.bak.${stamp}"
  cp "$target" "$backup"
  local cleaned tmp_out
  cleaned="$(tr -d '\r' < "$target" | sed $'1s/^\xef\xbb\xbf//')"
  if printf "%s\n" "$cleaned" | grep -Eiq '^#[[:space:]]*jev:'; then
    tmp_out="$(printf "%s\n" "$cleaned" | awk -v ns="$new_state" '!done && /^[[:space:]]*#[[:space:]]*[jJ][eE][vV]:/ { print "# jev: " ns; done=1; next } { print }')"
  elif printf "%s\n" "$cleaned" | grep -Eiq '^#[[:space:]]*budget:'; then
    tmp_out="$(printf "%s\n" "$cleaned" | awk -v ns="$new_state" '{ print } !done && /^[[:space:]]*#[[:space:]]*[bB][uU][dD][gG][eE][tT]:/ { print "# jev: " ns; done=1 }')"
  else
    tmp_out="$(printf "# jev: %s\n%s\n" "$new_state" "$cleaned")"
  fi
  printf "%s\n" "$tmp_out" > "$target"
  printf "%s" "$backup"
}

# Step 4c: Opt-in Per-Role Model Budget Profile (schema v2) & JEV opt-in toggle
if [[ "$CONFIGURE_MODELS" == true || "$ENABLE_JEV" == true || "$DISABLE_JEV" == true ]]; then
  profile_path="$(resolve_models_profile_path)"
  existing_jev="$(read_existing_jev_state "$profile_path")"
  target_jev="$existing_jev"
  [[ "$ENABLE_JEV" == true ]] && target_jev="enabled"
  [[ "$DISABLE_JEV" == true ]] && target_jev="disabled"

  if [[ "$ENABLE_JEV" == true ]]; then
    printf "[NOTICE] JEV Opt-In  -> Enabling JEV sends redacted spec/diff snippets (<= 4000 chars) to TypeSafe AI API when jev-proxy MCP is active.\n"
  fi

  if [[ "$CONFIGURE_MODELS" == true ]]; then
    case "$MODEL_BUDGET" in
      small|medium|large|inherit-parent) ;;
      *)
        echo "[ERROR] Unknown --model-budget '$MODEL_BUDGET'. Supported: small, medium, large, inherit-parent"
        exit 1
        ;;
    esac
    if [[ "$DRY_RUN" == true ]]; then
      printf "[DRY-RUN] Models     -> Would write schema v2 budget '%s' (jev: %s) to %s\n" "$MODEL_BUDGET" "$target_jev" "$profile_path"
    else
      if [[ -f "$profile_path" ]]; then
        stamp="$(date +%Y%m%d-%H%M%S)"
        backup="${profile_path}.bak.${stamp}"
        cp "$profile_path" "$backup"
        printf "[OK] Models Backup   -> %s\n" "$(basename "$backup")"
      fi
      write_models_v2_file "$profile_path" "$MODEL_BUDGET" "$target_jev"
      printf "[OK] Models          -> Wrote schema v2 budget '%s' (jev: %s) to %s\n" "$MODEL_BUDGET" "$target_jev" "$profile_path"
    fi
  elif [[ "$ENABLE_JEV" == true ]]; then
    if [[ "$DRY_RUN" == true ]]; then
      printf "[DRY-RUN] JEV        -> Would enable '# jev: enabled' in %s\n" "$profile_path"
    elif [[ -f "$profile_path" ]]; then
      backup="$(patch_jev_in_place "$profile_path" "enabled")"
      printf "[OK] JEV             -> Patched '# jev: enabled' in-place in %s (backup: %s)\n" "$profile_path" "$(basename "$backup")"
    else
      write_models_v2_file "$profile_path" "medium" "enabled"
      printf "[OK] JEV             -> Created schema v2 budget 'medium' with '# jev: enabled' at %s\n" "$profile_path"
    fi
  elif [[ "$DISABLE_JEV" == true ]]; then
    if [[ ! -f "$profile_path" ]]; then
      printf "[SKIP] JEV           -> Profile not found at %s (default is already disabled)\n" "$profile_path"
    elif [[ "$DRY_RUN" == true ]]; then
      printf "[DRY-RUN] JEV        -> Would set '# jev: disabled' in %s\n" "$profile_path"
    else
      backup="$(patch_jev_in_place "$profile_path" "disabled")"
      printf "[OK] JEV             -> Patched '# jev: disabled' in-place in %s (backup: %s)\n" "$profile_path" "$(basename "$backup")"
    fi
  fi
fi

if [[ "$DRY_RUN" == true ]]; then
  echo ""
  echo "Dry-run complete. Re-run with --all or --tools <list> (without --dry-run) to apply."
  exit 0
fi

if [[ "$SKIP_VERIFY" == false && -f "$SCRIPT_DIR/t-doctor.sh" ]]; then
  echo ""
  echo "=== POST-SETUP RE-VERIFICATION ==="
  bash "$SCRIPT_DIR/t-doctor.sh"
  exit $?
fi

exit $HAD_FAILURE
