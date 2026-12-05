#!/usr/bin/env bash
set -euo pipefail

SCOPE="global"
TARGET_WORKSPACE="$(pwd)"
CREATE_ZIP=false

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scope|-s)
      SCOPE="$(echo "$2" | tr '[:upper:]' '[:lower:]')"
      shift 2
      ;;
    --target|-t)
      TARGET_WORKSPACE="$2"
      shift 2
      ;;
    --zip|-z)
      CREATE_ZIP=true
      shift
      ;;
    *)
      echo "Unknown option: $1"
      echo "Usage: $0 [--scope global|workspace] [--target /path/to/project] [--zip]"
      exit 1
      ;;
  esac
done

if [[ "$SCOPE" != "global" && "$SCOPE" != "workspace" ]]; then
  echo "ERROR: --scope must be 'global' or 'workspace'."
  exit 1
fi

# Resolve canonical plugin & skill paths relative to this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
PLUGIN_NAME="t-stack"
SOURCE_SKILLS_ROOT="$REPO_ROOT/skills"
SOURCE_ASSETS_DIR="$REPO_ROOT/assets"
AGY_MANIFEST="$REPO_ROOT/.antigravity-plugin/plugin.json"
AGY_HOOKS_MANIFEST="$REPO_ROOT/.antigravity-plugin/hooks.json"
SOURCE_HOOKS_DIR="$REPO_ROOT/hooks"
CLAUDE_MANIFEST="$REPO_ROOT/.claude-plugin/plugin.json"
SOURCE_README="$REPO_ROOT/README.md"

if [[ ! -d "$SOURCE_SKILLS_ROOT" ]]; then
  echo "ERROR: Source skills directory not found at '$SOURCE_SKILLS_ROOT'"
  exit 1
fi

if [[ ! -f "$AGY_MANIFEST" ]]; then
  echo "ERROR: AGY plugin manifest not found at '$AGY_MANIFEST'"
  exit 1
fi

