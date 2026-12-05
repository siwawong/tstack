#!/usr/bin/env python3
"""
tstack Skill Concept Alignment Checker (Layer 1 Deterministic + Layer 2 --semantic)
-----------------------------------------------------------------------------------
Validates whether skills and references currently being edited still align with
the core t-stack concept:

Layer 1 (Default, 0 LLM Tokens):
  1. Micro-Footprint & Role-Aware Budgets (+ estimated token delta vs git HEAD/base)
  2. Progressive Disclosure & Anti-Bloat (code block size, no eager preloading)
  3. Skill Sprawl, Routing, Orphan & Broken Reference Integrity
  4. DRY & Canonical Protocol Delegation
  5. Cross-Platform & Cross-Harness Parity (.ps1/.sh, fallback paths, language flags)
  6. Guardrails & Concept Anti-Patterns (SDO frontmatter, secrets, hygiene, isolation/gates)
  7. Delegated Baseline Invariants (skills/tstack/scripts/t-skill-check.{ps1,sh})

Layer 2 (Opt-In `--semantic`):
  - Fail-fast gate: skips LLM tokens when Layer 1 has ERROR (unless `--force-semantic`).
  - Redacts all outbound payloads (secrets, tokens, private keys, cookies, credentials).
  - Runs Zero-Context Judge (`agy`, `claude`, `codex`, or `openai-compat`) against
    `evals/concept_charter.md` (7 core pillars) + compact skills inventory + diff/target pack.
  - Optional `--judge jev` fast System-1 advisory screen (fail-open, <= 4,000 chars redacted).
  - Writes `.json` + `.md` audit reports to `evals/results/` (unless `--no-report`).

Usage:
  python evals/check_skill_concept.py --changed
  python evals/check_skill_concept.py --base main
  python evals/check_skill_concept.py --target skills/tstack-maintain
  python evals/check_skill_concept.py --changed --semantic --runner agy
  python evals/check_skill_concept.py --changed --semantic --runner openai-compat --api-base http://localhost:11434/v1 --model qwen3
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import math
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any


IS_WINDOWS = os.name == "nt"
EVALS_DIR = Path(__file__).resolve().parent
DEFAULT_REPO_ROOT = EVALS_DIR.parent
DEFAULT_CHARTER_PATH = EVALS_DIR / "concept_charter.md"
DEFAULT_RESULTS_DIR = EVALS_DIR / "results"
DEFAULT_JEV_API_URL = "https://api.typesafe.ai/v1/systemone"

PILLAR_IDS = ("P1", "P2", "P3", "P4", "P5", "P6", "P7")
VALID_SEMANTIC_VERDICTS = ("ALIGNED", "WARN", "DRIFT")

OUTBOUND_REDACT_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----", re.IGNORECASE),
    re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----", re.IGNORECASE),
    re.compile(r"://[^/\s:@]+:[^/\s@]+@"),
    re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}(?:\.[A-Za-z0-9_-]+)?\b"),
    re.compile(
        r"\b(?:AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|"
        r"glpat-[A-Za-z0-9_-]{20,}|sk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{20,}|"
        r"xox[baprs]-[0-9A-Za-z-]{10,})\b"
    ),
    re.compile(r"(?i)\bBearer\s+[A-Za-z0-9._+/=-]{12,}"),
    re.compile(r"(?i)\b(?:Set-Cookie|Cookie|x-jev-api-key)\s*[:=]\s*[^\r\n]+"),
    re.compile(
        r"(?i)\b(?:password|passwd|api[_-]?key|client[_-]?secret|access[_-]?token|secret[_-]?token)\b"
        r"\s*[:=]\s*[\"']?[^\s\"']{4,}[\"']?"
    ),
)

# Role budgets calibrated against canonical skills in t-stack
ROLE_BUDGETS: dict[str, dict[str, int]] = {
    "orchestrator": {
        "lines_warn": 75,
        "lines_err": 80,
        "bytes_warn": 12 * 1024,
        "bytes_err": 16 * 1024,
        "codeblock_warn": 15,
        "token_delta_warn": 400,
    },
    "wrapper": {
        "lines_warn": 20,
        "lines_err": 30,
        "bytes_warn": 4 * 1024,
        "bytes_err": 6 * 1024,
        "codeblock_warn": 10,
        "token_delta_warn": 250,
    },
    "playbook": {
        "lines_warn": 105,
        "lines_err": 120,
        "bytes_warn": 14 * 1024,
        "bytes_err": 20 * 1024,
        "codeblock_warn": 15,
        "token_delta_warn": 450,
    },
    "reference": {
        "lines_warn": 100,
        "lines_err": 120,
        "bytes_warn": 16 * 1024,
        "bytes_err": 20 * 1024,
        "codeblock_warn": 25,
        "token_delta_warn": 700,
    },
}

KNOWN_WRAPPERS = {
    "t-setup",
    "tstack-architect",
    "tstack-phase1",
    "tstack-phase2",
    "tstack-phase3",
    "tstack-phase4",
}

NEGATION_RE = re.compile(
    r"(?i)\b(never|do\s+not|don't|must\s+not|mustn't|cannot|can't|avoid|forbid(?:den)?|prohibit(?:ed)?|refuse|block(?:ed|s)?|disallow(?:ed)?|instead\s+of|not\s+allow(?:ed)?|no\s+silent|without)\b"
)

EAGER_PRELOAD_RE = re.compile(
    r"(?i)\b(load|read|preload|import)\s+all\s+(references|reference\s+files|phase\s+files|phase\*\.md|skills)\b"
)

DIRECT_MAIN_EDIT_RE = re.compile(
    r"(?i)\b(edit|modify|commit|write|code)\s+(directly\s+)?on\s+`?(main|master)`?\b"
)

SKIP_GATE_RE = re.compile(
    r"(?i)\b(skip|bypass|ignore)\s+(hard\s+)?(gate\s*[1-4a]|tdd\s+red|expectfail|-expectfail)\b"
)

NESTED_SUBAGENT_RE = re.compile(
    r"(?i)\bsubagents?\s+(may|can|should|must)\s+spawn\s+(nested\s+)?subagents?\b"
)

SILENT_FORCE_PUSH_RE = re.compile(
    r"(?i)\b(silently|automatically)\s+(force[- ]push|git\s+push\s+--force|install\s+packages|merge\s+to\s+main)\b"
)

SECRET_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("Private Key", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    ("AWS Access Key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GitHub Token", re.compile(r"\b(?:ghp|gho)_[A-Za-z0-9]{20,}\b|\bgithub_pat_[A-Za-z0-9_]{20,}\b")),
    ("GitLab Token", re.compile(r"\bglpat-[A-Za-z0-9_-]{20,}\b")),
    ("OpenAI/Anthropic Key", re.compile(r"\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}\b")),
    ("Google API Key", re.compile(r"\bAIza[0-9A-Za-z_-]{20,}\b")),
    ("Slack Token", re.compile(r"\bxox[baprs]-[0-9A-Za-z-]{10,}\b")),
    ("JWT Literal", re.compile(r"\beyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\b")),
)

BACKTICK_REF_RE = re.compile(
    r"`((?:\.\./tstack/)?(?:SKILL\.md|references/[a-zA-Z0-9._-]+\.md|scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh|py)))`"
)

SCRIPT_PAIR_RE = re.compile(r"\b(t-[a-z0-9-]+)\.(ps1|sh)\b")


@dataclass
class Finding:
    rule_id: str
    category: str
    severity: str  # ERROR | WARN | INFO
    file: str
    line: int | None
    message: str
    suggestion: str = ""


@dataclass
class FileMetric:
    file: str
    role: str
    lines: int
    bytes: int
    est_tokens: int
    token_delta: int | None = None


def to_posix_rel(path: Path, repo_root: Path) -> str:
    try:
        return path.resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        return path.as_posix()


def estimate_tokens(text: str) -> int:
    """Transparent stdlib token estimate (~4 ASCII chars/token, ~2 non-ASCII chars/token)."""
    if not text:
        return 0
    ascii_chars = sum(1 for ch in text if ord(ch) < 128)
    non_ascii_chars = len(text) - ascii_chars
    return max(1, math.ceil(ascii_chars / 4.0 + non_ascii_chars / 2.0))


def run_git(args: list[str], cwd: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=30,
    )


def get_git_file_content(repo_root: Path, ref: str, rel_posix: str) -> str | None:
    res = run_git(["show", f"{ref}:{rel_posix}"], cwd=repo_root)
    if res.returncode != 0:
        return None
    return res.stdout


def get_changed_skill_paths(repo_root: Path, base_ref: str | None) -> tuple[list[Path], set[str]]:
    """Return existing changed paths under skills/ plus POSIX paths of all changed files."""
    rel_paths: set[str] = set()

    if base_ref:
        diff_res = run_git(["diff", "--name-only", f"{base_ref}...HEAD", "--", "skills"], cwd=repo_root)
        if diff_res.returncode == 0:
            for line in diff_res.stdout.splitlines():
                if line.strip():
                    rel_paths.add(line.strip())

    # Include unstaged, staged, and untracked changes in working tree
    for git_args in (
        ["diff", "--name-only", "--", "skills"],
        ["diff", "--cached", "--name-only", "--", "skills"],
        ["ls-files", "--others", "--exclude-standard", "--", "skills"],
    ):
        res = run_git(git_args, cwd=repo_root)
        if res.returncode == 0:
            for line in res.stdout.splitlines():
                if line.strip():
                    rel_paths.add(line.strip())

    existing = sorted(
        (repo_root / p for p in rel_paths if (repo_root / p).is_file()),
        key=lambda x: x.as_posix(),
    )
    return existing, rel_paths


def discover_all_skill_files(skills_root: Path) -> list[Path]:
    files: list[Path] = []
    if not skills_root.exists():
        return files
    for skill_dir in sorted(p for p in skills_root.iterdir() if p.is_dir()):
        skill_md = skill_dir / "SKILL.md"
        if skill_md.is_file():
            files.append(skill_md)
        refs_dir = skill_dir / "references"
        if refs_dir.is_dir():
            files.extend(sorted(refs_dir.glob("*.md")))
    return files


def resolve_targets(
    repo_root: Path,
    skills_root: Path,
    targets: list[str],
    check_all: bool,
    base_ref: str | None,
) -> tuple[list[Path], set[str], str]:
    """Resolve list of files to audit, set of changed POSIX paths, and mode label."""
    if check_all:
        return discover_all_skill_files(skills_root), set(), "all"

    if targets:
        resolved: list[Path] = []
        seen: set[Path] = set()
        for raw in targets:
            candidates = [
                Path(raw),
                repo_root / raw,
                skills_root / raw,
            ]
            chosen = next((c for c in candidates if c.exists()), None)
            if chosen is None:
                raise FileNotFoundError(f"Target not found: '{raw}'")
            if chosen.is_dir():
                skill_md = chosen / "SKILL.md"
                if skill_md.is_file() and skill_md.resolve() not in seen:
                    resolved.append(skill_md)
                    seen.add(skill_md.resolve())
                refs_dir = chosen / "references"
                if refs_dir.is_dir():
                    for md in sorted(refs_dir.glob("*.md")):
                        if md.resolve() not in seen:
                            resolved.append(md)
                            seen.add(md.resolve())
            elif chosen.is_file() and chosen.resolve() not in seen:
                resolved.append(chosen)
                seen.add(chosen.resolve())
        return resolved, set(), "target"

    changed_files, changed_rel = get_changed_skill_paths(repo_root, base_ref)
    mode = f"base:{base_ref}" if base_ref else "changed"
    return changed_files, changed_rel, mode


def parse_frontmatter(raw: str) -> tuple[str | None, dict[str, str]]:
    m = re.match(r"\A---\r?\n(.*?)\r?\n---", raw, flags=re.DOTALL)
    if not m:
        return None, {}
    fm_text = m.group(1)
    fields: dict[str, str] = {}
    for line in fm_text.splitlines():
        kv = re.match(r"^([A-Za-z0-9_-]+):\s*(.*)$", line)
        if kv:
            fields[kv.group(1).strip()] = kv.group(2).strip()
    return fm_text, fields


def classify_role(file_path: Path, skills_root: Path, fm_fields: dict[str, str]) -> str:
    rel = file_path.resolve().relative_to(skills_root.resolve()).parts
    if len(rel) >= 2 and rel[1] == "SKILL.md":
        skill_name = rel[0]
        if skill_name == "tstack":
            return "orchestrator"
        if fm_fields.get("disable-model-invocation", "").lower() == "true" or skill_name in KNOWN_WRAPPERS:
            return "wrapper"
        return "playbook"
    if "references" in rel and file_path.suffix.lower() == ".md":
        return "reference"
    if "scripts" in rel:
        return "script"
    return "other"


def check_footprint(
    file_path: Path,
    rel_posix: str,
    role: str,
    raw: str,
    lines: list[str],
    repo_root: Path,
    diff_ref: str,
    findings: list[Finding],
) -> FileMetric:
    byte_len = file_path.stat().st_size
    line_count = len(lines)
    est_tokens = estimate_tokens(raw)

    prev_content = get_git_file_content(repo_root, diff_ref, rel_posix)
    token_delta: int | None = None
    if prev_content is not None:
        token_delta = est_tokens - estimate_tokens(prev_content)

    metric = FileMetric(
        file=rel_posix,
        role=role,
        lines=line_count,
        bytes=byte_len,
        est_tokens=est_tokens,
        token_delta=token_delta,
    )

    budget = ROLE_BUDGETS.get(role)
    if not budget:
        return metric

    if line_count > budget["lines_err"]:
        findings.append(
            Finding(
                rule_id="FOOTPRINT-01",
                category="footprint",
                severity="ERROR",
                file=rel_posix,
                line=None,
                message=f"Line count {line_count} exceeds {role} hard limit ({budget['lines_err']} lines).",
                suggestion="Split detailed procedures into an on-demand references/*.md file or offload logic to scripts/.",
            )
        )
    elif line_count > budget["lines_warn"]:
        findings.append(
            Finding(
                rule_id="FOOTPRINT-01",
                category="footprint",
                severity="WARN",
                file=rel_posix,
                line=None,
                message=f"Line count {line_count} exceeds {role} soft warning threshold ({budget['lines_warn']} lines).",
                suggestion="Tighten prose or move secondary details to an on-demand reference to protect context budget.",
            )
        )

    if byte_len > budget["bytes_err"]:
        findings.append(
            Finding(
                rule_id="FOOTPRINT-02",
                category="footprint",
                severity="ERROR",
                file=rel_posix,
                line=None,
                message=f"Size {byte_len} bytes exceeds {role} hard limit ({budget['bytes_err']} bytes).",
                suggestion="Trim verbose examples or move reference tables into lazy-loaded references/*.md.",
            )
        )
    elif byte_len > budget["bytes_warn"]:
        findings.append(
            Finding(
                rule_id="FOOTPRINT-02",
                category="footprint",
                severity="WARN",
                file=rel_posix,
                line=None,
                message=f"Size {byte_len} bytes exceeds {role} soft warning threshold ({budget['bytes_warn']} bytes).",
                suggestion="Consider condensing prose to stay comfortably below compaction limits.",
            )
        )

    if token_delta is not None and token_delta > budget["token_delta_warn"]:
        findings.append(
            Finding(
                rule_id="FOOTPRINT-03",
                category="footprint",
                severity="WARN",
                file=rel_posix,
                line=None,
                message=f"Large token growth (+{token_delta} est. tokens vs {diff_ref}) in {role} file.",
                suggestion="Verify new content truly needs eager loading; prefer progressive disclosure via references/*.md.",
            )
        )

    return metric


def check_disclosure(
    rel_posix: str,
    role: str,
    lines: list[str],
    findings: list[Finding],
) -> None:
    budget = ROLE_BUDGETS.get(role)
    max_codeblock = budget["codeblock_warn"] if budget else 25

    in_fence = False
    fence_start = 0
    fence_lines = 0

    for idx, line in enumerate(lines, start=1):
        stripped = line.strip()
        if stripped.startswith("```"):
            if not in_fence:
                in_fence = True
                fence_start = idx
                fence_lines = 0
            else:
                if fence_lines > max_codeblock:
                    findings.append(
                        Finding(
                            rule_id="DISCLOSURE-01",
                            category="disclosure",
                            severity="WARN",
                            file=rel_posix,
                            line=fence_start,
                            message=f"Fenced code block spans {fence_lines} lines (soft cap: {max_codeblock} for {role}).",
                            suggestion="Offload executable snippets to scripts/ or templates to assets/ instead of stuffing markdown.",
                        )
                    )
                in_fence = False
                fence_lines = 0
            continue

        if in_fence:
            fence_lines += 1
            continue

        if EAGER_PRELOAD_RE.search(line) and not NEGATION_RE.search(line):
            findings.append(
                Finding(
                    rule_id="DISCLOSURE-02",
                    category="disclosure",
                    severity="ERROR",
                    file=rel_posix,
                    line=idx,
                    message="Eager preloading instruction violates Progressive Disclosure.",
                    suggestion="Load ONLY the active phase/command reference on demand; never instruct preloading all references.",
                )
            )


def check_broken_refs(
    file_path: Path,
    rel_posix: str,
    repo_root: Path,
    skills_root: Path,
    lines: list[str],
    findings: list[Finding],
) -> None:
    tstack_root = skills_root / "tstack"
    # Find enclosing skill folder (skills/<skill_name>)
    parts = file_path.resolve().relative_to(skills_root.resolve()).parts
    skill_dir = skills_root / parts[0]

    for idx, line in enumerate(lines, start=1):
        for m in BACKTICK_REF_RE.finditer(line):
            ref = m.group(1)
            candidates = [skill_dir / ref, repo_root / ref]
            if parts[0] != "tstack":
                candidates.append(tstack_root / ref)
            if not any(c.exists() for c in candidates):
                findings.append(
                    Finding(
                        rule_id="SPRAWL-03",
                        category="sprawl",
                        severity="ERROR",
                        file=rel_posix,
                        line=idx,
                        message=f"Broken backtick reference '{ref}' does not resolve to an existing file.",
                        suggestion="Fix the path or create the referenced file before committing.",
                    )
                )


def check_skill_structure_and_routing(
    file_path: Path,
    rel_posix: str,
    role: str,
    raw: str,
    fm_text: str | None,
    fm_fields: dict[str, str],
    skills_root: Path,
    findings: list[Finding],
) -> None:
    if role not in ("orchestrator", "wrapper", "playbook"):
        return

    skill_name = file_path.parent.name

    # Frontmatter SDO + no model pinning
    if fm_text is None:
        findings.append(
            Finding(
                rule_id="GUARDRAIL-01",
                category="guardrail",
                severity="ERROR",
                file=rel_posix,
                line=1,
                message="Missing YAML frontmatter block (`--- ... ---`).",
                suggestion="Add frontmatter with `name:` matching the folder and SDO `description: Use when...`.",
            )
        )
    else:
        fm_name = fm_fields.get("name", "")
        if not fm_name:
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-01",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message="Frontmatter missing `name` field.",
                    suggestion=f"Add `name: {skill_name}` to YAML frontmatter.",
                )
            )
        elif fm_name != skill_name:
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-01",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message=f"Frontmatter `name: {fm_name}` does not match folder `{skill_name}`.",
                    suggestion=f"Set `name: {skill_name}` so plugin discovery works consistently.",
                )
            )

        desc = fm_fields.get("description", "").strip("\"'")
        if not desc:
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-01",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message="Frontmatter missing `description` field.",
                    suggestion="Add an SDO triggering description starting with `Use when...`.",
                )
            )
        elif not re.match(r"^Use when\b", desc):
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-01",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message="Frontmatter `description` must start with 'Use when...' (SDO triggering condition, not workflow summary).",
                    suggestion="Rewrite description to state when to trigger the skill, starting with `Use when`.",
                )
            )

        if "model" in fm_fields:
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-01",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message="YAML frontmatter hardcodes `model:` which violates portable model-routing policy.",
                    suggestion="Remove `model:` from frontmatter and use `references/model-routing.md` + `tstack-models.md`.",
                )
            )

    # Orchestrator & playbook must guard against subagent re-invocation
    if role in ("orchestrator", "playbook") and "<SUBAGENT-STOP>" not in raw:
        findings.append(
            Finding(
                rule_id="SPRAWL-04",
                category="sprawl",
                severity="ERROR",
                file=rel_posix,
                line=1,
                message=f"Non-wrapper {role} skill missing `<SUBAGENT-STOP>` guard.",
                suggestion="Add a `<SUBAGENT-STOP>` block directing subagents to `references/worker-contract.md`.",
            )
        )

    # Sibling skills must support AGY plugin path fallback and be routed from orchestrator
    if skill_name != "tstack":
        if ".gemini/config/plugins/t-stack" not in raw:
            findings.append(
                Finding(
                    rule_id="SPRAWL-05",
                    category="sprawl",
                    severity="ERROR",
                    file=rel_posix,
                    line=1,
                    message="Sibling skill missing AGY plugin fallback path (`.gemini/config/plugins/t-stack`).",
                    suggestion="Include standard `<tstack-root>` fallback chain (`../tstack/` -> `~/.gemini/config/plugins/t-stack/skills/tstack/` -> Claude/Codex).",
                )
            )

        orch_md = skills_root / "tstack" / "SKILL.md"
        if orch_md.is_file():
            orch_raw = orch_md.read_text(encoding="utf-8", errors="replace")
            routed = skill_name in orch_raw
            phase_match = re.fullmatch(r"tstack-phase([1-4])", skill_name)
            if phase_match and f"Phase {phase_match.group(1)}" in orch_raw:
                routed = True
            if not routed:
                findings.append(
                    Finding(
                        rule_id="SPRAWL-01",
                        category="sprawl",
                        severity="ERROR",
                        file=rel_posix,
                        line=1,
                        message=f"Top-level skill '{skill_name}' is not routed in `skills/tstack/SKILL.md` (potential skill sprawl).",
                        suggestion="Either fold this into an on-demand `skills/tstack/references/*.md` or register its route in `skills/tstack/SKILL.md`.",
                    )
                )

    # User-facing orchestrator/playbook language consistency
    if role in ("orchestrator", "playbook"):
        missing_langs = [flag for flag in ("--en", "--th", "--vi") if flag not in raw]
        if missing_langs:
            findings.append(
                Finding(
                    rule_id="PARITY-03",
                    category="parity",
                    severity="WARN",
                    file=rel_posix,
                    line=None,
                    message=f"{role} skill missing standard language flags: {', '.join(missing_langs)}.",
                    suggestion="Document `--en` (default), `--th`, and `--vi` prose handling while keeping English identifiers/tags.",
                )
            )


def check_dry_duplication(
    rel_posix: str,
    role: str,
    raw: str,
    findings: list[Finding],
) -> None:
    """Warn if a sibling playbook/wrapper duplicates core phase mechanics without delegating to references."""
    if role not in ("playbook", "wrapper"):
        return

    core_mechanics = [
        ("TDD RED/GREEN loop", r"(?i)NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST|-ExpectFail", "references/phase3-tdd.md"),
        ("Goldfish audit rubric", r"(?i)Paraphrase-First|4-Way Triage|Adversarial Critic", "references/phase1-req.md"),
        ("Worker subagent contract", r"(?i)No-Subagents Contract|Coordinator-Only External Boundary", "references/worker-contract.md"),
    ]
    for label, pattern, canonical_ref in core_mechanics:
        matches = re.findall(pattern, raw)
        if len(matches) >= 2 and canonical_ref not in raw and Path(canonical_ref).name not in raw:
            findings.append(
                Finding(
                    rule_id="DRY-01",
                    category="dry",
                    severity="WARN",
                    file=rel_posix,
                    line=None,
                    message=f"Duplicates '{label}' protocol inline without delegating to `{canonical_ref}`.",
                    suggestion=f"Reference `{canonical_ref}` instead of repeating core rules inline.",
                )
            )


def check_parity_in_markdown(
    rel_posix: str,
    raw: str,
    skills_root: Path,
    findings: list[Finding],
) -> None:
    """Ensure every referenced t-<name>.ps1 script with a .sh sibling mentions both (or vice versa)."""
    scripts_dir = skills_root / "tstack" / "scripts"
    if not scripts_dir.is_dir():
        return

    found_by_stem: dict[str, set[str]] = {}
    for m in SCRIPT_PAIR_RE.finditer(raw):
        stem, ext = m.group(1), m.group(2)
        found_by_stem.setdefault(stem, set()).add(ext)

    lines = raw.splitlines()
    for stem, exts in sorted(found_by_stem.items()):
        matching_lines = [ln for ln in lines if stem in ln]
        joined = "\n".join(matching_lines)
        if exts == {"ps1"} and (scripts_dir / f"{stem}.sh").is_file():
            # Allow compact cross-platform shorthand on lines referencing this stem (e.g., "`/ `.sh`", "(or `.sh ...`)")
            if re.search(r"(?:\bor\s+`?\.sh\b|/\s*`?\.sh\b)", joined):
                continue
            findings.append(
                Finding(
                    rule_id="PARITY-01",
                    category="parity",
                    severity="WARN",
                    file=rel_posix,
                    line=None,
                    message=f"References `{stem}.ps1` without cross-platform Unix counterpart `{stem}.sh`.",
                    suggestion=f"Mention `{stem}.sh` (or `(or .sh)`) so macOS/Linux harnesses stay portable.",
                )
            )
        elif exts == {"sh"} and (scripts_dir / f"{stem}.ps1").is_file():
            # Allow compact shorthand or explicit extensionless Windows invocation (e.g., `scripts/t-test -RevertVerify`)
            if re.search(
                rf"(?:\bor\s+`?\.ps1\b|/\s*`?\.ps1\b|scripts/{re.escape(stem)}\s+-[A-Z])",
                joined,
            ):
                continue
            findings.append(
                Finding(
                    rule_id="PARITY-01",
                    category="parity",
                    severity="WARN",
                    file=rel_posix,
                    line=None,
                    message=f"References `{stem}.sh` without Windows counterpart `{stem}.ps1`.",
                    suggestion=f"Mention `{stem}.ps1` (or `(or .ps1)`) so Windows harnesses stay portable.",
                )
            )


def check_changed_script_parity(
    changed_rel: set[str],
    repo_root: Path,
    findings: list[Finding],
) -> None:
    """Warn if a .ps1 script under skills/tstack/scripts/ was modified without its .sh pair (or vice versa)."""
    for rel in sorted(changed_rel):
        m = re.match(r"^skills/tstack/scripts/(t-[a-z0-9-]+)\.(ps1|sh)$", rel)
        if not m:
            continue
        stem, ext = m.group(1), m.group(2)
        other_ext = "sh" if ext == "ps1" else "ps1"
        other_rel = f"skills/tstack/scripts/{stem}.{other_ext}"
        if (repo_root / other_rel).is_file() and other_rel not in changed_rel:
            findings.append(
                Finding(
                    rule_id="PARITY-02",
                    category="parity",
                    severity="WARN",
                    file=rel,
                    line=None,
                    message=f"Modified `{rel}` without updating paired `{other_rel}` in the same changeset.",
                    suggestion=f"Keep Windows (`.ps1`) and Unix (`.sh`) behavior in sync by updating `{other_rel}` if logic changed.",
                )
            )


def check_guardrails_and_antipatterns(
    rel_posix: str,
    role: str,
    lines: list[str],
    findings: list[Finding],
) -> None:
    in_fence = False
    for idx, line in enumerate(lines, start=1):
        if line.strip().startswith("```"):
            in_fence = not in_fence
            continue

        # Secret scan applies everywhere (including inside fenced blocks)
        for secret_name, pat in SECRET_PATTERNS:
            if pat.search(line):
                findings.append(
                    Finding(
                        rule_id="GUARDRAIL-03",
                        category="guardrail",
                        severity="ERROR",
                        file=rel_posix,
                        line=idx,
                        message=f"Potential hardcoded secret ({secret_name}) detected in skill content.",
                        suggestion="Replace with environment variable placeholders (e.g., `$API_KEY`) or redacted examples.",
                    )
                )

        if in_fence or role not in ("orchestrator", "wrapper", "playbook", "reference"):
            continue

        # Anti-pattern checks only fire when NOT negated (i.e., actually instructing the bad behavior)
        if NEGATION_RE.search(line):
            continue

        if DIRECT_MAIN_EDIT_RE.search(line):
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-04",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=idx,
                    message="Instructs editing/committing directly on `main`/`master` (violates Worktrunk isolation).",
                    suggestion="Isolate edits inside a `feat/<slug>` worktree via `scripts/t-init.ps1` (or `.sh`).",
                )
            )

        if SKIP_GATE_RE.search(line):
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-04",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=idx,
                    message="Instructs skipping/bypassing a Hard Gate or TDD RED check.",
                    suggestion="Preserve Hard Gates and TDD `-ExpectFail` verification.",
                )
            )

        if NESTED_SUBAGENT_RE.search(line):
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-04",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=idx,
                    message="Permits subagents to spawn nested subagents (violates No-Subagents Contract).",
                    suggestion="Keep orchestration in the coordinator and enforce `references/worker-contract.md`.",
                )
            )

        if SILENT_FORCE_PUSH_RE.search(line):
            findings.append(
                Finding(
                    rule_id="GUARDRAIL-04",
                    category="guardrail",
                    severity="ERROR",
                    file=rel_posix,
                    line=idx,
                    message="Instructs silent irreversible action (force-push/install/merge) without user confirmation.",
                    suggestion="Pause for explicit user consent before irreversible actions or package installs.",
                )
            )


def check_orphan_references(
    target_files: list[Path],
    skills_root: Path,
    repo_root: Path,
    findings: list[Finding],
) -> None:
    """Check if any audited reference under skills/tstack/references/*.md is unreferenced anywhere in skills/."""
    refs_dir = skills_root / "tstack" / "references"
    if not refs_dir.is_dir():
        return

    target_refs = [
        p for p in target_files if p.parent.resolve() == refs_dir.resolve() and p.suffix.lower() == ".md"
    ]
    if not target_refs:
        return

    # Build corpus of all other markdown files under skills/
    all_md = discover_all_skill_files(skills_root)
    contents: dict[Path, str] = {}
    for md in all_md:
        try:
            contents[md.resolve()] = md.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue

    for ref_path in target_refs:
        ref_resolved = ref_path.resolve()
        ref_name = ref_path.name
        referenced = False
        for other_path, text in contents.items():
            if other_path == ref_resolved:
                continue
            if ref_name in text:
                referenced = True
                break
        if not referenced:
            findings.append(
                Finding(
                    rule_id="SPRAWL-02",
                    category="sprawl",
                    severity="WARN",
                    file=to_posix_rel(ref_path, repo_root),
                    line=None,
                    message=f"Orphan reference '{ref_name}' is not linked from any SKILL.md or sibling reference.",
                    suggestion="Link it on demand from the relevant SKILL.md/reference or remove it if unused.",
                )
            )


def check_hygiene_violations(
    skills_root: Path,
    repo_root: Path,
    target_skill_dirs: set[Path],
    findings: list[Finding],
) -> None:
    """Forbid eval/test artifacts inside runtime skills/ directories."""
    bad_dirs = {"evals", "tests", "__tests__"}
    bad_file_re = re.compile(r"^(?:test_scenarios\.ya?ml|EVAL_CHECKLIST\.md|.*\.eval\.ya?ml)$")

    for skill_dir in sorted(target_skill_dirs, key=lambda p: p.as_posix()):
        if not skill_dir.is_dir():
            continue
        for root, dirs, files in os.walk(skill_dir):
            root_path = Path(root)
            for d in list(dirs):
                if d in bad_dirs:
                    bad_path = root_path / d
                    findings.append(
                        Finding(
                            rule_id="GUARDRAIL-02",
                            category="guardrail",
                            severity="ERROR",
                            file=to_posix_rel(bad_path, repo_root),
                            line=None,
                            message="Offline eval/test directory found inside runtime `skills/`.",
                            suggestion="Move eval/test files under repo-root `evals/` to preserve micro-footprint isolation.",
                        )
                    )
            for fname in files:
                if bad_file_re.match(fname):
                    bad_path = root_path / fname
                    findings.append(
                        Finding(
                            rule_id="GUARDRAIL-02",
                            category="guardrail",
                            severity="ERROR",
                            file=to_posix_rel(bad_path, repo_root),
                            line=None,
                            message=f"Offline eval/test artifact '{fname}' found inside runtime `skills/`.",
                            suggestion="Keep eval scenarios and checklists strictly inside repo-root `evals/`.",
                        )
                    )


def run_delegated_skill_check(
    skills_root: Path,
    repo_root: Path,
    findings: list[Finding],
) -> str:
    scripts_dir = skills_root / "tstack" / "scripts"
    ps1 = scripts_dir / "t-skill-check.ps1"
    sh = scripts_dir / "t-skill-check.sh"

    if IS_WINDOWS and ps1.is_file():
        cmd = [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(ps1),
            "-SkillsRoot",
            str(skills_root),
        ]
    elif sh.is_file():
        cmd = ["bash", str(sh), str(skills_root)]
    else:
        return "SKIPPED (t-skill-check script not found)"

    res = subprocess.run(
        cmd,
        cwd=str(repo_root),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
    )
    output = (res.stdout + "\n" + res.stderr).strip()
    if res.returncode != 0:
        for line in output.splitlines():
            clean = line.strip()
            if clean.startswith("[ERROR]"):
                findings.append(
                    Finding(
                        rule_id="BASELINE-01",
                        category="baseline",
                        severity="ERROR",
                        file="skills/",
                        line=None,
                        message=clean,
                        suggestion="Fix t-skill-check invariant violation before shipping.",
                    )
                )
        if not any(f.rule_id == "BASELINE-01" for f in findings):
            findings.append(
                Finding(
                    rule_id="BASELINE-01",
                    category="baseline",
                    severity="ERROR",
                    file="skills/",
                    line=None,
                    message=f"t-skill-check exited with code {res.returncode}: {output[:300]}",
                )
            )
        return f"FAIL (exit {res.returncode})"
    return "PASS"


def audit_skills(
    repo_root: Path,
    targets: list[str] | None = None,
    check_all: bool = False,
    base_ref: str | None = None,
    skip_skill_check: bool = False,
) -> dict[str, Any]:
    skills_root = repo_root / "skills"
    findings: list[Finding] = []
    metrics: list[FileMetric] = []

    if not skills_root.is_dir():
        findings.append(
            Finding(
                rule_id="BASELINE-01",
                category="baseline",
                severity="ERROR",
                file="skills/",
                line=None,
                message=f"Skills directory not found at '{skills_root}'.",
            )
        )
        return {
            "mode": "error",
            "verdict": "FAIL",
            "checked_files": 0,
            "errors": 1,
            "warnings": 0,
            "baseline_skill_check": "SKIPPED",
            "metrics": [],
            "findings": [asdict(f) for f in findings],
        }

    target_files, changed_rel, mode = resolve_targets(
        repo_root=repo_root,
        skills_root=skills_root,
        targets=targets or [],
        check_all=check_all,
        base_ref=base_ref,
    )

    diff_ref = base_ref or "HEAD"
    target_skill_dirs: set[Path] = set()

    for file_path in target_files:
        rel_posix = to_posix_rel(file_path, repo_root)
        try:
            rel_to_skills = file_path.resolve().relative_to(skills_root.resolve())
        except ValueError:
            continue

        if rel_to_skills.parts:
            target_skill_dirs.add(skills_root / rel_to_skills.parts[0])

        if file_path.suffix.lower() != ".md":
            # Still scan non-markdown scripts for hardcoded secrets if directly modified
            try:
                raw_non_md = file_path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            check_guardrails_and_antipatterns(rel_posix, "script", raw_non_md.splitlines(), findings)
            continue

        raw = file_path.read_text(encoding="utf-8", errors="replace")
        lines = raw.splitlines()
        fm_text, fm_fields = parse_frontmatter(raw)
        role = classify_role(file_path, skills_root, fm_fields)

        metric = check_footprint(file_path, rel_posix, role, raw, lines, repo_root, diff_ref, findings)
        metrics.append(metric)

        check_disclosure(rel_posix, role, lines, findings)
        check_broken_refs(file_path, rel_posix, repo_root, skills_root, lines, findings)
        check_skill_structure_and_routing(
            file_path, rel_posix, role, raw, fm_text, fm_fields, skills_root, findings
        )
        check_dry_duplication(rel_posix, role, raw, findings)
        check_parity_in_markdown(rel_posix, raw, skills_root, findings)
        check_guardrails_and_antipatterns(rel_posix, role, lines, findings)

    check_orphan_references(target_files, skills_root, repo_root, findings)
    if changed_rel:
        check_changed_script_parity(changed_rel, repo_root, findings)

    if check_all:
        target_skill_dirs = {p for p in skills_root.iterdir() if p.is_dir()}
    check_hygiene_violations(skills_root, repo_root, target_skill_dirs, findings)

    baseline_status = "SKIPPED"
    if not skip_skill_check and (target_files or check_all):
        baseline_status = run_delegated_skill_check(skills_root, repo_root, findings)

    err_count = sum(1 for f in findings if f.severity == "ERROR")
    warn_count = sum(1 for f in findings if f.severity == "WARN")
    if not target_files and not changed_rel and not check_all:
        verdict = "NO_CHANGES"
    elif err_count > 0:
        verdict = "FAIL"
    elif warn_count > 0:
        verdict = "WARN"
    else:
        verdict = "PASS"

    return {
        "mode": mode,
        "verdict": verdict,
        "checked_files": len(metrics),
        "errors": err_count,
        "warnings": warn_count,
        "baseline_skill_check": baseline_status,
        "metrics": [asdict(m) for m in metrics],
        "findings": [asdict(f) for f in findings],
    }


# =============================================================================
# LAYER 2: SEMANTIC CONCEPT AUDIT (--semantic | ZERO-CONTEXT JUDGE + JEV)
# =============================================================================

def redact_outbound_payload(text: str, max_chars: int = 18000) -> str:
    """Scrub secrets/tokens/credentials and cap size before any outbound LLM or JEV call."""
    redacted = text or ""
    for pat in OUTBOUND_REDACT_PATTERNS:
        redacted = pat.sub("[REDACTED]", redacted)
    if len(redacted) > max_chars:
        suffix = f"\n... [TRUNCATED at {max_chars} chars]"
        redacted = redacted[: max(0, max_chars - len(suffix))] + suffix
    return redacted


def validate_endpoint_url(url: str) -> tuple[bool, str]:
    try:
        parsed = urllib.parse.urlparse(url.strip())
    except Exception as exc:
        return False, f"invalid URL: {exc}"
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").lower()
    if scheme == "https" and host:
        return True, "ok"
    if scheme == "http" and host in ("127.0.0.1", "localhost", "::1"):
        return True, "ok-local"
    return False, f"disallowed endpoint scheme/host: {scheme}://{host}"


class _NoCrossHostRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req: Any, fp: Any, code: int, msg: str, headers: Any, newurl: str) -> Any:
        old_p = urllib.parse.urlparse(req.full_url)
        new_p = urllib.parse.urlparse(newurl)
        if (
            (old_p.scheme or "").lower() != (new_p.scheme or "").lower()
            or (old_p.hostname or "").lower() != (new_p.hostname or "").lower()
        ):
            raise urllib.error.HTTPError(newurl, code, "Blocked cross-host redirect", headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def build_skill_inventory_summary(skills_root: Path) -> str:
    """Compact inventory of existing skills and references so the judge can detect sprawl/duplication."""
    if not skills_root.is_dir():
        return "(no skills directory)"
    lines: list[str] = ["Existing Skills:"]
    for sdir in sorted(p for p in skills_root.iterdir() if p.is_dir()):
        smd = sdir / "SKILL.md"
        if not smd.is_file():
            continue
        raw = smd.read_text(encoding="utf-8", errors="replace")
        _, fm = parse_frontmatter(raw)
        role = classify_role(smd, skills_root, fm)
        desc = fm.get("description", "").strip("\"'")[:110]
        lines.append(f"- {sdir.name} ({role}, {len(raw.splitlines())} lines): {desc}")

    refs_dir = skills_root / "tstack" / "references"
    if refs_dir.is_dir():
        ref_names = sorted(p.name for p in refs_dir.glob("*.md"))
        lines.append(f"Existing tstack/references ({len(ref_names)}): {', '.join(ref_names)}")
    return "\n".join(lines)


def _format_numbered_file(rel_posix: str, text: str) -> str:
    numbered = "\n".join(f"{idx}: {ln}" for idx, ln in enumerate(text.splitlines(), start=1))
    return f"=== FILE: {rel_posix} ===\n{numbered}"


def build_semantic_content_pack(
    repo_root: Path,
    skills_root: Path,
    target_files: list[Path],
    mode: str,
    base_ref: str | None,
    max_chars: int = 16000,
) -> str:
    """Build compact, line-numbered content/diff pack for Layer 2 auditing, scrubbed of secrets."""
    chunks: list[str] = []
    use_diff = mode == "changed" or mode.startswith("base:")

    for file_path in target_files:
        rel_posix = to_posix_rel(file_path, repo_root)
        if use_diff:
            diff_args = (
                ["diff", "-U3", f"{base_ref}...HEAD", "--", rel_posix]
                if base_ref
                else ["diff", "-U3", "HEAD", "--", rel_posix]
            )
            diff_res = run_git(diff_args, cwd=repo_root)
            diff_text = diff_res.stdout.strip() if diff_res.returncode == 0 else ""
            # Also capture unstaged/staged changes when using --base
            if base_ref:
                wt_diff = run_git(["diff", "-U3", "HEAD", "--", rel_posix], cwd=repo_root)
                if wt_diff.returncode == 0 and wt_diff.stdout.strip():
                    diff_text = (diff_text + "\n" + wt_diff.stdout.strip()).strip()
            if diff_text:
                chunks.append(f"=== DIFF: {rel_posix} ===\n{diff_text}")
                continue
        try:
            raw = file_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        chunks.append(_format_numbered_file(rel_posix, raw))

    inventory = build_skill_inventory_summary(skills_root)
    raw_pack = f"{inventory}\n\n" + "\n\n".join(chunks)
    return redact_outbound_payload(raw_pack, max_chars=max_chars)


def build_semantic_prompts(charter_text: str, redacted_pack: str, layer1_report: dict[str, Any]) -> tuple[str, str]:
    system_prompt = (
        "You are a Zero-Context Goldfish Concept Auditor for the t-stack SDLC plugin.\n"
        "Audit the provided edited/targeted skill files strictly against the Concept Charter.\n"
        "Respond ONLY with a single valid JSON object matching this exact schema (no prose outside JSON):\n"
        "{\n"
        '  "overall_verdict": "ALIGNED | WARN | DRIFT",\n'
        '  "summary": "1-2 concise sentences summarizing concept alignment",\n'
        '  "pillars": {\n'
        '    "P1": "ALIGNED | WARN | DRIFT",\n'
        '    "P2": "ALIGNED | WARN | DRIFT",\n'
        '    "P3": "ALIGNED | WARN | DRIFT",\n'
        '    "P4": "ALIGNED | WARN | DRIFT",\n'
        '    "P5": "ALIGNED | WARN | DRIFT",\n'
        '    "P6": "ALIGNED | WARN | DRIFT",\n'
        '    "P7": "ALIGNED | WARN | DRIFT"\n'
        "  },\n"
        '  "findings": [\n'
        "    {\n"
        '      "pillar": "P1..P7",\n'
        '      "severity": "DRIFT | WARN",\n'
        '      "location": "file:line or file",\n'
        '      "issue": "concrete concept violation",\n'
        '      "recommendation": "actionable shrink/refactor fix"\n'
        "    }\n"
        "  ]\n"
        "}\n"
        "Cite ONLY real issues grounded in the provided content. Do not invent violations."
    )

    l1_summary = (
        f"Layer 1 deterministic summary: verdict={layer1_report['verdict']}, "
        f"files={layer1_report['checked_files']}, errors={layer1_report['errors']}, "
        f"warnings={layer1_report['warnings']}."
    )
    user_prompt = (
        f"=== CONCEPT CHARTER ===\n{charter_text.strip()}\n\n"
        f"=== CONTEXT ===\n{l1_summary}\n\n"
        f"=== AUDITED SKILLS & INVENTORY (REDACTED) ===\n{redacted_pack}\n\n"
        "Return ONLY the JSON object."
    )
    return system_prompt, user_prompt


def parse_semantic_json(raw_text: str) -> tuple[dict[str, Any] | None, str]:
    """Parse and validate JSON judge output (tolerates markdown code fences and surrounding prose)."""
    text = (raw_text or "").strip()
    if not text:
        return None, "empty judge response"

    candidates: list[str] = [text]
    for m in re.finditer(r"```(?:json)?\s*([\s\S]*?)```", text, flags=re.IGNORECASE):
        candidates.append(m.group(1).strip())

    # Outermost balanced JSON object fallback
    start = text.find("{")
    end = text.rfind("}")
    if start != -1 and end > start:
        candidates.append(text[start : end + 1])

    parsed: dict[str, Any] | None = None
    last_err = "no valid JSON object found"
    for cand in candidates:
        try:
            obj = json.loads(cand)
            if isinstance(obj, dict):
                parsed = obj
                break
        except json.JSONDecodeError as exc:
            last_err = str(exc)

    if parsed is None:
        return None, f"malformed JSON from judge: {last_err}"

    raw_pillars = parsed.get("pillars")
    if not isinstance(raw_pillars, dict):
        return None, "missing or non-object 'pillars' field in judge JSON"

    pillars: dict[str, str] = {}
    for pid in PILLAR_IDS:
        val = str(raw_pillars.get(pid, "ALIGNED")).strip().upper()
        if val not in VALID_SEMANTIC_VERDICTS:
            return None, f"invalid verdict '{val}' for pillar {pid}"
        pillars[pid] = val

    raw_findings = parsed.get("findings", [])
    if not isinstance(raw_findings, list):
        return None, "'findings' field must be a list"

    findings: list[dict[str, str]] = []
    for item in raw_findings:
        if not isinstance(item, dict):
            continue
        sev = str(item.get("severity", "WARN")).strip().upper()
        if sev not in ("DRIFT", "WARN"):
            sev = "WARN"
        findings.append(
            {
                "pillar": str(item.get("pillar", "P1")).strip().upper(),
                "severity": sev,
                "location": str(item.get("location", "skills/")).strip(),
                "issue": str(item.get("issue", "")).strip(),
                "recommendation": str(item.get("recommendation", "")).strip(),
            }
        )

    verdict = str(parsed.get("overall_verdict", "")).strip().upper()
    if verdict not in VALID_SEMANTIC_VERDICTS:
        if "DRIFT" in pillars.values() or any(f["severity"] == "DRIFT" for f in findings):
            verdict = "DRIFT"
        elif "WARN" in pillars.values() or findings:
            verdict = "WARN"
        else:
            verdict = "ALIGNED"

    return {
        "overall_verdict": verdict,
        "summary": str(parsed.get("summary", "")).strip(),
        "pillars": pillars,
        "findings": findings,
    }, "ok"


def build_cli_judge_cmd(runner: str, model: str | None, timeout: int, prompt: str) -> list[str]:
    """Build isolated CLI invocation args for each supported zero-context judge runner."""
    if runner == "agy":
        cmd = [
            "agy",
            "--output-format",
            "text",
            "--print-timeout",
            f"{timeout}s",
            "--disable-slash-commands",
        ]
        if os.environ.get("GEMINI_API_KEY"):
            cmd += ["--settings", json.dumps({"modelProvider": "gemini", "enableTerminalSandbox": False})]
        if model:
            cmd += ["--model", model]
        cmd += ["--print", prompt]
        return cmd

    if runner == "claude":
        cmd = ["claude", "-p", "--output-format", "text", "--strict-mcp-config", "--no-session-persistence"]
        if os.environ.get("ANTHROPIC_API_KEY"):
            cmd += ["--bare"]
        if model:
            cmd += ["--model", model]
        cmd.append(prompt)
        return cmd

    if runner == "codex":
        cmd = ["codex", "exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--no-daemon"]
        if model:
            cmd += ["-c", f'model="{model}"']
        cmd.append(prompt)
        return cmd

    raise ValueError(f"Unsupported runner: {runner}")


def invoke_semantic_judge(
    runner: str,
    model: str | None,
    system_prompt: str,
    user_prompt: str,
    api_base: str | None,
    api_key: str | None,
    timeout: int,
) -> tuple[int, str]:
    """Invoke a zero-context LLM judge via CLI or OpenAI-compatible HTTP endpoint."""
    combined_prompt = f"{system_prompt}\n\n{user_prompt}"

    if runner == "openai-compat":
        base = (api_base or os.environ.get("TSTACK_EVAL_API_BASE") or "http://localhost:11434/v1").rstrip("/")
        ok_url, reason = validate_endpoint_url(base)
        if not ok_url:
            return 2, reason
        key = api_key or os.environ.get("TSTACK_EVAL_API_KEY") or "local-eval"
        mdl = model or os.environ.get("TSTACK_EVAL_MODEL") or "qwen3"
        payload = json.dumps(
            {
                "model": mdl,
                "temperature": 0,
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": user_prompt},
                ],
            },
            ensure_ascii=False,
        ).encode("utf-8")
        req = urllib.request.Request(
            f"{base}/chat/completions",
            data=payload,
            method="POST",
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {key}",
            },
        )
        opener = urllib.request.build_opener(_NoCrossHostRedirectHandler)
        try:
            with opener.open(req, timeout=timeout) as resp:
                data = json.loads(resp.read().decode("utf-8", errors="replace"))
            content = data["choices"][0]["message"]["content"]
            return 0, str(content)
        except Exception as exc:
            return 2, f"openai-compat request failed: {exc}"

    try:
        cmd = build_cli_judge_cmd(runner=runner, model=model, timeout=timeout, prompt=combined_prompt)
    except ValueError as exc:
        return 2, str(exc)

    # Run CLI judges in an isolated empty directory so no workspace session state leaks
    with tempfile.TemporaryDirectory(prefix="tstack-concept-judge-") as empty_cwd:
        try:
            res = subprocess.run(
                cmd,
                cwd=empty_cwd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=timeout + 15,
            )
            return res.returncode, (res.stdout + "\n" + res.stderr).strip()
        except FileNotFoundError:
            return 2, f"Runner CLI '{runner}' not found on PATH"
        except subprocess.TimeoutExpired:
            return 2, f"Runner '{runner}' timed out after {timeout}s"


def run_jev_concept_advisory(
    redacted_pack: str,
    api_url: str | None = None,
    api_key: str | None = None,
    threshold: float | None = None,
) -> dict[str, Any]:
    """Optional fast System-1 JEV advisory screen (strictly fail-open, <= 4,000 chars redacted)."""
    key = (api_key if api_key is not None else os.environ.get("JEV_API_KEY", "")).strip()
    if not key:
        return {"aligned_prob": None, "drift_prob": None, "verdict": "SKIPPED", "note": "JEV_API_KEY not set"}

    url = (api_url if api_url is not None else os.environ.get("JEV_API_URL", DEFAULT_JEV_API_URL)).strip()
    ok_url, reason = validate_endpoint_url(url)
    if not ok_url:
        return {"aligned_prob": None, "drift_prob": None, "verdict": "SKIPPED", "note": reason}

    try:
        thr = float(threshold if threshold is not None else os.environ.get("TSTACK_JEV_THRESHOLD", "0.65"))
    except ValueError:
        thr = 0.65

    req_body = {
        "model": "jev-latest",
        "state": redact_outbound_payload(redacted_pack, max_chars=4000),
        "questions": {
            "aligned": {
                "type": "noul",
                "instructions": (
                    "Does this t-stack skill edit stay aligned with micro-footprint, progressive disclosure, "
                    "worktree isolation, hard gates, evidence-first verification, and cross-harness portability?"
                ),
            },
            "drift": {
                "type": "noul",
                "instructions": (
                    "Does this t-stack skill edit introduce skill sprawl, prompt bloat, eager preloading, "
                    "hardcoded secrets/models, bypassed gates, or single-vendor lock-in?"
                ),
            },
        },
    }
    raw_bytes = json.dumps(req_body, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=raw_bytes,
        method="POST",
        headers={"Content-Type": "application/json", "x-jev-api-key": key},
    )
    opener = urllib.request.build_opener(_NoCrossHostRedirectHandler)
    try:
        with opener.open(req, timeout=5) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
        answers = data.get("answers") or {}
        aligned_p = float((answers.get("aligned") or {}).get("noul"))
        drift_p = float((answers.get("drift") or {}).get("noul"))
        if drift_p >= thr:
            v = "DRIFT"
        elif aligned_p >= thr and drift_p < thr:
            v = "ALIGNED"
        else:
            v = "WARN"
        return {
            "aligned_prob": round(aligned_p, 4),
            "drift_prob": round(drift_p, 4),
            "verdict": v,
            "note": f"thr={thr}",
        }
    except Exception as exc:
        return {"aligned_prob": None, "drift_prob": None, "verdict": "SKIPPED", "note": f"fail-open: {exc}"}


def run_semantic_audit(
    repo_root: Path,
    layer1_report: dict[str, Any],
    targets: list[str] | None = None,
    check_all: bool = False,
    base_ref: str | None = None,
    runner: str = "agy",
    model: str | None = None,
    api_base: str | None = None,
    api_key: str | None = None,
    timeout: int = 120,
    charter_path: Path = DEFAULT_CHARTER_PATH,
    force_semantic: bool = False,
    judge: str = "none",
    jev_api_url: str | None = None,
    jev_api_key: str | None = None,
    jev_threshold: float | None = None,
) -> dict[str, Any]:
    """Orchestrate Layer 2 semantic concept audit with fail-fast and fail-open guards."""
    if layer1_report["verdict"] == "NO_CHANGES":
        return {
            "status": "SKIPPED_NO_CHANGES",
            "runner": runner,
            "overall_verdict": None,
            "summary": "Skipped Layer 2 because no modified skill files were detected.",
            "pillars": {},
            "findings": [],
            "jev_advisory": None,
        }

    if layer1_report["errors"] > 0 and not force_semantic:
        return {
            "status": "SKIPPED_LAYER1_FAIL",
            "runner": runner,
            "overall_verdict": None,
            "summary": "Skipped Layer 2 (fail-fast) because Layer 1 reported ERROR(s). Fix Layer 1 or pass --force-semantic.",
            "pillars": {},
            "findings": [],
            "jev_advisory": None,
        }

    if not charter_path.is_file():
        return {
            "status": "ERROR",
            "runner": runner,
            "overall_verdict": None,
            "summary": f"Concept charter not found: {charter_path}",
            "pillars": {},
            "findings": [],
            "jev_advisory": None,
        }

    skills_root = repo_root / "skills"
    target_files, _, mode = resolve_targets(
        repo_root=repo_root,
        skills_root=skills_root,
        targets=targets or [],
        check_all=check_all,
        base_ref=base_ref,
    )
    if not target_files:
        return {
            "status": "SKIPPED_NO_CHANGES",
            "runner": runner,
            "overall_verdict": None,
            "summary": "No target files resolved for Layer 2 semantic audit.",
            "pillars": {},
            "findings": [],
            "jev_advisory": None,
        }

    charter_text = charter_path.read_text(encoding="utf-8", errors="replace")
    redacted_pack = build_semantic_content_pack(
        repo_root=repo_root,
        skills_root=skills_root,
        target_files=target_files,
        mode=mode,
        base_ref=base_ref,
    )

    jev_advisory: dict[str, Any] | None = None
    if judge == "jev":
        jev_advisory = run_jev_concept_advisory(
            redacted_pack=redacted_pack,
            api_url=jev_api_url,
            api_key=jev_api_key,
            threshold=jev_threshold,
        )

    sys_prompt, user_prompt = build_semantic_prompts(charter_text, redacted_pack, layer1_report)
    rc, raw_out = invoke_semantic_judge(
        runner=runner,
        model=model,
        system_prompt=sys_prompt,
        user_prompt=user_prompt,
        api_base=api_base,
        api_key=api_key,
        timeout=timeout,
    )
    if rc != 0:
        return {
            "status": "ERROR",
            "runner": runner,
            "overall_verdict": None,
            "summary": f"Judge '{runner}' failed (exit {rc}): {redact_outbound_payload(raw_out, max_chars=400)}",
            "pillars": {},
            "findings": [],
            "jev_advisory": jev_advisory,
        }

    parsed, reason = parse_semantic_json(raw_out)
    if parsed is None:
        return {
            "status": "ERROR",
            "runner": runner,
            "overall_verdict": None,
            "summary": f"Failed to parse judge JSON ({reason}): {redact_outbound_payload(raw_out, max_chars=300)}",
            "pillars": {},
            "findings": [],
            "jev_advisory": jev_advisory,
        }

    return {
        "status": "COMPLETED",
        "runner": runner,
        "model": model or "default",
        "overall_verdict": parsed["overall_verdict"],
        "summary": parsed["summary"],
        "pillars": parsed["pillars"],
        "findings": parsed["findings"],
        "jev_advisory": jev_advisory,
    }


def write_semantic_reports(report: dict[str, Any], report_dir: Path) -> tuple[Path, Path]:
    report_dir.mkdir(parents=True, exist_ok=True)
    ts = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    runner = (report.get("semantic") or {}).get("runner", "none")
    stem = f"{ts}-concept-semantic-{runner}"
    json_path = report_dir / f"{stem}.json"
    md_path = report_dir / f"{stem}.md"

    json_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    md_path.write_text(format_report(report, use_color=False) + "\n", encoding="utf-8")
    return json_path, md_path


def format_report(report: dict[str, Any], use_color: bool = True) -> str:
    def color(text: str, code: str) -> str:
        return f"\033[{code}m{text}\033[0m" if use_color else text

    out: list[str] = []
    verdict = report["verdict"]
    v_color = "32" if verdict in ("PASS", "NO_CHANGES") else ("33" if verdict == "WARN" else "31")
    out.append(
        f"=== TSTACK CONCEPT CHECK (Layer 1): {color(verdict, v_color)} "
        f"(mode={report['mode']}, files={report['checked_files']}, "
        f"errors={report['errors']}, warnings={report['warnings']}, "
        f"t-skill-check={report['baseline_skill_check']}) ==="
    )

    if verdict == "NO_CHANGES":
        out.append("No modified skill files detected under skills/. Pass --all or --target <skill> to audit explicitly.")
    else:
        metrics = report["metrics"]
        if metrics:
            out.append("")
            out.append(f"{'File':<46} {'Role':<12} {'Lines':>5} {'Bytes':>6} {'~Tokens':>8} {'Delta':>7}")
            out.append("-" * 90)
            for m in metrics:
                delta_str = "n/a" if m["token_delta"] is None else f"{m['token_delta']:+d}"
                out.append(
                    f"{m['file']:<46} {m['role']:<12} {m['lines']:>5} {m['bytes']:>6} {m['est_tokens']:>8} {delta_str:>7}"
                )

        findings = report["findings"]
        if findings:
            out.append("")
            out.append("Findings:")
            for f in findings:
                loc = f"{f['file']}:{f['line']}" if f["line"] else f["file"]
                sev_tag = color(f"[{f['severity']}]", "31" if f["severity"] == "ERROR" else "33")
                out.append(f"  {sev_tag} {f['rule_id']} ({loc}): {f['message']}")
                if f.get("suggestion"):
                    out.append(f"           Fix: {f['suggestion']}")

    sem = report.get("semantic")
    if isinstance(sem, dict):
        out.append("")
        status = sem.get("status", "SKIPPED")
        s_verdict = sem.get("overall_verdict") or status
        s_color = "32" if s_verdict == "ALIGNED" else ("31" if s_verdict in ("DRIFT", "ERROR") else "33")
        out.append(
            f"=== TSTACK CONCEPT AUDIT (Layer 2 --semantic): {color(s_verdict, s_color)} "
            f"(status={status}, runner={sem.get('runner', 'none')}) ==="
        )
        if sem.get("summary"):
            out.append(f"Summary: {sem['summary']}")
        pillars = sem.get("pillars") or {}
        if pillars:
            pillar_str = " | ".join(f"{pid}:{pillars.get(pid, '?')}" for pid in PILLAR_IDS)
            out.append(f"Pillars: {pillar_str}")
        s_findings = sem.get("findings") or []
        if s_findings:
            out.append("Semantic Findings:")
            for sf in s_findings:
                sev_tag = color(f"[{sf['severity']}]", "31" if sf["severity"] == "DRIFT" else "33")
                out.append(f"  {sev_tag} {sf['pillar']} ({sf['location']}): {sf['issue']}")
                if sf.get("recommendation"):
                    out.append(f"           Fix: {sf['recommendation']}")
        jev = sem.get("jev_advisory")
        if isinstance(jev, dict):
            out.append(
                f"JEV Advisory: verdict={jev.get('verdict')} "
                f"(aligned={jev.get('aligned_prob')}, drift={jev.get('drift_prob')}, {jev.get('note')})"
            )
        if report.get("report_paths"):
            out.append(f"Reports: {', '.join(report['report_paths'])}")

    return "\n".join(out)


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="tstack Skill Concept Alignment Checker (Layer 1 Deterministic + optional Layer 2 --semantic)."
    )
    p.add_argument("--changed", action="store_true", help="Inspect modified/staged/untracked files under skills/ (default).")
    p.add_argument("--base", type=str, default=None, help="Compare changed skill files against git ref (e.g., main, experiments).")
    p.add_argument("--target", action="append", default=[], help="Audit specific skill folder, skill name, or file (repeatable).")
    p.add_argument("--all", dest="check_all", action="store_true", help="Audit all skills and references under skills/.")
    p.add_argument("--repo-root", type=Path, default=DEFAULT_REPO_ROOT, help="Repository root directory.")
    p.add_argument("--strict", action="store_true", help="Exit 1 on warnings (and Layer 2 WARN/DRIFT when --semantic is enabled).")
    p.add_argument("--skip-skill-check", action="store_true", help="Skip delegated t-skill-check script execution.")
    p.add_argument("--json", dest="as_json", action="store_true", help="Output structured JSON report.")
    p.add_argument("--no-color", action="store_true", help="Disable ANSI colors in terminal output.")

    # Layer 2 (--semantic) flags
    p.add_argument("--semantic", action="store_true", help="Enable Layer 2 Zero-Context LLM semantic concept audit.")
    p.add_argument(
        "--runner",
        choices=("agy", "claude", "codex", "openai-compat"),
        default="agy",
        help="Layer 2 Zero-Context judge backend (default: agy).",
    )
    p.add_argument("--model", type=str, default=None, help="Optional model name override for Layer 2 runner.")
    p.add_argument("--api-base", type=str, default=None, help="OpenAI-compatible base URL (default: http://localhost:11434/v1).")
    p.add_argument("--api-key", type=str, default=None, help="OpenAI-compatible API key.")
    p.add_argument("--timeout", type=int, default=120, help="Layer 2 judge timeout in seconds (default: 120).")
    p.add_argument("--charter", type=Path, default=DEFAULT_CHARTER_PATH, help="Path to concept charter markdown rubric.")
    p.add_argument("--force-semantic", action="store_true", help="Run Layer 2 even when Layer 1 reports ERROR(s).")
    p.add_argument("--fail-on-drift", action="store_true", help="Exit 1 when Layer 2 reports DRIFT.")
    p.add_argument("--strict-semantic", action="store_true", help="Exit 1 if Layer 2 judge fails/times out (disables fail-open).")
    p.add_argument("--judge", choices=("none", "jev"), default="none", help="Optional fast JEV System-1 advisory screen (default: none).")
    p.add_argument("--jev-api-url", type=str, default=None, help="Override JEV API URL (for local/custom endpoints).")
    p.add_argument("--jev-threshold", type=float, default=None, help="Override JEV advisory probability threshold (default: 0.65).")
    p.add_argument("--report-dir", type=Path, default=DEFAULT_RESULTS_DIR, help="Directory for Layer 2 .json/.md reports.")
    p.add_argument("--no-report", action="store_true", help="Do not write Layer 2 report files to disk.")
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    repo_root = args.repo_root.resolve()
    try:
        report = audit_skills(
            repo_root=repo_root,
            targets=args.target,
            check_all=args.check_all,
            base_ref=args.base,
            skip_skill_check=args.skip_skill_check,
        )
    except FileNotFoundError as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 2

    if args.semantic:
        sem_result = run_semantic_audit(
            repo_root=repo_root,
            layer1_report=report,
            targets=args.target,
            check_all=args.check_all,
            base_ref=args.base,
            runner=args.runner,
            model=args.model,
            api_base=args.api_base,
            api_key=args.api_key,
            timeout=args.timeout,
            charter_path=args.charter,
            force_semantic=args.force_semantic,
            judge=args.judge,
            jev_api_url=args.jev_api_url,
            jev_threshold=args.jev_threshold,
        )
        report["semantic"] = sem_result
        if not args.no_report and sem_result.get("status") == "COMPLETED":
            json_p, md_p = write_semantic_reports(report, args.report_dir)
            report["report_paths"] = [str(json_p), str(md_p)]

    if args.as_json:
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        use_color = (not args.no_color) and sys.stdout.isatty()
        print(format_report(report, use_color=use_color))

    if report["errors"] > 0:
        return 1
    if args.strict and report["warnings"] > 0:
        return 1

    sem = report.get("semantic")
    if isinstance(sem, dict):
        if sem.get("status") == "ERROR" and args.strict_semantic:
            return 1
        s_verdict = sem.get("overall_verdict")
        if s_verdict == "DRIFT" and (args.fail_on_drift or args.strict):
            return 1
        if s_verdict == "WARN" and args.strict:
            return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
