#!/usr/bin/env bash

verify_rtk_identity() {
  local bin="$1"
  "$bin" gain --help >/dev/null 2>&1
}

check_tool() {
  local tier="$1"
  local name="$2"
  local cmds="$3"
  local extra_paths="$4"
  local verify_rtk="${5:-0}"

  for cmd in $cmds; do
    if command -v "$cmd" >/dev/null 2>&1; then
      local resolved
      resolved="$(command -v "$cmd")"
      if [ "$verify_rtk" = "1" ] && ! verify_rtk_identity "$resolved"; then
        printf "%-12s | %-20s | %-20s | %s\n" "$tier" "$name" "WARN (not rtk-ai)" "$resolved"
        return 3
      fi
      printf "%-12s | %-20s | %-20s | %s\n" "$tier" "$name" "INSTALLED" "$resolved"
      return 0
    fi
  done

  for path in $extra_paths; do
    if [ -x "$path" ]; then
      if [ "$verify_rtk" = "1" ] && ! verify_rtk_identity "$path"; then
        printf "%-12s | %-20s | %-20s | %s\n" "$tier" "$name" "WARN (not rtk-ai)" "$path"
        return 3
      fi
      printf "%-12s | %-20s | %-20s | %s\n" "$tier" "$name" "INSTALLED (Unlinked)" "$path"
      return 2
    fi
  done

  printf "%-12s | %-20s | %-20s | %s\n" "$tier" "$name" "MISSING" "-"
  return 1
}