# Discover all valid skill directories (containing SKILL.md)
SKILLS=()
for dir in "$SOURCE_SKILLS_ROOT"/*; do
  if [[ -d "$dir" && -f "$dir/SKILL.md" ]]; then
    SKILLS+=("$(basename "$dir")")
    if [[ -d "$dir/scripts" ]]; then
      chmod +x "$dir/scripts/"*.sh "$dir/scripts/"*.py 2>/dev/null || true
    fi
  fi
done

if [[ ${#SKILLS[@]} -eq 0 ]]; then
  echo "ERROR: No valid skills (with SKILL.md) found under '$SOURCE_SKILLS_ROOT'"
  exit 1
fi

sync_skill_logos() {
  local dest_skill="$1"
  [[ -d "$SOURCE_ASSETS_DIR" ]] || return 0
  mkdir -p "$dest_skill/assets"
  for logo_file in logo.png logo.svg; do
    if [[ -f "$SOURCE_ASSETS_DIR/$logo_file" ]]; then
      cp -f "$SOURCE_ASSETS_DIR/$logo_file" "$dest_skill/assets/$logo_file"
    fi
  done
}

install_target_root() {
  local platform="$1"
  local target_root="$2"
  mkdir -p "$target_root"

  local resolved_root
  resolved_root="$(cd "$target_root" && pwd)"

  for skill in "${SKILLS[@]}"; do
    local src="$SOURCE_SKILLS_ROOT/$skill"
    local resolved_src
    resolved_src="$(cd "$src" && pwd)"
    local dest="$resolved_root/$skill"

    if [[ "$dest" == "$resolved_src" ]]; then
      printf "[SKIP] %-26s (%s) -> already at source\n" "$platform" "$skill"
      continue
    fi

    rm -rf "$dest"
    cp -R "$resolved_src" "$dest"
    sync_skill_logos "$dest"
    printf "[OK] %-28s (%s) -> %s\n" "$platform" "$skill" "$dest"
  done
}

install_agy_plugin() {
  local platform="$1"
  local plugin_root="$2"
  mkdir -p "$(dirname "$plugin_root")"

  rm -rf "$plugin_root"
  mkdir -p "$plugin_root/skills"

  cp -f "$AGY_MANIFEST" "$plugin_root/plugin.json"
  if [[ -f "$AGY_HOOKS_MANIFEST" ]]; then
    cp -f "$AGY_HOOKS_MANIFEST" "$plugin_root/hooks.json"
  fi
  if [[ -d "$SOURCE_HOOKS_DIR" ]]; then
    cp -R "$SOURCE_HOOKS_DIR" "$plugin_root/hooks"
    chmod +x "$plugin_root/hooks/run-hook.cmd" "$plugin_root/hooks/agy-session-resume" "$plugin_root/hooks/agy-usage-summary" "$plugin_root/hooks/post-compact" 2>/dev/null || true
  fi
  if [[ -f "$SOURCE_README" ]]; then
    cp -f "$SOURCE_README" "$plugin_root/README.md"
  fi
  if [[ -d "$SOURCE_ASSETS_DIR" ]]; then
    cp -R "$SOURCE_ASSETS_DIR" "$plugin_root/assets"
  fi

  for skill in "${SKILLS[@]}"; do
    local src="$SOURCE_SKILLS_ROOT/$skill"
    local dest="$plugin_root/skills/$skill"
    cp -R "$src" "$dest"
    sync_skill_logos "$dest"
  done

  printf "[OK] %-28s (%s) -> %s\n" "$platform" "$PLUGIN_NAME" "$plugin_root"
}

echo "=== INSTALLING T-STACK PLUGIN & SKILLS (${SCOPE^^} SCOPE: ${SKILLS[*]}) ==="

LEGACY_AGY_SKILLS_DIR=""
STALE_PLUGINS_SKILLS_DIR=""

if [[ "$SCOPE" == "global" ]]; then
  # 1. AGY Desktop -> Native Plugin bundle (enables custom logo & plugin management)
  install_agy_plugin  "AGY Desktop (Plugin)"   "$HOME/.gemini/config/plugins/$PLUGIN_NAME"

  # 2. Claude Code / Claude Co-work -> User skills
  install_target_root "Claude Code (Skills)"   "$HOME/.claude/skills"

  # 3. Codex Desktop -> User skills (with agents/openai.yaml + assets/logo.*)
  install_target_root "Codex Desktop (Skills)" "$HOME/.codex/skills"

  LEGACY_AGY_SKILLS_DIR="$HOME/.gemini/config/skills"
  LEGACY_WF_DIR="$HOME/.gemini/antigravity/global_workflows"
  STALE_PLUGINS_SKILLS_DIR="$HOME/.gemini/config/plugins/skills"
else
  RESOLVED_WORKSPACE="$(cd "$TARGET_WORKSPACE" && pwd)"
  RESOLVED_REPO_ROOT="$(cd "$REPO_ROOT" && pwd)"
  if [[ "$RESOLVED_WORKSPACE" == "$RESOLVED_REPO_ROOT" ]]; then
    echo "[WARN] --target is the t-stack source repository itself; skipping workspace install to avoid shadowing global plugin."
    exit 0
  fi

  # 1. AGY Desktop (Workspace Plugin bundle)
  install_agy_plugin  "AGY Workspace (Plugin)"    "$RESOLVED_WORKSPACE/.agents/plugins/$PLUGIN_NAME"

  # 2. Claude Code (Workspace Skills)
  install_target_root "Claude Workspace (Skills)" "$RESOLVED_WORKSPACE/.claude/skills"

  # 3. Codex Desktop (Workspace Skills — isolated under .codex/skills so .agents/skills does not shadow AGY plugin)
  install_target_root "Codex Workspace (Skills)"  "$RESOLVED_WORKSPACE/.codex/skills"

  LEGACY_AGY_SKILLS_DIR="$RESOLVED_WORKSPACE/.agents/skills"
  LEGACY_WF_DIR="$RESOLVED_WORKSPACE/.agents/workflows"
fi

# Remove legacy loose AGY skill copies (prevents standalone skills from overriding the AGY plugin)
if [[ -n "$LEGACY_AGY_SKILLS_DIR" && -d "$LEGACY_AGY_SKILLS_DIR" ]]; then
  for skill in "${SKILLS[@]}"; do
    legacy_dir="$LEGACY_AGY_SKILLS_DIR/$skill"
    if [[ -d "$legacy_dir" ]]; then
      resolved_legacy="$(cd "$legacy_dir" && pwd)"
      resolved_src="$(cd "$SOURCE_SKILLS_ROOT/$skill" && pwd)"
      if [[ "$resolved_legacy" != "$resolved_src" ]]; then
        rm -rf "$legacy_dir"
        printf "[CLEAN] Removed shadowed AGY standalone skill -> %s\n" "$legacy_dir"
      fi
    fi
  done
fi

# Remove stale misplaced plugins/skills/<skill> directory if present
if [[ -n "$STALE_PLUGINS_SKILLS_DIR" && -d "$STALE_PLUGINS_SKILLS_DIR" ]]; then
  for skill in "${SKILLS[@]}"; do
    stale_dir="$STALE_PLUGINS_SKILLS_DIR/$skill"
    if [[ -d "$stale_dir" ]]; then
      rm -rf "$stale_dir"
      printf "[CLEAN] Removed stale directory -> %s\n" "$stale_dir"
    fi
  done
  if [[ -z "$(ls -A "$STALE_PLUGINS_SKILLS_DIR" 2>/dev/null)" ]]; then
    rmdir "$STALE_PLUGINS_SKILLS_DIR" 2>/dev/null || true
    printf "[CLEAN] Removed empty directory -> %s\n" "$STALE_PLUGINS_SKILLS_DIR"
  fi
fi

# Clean up deprecated AGY legacy workflow files (slash commands now come from SKILL.md)
if [[ -d "$LEGACY_WF_DIR" ]]; then
  for skill in "${SKILLS[@]}"; do
    legacy_file="$LEGACY_WF_DIR/$skill.md"
    if [[ -f "$legacy_file" ]]; then
      rm -f "$legacy_file"
      printf "[CLEAN] Removed legacy workflow -> %s\n" "$legacy_file"
    fi
  done
fi

# Optional: Package .zip bundles for Claude Desktop / Claude Co-work UI upload
if [[ "$CREATE_ZIP" == true ]]; then
  # 1. Complete Claude Plugin bundle zip (includes .claude-plugin/plugin.json + assets/logo.* + skills/)
  plugin_zip_out="$REPO_ROOT/${PLUGIN_NAME}-claude-plugin.zip"
  rm -f "$plugin_zip_out"
  staging_dir="$(mktemp -d)"
  trap 'rm -rf "$staging_dir"' EXIT
  mkdir -p "$staging_dir/.claude-plugin"
  if [[ -f "$CLAUDE_MANIFEST" ]]; then
    cp -f "$CLAUDE_MANIFEST" "$staging_dir/.claude-plugin/plugin.json"
  fi
  if [[ -f "$SOURCE_README" ]]; then
    cp -f "$SOURCE_README" "$staging_dir/README.md"
  fi
  if [[ -d "$SOURCE_ASSETS_DIR" ]]; then
    cp -R "$SOURCE_ASSETS_DIR" "$staging_dir/assets"
  fi
  if [[ -d "$SOURCE_HOOKS_DIR" ]]; then
    cp -R "$SOURCE_HOOKS_DIR" "$staging_dir/hooks"
    chmod +x "$staging_dir/hooks/run-hook.cmd" "$staging_dir/hooks/agy-session-resume" "$staging_dir/hooks/agy-usage-summary" "$staging_dir/hooks/post-compact" 2>/dev/null || true
  fi
  cp -R "$SOURCE_SKILLS_ROOT" "$staging_dir/skills"
  (cd "$staging_dir" && zip -rq "$plugin_zip_out" .)
  printf "[ZIP] Claude Desktop Plugin Bundle (Recommended) -> %s\n" "$plugin_zip_out"

  # 2. Per-skill zips (for Customize -> Skills -> Upload)
  printf "[WARN] Sibling/wrapper skills (t-setup, tstack-architect, tstack-maintain, tstack-unslop, tstack-phase1..4) require the sibling 'tstack' skill; prefer '%s-claude-plugin.zip' over standalone skill zips.\n" "$PLUGIN_NAME"
  for skill in "${SKILLS[@]}"; do
    zip_out="$REPO_ROOT/${skill}-claude-desktop.zip"
    rm -f "$zip_out"
    (cd "$SOURCE_SKILLS_ROOT" && zip -rq "$zip_out" "$skill")
    printf "[ZIP] Claude Desktop Skill Package (%s) -> %s\n" "$skill" "$zip_out"
  done
fi

echo ""
echo "Done! Start a new session in your agent app. Available commands: $(printf '/%s ' "${SKILLS[@]}")"
echo "Tip (Claude Code plugin with logo): run 'claude --plugin-dir \"$REPO_ROOT\"' or upload '${PLUGIN_NAME}-claude-plugin.zip' via --zip."
