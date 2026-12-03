---
name: t-setup
description: Use when the user invokes /t-setup or /tstack doctor, reports missing tstack tools/PATH/MCP configs, or needs an environment pre-flight check before starting SDLC work.
---

# Execute tstack Environment Setup (Phase 0)

1. Locate the canonical `tstack` skill directory (`<tstack-root>`) using this fallback order: `../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> `${CLAUDE_PLUGIN_ROOT}/skills/tstack/` -> `~/.claude/skills/tstack/` -> `~/.codex/skills/tstack/`. Read `<tstack-root>/SKILL.md` and `<tstack-root>/references/phase0-doctor.md`.
2. Run the read-only pre-flight check (`<tstack-root>/scripts/t-doctor.ps1` on Windows or `<tstack-root>/scripts/t-doctor.sh` on Unix) first to report current tool, AGY plugin hook, Codex `multi_agent`, project test runner, package manager, Forge CLI/auth, MCP config, and workspace Graphify status.
3. Follow the **Opt-In Consent Menu** in `<tstack-root>/references/phase0-doctor.md` for `$ARGUMENTS` (preview with `-DryRun`/`--dry-run` when uncertain; NEVER install packages, modify user `PATH`, or patch MCP/Codex/model configs silently without explicit user approval).
4. After explicit approval, execute `<tstack-root>/scripts/t-setup.ps1` (or `<tstack-root>/scripts/t-setup.sh`) with the requested scope (`-All`, `-Tools <worktrunk,graphify,rtk,headroom,forge>`, `-LinkPath`, `-ConfigureMcp`, `-ConfigureModels [-ModelBudget small|medium|large|inherit-parent]`, `-ConfigureRtkHook`, `-EnableJev`, `-DisableJev`, `-EnableCodexMultiAgent`, `-WarmGraph`), confirm the post-setup `t-doctor` verification output, and state graceful fallbacks for any skipped or blocked items.