detect_pkg_managers() {
  local found=()
  for pm in brew uv pipx cargo; do
    if command -v "$pm" >/dev/null 2>&1; then
      found+=("$pm")
    fi
  done
  if [ ${#found[@]} -eq 0 ]; then
    echo "none detected"
  else
    local IFS=", "
    echo "${found[*]}"
  fi
}

echo "=== TSTACK ENVIRONMENT DOCTOR ==="
printf "%-12s | %-20s | %-20s | %s\n" "Tier" "Tool" "Status" "Location"
echo "--------------------------------------------------------------------------------------"

missing=0
needs_setup=0

run_check() {
  local tier="$1"
  check_tool "$1" "$2" "$3" "$4" "${5:-0}"
  local rc=$?
  if [ "$tier" != "Optional" ]; then
    if [ $rc -eq 1 ]; then
      missing=1
      needs_setup=1
    elif [ $rc -eq 2 ]; then
      needs_setup=1
    fi
  fi
}

run_check "Required"    "Git"                "git"       ""
run_check "Recommended" "Worktrunk (git-wt)" "git-wt wt" "$HOME/.local/bin/git-wt $HOME/.local/bin/wt $HOME/.cargo/bin/wt /opt/homebrew/bin/wt"
run_check "Recommended" "Graphify"           "graphify"  "$HOME/.local/bin/graphify /opt/homebrew/bin/graphify"
run_check "Recommended" "RTK"                "rtk"       "$HOME/.local/bin/rtk $HOME/.cargo/bin/rtk /opt/homebrew/bin/rtk" 1
run_check "Optional"    "Headroom"           "headroom"  "$HOME/.local/bin/headroom /opt/homebrew/bin/headroom"

# Git identity health check (read-only)
git_identity="N/A"
if command -v git >/dev/null 2>&1; then
  git_name="$(git config user.name 2>/dev/null || true)"
  git_email="$(git config user.email 2>/dev/null || true)"
  if [ -z "$git_name" ] || [ -z "$git_email" ]; then
    git_identity="WARN (user.name or user.email not set)"
  else
    git_identity="OK ($git_name <$git_email>)"
  fi
fi

echo ""
echo "Git Identity    : $git_identity"
echo "Package Managers: $(detect_pkg_managers)"

# Harness / Agentic Readiness Checks (read-only: AGY hooks, Codex multi_agent, Model Profile, Project Test Runner)
agy_plugin_root="$HOME/.gemini/config/plugins/t-stack"
if [ -f "$agy_plugin_root/plugin.json" ] && [ -f "$agy_plugin_root/hooks.json" ] && [ ! -f "$HOME/.gemini/config/skills/tstack/SKILL.md" ]; then
  agy_status="OK (plugin + hooks.json ready)"
elif [ -f "$HOME/.gemini/config/skills/tstack/SKILL.md" ]; then
  agy_status="WARN (shadowed standalone skill in ~/.gemini/config/skills/tstack)"
elif [ -f "$agy_plugin_root/plugin.json" ]; then
  agy_status="WARN (plugin installed, missing root hooks.json — re-run scripts/install.sh)"
else
  agy_status="Not installed globally"
fi

codex_cfg="$HOME/.codex/config.toml"
codex_agent_status="N/A (no ~/.codex/config.toml)"
if [ -f "$codex_cfg" ]; then
  has_ma=0; has_dsm=0
  grep -Eq '^[[:space:]]*multi_agent[[:space:]]*=[[:space:]]*true\b' "$codex_cfg" 2>/dev/null && has_ma=1
  grep -Eq '^[[:space:]]*default_subagent_model[[:space:]]*=' "$codex_cfg" 2>/dev/null && has_dsm=1
  if [ $has_ma -eq 1 ] && [ $has_dsm -eq 1 ]; then
    codex_agent_status="OK (multi_agent=true, default_subagent_model set)"
  elif [ $has_ma -eq 1 ]; then
    codex_agent_status="OK (multi_agent=true; default_subagent_model optional)"
  else
    codex_agent_status="Not set (enable [features] multi_agent = true via /t-setup --enable-codex-multi-agent)"
  fi
fi

parse_model_profile() {
  local target=""
  if [ -n "${TSTACK_MODELS_FILE:-}" ]; then
    if [ -f "$TSTACK_MODELS_FILE" ]; then
      target="$TSTACK_MODELS_FILE"
    fi
  else
    for mp in "$HOME/.gemini/config/tstack-models.md" "$HOME/.agents/tstack-models.md"; do
      if [ -f "$mp" ]; then
        target="$mp"
        break
      fi
    done
  fi
  if [ -z "$target" ]; then
    echo "Default (medium; optional via /t-setup --configure-models)"
    return 0
  fi

  local is_v2=0 budget_val="" jev_val="disabled" malformed=0
  local cleaned
  cleaned="$(tr -d '\r' < "$target" | sed $'1s/^\xef\xbb\xbf//')"
  if printf "%s\n" "$cleaned" | grep -Eiq '^[[:space:]]*#[[:space:]]*schema:[[:space:]]*v2[[:space:]]*$'; then
    is_v2=1
  fi

  local v2_keys="|phase0-main|phase1-main|phase2-main|phase3-main|phase4-main|builder-check|goldfish-critic|arena-candidate|arena-judge|task-implementer-mechanical|task-implementer-standard|task-review|fix-escalation|final-review|browser-verify|goldfish-diff-audit|"
  local v1_keys="|goldfish-audit|final-review|browser-verify|subagent-implementer|"

  while IFS= read -r raw_ln || [ -n "$raw_ln" ]; do
    local t
    t="$(printf "%s" "$raw_ln" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -z "$t" ] && continue
    if printf "%s" "$t" | grep -Eiq '^#[[:space:]]*schema:[[:space:]]*'; then
      local sv
      sv="$(printf "%s" "$t" | sed -E 's/^#[[:space:]]*[sS][cC][hH][eE][mM][aA]:[[:space:]]*//' | tr '[:upper:]' '[:lower:]')"
      [ "$sv" = "v2" ] || malformed=1
      continue
    fi
    if printf "%s" "$t" | grep -Eiq '^#[[:space:]]*budget:[[:space:]]*'; then
      local bv
      bv="$(printf "%s" "$t" | sed -E 's/^#[[:space:]]*[bB][uU][dD][gG][eE][tT]:[[:space:]]*//' | tr '[:upper:]' '[:lower:]')"
      case "$bv" in
        small|medium|large|inherit-parent) budget_val="$bv" ;;
        *) malformed=1 ;;
      esac
      continue
    fi
    if printf "%s" "$t" | grep -Eiq '^#[[:space:]]*jev:[[:space:]]*'; then
      local jv
      jv="$(printf "%s" "$t" | sed -E 's/^#[[:space:]]*[jJ][eE][vV]:[[:space:]]*//' | tr '[:upper:]' '[:lower:]')"
      case "$jv" in
        disabled|enabled) jev_val="$jv" ;;
        *) malformed=1 ;;
      esac
      continue
    fi
    case "$t" in
      \#*) continue ;;
    esac

    if printf "%s" "$t" | grep -Eq '^[a-zA-Z0-9_-]+[[:space:]]*:'; then
      local k v v_low
      k="$(printf "%s" "$t" | sed -E 's/^([a-zA-Z0-9_-]+)[[:space:]]*:.*$/\1/' | tr '[:upper:]' '[:lower:]')"
      v="$(printf "%s" "$t" | sed -E 's/^[a-zA-Z0-9_-]+[[:space:]]*:[[:space:]]*//' | sed 's/[[:space:]]*$//')"
      if [ $is_v2 -eq 0 ]; then
        v_low="$(printf "%s" "$v" | tr '[:upper:]' '[:lower:]')"
        case "$v_low" in
          "pro (high reasoning)"|"pro") v="high" ;;
          "flash") v="fast" ;;
          "flash_lite") v="lite" ;;
          "inherit-parent"|"auto") v="inherit" ;;
        esac
        case "$v2_keys" in *"|$k|"*) ;; *)
          case "$v1_keys" in *"|$k|"*) ;; *) malformed=1 ;; esac
        ;; esac
      else
        case "$v2_keys" in *"|$k|"*) ;; *) malformed=1 ;; esac
      fi
      if [ -z "$v" ] || ! printf "%s" "$v" | grep -Eq '^[a-zA-Z0-9._:/-]+$'; then
        malformed=1
      fi
    else
      malformed=1
    fi
  done <<< "$cleaned"

  [ -z "$budget_val" ] && malformed=1
  if [ $malformed -eq 1 ]; then
    echo "WARN (malformed budget/values/keys; using fallback @ $target)"
  elif [ $is_v2 -eq 1 ]; then
    echo "Configured (budget: $budget_val, schema: v2, jev: $jev_val @ $target)"
  else
    echo "Configured (budget: $budget_val, schema: v1 compat, jev: $jev_val @ $target)"
  fi
}

model_profile_status="$(parse_model_profile)"

runners=()
[ -f "package.json" ] && runners+=("Node (package.json)")
{ [ -f "pyproject.toml" ] || [ -f "pytest.ini" ] || [ -f "setup.py" ]; } && runners+=("Python (pytest)")
{ compgen -G "*.csproj" >/dev/null 2>&1 || compgen -G "*.sln" >/dev/null 2>&1; } && runners+=(".NET (dotnet test)")
[ -f "go.mod" ] && runners+=("Go (go test ./...)")
[ -f "Cargo.toml" ] && runners+=("Rust (cargo test)")
[ -f "Makefile" ] && runners+=("Make (Makefile)")
[ -f "evals/run_evals.py" ] && runners+=("Repo evals (evals/run_evals.py)")

verify_skills=()
for vroot in ".agents/skills" ".gemini/skills" ".claude/skills" ".cursor/skills"; do
  if [ -d "$vroot" ]; then
    for vdir in "$vroot"/verify-*; do
      if [ -d "$vdir" ] && [ -f "$vdir/SKILL.md" ]; then
        vname="$(basename "$vdir")"
        verify_skills+=("$vname @ $vroot/$vname")
      fi
    done
  fi
done
if [ ${#verify_skills[@]} -gt 0 ]; then
  v_joined=""
  for vs in "${verify_skills[@]}"; do
    [ -n "$v_joined" ] && v_joined="$v_joined; "
    v_joined="${v_joined}${vs}"
  done
  runners+=("Project verify harness ($v_joined)")
fi

has_web_markers=0
if [ -f "package.json" ] || compgen -G "playwright.config.*" >/dev/null 2>&1 || compgen -G "cypress.config.*" >/dev/null 2>&1; then
  has_web_markers=1
fi

if [ ${#runners[@]} -gt 0 ]; then
  r_joined=""
  for rn in "${runners[@]}"; do
    [ -n "$r_joined" ] && r_joined="$r_joined, "
    r_joined="${r_joined}${rn}"
  done
  runner_summary="$r_joined"
else
  runner_summary="None auto-detected"
fi
if [ $has_web_markers -eq 1 ] && [ ${#verify_skills[@]} -eq 0 ]; then
  runner_summary="$runner_summary | No verify-* skill found (optional: run /tstack verify init for UI/E2E proof)"
fi

echo "AGY Plugin/Hooks: $agy_status"
echo "Codex MultiAgent: $codex_agent_status"
echo "Model Profile   : $model_profile_status"
echo "Project Verifier: $runner_summary"

# Forge CLI & Auth Status (Phase 4, read-only)
in_git=0
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  in_git=1
  remote_url="$(git remote get-url origin 2>/dev/null || true)"
  echo ""
  echo "=== FORGE CLI STATUS (PHASE 4) ==="
  printf "%-14s | %-20s | %-12s | %s\n" "Forge" "CLI" "Status" "Auth"
  echo "--------------------------------------------------------------------------------"
  if [ -z "$remote_url" ]; then
    printf "%-14s | %-20s | %-12s | %s\n" "Local-only" "-" "N/A" "No origin remote"
  elif echo "$remote_url" | grep -qi "github\.com"; then
    if command -v gh >/dev/null 2>&1; then
      if gh auth status >/dev/null 2>&1; then auth_s="Authenticated"; else auth_s="Not logged in (run: gh auth login)"; fi
      printf "%-14s | %-20s | %-12s | %s\n" "GitHub" "gh" "INSTALLED" "$auth_s"
    else
      printf "%-14s | %-20s | %-12s | %s\n" "GitHub" "gh" "MISSING" "-"
    fi
  elif echo "$remote_url" | grep -qi "gitlab"; then
    if command -v glab >/dev/null 2>&1; then
      if glab auth status >/dev/null 2>&1; then auth_s="Authenticated"; else auth_s="Not logged in (run: glab auth login)"; fi
      printf "%-14s | %-20s | %-12s | %s\n" "GitLab" "glab" "INSTALLED" "$auth_s"
    else
      printf "%-14s | %-20s | %-12s | %s\n" "GitLab" "glab" "MISSING" "-"
    fi
  elif echo "$remote_url" | grep -qiE "(dev\.azure\.com|visualstudio\.com)"; then
    if command -v az >/dev/null 2>&1; then
      ext="$(az extension list --query "[?name=='azure-devops'].name" -o tsv 2>/dev/null || true)"
      if [ -n "$ext" ]; then auth_s="azure-devops ext ready"; else auth_s="Missing ext (run: az extension add --name azure-devops)"; fi
      printf "%-14s | %-20s | %-12s | %s\n" "Azure DevOps" "az" "INSTALLED" "$auth_s"
    else
      printf "%-14s | %-20s | %-12s | %s\n" "Azure DevOps" "az" "MISSING" "-"
    fi
  elif echo "$remote_url" | grep -qi "bitbucket"; then
    if command -v bkt >/dev/null 2>&1; then
      if [ -n "${BITBUCKET_TOKEN:-}" ]; then auth_s="bkt + BITBUCKET_TOKEN set"; else auth_s="bkt installed (verify auth)"; fi
      printf "%-14s | %-20s | %-12s | %s\n" "Bitbucket" "bkt" "INSTALLED" "$auth_s"
    elif [ -n "${BITBUCKET_TOKEN:-}" ]; then
      printf "%-14s | %-20s | %-12s | %s\n" "Bitbucket" "BITBUCKET_TOKEN" "INSTALLED" "Env token set"
    else
      printf "%-14s | %-20s | %-12s | %s\n" "Bitbucket" "bkt / BITBUCKET_TOKEN" "MISSING" "Set BITBUCKET_TOKEN or install bkt"
    fi
  else
    printf "%-14s | %-20s | %-12s | %s\n" "Custom" "-" "N/A" "$remote_url"
  fi
fi

# Check MCP / Agent Config Registration
configs=(
  "$HOME/.gemini/antigravity/mcp_config.json"
  "$HOME/.claude.json"
  "$HOME/.codex/config.toml"
)

has_cfg=0
any_jev_mcp=0
mcp_rows=()
for cfg in "${configs[@]}"; do
  if [ -f "$cfg" ]; then
    g_status="Not set"
    h_status="Not set (optional)"
    j_status="Not set (optional)"
    if [[ "$cfg" == *.json ]] && command -v python3 >/dev/null 2>&1; then
      mcp_triple="$(python3 - "$cfg" <<'PY' 2>/dev/null || echo "0|0|0"
import json, sys
try:
    d = json.loads(open(sys.argv[1], encoding="utf-8").read())
    s = d.get("mcpServers") or {}
    print(f"{1 if 'graphify' in s else 0}|{1 if 'headroom' in s else 0}|{1 if 'jev-proxy' in s else 0}")
except Exception:
    print("0|0|0")
PY
)"
      IFS='|' read -r g_ok h_ok j_ok <<< "$mcp_triple"
      [ "${g_ok:-0}" = "1" ] && g_status="Configured"
      [ "${h_ok:-0}" = "1" ] && h_status="Configured (optional)"
      [ "${j_ok:-0}" = "1" ] && { j_status="Configured (opt-in)"; any_jev_mcp=1; }
    elif [[ "$cfg" == *.toml ]]; then
      grep -q '^\[mcp_servers\.graphify\]' "$cfg" 2>/dev/null && g_status="Configured"
      grep -q '^\[mcp_servers\.headroom\]' "$cfg" 2>/dev/null && h_status="Configured (optional)"
      grep -q '^\[mcp_servers\.jev-proxy\]' "$cfg" 2>/dev/null && { j_status="Configured (opt-in)"; any_jev_mcp=1; }
    else
      grep -qi '"graphify"[[:space:]]*:' "$cfg" 2>/dev/null && g_status="Configured"
      grep -qi '"headroom"[[:space:]]*:' "$cfg" 2>/dev/null && h_status="Configured (optional)"
      grep -qi '"jev-proxy"[[:space:]]*:' "$cfg" 2>/dev/null && { j_status="Configured (opt-in)"; any_jev_mcp=1; }
    fi
    if [ "$g_status" = "Not set" ]; then
      needs_setup=1
    fi
    mcp_rows+=("$(printf "%-20s | %-12s | %-22s | %s" "$(basename "$cfg")" "$g_status" "$h_status" "$j_status")")
    has_cfg=1
  fi
done

jev_mcp_status="Not set (optional)"
[ $any_jev_mcp -eq 1 ] && jev_mcp_status="Configured (opt-in)"
echo "JEV Proxy MCP   : $jev_mcp_status"

if [ $has_cfg -eq 1 ]; then
  echo ""
  echo "=== MCP / AGENT CONFIG STATUS ==="
  printf "%-20s | %-12s | %-22s | %s\n" "Config" "Graphify" "Headroom" "JevProxy"
  echo "--------------------------------------------------------------------------------"
  for row in "${mcp_rows[@]}"; do
    echo "$row"
  done
fi

# Read-Only Workspace Graphify Freshness & GitIgnore Check
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if { [ $in_git -eq 1 ] || [ -d "graphify-out" ]; } && [ -f "$SCRIPT_DIR/t-graph.sh" ]; then
  echo ""
  bash "$SCRIPT_DIR/t-graph.sh" --check-only || true
fi

if [ $needs_setup -eq 1 ]; then
  echo ""
  echo "Hint: Reply to the setup menu above or run /t-setup anytime to install/fix missing items."
fi

exit $missing
