#!/usr/bin/env python3
"""
t-usage-core.py — Single-owner read-only token usage analyzer for tstack.

Supports:
  - AGY Desktop / AGY CLI (transcript.jsonl + recursive child subagent linking)
  - Claude Code (~/.claude/projects/<slug>/*.jsonl + sibling subagents/)
  - Codex CLI (~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl)
  - AGY PostInvocation hook mode (--hook-mode) with incremental byte-offset cache
    and zero-model-token UI rendering (systemMessage="" + metadata.user_markdown).

Stdlib only (Python 3.9+). Zero external dependencies.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import tempfile
from pathlib import Path
from typing import Any

PHASE_ORDER = ("PRE", "P0", "P1", "P2", "P3", "P4", "AUX")

RE_PHASE_FILE = re.compile(r"references[/\\]+phase([0-4])-[a-z0-9_-]+\.md", re.IGNORECASE)
RE_AUX_FILE = re.compile(
    r"references[/\\]+(?:pr-feedback|diagnose-session|drift-check|verify-harness|qa-e2e)\.md",
    re.IGNORECASE,
)
RE_SKILL_FILE = re.compile(r"(?:skills[/\\]+)?tstack(?:-[a-z0-9]+)?[/\\]+SKILL\.md", re.IGNORECASE)
RE_CMD_P0 = re.compile(r"\bt-doctor\.(?:ps1|sh)\b", re.IGNORECASE)
RE_CMD_P1_LINT = re.compile(r"\bt-spec-lint\.(?:ps1|sh)\b", re.IGNORECASE)
RE_LINT_NON_SPEC_MODE = re.compile(r"(?:-Mode|--mode)(?:\s+|=)[\"']?(?:PR|Verify|QA)[\"']?\b", re.IGNORECASE)
RE_CMD_P2 = re.compile(r"\bt-init\.(?:ps1|sh)\b", re.IGNORECASE)
RE_CMD_P3_TEST = re.compile(r"\bt-test\.(?:ps1|sh)\b", re.IGNORECASE)
RE_CMD_P4 = re.compile(r"\bt-ship\.(?:ps1|sh)\b", re.IGNORECASE)
RE_SHIP_VERIFY_ONLY = re.compile(r"(?:-VerifyOnly|--verify-only)\b", re.IGNORECASE)
RE_SHELL_READ_CMD = re.compile(r"\b(?:cat|head|tail|sed|awk|less|more|type|get-content|gc)\b", re.IGNORECASE)
RE_SHELL_WRITE_OP = re.compile(r"(?:>>?|\btee\b|\bset-content\b|\bout-file\b|\badd-content\b|writealltext|\brm\b|\bmv\b|\bcp\b)", re.IGNORECASE)
RE_JEV_TOOL = re.compile(r"^(?:mcp__jev-proxy__)?jev_(?:evaluate|choice|noul|score)$", re.IGNORECASE)
RE_SPEC_WRITE_PATH = re.compile(r"docs[/\\]+designs[/\\]+[^/\\]+-spec\.md", re.IGNORECASE)
RE_PLAN_WRITE_PATH = re.compile(r"docs[/\\]+plans[/\\]+[^/\\]+-plan\.md", re.IGNORECASE)
FILE_WRITE_TOOLS = frozenset(
    ("write_file", "write_to_file", "edit_file", "replace_file_content", "multi_replace_file_content", "create_file", "apply_patch")
)
SHELL_TOOLS = frozenset(("run_command", "bash", "shell", "shell_command", "exec_command", "terminal"))
READ_TOOLS = frozenset(("read_file", "view_file", "read", "open_file", "cat", "get_file"))

V2_CANONICAL_KEYS = (
    "phase0-main", "phase1-main", "phase2-main", "phase3-main", "phase4-main",
    "builder-check", "goldfish-critic", "arena-candidate", "arena-judge",
    "task-implementer-mechanical", "task-implementer-standard", "task-review",
    "fix-escalation", "final-review", "browser-verify", "goldfish-diff-audit",
)
V1_KEY_MAP = {
    "goldfish-audit": ("goldfish-critic", "goldfish-diff-audit"),
    "final-review": ("final-review",),
    "browser-verify": ("browser-verify",),
    "subagent-implementer": ("task-implementer-standard",),
}
V1_VALUE_NORM = {
    "pro (high reasoning)": "high",
    "pro": "high",
    "flash": "fast",
    "flash_lite": "lite",
    "inherit-parent": "inherit",
    "auto": "inherit",
}
MODEL_BUDGET_MATRICES: dict[str, dict[str, str]] = {
    "small": {
        "phase0-main": "fast", "phase1-main": "standard", "phase2-main": "fast", "phase3-main": "standard", "phase4-main": "fast",
        "builder-check": "lite", "goldfish-critic": "fast", "arena-candidate": "fast", "arena-judge": "standard",
        "task-implementer-mechanical": "lite", "task-implementer-standard": "fast", "task-review": "lite",
        "fix-escalation": "standard", "final-review": "fast", "browser-verify": "fast", "goldfish-diff-audit": "fast",
    },
    "medium": {
        "phase0-main": "fast", "phase1-main": "high", "phase2-main": "standard", "phase3-main": "standard", "phase4-main": "fast",
        "builder-check": "fast", "goldfish-critic": "standard", "arena-candidate": "standard", "arena-judge": "high",
        "task-implementer-mechanical": "fast", "task-implementer-standard": "standard", "task-review": "fast",
        "fix-escalation": "high", "final-review": "standard", "browser-verify": "fast", "goldfish-diff-audit": "standard",
    },
    "large": {
        "phase0-main": "fast", "phase1-main": "high", "phase2-main": "standard", "phase3-main": "standard", "phase4-main": "standard",
        "builder-check": "standard", "goldfish-critic": "high", "arena-candidate": "standard", "arena-judge": "high",
        "task-implementer-mechanical": "standard", "task-implementer-standard": "standard", "task-review": "standard",
        "fix-escalation": "high", "final-review": "high", "browser-verify": "fast", "goldfish-diff-audit": "high",
    },
    "inherit-parent": {k: "inherit" for k in V2_CANONICAL_KEYS},
}
RE_VALID_MODEL_TOKEN = re.compile(r"^[a-zA-Z0-9._:/-]+$")
RE_HIGH_MODEL_POS = re.compile(r"(?:^|[^a-z0-9])(opus|pro|high|xhigh|max|o1|o3)(?:$|[^a-z0-9])")
RE_HIGH_MODEL_NEG = re.compile(r"(?:^|[^a-z0-9])(flash|mini|lite|haiku|fast|low)(?:$|[^a-z0-9])")


def debug_log(msg: str) -> None:
    if os.environ.get("TSTACK_USAGE_DEBUG", "").strip().lower() in ("1", "true", "on", "yes"):
        print(f"[t-usage debug] {msg}", file=sys.stderr)


def classify_agy_model_tier(name: Any) -> str:
    if not isinstance(name, str):
        return "unknown"
    norm = name.strip().lower()
    if not norm or norm == "auto":
        return "unknown"
    if RE_HIGH_MODEL_NEG.search(norm):
        return "unknown"
    if RE_HIGH_MODEL_POS.search(norm):
        return "high"
    return "unknown"


def load_model_profile(models_file_override: str | None = None) -> dict[str, Any]:
    env_override = (models_file_override if models_file_override is not None else os.environ.get("TSTACK_MODELS_FILE", "")).strip()
    if env_override:
        candidates = [Path(env_override)]
    else:
        candidates = [
            Path.home() / ".gemini" / "config" / "tstack-models.md",
            Path.home() / ".agents" / "tstack-models.md",
        ]

    target: Path | None = None
    for cand in candidates:
        if cand.is_file():
            target = cand
            break

    if target is None:
        return {
            "schema": "default",
            "budget": "medium",
            "jev": "disabled",
            "roles": dict(MODEL_BUDGET_MATRICES["medium"]),
            "path": None,
            "malformed": False,
        }

    raw = target.read_text(encoding="utf-8-sig", errors="replace").replace("\r", "")
    lines = raw.split("\n")
    is_v2 = any(re.match(r"^\s*#\s*schema:\s*v2\s*$", ln, re.IGNORECASE) for ln in lines)
    budget: str | None = None
    jev_state = "disabled"
    malformed = False
    explicit_v2: dict[str, str] = {}
    explicit_v1: dict[str, str] = {}

    for ln in lines:
        t = ln.strip()
        if not t:
            continue
        m_sch = re.match(r"^#\s*schema:\s*(.*)$", t, re.IGNORECASE)
        if m_sch:
            if m_sch.group(1).strip().lower() != "v2":
                malformed = True
            continue
        m_b = re.match(r"^#\s*budget:\s*(.*)$", t, re.IGNORECASE)
        if m_b:
            bval = m_b.group(1).strip().lower()
            if bval in MODEL_BUDGET_MATRICES:
                budget = bval
            else:
                malformed = True
            continue
        m_j = re.match(r"^#\s*jev:\s*(.*)$", t, re.IGNORECASE)
        if m_j:
            jval = m_j.group(1).strip().lower()
            if jval in ("disabled", "enabled"):
                jev_state = jval
            else:
                malformed = True
            continue
        if t.startswith("#"):
            continue
        m_kv = re.match(r"^([a-zA-Z0-9_-]+)\s*:\s*(.*)$", t)
        if not m_kv:
            malformed = True
            continue
        k = m_kv.group(1).strip().lower()
        v = m_kv.group(2).strip()
        if not is_v2:
            v = V1_VALUE_NORM.get(v.lower(), v)
        if not v or not RE_VALID_MODEL_TOKEN.match(v):
            malformed = True
            continue
        if k in MODEL_BUDGET_MATRICES["medium"]:
            explicit_v2[k] = v
        elif not is_v2 and k in V1_KEY_MAP:
            for mapped in V1_KEY_MAP[k]:
                explicit_v1[mapped] = v
        else:
            malformed = True

    if budget is None:
        budget = "medium"
        malformed = True
        roles = dict(MODEL_BUDGET_MATRICES["medium"])
    else:
        roles = dict(MODEL_BUDGET_MATRICES[budget])
        if not is_v2:
            roles.update(explicit_v1)
        roles.update(explicit_v2)

    return {
        "schema": "v2" if is_v2 else "v1",
        "budget": budget,
        "jev": jev_state,
        "roles": roles,
        "path": str(target),
        "malformed": malformed,
    }
RE_USER_PHASE = re.compile(r"(?:^|\s)/tstack(?:-phase|\s+phase\s+)([1-4])\b", re.IGNORECASE)
RE_USER_DOCTOR = re.compile(r"(?:^|\s)/tstack\s+(?:doctor|setup)\b|(?:^|\s)/t-setup\b", re.IGNORECASE)
RE_USER_AUX = re.compile(r"(?:^|\s)/tstack\s+(?:review|diagnose|drift|verify|qa)\b", re.IGNORECASE)
RE_USER_TSTACK = re.compile(r"(?:^|\s)/(?:tstack(?:-[a-z0-9]+)?|t-setup)\b", re.IGNORECASE)
RE_AGY_SUBAGENT = re.compile(
    r'Created the following subagent:\s*\{[^}]*"conversationId"\s*:\s*"([a-f0-9-]+)"',
    re.IGNORECASE | re.DOTALL,
)


def empty_counts() -> dict[str, int]:
    return {"input": 0, "cache_read": 0, "cache_write": 0, "output": 0}


def empty_jev_counts() -> dict[str, int]:
    return {"calls": 0, "input": 0, "output": 0}


def empty_session_subagents() -> dict[str, Any]:
    return {"count": 0, "partial": 0, "input": 0, "cache_read": 0, "cache_write": 0, "output": 0, "models": {}}


def empty_phase_bucket() -> dict[str, Any]:
    return {
        "visits": 0,
        "parent": empty_counts(),
        "subagents": {"count": 0, "partial": 0, "input": 0, "cache_read": 0, "cache_write": 0, "output": 0},
        "jev": empty_jev_counts(),
        "models": {},
    }


def add_jev_counts(bucket: dict[str, Any], inp: int, out: int) -> None:
    jev = bucket.setdefault("jev", empty_jev_counts())
    jev["calls"] += 1
    jev["input"] += max(0, inp)
    jev["output"] += max(0, out)


def extract_jev_usage_from_payload(payload: Any) -> tuple[int, int] | None:
    """Fail-open extractor for JEV tool output usage dicts/JSON strings ([UNVERIFIED])."""
    obj = payload
    if isinstance(obj, str):
        s = obj.strip()
        if not s:
            return None
        try:
            obj = json.loads(s)
        except Exception:
            m_in = re.search(r'"input_tokens"\s*:\s*(\d+)', s)
            m_out = re.search(r'"output_tokens"\s*:\s*(\d+)', s)
            m_tot = re.search(r'"total_tokens"\s*:\s*(\d+)', s)
            if m_in or m_out or m_tot:
                inp = int(m_in.group(1)) if m_in else (int(m_tot.group(1)) if m_tot else 0)
                out = int(m_out.group(1)) if m_out else 0
                return inp, out
            return None
    if isinstance(obj, list):
        for item in obj:
            if isinstance(item, dict) and isinstance(item.get("text"), str):
                got = extract_jev_usage_from_payload(item["text"])
                if got is not None:
                    return got
        return None
    if not isinstance(obj, dict):
        return None
    u = obj.get("token_usage") or obj.get("usage") or obj
    if isinstance(u, dict) and any(k in u for k in ("input_tokens", "prompt_tokens", "total_tokens", "output_tokens")):
        inp = safe_int(u.get("input_tokens") if "input_tokens" in u else u.get("prompt_tokens"))
        out = safe_int(u.get("output_tokens") if "output_tokens" in u else u.get("completion_tokens"))
        if inp == 0 and out == 0 and "total_tokens" in u:
            inp = safe_int(u.get("total_tokens"))
        return inp, out
    return None


def add_counts(target: dict[str, int], inp: int, cr: int, cw: int, out: int) -> None:
    target["input"] += inp
    target["cache_read"] += cr
    target["cache_write"] += cw
    target["output"] += out


def ensure_phase(phases: dict[str, dict[str, Any]], phase: str, bump_visit: bool = False) -> dict[str, Any]:
    if phase not in phases:
        phases[phase] = empty_phase_bucket()
        phases[phase]["visits"] = 1
    elif bump_visit:
        phases[phase]["visits"] += 1
    elif phases[phase]["visits"] == 0:
        phases[phase]["visits"] = 1
    return phases[phase]


def record_model(bucket: dict[str, Any], model: str, inp: int, cr: int, cw: int, out: int) -> None:
    if not (inp or cr or cw or out):
        return
    mkey = model or "unknown"
    models = bucket["models"]
    if mkey not in models:
        models[mkey] = empty_counts()
    add_counts(models[mkey], inp, cr, cw, out)


def safe_int(val: Any) -> int:
    try:
        return int(val) if val is not None else 0
    except (TypeError, ValueError):
        return 0


def flatten_text(val: Any) -> str:
    if isinstance(val, str):
        return val
    if isinstance(val, list):
        parts: list[str] = []
        for item in val:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict):
                t = item.get("text") or item.get("content") or ""
                if isinstance(t, str):
                    parts.append(t)
        return "\n".join(parts)
    if isinstance(val, dict):
        return json.dumps(val, ensure_ascii=False)
    return ""


def detect_phase_from_user_text(text: str) -> tuple[bool, str | None]:
    if not text:
        return False, None
    is_ts = bool(RE_USER_TSTACK.search(text))
    m = RE_USER_PHASE.search(text)
    if m:
        return True, f"P{m.group(1)}"
    if RE_USER_DOCTOR.search(text):
        return True, "P0"
    if RE_USER_AUX.search(text):
        return True, "AUX"
    return is_ts, None


def detect_phase_from_tool_call(
    name: str,
    args_str: str,
    current_phase: str = "PRE",
) -> tuple[bool, str | None, bool, bool]:
    """Return (is_tstack_signal, target_phase_or_none, ship_final_triggered, ship_verify_only_seen)."""
    lname = (name or "").lower()
    is_ts = False
    target_phase: str | None = None
    ship_triggered = False
    ship_verify_only = False

    if lname in READ_TOOLS:
        if RE_SKILL_FILE.search(args_str):
            is_ts = True
        m = RE_PHASE_FILE.search(args_str)
        if m:
            is_ts = True
            target_phase = f"P{m.group(1)}"
        elif RE_AUX_FILE.search(args_str):
            is_ts = True
            target_phase = "AUX"
    elif lname in SHELL_TOOLS:
        if RE_CMD_P4.search(args_str):
            is_ts = True
            target_phase = "P4"
            if RE_SHIP_VERIFY_ONLY.search(args_str):
                ship_verify_only = True
            else:
                ship_triggered = True
        elif RE_CMD_P2.search(args_str):
            is_ts = True
            target_phase = "P2"
        elif RE_CMD_P0.search(args_str):
            is_ts = True
            target_phase = "P0"
        elif RE_CMD_P1_LINT.search(args_str):
            is_ts = True
            if not RE_LINT_NON_SPEC_MODE.search(args_str):
                target_phase = "P1"
        elif RE_CMD_P3_TEST.search(args_str):
            is_ts = True
            if current_phase in ("PRE", "P2", "P3"):
                target_phase = "P3"
        elif RE_SHELL_READ_CMD.search(args_str) and not RE_SHELL_WRITE_OP.search(args_str):
            if RE_SKILL_FILE.search(args_str):
                is_ts = True
            m = RE_PHASE_FILE.search(args_str)
            if m:
                is_ts = True
                target_phase = f"P{m.group(1)}"
            elif RE_AUX_FILE.search(args_str):
                is_ts = True
                target_phase = "AUX"

    return is_ts, target_phase, ship_triggered, ship_verify_only


def record_phase_milestone(state: dict[str, Any], phase: str, flag: str) -> None:
    milestones = state.setdefault("phase_milestones", {})
    visits = state.get("phases", {}).get(phase, {}).get("visits", 1)
    entry = milestones.get(phase)
    if not isinstance(entry, dict) or entry.get("visit") != visits:
        entry = {"visit": visits, "flags": []}
        milestones[phase] = entry
    flags = entry.setdefault("flags", [])
    if flag not in flags:
        flags.append(flag)


def has_phase_milestone(state: dict[str, Any], phase: str, *required_any: str) -> bool:
    milestones = state.get("phase_milestones")
    if not isinstance(milestones, dict):
        return False
    entry = milestones.get(phase)
    if not isinstance(entry, dict):
        return False
    visits = state.get("phases", {}).get(phase, {}).get("visits", 1)
    if entry.get("visit") != visits:
        return False
    flags = entry.get("flags") or []
    return any(f in flags for f in required_any)


def resolve_agy_child_transcript(parent_transcript: Path, child_id: str) -> Path:
    # Standard AGY layout: <brain_root>/<session_id>/.system_generated/logs/transcript.jsonl
    if parent_transcript.parent.name == "logs" and parent_transcript.parent.parent.name == ".system_generated":
        brain_root = parent_transcript.parent.parent.parent.parent
        return brain_root / child_id / ".system_generated" / "logs" / "transcript.jsonl"
    # Fallback flat fixture layout: <root>/<session_id>/transcript.jsonl
    return parent_transcript.parent.parent / child_id / "transcript.jsonl"


def detect_harness_from_file(path: Path) -> str:
    p_str = str(path).replace("\\", "/").lower()
    if "/.claude/projects/" in p_str:
        return "claude"
    if "/.codex/sessions/" in p_str or path.name.startswith("rollout-"):
        return "codex"
    if path.name in ("transcript.jsonl", "transcript_full.jsonl"):
        return "agy"
    try:
        with path.open("r", encoding="utf-8-sig", errors="replace") as fh:
            for _ in range(15):
                line = fh.readline()
                if not line:
                    break
                line = line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if "step_index" in obj and "source" in obj:
                    return "agy"
                if "payload" in obj and isinstance(obj.get("payload"), dict):
                    return "codex"
                if "message" in obj or "parentUuid" in obj or "sessionId" in obj:
                    return "claude"
    except OSError:
        pass
    return "agy"


def infer_session_id(path: Path, harness: str) -> str:
    if harness == "agy":
        if path.parent.name == "logs" and path.parent.parent.name == ".system_generated":
            return path.parent.parent.parent.name
        return path.parent.name
    return path.stem


def stream_jsonl_lines(
    path: Path,
    start_offset: int = 0,
    only_complete_lines: bool = False,
) -> tuple[list[dict[str, Any]], int, int]:
    """
    Stream JSONL objects from start_offset.
    Returns (parsed_objects, new_byte_offset, malformed_line_count).
    When only_complete_lines=True (hook mode), a trailing line without b'\\n' is
    left unread so byte_offset advances only past complete lines.
    """
    objs: list[dict[str, Any]] = []
    malformed = 0
    new_offset = start_offset
    with path.open("rb") as fh:
        fh.seek(0, os.SEEK_END)
        file_size = fh.tell()
        if file_size < start_offset:
            start_offset = 0
            new_offset = 0
        fh.seek(start_offset)
        while True:
            pos_before = fh.tell()
            raw = fh.readline()
            if not raw:
                break
            if only_complete_lines and not raw.endswith(b"\n"):
                new_offset = pos_before
                break
            new_offset = fh.tell()
            text = raw.decode("utf-8-sig", errors="replace").strip()
            if not text:
                continue
            try:
                obj = json.loads(text)
            except json.JSONDecodeError:
                malformed += 1
                continue
            if isinstance(obj, dict):
                objs.append(obj)
            else:
                malformed += 1
    return objs, new_offset, malformed


def record_tool_milestones_and_jev(
    state: dict[str, Any],
    tname: str,
    targs_str: str,
    call_id: str | None,
    active_phase: str,
    ship_verify_only: bool,
) -> None:
    lname = (tname or "").lower()
    if RE_JEV_TOOL.match(tname or ""):
        if call_id:
            state.setdefault("jev_call_ids", {})[call_id] = active_phase
        else:
            state.setdefault("jev_pending_phases", []).append(active_phase)
    if lname in SHELL_TOOLS:
        if RE_CMD_P0.search(targs_str):
            record_phase_milestone(state, "P0", "doctor")
        if RE_CMD_P1_LINT.search(targs_str) and not RE_LINT_NON_SPEC_MODE.search(targs_str):
            record_phase_milestone(state, "P1", "spec_lint")
        if RE_CMD_P3_TEST.search(targs_str) and active_phase in ("PRE", "P2", "P3"):
            record_phase_milestone(state, "P3", "test")
        if ship_verify_only:
            record_phase_milestone(state, "P4", "ship_verify")
    elif lname in FILE_WRITE_TOOLS:
        if RE_SPEC_WRITE_PATH.search(targs_str):
            record_phase_milestone(state, "P1", "spec_write")
        if RE_PLAN_WRITE_PATH.search(targs_str):
            record_phase_milestone(state, "P2", "plan_write")


def process_agy_objects(
    objs: list[dict[str, Any]],
    state: dict[str, Any],
    is_child: bool = False,
    child_phase: str = "PRE",
) -> tuple[list[tuple[str, str]], bool, bool]:
    """
    Process AGY transcript objects into mutable state.
    Returns (transitions_list, ship_seen, tokens_added).
    """
    phases: dict[str, dict[str, Any]] = state["phases"]
    transitions: list[tuple[str, str]] = []
    ship_seen = False
    tokens_added = False
    if not is_child:
        state["last_turn_terminal_text"] = None
        state["last_turn_spawned_subagent"] = False

    for obj in objs:
        stype = str(obj.get("type") or "").upper()
        source = str(obj.get("source") or "").upper()

        if not is_child and (stype == "USER_INPUT" or source == "USER_EXPLICIT"):
            text = flatten_text(obj.get("content"))
            is_ts, user_phase = detect_phase_from_user_text(text)
            if is_ts:
                state["is_tstack"] = True
            if user_phase and user_phase != state["current_phase"]:
                old_p = state["current_phase"]
                old_v = phases.get(old_p, {}).get("visits", 1)
                state["current_phase"] = user_phase
                ensure_phase(phases, user_phase, bump_visit=True)
                transitions.append((old_p, old_v, user_phase))
            continue

        if stype == "PLANNER_RESPONSE" or (
            source == "MODEL"
            and any(k in obj for k in ("input_tokens", "cache_read_tokens", "output_tokens"))
        ):
            inp = safe_int(obj.get("input_tokens"))
            cr = safe_int(obj.get("cache_read_tokens"))
            cw = safe_int(obj.get("cache_write_tokens"))
            out = safe_int(obj.get("output_tokens"))
            raw_model = obj.get("model")
            if not is_child and isinstance(raw_model, str) and raw_model.strip():
                state["last_parent_model"] = raw_model.strip()
            model = raw_model.strip() if isinstance(raw_model, str) and raw_model.strip() else "unknown"

            target_phase = child_phase if is_child else state["current_phase"]
            bucket = ensure_phase(phases, target_phase)
            if inp or cr or cw or out:
                tokens_added = True
                if is_child:
                    add_counts(bucket["subagents"], inp, cr, cw, out)
                else:
                    add_counts(bucket["parent"], inp, cr, cw, out)
                record_model(bucket, model, inp, cr, cw, out)

            if not is_child:
                next_phase: str | None = None
                pending_milestones: list[tuple[str, str, str | None, str | None, bool]] = []
                tool_calls = obj.get("tool_calls") or []
                has_tc = isinstance(tool_calls, list) and len(tool_calls) > 0
                if has_tc:
                    state["last_turn_terminal_text"] = None
                    for tc in tool_calls:
                        if not isinstance(tc, dict):
                            continue
                        tname = str(tc.get("name") or "")
                        if tname.lower() == "invoke_subagent":
                            state["last_turn_spawned_subagent"] = True
                        targs = tc.get("args")
                        targs_str = json.dumps(targs, ensure_ascii=False) if not isinstance(targs, str) else targs
                        call_id = tc.get("id") or tc.get("call_id") or tc.get("tool_call_id")
                        is_ts, detected_p, ship_hit, ship_verify = detect_phase_from_tool_call(
                            tname, targs_str, state["current_phase"]
                        )
                        if is_ts:
                            state["is_tstack"] = True
                        if ship_hit:
                            ship_seen = True
                        if detected_p:
                            next_phase = detected_p
                        pending_milestones.append(
                            (tname, targs_str, str(call_id) if call_id else None, detected_p, ship_verify)
                        )
                else:
                    # Terminal assistant response (0 tool_calls): capture text via fallback keys ([UNVERIFIED])
                    term_raw = None
                    for tk in ("content", "response", "text", "message"):
                        if obj.get(tk):
                            term_raw = obj.get(tk)
                            break
                    state["last_turn_terminal_text"] = flatten_text(term_raw)
                if next_phase and next_phase != state["current_phase"]:
                    old_p = state["current_phase"]
                    old_v = phases.get(old_p, {}).get("visits", 1)
                    state["current_phase"] = next_phase
                    ensure_phase(phases, next_phase, bump_visit=True)
                    transitions.append((old_p, old_v, next_phase))
                for tname, targs_str, cid_s, det_p, ship_v in pending_milestones:
                    record_tool_milestones_and_jev(
                        state, tname, targs_str, cid_s, det_p or state["current_phase"], ship_v
                    )
            continue

        if stype in ("TOOL_RESULT", "TOOL_OUTPUT", "GENERIC"):
            content = flatten_text(obj.get("content") if "content" in obj else obj.get("output"))
            if stype == "GENERIC" and "Created the following subagent:" in content:
                spawn_phase = child_phase if is_child else state["current_phase"]
                for m in RE_AGY_SUBAGENT.finditer(content):
                    cid = m.group(1)
                    if cid not in state["child_phase_map"]:
                        state["child_phase_map"][cid] = spawn_phase
                        bucket = ensure_phase(phases, spawn_phase)
                        bucket["subagents"]["count"] += 1
            if not is_child:
                try:
                    cid_key = obj.get("tool_call_id") or obj.get("call_id") or obj.get("id")
                    jev_map = state.get("jev_call_ids") or {}
                    jev_pending = state.get("jev_pending_phases") or []
                    jphase: str | None = None
                    if cid_key and str(cid_key) in jev_map:
                        jphase = jev_map.pop(str(cid_key))
                    elif jev_pending and (
                        RE_JEV_TOOL.match(str(obj.get("name") or obj.get("tool_name") or ""))
                        or ("token_usage" in content and ("noul" in content or "answers" in content or "jev" in content.lower()))
                    ):
                        jphase = jev_pending.pop(0)
                    if jphase:
                        got = extract_jev_usage_from_payload(obj.get("content") if "content" in obj else obj.get("output"))
                        if got is not None:
                            add_jev_counts(ensure_phase(phases, jphase), got[0], got[1])
                except Exception as exc:
                    debug_log(f"AGY JEV tool_result parse skipped: {exc}")

    return transitions, ship_seen, tokens_added


def process_claude_objects(
    objs: list[dict[str, Any]],
    state: dict[str, Any],
    is_child: bool = False,
    child_phase: str = "PRE",
    target_bucket_override: dict[str, Any] | None = None,
) -> tuple[list[tuple[str, str]], bool, bool]:
    phases: dict[str, dict[str, Any]] = state["phases"]
    transitions: list[tuple[str, str]] = []
    ship_seen = False
    tokens_added = False

    for obj in objs:
        otype = str(obj.get("type") or "").lower()
        msg = obj.get("message") if isinstance(obj.get("message"), dict) else {}
        role = str(msg.get("role") or otype).lower()
        ts = str(obj.get("timestamp") or "")

        if not is_child and role == "user":
            raw_content = msg.get("content") if "content" in msg else obj.get("content")
            if isinstance(raw_content, list):
                # Inspect tool_result ONLY for registered JEV tool_use_ids (never let tool_result trigger user phase markers)
                jev_map = state.get("jev_call_ids") or {}
                for blk in raw_content:
                    if isinstance(blk, dict) and blk.get("type") == "tool_result":
                        tid = str(blk.get("tool_use_id") or "")
                        if tid and tid in jev_map:
                            try:
                                jphase = jev_map.pop(tid)
                                got = extract_jev_usage_from_payload(blk.get("content"))
                                if got is not None:
                                    add_jev_counts(ensure_phase(phases, jphase), got[0], got[1])
                            except Exception as exc:
                                debug_log(f"Claude JEV tool_result parse skipped: {exc}")
                user_blocks = [
                    b for b in raw_content
                    if isinstance(b, str) or (isinstance(b, dict) and b.get("type") == "text")
                ]
                text = flatten_text(user_blocks)
            else:
                text = flatten_text(raw_content)
            is_ts, user_phase = detect_phase_from_user_text(text)
            if is_ts:
                state["is_tstack"] = True
            if user_phase and user_phase != state["current_phase"]:
                old_p = state["current_phase"]
                old_v = phases.get(old_p, {}).get("visits", 1)
                state["current_phase"] = user_phase
                ensure_phase(phases, user_phase, bump_visit=True)
                transitions.append((old_p, old_v, user_phase))
            continue

        if role == "assistant":
            usage = msg.get("usage") if isinstance(msg.get("usage"), dict) else {}
            inp = safe_int(usage.get("input_tokens"))
            cr = safe_int(usage.get("cache_read_input_tokens"))
            cw = safe_int(usage.get("cache_creation_input_tokens"))
            out = safe_int(usage.get("output_tokens"))
            raw_model = msg.get("model")
            model = raw_model.strip() if isinstance(raw_model, str) and raw_model.strip() else "unknown"

            if target_bucket_override is not None:
                if inp or cr or cw or out:
                    tokens_added = True
                    add_counts(target_bucket_override, inp, cr, cw, out)
                    record_model(target_bucket_override, model, inp, cr, cw, out)
            else:
                target_phase = child_phase if is_child else state["current_phase"]
                bucket = ensure_phase(phases, target_phase)
                if inp or cr or cw or out:
                    tokens_added = True
                    if is_child:
                        add_counts(bucket["subagents"], inp, cr, cw, out)
                    else:
                        add_counts(bucket["parent"], inp, cr, cw, out)
                    record_model(bucket, model, inp, cr, cw, out)

            if not is_child:
                next_phase: str | None = None
                pending_cc: list[tuple[str, str, str | None, str | None, bool]] = []
                content = msg.get("content")
                if isinstance(content, list):
                    for block in content:
                        if not isinstance(block, dict) or block.get("type") != "tool_use":
                            continue
                        tname = str(block.get("name") or "")
                        tid = str(block.get("id") or "")
                        tinput = json.dumps(block.get("input") or {}, ensure_ascii=False)
                        if tname in ("Agent", "Task"):
                            state.setdefault("claude_agent_spawns", []).append(
                                {"id": tid, "ts": ts, "phase": state["current_phase"]}
                            )
                        is_ts, detected_p, ship_hit, ship_verify = detect_phase_from_tool_call(
                            tname, tinput, state["current_phase"]
                        )
                        if is_ts:
                            state["is_tstack"] = True
                        if ship_hit:
                            ship_seen = True
                        if detected_p:
                            next_phase = detected_p
                        pending_cc.append((tname, tinput, tid or None, detected_p, ship_verify))
                if next_phase and next_phase != state["current_phase"]:
                    old_p = state["current_phase"]
                    old_v = phases.get(old_p, {}).get("visits", 1)
                    state["current_phase"] = next_phase
                    ensure_phase(phases, next_phase, bump_visit=True)
                    transitions.append((old_p, old_v, next_phase))
                for tname, tinput, tid_s, det_p, ship_v in pending_cc:
                    record_tool_milestones_and_jev(
                        state, tname, tinput, tid_s, det_p or state["current_phase"], ship_v
                    )

    return transitions, ship_seen, tokens_added


def process_codex_objects(
    objs: list[dict[str, Any]],
    state: dict[str, Any],
) -> tuple[list[tuple[str, str]], bool, bool]:
    phases: dict[str, dict[str, Any]] = state["phases"]
    transitions: list[tuple[str, str]] = []
    ship_seen = False
    tokens_added = False
    codex_meta = state.setdefault(
        "codex_meta",
        {"model": "codex", "prev_total": {"input": 0, "cache_read": 0, "output": 0}},
    )

    for obj in objs:
        payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else obj
        ptype = str(payload.get("type") or obj.get("type") or "").lower()

        if ptype in ("session_meta", "turn_context"):
            mdl = payload.get("model")
            if isinstance(mdl, str) and mdl.strip():
                codex_meta["model"] = mdl.strip()
            continue

        if ptype in ("user_message", "message") and str(payload.get("role") or "user").lower() == "user":
            text = flatten_text(payload.get("message") or payload.get("content") or payload.get("text"))
            is_ts, user_phase = detect_phase_from_user_text(text)
            if is_ts:
                state["is_tstack"] = True
            if user_phase and user_phase != state["current_phase"]:
                old_p = state["current_phase"]
                old_v = phases.get(old_p, {}).get("visits", 1)
                state["current_phase"] = user_phase
                ensure_phase(phases, user_phase, bump_visit=True)
                transitions.append((old_p, old_v, user_phase))
            continue

        if ptype in ("function_call", "custom_tool_call", "tool_call"):
            tname = str(payload.get("name") or "")
            call_id = str(payload.get("call_id") or payload.get("id") or "")
            targs = flatten_text(payload.get("arguments") or payload.get("input"))
            is_ts, detected_p, ship_hit, ship_verify = detect_phase_from_tool_call(
                tname, targs, state["current_phase"]
            )
            if is_ts:
                state["is_tstack"] = True
            if ship_hit:
                ship_seen = True
            if detected_p and detected_p != state["current_phase"]:
                old_p = state["current_phase"]
                old_v = phases.get(old_p, {}).get("visits", 1)
                state["current_phase"] = detected_p
                ensure_phase(phases, detected_p, bump_visit=True)
                transitions.append((old_p, old_v, detected_p))
            record_tool_milestones_and_jev(
                state, tname, targs, call_id or None, detected_p or state["current_phase"], ship_verify
            )
            continue

        if ptype in ("function_call_output", "tool_call_output"):
            call_id = str(payload.get("call_id") or payload.get("id") or "")
            jev_map = state.get("jev_call_ids") or {}
            if call_id and call_id in jev_map:
                try:
                    jphase = jev_map.pop(call_id)
                    got = extract_jev_usage_from_payload(payload.get("output") or payload.get("content"))
                    if got is not None:
                        add_jev_counts(ensure_phase(phases, jphase), got[0], got[1])
                except Exception as exc:
                    debug_log(f"Codex JEV tool_output parse skipped: {exc}")
            continue

        if ptype == "token_count":
            info = payload.get("info") if isinstance(payload.get("info"), dict) else payload
            last_u = info.get("last_token_usage") if isinstance(info.get("last_token_usage"), dict) else None
            total_u = info.get("total_token_usage") if isinstance(info.get("total_token_usage"), dict) else None

            inp = cr = out = 0
            if total_u:
                # Prefer monotonic total_token_usage deltas so repeated status/rate-limit token_count events never double-count
                cur_total_in = safe_int(total_u.get("input_tokens"))
                cur_total_cr = safe_int(total_u.get("cached_input_tokens") or total_u.get("cache_read_tokens"))
                cur_total_out = safe_int(total_u.get("output_tokens"))
                if cur_total_cr > 0 and cur_total_in >= cur_total_cr and total_u.get("cached_input_tokens") is not None:
                    cur_total_in = cur_total_in - cur_total_cr
                prev = codex_meta["prev_total"]
                inp = max(0, cur_total_in - prev["input"])
                cr = max(0, cur_total_cr - prev["cache_read"])
                out = max(0, cur_total_out - prev["output"])
                codex_meta["prev_total"] = {
                    "input": max(prev["input"], cur_total_in),
                    "cache_read": max(prev["cache_read"], cur_total_cr),
                    "output": max(prev["output"], cur_total_out),
                }
            elif last_u:
                inp = safe_int(last_u.get("input_tokens"))
                cr = safe_int(last_u.get("cached_input_tokens") or last_u.get("cache_read_tokens"))
                out = safe_int(last_u.get("output_tokens"))
                # Some Codex builds include cached tokens inside input_tokens; clamp non-negative
                if cr > 0 and inp >= cr and last_u.get("cached_input_tokens") is not None:
                    inp = inp - cr
                codex_meta["prev_total"]["input"] += inp
                codex_meta["prev_total"]["cache_read"] += cr
                codex_meta["prev_total"]["output"] += out

            if inp or cr or out:
                tokens_added = True
                bucket = ensure_phase(phases, state["current_phase"])
                add_counts(bucket["parent"], inp, cr, 0, out)
                record_model(bucket, codex_meta["model"], inp, cr, 0, out)

    return transitions, ship_seen, tokens_added


def sync_agy_children(
    parent_transcript: Path,
    state: dict[str, Any],
    only_complete_lines: bool = False,
) -> bool:
    """
    Incrementally process all discovered AGY child transcripts (recursively) without double-counting.
    Returns True if any child added tokens.
    """
    any_tokens = False
    parent_id = state.get("session_id") or infer_session_id(parent_transcript, "agy")
    child_offsets: dict[str, int] = state.setdefault("child_offsets", {})
    child_tokens: dict[str, int] = state.setdefault("child_tokens", {})
    partial_counted: list[str] = state.setdefault("partial_children", [])
    partial_set = set(partial_counted)
    processed_in_pass: set[str] = {parent_id}

    while True:
        pending = [cid for cid in list(state["child_phase_map"].keys()) if cid not in processed_in_pass]
        if not pending:
            break
        for cid in pending:
            processed_in_pass.add(cid)
            cphase = state["child_phase_map"][cid]
            cpath = resolve_agy_child_transcript(parent_transcript, cid)
            bucket = ensure_phase(state["phases"], cphase)
            if not cpath.is_file():
                if cid not in partial_set:
                    partial_set.add(cid)
                    bucket["subagents"]["partial"] += 1
                continue

            prev_off = child_offsets.get(cid, 0)
            try:
                objs, new_off, malformed = stream_jsonl_lines(
                    cpath, start_offset=prev_off, only_complete_lines=only_complete_lines
                )
            except OSError:
                if cid not in partial_set:
                    partial_set.add(cid)
                    bucket["subagents"]["partial"] += 1
                continue

            child_offsets[cid] = new_off
            if malformed > 0 and cid not in partial_set:
                partial_set.add(cid)
                bucket["subagents"]["partial"] += 1
            sub_b = bucket["subagents"]
            before_tok = (
                safe_int(sub_b.get("input", 0))
                + safe_int(sub_b.get("cache_read", 0))
                + safe_int(sub_b.get("cache_write", 0))
                + safe_int(sub_b.get("output", 0))
            )
            _, _, added = process_agy_objects(objs, state, is_child=True, child_phase=cphase)
            after_tok = (
                safe_int(sub_b.get("input", 0))
                + safe_int(sub_b.get("cache_read", 0))
                + safe_int(sub_b.get("cache_write", 0))
                + safe_int(sub_b.get("output", 0))
            )
            delta_tok = max(0, after_tok - before_tok)
            if delta_tok > 0:
                child_tokens[cid] = safe_int(child_tokens.get(cid, 0)) + delta_tok
            if added:
                any_tokens = True

    state["partial_children"] = sorted(partial_set)
    return any_tokens


def sync_claude_children(parent_transcript: Path, state: dict[str, Any]) -> None:
    candidate_dirs = [
        parent_transcript.parent / "subagents",
        parent_transcript.parent / parent_transcript.stem / "subagents",
    ]
    seen_files: set[str] = set(state.setdefault("claude_child_files", []))
    session_id = state.get("session_id") or parent_transcript.stem
    spawns: list[dict[str, str]] = list(state.get("claude_agent_spawns") or [])
    spawn_by_id = {sp["id"]: sp["phase"] for sp in spawns if sp.get("id")}
    session_sub = state.setdefault("session_subagents", empty_session_subagents())

    for sdir in candidate_dirs:
        if not sdir.is_dir():
            continue
        for cfile in sorted(sdir.glob("agent-*.jsonl")):
            key = str(cfile.resolve())
            if key in seen_files:
                continue
            try:
                objs, _, malformed = stream_jsonl_lines(cfile, start_offset=0, only_complete_lines=False)
            except OSError:
                continue
            child_sids = {o.get("sessionId") for o in objs if isinstance(o.get("sessionId"), str)}
            if child_sids and session_id not in child_sids:
                continue
            seen_files.add(key)

            # Match child to parent Agent/Task tool_use phase ([UNVERIFIED]); unmatched -> top-level session_subagents
            matched_phase: str | None = None
            for o in objs:
                for id_key in ("toolUseId", "tool_use_id", "parentToolUseId"):
                    val = o.get(id_key)
                    if isinstance(val, str) and val in spawn_by_id:
                        matched_phase = spawn_by_id[val]
                        break
                if matched_phase:
                    break
            if not matched_phase and spawns:
                child_ts = next((str(o.get("timestamp")) for o in objs if isinstance(o.get("timestamp"), str) and o.get("timestamp")), "")
                if child_ts:
                    eligible = [sp for sp in spawns if sp.get("ts") and sp["ts"] <= child_ts]
                    if eligible:
                        matched_phase = eligible[-1]["phase"]

            if matched_phase:
                bucket = ensure_phase(state["phases"], matched_phase)
                bucket["subagents"]["count"] += 1
                if malformed > 0:
                    bucket["subagents"]["partial"] += 1
                process_claude_objects(objs, state, is_child=True, child_phase=matched_phase)
            else:
                session_sub["count"] += 1
                if malformed > 0:
                    session_sub["partial"] += 1
                process_claude_objects(objs, state, is_child=True, child_phase="PRE", target_bucket_override=session_sub)

    state["claude_child_files"] = sorted(seen_files)


def load_pricing(pricing_arg: str | None) -> dict[str, dict[str, float]] | None:
    if not pricing_arg:
        return None
    if pricing_arg.strip().lower() == "auto":
        p = Path.home() / ".gemini" / "config" / "tstack-pricing.json"
        if not p.is_file():
            return None
    else:
        p = Path(pricing_arg)
        if not p.is_file():
            raise FileNotFoundError(f"Pricing file not found: {pricing_arg}")
    data = json.loads(p.read_text(encoding="utf-8-sig"))
    if not isinstance(data, dict):
        raise ValueError("Pricing JSON must be an object mapping model names to rate objects.")
    return data


def match_pricing_rate(model: str, pricing: dict[str, dict[str, float]]) -> dict[str, float] | None:
    if model in pricing and isinstance(pricing[model], dict):
        return pricing[model]
    lmodel = model.lower()
    best_key = ""
    best_rate: dict[str, float] | None = None
    for k, v in pricing.items():
        if k == "default" or not isinstance(v, dict):
            continue
        lk = k.lower()
        if lk in lmodel and len(lk) > len(best_key):
            best_key = lk
            best_rate = v
    if best_rate is not None:
        return best_rate
    default_rate = pricing.get("default")
    return default_rate if isinstance(default_rate, dict) else None


def compute_totals_and_cost(
    phases: dict[str, dict[str, Any]],
    pricing: dict[str, dict[str, float]] | None,
    session_subagents: dict[str, Any] | None = None,
) -> dict[str, Any]:
    tot_in = tot_cr = tot_cw = tot_out = 0
    jev_tot = empty_jev_counts()
    model_agg: dict[str, dict[str, int]] = {}
    for bucket in phases.values():
        p = bucket["parent"]
        s = bucket["subagents"]
        tot_in += p["input"] + s["input"]
        tot_cr += p["cache_read"] + s["cache_read"]
        tot_cw += p["cache_write"] + s["cache_write"]
        tot_out += p["output"] + s["output"]
        jv = bucket.get("jev")
        if isinstance(jv, dict):
            jev_tot["calls"] += safe_int(jv.get("calls"))
            jev_tot["input"] += safe_int(jv.get("input"))
            jev_tot["output"] += safe_int(jv.get("output"))
        for mname, mc in bucket["models"].items():
            if mname not in model_agg:
                model_agg[mname] = empty_counts()
            add_counts(model_agg[mname], mc["input"], mc["cache_read"], mc["cache_write"], mc["output"])

    if isinstance(session_subagents, dict):
        tot_in += safe_int(session_subagents.get("input"))
        tot_cr += safe_int(session_subagents.get("cache_read"))
        tot_cw += safe_int(session_subagents.get("cache_write"))
        tot_out += safe_int(session_subagents.get("output"))
        for mname, mc in (session_subagents.get("models") or {}).items():
            if mname not in model_agg:
                model_agg[mname] = empty_counts()
            add_counts(model_agg[mname], mc["input"], mc["cache_read"], mc["cache_write"], mc["output"])

    denom = tot_in + tot_cr
    cache_hit = round((tot_cr / denom) * 100.0, 1) if denom > 0 else 0.0

    cost_usd: float | None = None
    if pricing is not None:
        total_cost = 0.0
        matched_any = False
        for mname, mc in model_agg.items():
            rate = match_pricing_rate(mname, pricing)
            if rate is None:
                continue
            matched_any = True
            total_cost += (mc["input"] / 1_000_000.0) * float(rate.get("input_per_1m") or 0.0)
            total_cost += (mc["cache_read"] / 1_000_000.0) * float(rate.get("cache_read_per_1m") or 0.0)
            total_cost += (mc["cache_write"] / 1_000_000.0) * float(rate.get("cache_write_per_1m") or 0.0)
            total_cost += (mc["output"] / 1_000_000.0) * float(rate.get("output_per_1m") or 0.0)
        cost_usd = round(total_cost, 6) if matched_any else 0.0

    return {
        "input": tot_in,
        "cache_read": tot_cr,
        "cache_write": tot_cw,
        "output": tot_out,
        "cache_hit_pct": cache_hit,
        "cost_usd": cost_usd,
        "jev": jev_tot,
    }


def ordered_phases(phases: dict[str, dict[str, Any]]) -> dict[str, dict[str, Any]]:
    out: dict[str, dict[str, Any]] = {}
    for key in PHASE_ORDER:
        if key in phases:
            b = phases[key]
            jv = b.get("jev") if isinstance(b.get("jev"), dict) else {}
            has_activity = (
                b["parent"]["input"]
                + b["parent"]["cache_read"]
                + b["parent"]["cache_write"]
                + b["parent"]["output"]
                + b["subagents"]["input"]
                + b["subagents"]["cache_read"]
                + b["subagents"]["cache_write"]
                + b["subagents"]["output"]
                + b["subagents"]["count"]
                + safe_int(jv.get("calls"))
                > 0
            )
            if has_activity:
                out[key] = b
    for key in phases:
        if key not in out and key not in PHASE_ORDER:
            out[key] = phases[key]
    return out


def discover_transcript(session_arg: str | None, harness_arg: str, cwd: Path) -> tuple[Path, str]:
    # 1. Explicit file path or session ID
    if session_arg:
        direct = Path(session_arg)
        if direct.is_file():
            h = detect_harness_from_file(direct) if harness_arg == "auto" else harness_arg
            return direct.resolve(), h
        # Do not pass path-like strings (with separators or drive colons) into rglob patterns
        if any(ch in session_arg for ch in ("/", "\\", ":")):
            raise FileNotFoundError(f"Transcript file not found: '{session_arg}'.")
        # Session UUID lookup in AGY brain dirs
        for app_dir in ("antigravity", "antigravity-cli", "antigravity-ide"):
            cand = Path.home() / ".gemini" / app_dir / "brain" / session_arg / ".system_generated" / "logs" / "transcript.jsonl"
            if cand.is_file():
                return cand.resolve(), "agy"
        # Session lookup in Claude projects
        claude_root = Path.home() / ".claude" / "projects"
        if claude_root.is_dir():
            for match in claude_root.rglob(f"{session_arg}.jsonl"):
                if match.is_file():
                    return match.resolve(), "claude"
        # Session lookup in Codex sessions
        codex_root = Path.home() / ".codex" / "sessions"
        if codex_root.is_dir():
            for match in codex_root.rglob(f"*{session_arg}*.jsonl"):
                if match.is_file():
                    return match.resolve(), "codex"
        raise FileNotFoundError(f"Transcript not found for session '{session_arg}'.")

    # 2. Auto-discover latest transcript
    candidates: list[tuple[float, Path, str]] = []
    if harness_arg in ("auto", "agy"):
        best_agy: tuple[float, Path] | None = None
        for app_dir in ("antigravity", "antigravity-cli", "antigravity-ide"):
            brain_root = Path.home() / ".gemini" / app_dir / "brain"
            if not brain_root.is_dir():
                continue
            try:
                for d in brain_root.iterdir():
                    if not d.is_dir():
                        continue
                    t = d / ".system_generated" / "logs" / "transcript.jsonl"
                    if not t.is_file():
                        continue
                    mt = t.stat().st_mtime
                    if best_agy is None or mt > best_agy[0]:
                        best_agy = (mt, t)
            except OSError:
                continue
        if best_agy:
            candidates.append((best_agy[0], best_agy[1], "agy"))

    if harness_arg in ("auto", "claude"):
        claude_root = Path.home() / ".claude" / "projects"
        if claude_root.is_dir():
            norm_slug = re.sub(r"[^a-z0-9]+", "-", str(cwd.resolve()).lower()).strip("-")
            search_dirs = [
                d
                for d in claude_root.iterdir()
                if d.is_dir() and norm_slug in re.sub(r"[^a-z0-9]+", "-", d.name.lower()).strip("-")
            ]
            if not search_dirs and harness_arg == "claude":
                search_dirs = [d for d in claude_root.iterdir() if d.is_dir()]
            best_c: tuple[float, Path] | None = None
            for d in search_dirs:
                for jf in d.glob("*.jsonl"):
                    mt = jf.stat().st_mtime
                    if best_c is None or mt > best_c[0]:
                        best_c = (mt, jf)
            if best_c:
                candidates.append((best_c[0], best_c[1], "claude"))

    if harness_arg in ("auto", "codex"):
        codex_root = Path.home() / ".codex" / "sessions"
        if codex_root.is_dir():
            cwd_norm = re.sub(r"[/\\]+", "/", str(cwd.resolve())).lower()
            all_rollouts = sorted(codex_root.rglob("rollout-*.jsonl"), key=lambda p: p.stat().st_mtime, reverse=True)[:50]
            matched_codex: tuple[float, Path] | None = None
            for rf in all_rollouts:
                try:
                    with rf.open("rb") as fh:
                        head_raw = fh.read(4096).decode("utf-8-sig", errors="replace")
                    head_norm = re.sub(r"[/\\]+", "/", head_raw).lower()
                except OSError:
                    continue
                if cwd_norm in head_norm:
                    matched_codex = (rf.stat().st_mtime, rf)
                    break
            if matched_codex is None and harness_arg == "codex" and all_rollouts:
                matched_codex = (all_rollouts[0].stat().st_mtime, all_rollouts[0])
            if matched_codex:
                candidates.append((matched_codex[0], matched_codex[1], "codex"))

    if not candidates:
        raise FileNotFoundError("No AGY, Claude Code, or Codex session transcripts found.")
    candidates.sort(key=lambda x: x[0], reverse=True)
    _, best_path, best_harness = candidates[0]
    return best_path.resolve(), best_harness


def fmt_num(n: int) -> str:
    return f"{n:,}"


def format_report(result: dict[str, Any], fmt: str) -> str:
    if fmt == "json":
        return json.dumps(result, indent=2, ensure_ascii=False)

    phases = result["phases"]
    totals = result["totals"]
    lines: list[str] = []

    if fmt == "md":
        lines.append(f"### tstack Token Usage (`{result['harness']}` | `{result['session_id']}`)")
        lines.append("")
        lines.append("| Phase | Visits | Parent (In / Cache / Out) | Subagents (Cnt: In / Cache / Out) | Phase Total | Cache Hit |")
        lines.append("| :--- | :---: | :---: | :---: | :---: | :---: |")
        for pk, b in phases.items():
            p = b["parent"]
            s = b["subagents"]
            ptot = p["input"] + p["cache_read"] + p["cache_write"] + p["output"] + s["input"] + s["cache_read"] + s["cache_write"] + s["output"]
            p_in_all = p["input"] + s["input"]
            p_cr_all = p["cache_read"] + s["cache_read"]
            hit = f"{(p_cr_all / (p_in_all + p_cr_all) * 100.0):.1f}%" if (p_in_all + p_cr_all) > 0 else "0.0%"
            sub_tag = f"{s['count']}" + (f" ({s['partial']} partial)" if s["partial"] else "")
            lines.append(
                f"| `{pk}` | {b['visits']} | {fmt_num(p['input'])} / {fmt_num(p['cache_read'])} / {fmt_num(p['output'])} "
                f"| {sub_tag}: {fmt_num(s['input'])} / {fmt_num(s['cache_read'])} / {fmt_num(s['output'])} "
                f"| **{fmt_num(ptot)}** | {hit} |"
            )
        grand = totals["input"] + totals["cache_read"] + totals["cache_write"] + totals["output"]
        cost_str = f" | Est. Cost: `${totals['cost_usd']:.4f}`" if totals["cost_usd"] is not None else ""
        lines.append("")
        lines.append(
            f"**Total:** `{fmt_num(grand)}` tokens "
            f"(In `{fmt_num(totals['input'])}` / CacheRead `{fmt_num(totals['cache_read'])}` / "
            f"CacheWrite `{fmt_num(totals['cache_write'])}` / Out `{fmt_num(totals['output'])}` | "
            f"Cache Hit `{totals['cache_hit_pct']:.1f}%`{cost_str})"
        )
        ssub = result.get("session_subagents") or {}
        if safe_int(ssub.get("count")) > 0:
            st = safe_int(ssub.get("input")) + safe_int(ssub.get("cache_read")) + safe_int(ssub.get("cache_write")) + safe_int(ssub.get("output"))
            lines.append(f"**Session Subagents (unattributed):** `{ssub['count']}` (`{fmt_num(st)}` tokens)")
        jtot = totals.get("jev") or {}
        if safe_int(jtot.get("calls")) > 0:
            lines.append(f"**Tools (JEV):** `{jtot['calls']}` calls (`{fmt_num(jtot['input'])}` in / `{fmt_num(jtot['output'])}` out)")
        return "\n".join(lines)

    # Default ASCII table
    lines.append(f"=== TSTACK TOKEN USAGE ({result['harness'].upper()} | {result['session_id']}) ===")
    lines.append(f"Transcript : {result['transcript_path']}")
    lines.append("-" * 96)
    lines.append(f"{'Phase':<7} {'Vis':>3}  {'Parent In/Cache/Out':<28}  {'Subagents (N: In/Cache/Out)':<32}  {'Total':>10} {'Hit%':>6}")
    lines.append("-" * 96)
    for pk, b in phases.items():
        p = b["parent"]
        s = b["subagents"]
        ptot = p["input"] + p["cache_read"] + p["cache_write"] + p["output"] + s["input"] + s["cache_read"] + s["cache_write"] + s["output"]
        p_in_all = p["input"] + s["input"]
        p_cr_all = p["cache_read"] + s["cache_read"]
        hit = (p_cr_all / (p_in_all + p_cr_all) * 100.0) if (p_in_all + p_cr_all) > 0 else 0.0
        p_str = f"{fmt_num(p['input'])}/{fmt_num(p['cache_read'])}/{fmt_num(p['output'])}"
        sub_prefix = f"{s['count']}" + (f"*{s['partial']}" if s["partial"] else "")
        s_str = f"{sub_prefix}: {fmt_num(s['input'])}/{fmt_num(s['cache_read'])}/{fmt_num(s['output'])}"
        lines.append(f"{pk:<7} {b['visits']:>3}  {p_str:<28}  {s_str:<32}  {fmt_num(ptot):>10} {hit:>5.1f}%")
    lines.append("-" * 96)
    grand = totals["input"] + totals["cache_read"] + totals["cache_write"] + totals["output"]
    cost_part = f" | Cost: ${totals['cost_usd']:.4f}" if totals["cost_usd"] is not None else ""
    lines.append(
        f"TOTAL : {fmt_num(grand)} tokens "
        f"(In {fmt_num(totals['input'])} | CacheRead {fmt_num(totals['cache_read'])} | "
        f"CacheWrite {fmt_num(totals['cache_write'])} | Out {fmt_num(totals['output'])} | "
        f"CacheHit {totals['cache_hit_pct']:.1f}%{cost_part})"
    )
    ssub = result.get("session_subagents") or {}
    if safe_int(ssub.get("count")) > 0:
        st = safe_int(ssub.get("input")) + safe_int(ssub.get("cache_read")) + safe_int(ssub.get("cache_write")) + safe_int(ssub.get("output"))
        lines.append(f"SUBAGENTS (session/unattributed): {ssub['count']} ({fmt_num(st)} tokens)")
    jtot = totals.get("jev") or {}
    if safe_int(jtot.get("calls")) > 0:
        lines.append(f"JEV   : {jtot['calls']} calls ({fmt_num(jtot['input'])} in | {fmt_num(jtot['output'])} out)")
    return "\n".join(lines)


def format_phase_summary(result: dict[str, Any], target_phase: str, fmt: str) -> str:
    phases = result["phases"]
    totals = result["totals"]
    ssub = result.get("session_subagents") or empty_session_subagents()
    bucket = phases.get(target_phase) or empty_phase_bucket()
    jev_phase = bucket.get("jev") if isinstance(bucket.get("jev"), dict) else empty_jev_counts()

    if fmt == "json":
        payload = {
            "harness": result["harness"],
            "session_id": result["session_id"],
            "target_phase": target_phase,
            "phase": bucket,
            "session_subagents": {k: v for k, v in ssub.items() if k != "models"},
            "jev": jev_phase,
            "totals": totals,
        }
        return json.dumps(payload, indent=2, ensure_ascii=False)

    p = bucket["parent"]
    s = bucket["subagents"]
    ptot = p["input"] + p["cache_read"] + p["cache_write"] + p["output"] + s["input"] + s["cache_read"] + s["cache_write"] + s["output"]
    p_in_all = p["input"] + s["input"]
    p_cr_all = p["cache_read"] + s["cache_read"]
    phit = (p_cr_all / (p_in_all + p_cr_all) * 100.0) if (p_in_all + p_cr_all) > 0 else 0.0
    grand = totals["input"] + totals["cache_read"] + totals["cache_write"] + totals["output"]

    lines = [
        f"**[tstack usage | `{target_phase}`]** `{fmt_num(ptot)}` tokens "
        f"(Parent `{fmt_num(p['input'])}/{fmt_num(p['cache_read'])}/{fmt_num(p['output'])}` | "
        f"Subagents `{s['count']}`: `{fmt_num(s['input'])}/{fmt_num(s['cache_read'])}/{fmt_num(s['output'])}` | "
        f"Hit `{phit:.1f}%`)"
    ]
    if safe_int(jev_phase.get("calls")) > 0:
        lines.append(
            f"- **Tools (JEV):** `{jev_phase['calls']}` calls (`{fmt_num(jev_phase['input'])}` in / `{fmt_num(jev_phase['output'])}` out)"
        )
    if safe_int(ssub.get("count")) > 0:
        st = safe_int(ssub.get("input")) + safe_int(ssub.get("cache_read")) + safe_int(ssub.get("cache_write")) + safe_int(ssub.get("output"))
        lines.append(f"- **Session Subagents (unattributed):** `{ssub['count']}` (`{fmt_num(st)}` tokens)")
    cost_str = f" | Cost `${totals['cost_usd']:.4f}`" if totals.get("cost_usd") is not None else ""
    lines.append(f"- **Session Total:** `{fmt_num(grand)}` tokens (Hit `{totals['cache_hit_pct']:.1f}%`{cost_str})")

    if target_phase == "P4" and phases:
        rollup_parts: list[str] = []
        for pk, b in phases.items():
            bp, bs = b["parent"], b["subagents"]
            btot = bp["input"] + bp["cache_read"] + bp["cache_write"] + bp["output"] + bs["input"] + bs["cache_read"] + bs["cache_write"] + bs["output"]
            rollup_parts.append(f"`{pk}`: `{fmt_num(btot)}`")
        lines.append("- **Rollup (P0–P4):** " + " | ".join(rollup_parts))
    return "\n".join(lines)


def analyze_session(
    transcript_path: Path,
    harness: str,
    include_subagents: bool = True,
    pricing: dict[str, dict[str, float]] | None = None,
) -> dict[str, Any]:
    session_id = infer_session_id(transcript_path, harness)
    state: dict[str, Any] = {
        "session_id": session_id,
        "current_phase": "PRE",
        "is_tstack": False,
        "phases": {},
        "child_phase_map": {},
        "child_offsets": {},
        "partial_children": [],
        "session_subagents": empty_session_subagents(),
        "jev_call_ids": {},
        "jev_pending_phases": [],
        "claude_agent_spawns": [],
    }
    objs, _, malformed = stream_jsonl_lines(transcript_path, start_offset=0, only_complete_lines=False)
    if not objs and malformed > 0:
        raise ValueError(f"Transcript contains no valid JSONL entries: {transcript_path}")

    if harness == "agy":
        process_agy_objects(objs, state, is_child=False)
        if include_subagents:
            sync_agy_children(transcript_path, state, only_complete_lines=False)
    elif harness == "claude":
        process_claude_objects(objs, state, is_child=False)
        if include_subagents:
            sync_claude_children(transcript_path, state)
    elif harness == "codex":
        process_codex_objects(objs, state)
    else:
        raise ValueError(f"Unsupported harness: {harness}")

    ordered = ordered_phases(state["phases"])
    ssub = state.get("session_subagents") or empty_session_subagents()
    totals = compute_totals_and_cost(ordered, pricing, session_subagents=ssub)
    return {
        "harness": harness,
        "session_id": session_id,
        "transcript_path": str(transcript_path),
        "partial_parent": malformed > 0,
        "phases": ordered,
        "session_subagents": {k: v for k, v in ssub.items() if k != "models"},
        "totals": totals,
    }


def get_hook_cache_path(conversation_id: str, transcript_path: Path) -> Path:
    plugin_data = os.environ.get("PLUGIN_DATA", "").strip()
    if plugin_data:
        base = Path(plugin_data) / "usage-cache"
    else:
        base = Path(tempfile.gettempdir()) / "tstack-usage-cache"
    base.mkdir(parents=True, exist_ok=True)
    safe_id = re.sub(r"[^a-zA-Z0-9._-]+", "_", conversation_id or "").strip("_")
    if not safe_id:
        safe_id = hashlib.sha256(str(transcript_path).encode("utf-8")).hexdigest()[:16]
    return base / f"{safe_id}.json"


PHASE_GATE_CUES = {
    "lite": "flash-lite",
    "fast": "flash",
    "standard": "balanced/non-pro",
}


def is_gate_ready(state: dict[str, Any], phase: str) -> bool:
    term = state.get("last_turn_terminal_text")
    if not isinstance(term, str) or not term.strip():
        return False
    if state.get("last_turn_spawned_subagent"):
        return False
    low = term.lower()
    # Per-child Subagent-Completion Guard across ALL phases (P1, P3, P4, etc.)
    cmap = state.get("child_phase_map") or {}
    ctok = state.get("child_tokens") or {}
    children_in_phase = [cid for cid, p in cmap.items() if p == phase]
    if children_in_phase and "self-audit (no subagent)" not in low:
        if any(safe_int(ctok.get(cid, 0)) <= 0 for cid in children_in_phase):
            return False
    if phase == "P0":
        return has_phase_milestone(state, "P0", "doctor")
    if phase == "P1":
        return has_phase_milestone(state, "P1", "spec_lint", "spec_write") and (
            "approve gate 1" in low or "gate 1:" in low or "gate 1 summary" in low
        )
    if phase == "P2":
        return has_phase_milestone(state, "P2", "plan_write") and "gate 2" in low
    if phase == "P3":
        return has_phase_milestone(state, "P3", "test") and "gate 3" in low
    if phase == "P4":
        return has_phase_milestone(state, "P4", "ship_verify") and (
            "gate 4" in low or "integration menu" in low
        )
    return False


def format_hook_markdown(
    state: dict[str, Any],
    completed_phase: str | None,
    entered_phase: str | None,
    is_final: bool,
    is_turn: bool,
    is_gate: bool = False,
) -> str:
    phases = ordered_phases(state["phases"])
    totals = compute_totals_and_cost(phases, pricing=None)
    grand = totals["input"] + totals["cache_read"] + totals["cache_write"] + totals["output"]

    if is_final:
        rows = ["**[tstack usage] Final Session Summary**", ""]
        rows.append("| Phase | Parent (In/Cache/Out) | Subagents (In/Cache/Out) | Total |")
        rows.append("| :--- | :---: | :---: | :---: |")
        for pk, b in phases.items():
            p = b["parent"]
            s = b["subagents"]
            ptot = p["input"] + p["cache_read"] + p["cache_write"] + p["output"] + s["input"] + s["cache_read"] + s["cache_write"] + s["output"]
            rows.append(
                f"| `{pk}` | {fmt_num(p['input'])}/{fmt_num(p['cache_read'])}/{fmt_num(p['output'])} "
                f"| {s['count']}: {fmt_num(s['input'])}/{fmt_num(s['cache_read'])}/{fmt_num(s['output'])} "
                f"| **{fmt_num(ptot)}** |"
            )
        rows.append("")
        rows.append(
            f"**Total:** `{fmt_num(grand)}` tokens "
            f"(In `{fmt_num(totals['input'])}` / Cache `{fmt_num(totals['cache_read'])}` / Out `{fmt_num(totals['output'])}` | "
            f"Cache Hit `{totals['cache_hit_pct']:.1f}%`)"
        )
        jtot = totals.get("jev") or {}
        if safe_int(jtot.get("calls")) > 0:
            rows.append(f"**Tools (JEV):** `{jtot['calls']}` calls (`{fmt_num(jtot['input'])}` in / `{fmt_num(jtot['output'])}` out)")
        return "\n".join(rows)

    if is_turn:
        cur = state["current_phase"]
        return (
            f"**[tstack usage | `{cur}`]** Running total: `{fmt_num(grand)}` tokens "
            f"(In `{fmt_num(totals['input'])}` / Cache `{fmt_num(totals['cache_read'])}` / Out `{fmt_num(totals['output'])}` | "
            f"Hit `{totals['cache_hit_pct']:.1f}%`)"
        )

    b = state["phases"].get(completed_phase or "", empty_phase_bucket())
    p = b["parent"]
    s = b["subagents"]
    jv = b.get("jev") if isinstance(b.get("jev"), dict) else empty_jev_counts()
    ptot = p["input"] + p["cache_read"] + p["cache_write"] + p["output"] + s["input"] + s["cache_read"] + s["cache_write"] + s["output"]
    jev_part = f" | JEV `{jv['calls']}` ({fmt_num(jv['input'])} in)" if safe_int(jv.get("calls")) > 0 else ""

    if is_gate:
        return (
            f"**[tstack usage | `{completed_phase}` Gate Complete]** `{fmt_num(ptot)}` tokens "
            f"(Parent In `{fmt_num(p['input'])}` / Cache `{fmt_num(p['cache_read'])}` / Out `{fmt_num(p['output'])}`; "
            f"Subagents `{s['count']}`: In `{fmt_num(s['input'])}` / Cache `{fmt_num(s['cache_read'])}` / Out `{fmt_num(s['output'])}`{jev_part}) | "
            f"Session Total: `{fmt_num(grand)}` (Hit `{totals['cache_hit_pct']:.1f}%`)"
        )

    # Phase transition summary
    return (
        f"**[tstack usage]** `{completed_phase}` -> `{entered_phase}` | "
        f"`{completed_phase}`: `{fmt_num(ptot)}` tokens "
        f"(Parent In `{fmt_num(p['input'])}` / Cache `{fmt_num(p['cache_read'])}` / Out `{fmt_num(p['output'])}`; "
        f"Subagents `{s['count']}`: In `{fmt_num(s['input'])}` / Cache `{fmt_num(s['cache_read'])}` / Out `{fmt_num(s['output'])}`{jev_part}) | "
        f"Session Total: `{fmt_num(grand)}` (Hit `{totals['cache_hit_pct']:.1f}%`)"
    )


def maybe_build_model_tip(
    state: dict[str, Any],
    payload: dict[str, Any],
    emitted: list[str],
    ship_seen: bool,
) -> str | None:
    if not state.get("is_tstack"):
        return None
    adv_env = os.environ.get("TSTACK_MODEL_ADVISORY", "on").strip().lower()
    if adv_env in ("off", "0", "false", "disabled"):
        return None
    if ship_seen or ("SHIP_FINAL" in emitted):
        return None
    cur_p = str(state.get("current_phase") or "PRE")
    if cur_p not in ("P0", "P1", "P2", "P3", "P4"):
        return None
    cur_visit = state.get("phases", {}).get(cur_p, {}).get("visits", 1)
    tip_key = f"model-tip:{cur_p}@{cur_visit}"
    if tip_key in emitted:
        return None

    raw_model_name = payload.get("modelName")
    if isinstance(raw_model_name, str) and raw_model_name.strip():
        if raw_model_name.strip().lower() == "auto":
            return None
        tier = classify_agy_model_tier(raw_model_name)
    else:
        tier = classify_agy_model_tier(state.get("last_parent_model"))

    if tier != "high":
        return None

    profile = load_model_profile()
    budget = profile.get("budget", "medium")
    if budget in ("large", "inherit-parent"):
        return None

    role_key = f"phase{cur_p[1]}-main"
    target_tier = profile.get("roles", {}).get(role_key, "standard")
    should_tip = (budget == "medium" and target_tier in ("lite", "fast")) or (
        budget == "small" and target_tier in ("lite", "fast", "standard")
    )
    if not should_tip:
        return None

    emitted.append(tip_key)
    cue = PHASE_GATE_CUES.get(target_tier, target_tier)
    return (
        f"**[tstack model tip | `{cur_p}`]** Budget `{budget}` recommends `{target_tier}` (`{cue}`) for `{cur_p}` "
        f"(currently on a high-tier model; switch anytime or set `TSTACK_MODEL_ADVISORY=off`)."
    )


def has_active_tstack_ledger(cwd_str: str) -> bool:
    if not cwd_str:
        return False
    tstack_dir = Path(cwd_str) / ".tstack"
    if not tstack_dir.is_dir():
        return False
    return any(tstack_dir.glob("*-progress.md"))


def run_hook_mode() -> int:
    try:
        mode = os.environ.get("TSTACK_USAGE_HOOK", "gate").strip().lower()
        if mode in ("off", "0", "false", "disabled"):
            print("{}")
            return 0

        raw_stdin = sys.stdin.read() if not sys.stdin.isatty() else ""
        if not raw_stdin.strip():
            print("{}")
            return 0

        payload = json.loads(raw_stdin)
        if not isinstance(payload, dict):
            print("{}")
            return 0

        t_str = payload.get("transcriptPath") or ""
        if not isinstance(t_str, str) or not t_str.strip():
            print("{}")
            return 0

        transcript_path = Path(t_str)
        if not transcript_path.is_file():
            print("{}")
            return 0

        conv_id = str(payload.get("conversationId") or infer_session_id(transcript_path, "agy"))
        cwd_str = str(payload.get("cwd") or "")
        cache_path = get_hook_cache_path(conv_id, transcript_path)

        file_size = transcript_path.stat().st_size
        state: dict[str, Any] | None = None
        if cache_path.is_file():
            try:
                loaded = json.loads(cache_path.read_text(encoding="utf-8"))
                if (
                    isinstance(loaded, dict)
                    and loaded.get("transcript_path") == str(transcript_path)
                    and isinstance(loaded.get("byte_offset"), int)
                    and loaded["byte_offset"] <= file_size
                ):
                    state = loaded
            except Exception as exc:
                debug_log(f"cache load reset: {exc}")
                state = None

        if state is None:
            state = {
                "session_id": conv_id,
                "transcript_path": str(transcript_path),
                "byte_offset": 0,
                "current_phase": "PRE",
                "is_tstack": False,
                "phases": {},
                "child_phase_map": {},
                "child_offsets": {},
                "child_tokens": {},
                "partial_children": [],
                "emitted_events": [],
                "phase_milestones": {},
                "jev_call_ids": {},
                "jev_pending_phases": [],
                "last_parent_model": None,
            }
        else:
            state.setdefault("phases", {})
            state.setdefault("child_phase_map", {})
            state.setdefault("child_offsets", {})
            state.setdefault("child_tokens", {})
            state.setdefault("partial_children", [])
            state.setdefault("emitted_events", [])
            state.setdefault("phase_milestones", {})
            state.setdefault("jev_call_ids", {})
            state.setdefault("jev_pending_phases", [])
            state.setdefault("last_parent_model", None)

        objs, new_offset, _ = stream_jsonl_lines(
            transcript_path, start_offset=state["byte_offset"], only_complete_lines=True
        )
        state["byte_offset"] = new_offset

        transitions, ship_seen, parent_tokens_added = process_agy_objects(objs, state, is_child=False)
        if not state["is_tstack"] and has_active_tstack_ledger(cwd_str):
            state["is_tstack"] = True

        child_tokens_added = False
        if state["is_tstack"] and state["child_phase_map"]:
            child_tokens_added = sync_agy_children(transcript_path, state, only_complete_lines=True)

        emitted: list[str] = state.setdefault("emitted_events", [])
        parts: list[str] = []

        if state["is_tstack"]:
            if ship_seen:
                if "SHIP_FINAL" not in emitted:
                    emitted.append("SHIP_FINAL")
                    parts.append(format_hook_markdown(state, None, None, is_final=True, is_turn=False))
            else:
                # Emit un-emitted transitions (using unified dedupe key phase-emitted:<old>@<old_visit>)
                if transitions:
                    for old_p, old_visit, new_p in transitions:
                        if old_p == "PRE":
                            continue
                        ev_key = f"phase-emitted:{old_p}@{old_visit}"
                        if ev_key not in emitted:
                            emitted.append(ev_key)
                            parts.append(format_hook_markdown(state, old_p, new_p, is_final=False, is_turn=False))
                # In gate mode, also emit Gate-Ready card for current phase if ready and un-emitted
                if mode == "gate":
                    cur_p = str(state.get("current_phase") or "PRE")
                    if cur_p in ("P0", "P1", "P2", "P3", "P4") and is_gate_ready(state, cur_p):
                        cur_visit = state.get("phases", {}).get(cur_p, {}).get("visits", 1)
                        ev_key = f"phase-emitted:{cur_p}@{cur_visit}"
                        if ev_key not in emitted:
                            emitted.append(ev_key)
                            parts.append(format_hook_markdown(state, cur_p, None, is_final=False, is_turn=False, is_gate=True))
                if not parts and mode == "turn" and (parent_tokens_added or child_tokens_added):
                    parts.append(format_hook_markdown(state, None, None, is_final=False, is_turn=True))

        # Isolated fail-open block for zero-token over-provisioned model tip
        try:
            tip_md = maybe_build_model_tip(state, payload, emitted, ship_seen)
            if tip_md:
                parts.append(tip_md)
        except Exception as exc:
            debug_log(f"model tip skipped: {exc}")

        md_text = "\n\n".join(parts) if parts else None

        # Persist incremental cache atomically (PID-scoped temp avoids overlapping hook race)
        tmp_cache = cache_path.with_suffix(f".{os.getpid()}.tmp")
        tmp_cache.write_text(json.dumps(state, ensure_ascii=False), encoding="utf-8")
        os.replace(tmp_cache, cache_path)

        if md_text:
            out_payload = {
                "injectSteps": [
                    {
                        "systemMessage": {
                            "systemMessage": "",
                            "metadata": {"user_markdown": md_text},
                        }
                    }
                ]
            }
            print(json.dumps(out_payload, ensure_ascii=False))
        else:
            print("{}")
        return 0
    except Exception as exc:
        debug_log(f"hook top-level fail-open: {exc}")
        print("{}")
        return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read-only per-phase token usage analyzer for tstack.")
    parser.add_argument("--hook-mode", action="store_true", help="Run as AGY PostInvocation hook reading JSON stdin.")
    parser.add_argument("--session", default=None, help="Session ID or explicit path to transcript JSONL.")
    parser.add_argument(
        "--harness",
        choices=["auto", "agy", "claude", "codex"],
        default="auto",
        help="Target transcript harness format (default: auto).",
    )
    parser.add_argument(
        "--format",
        choices=["table", "json", "md"],
        default="table",
        help="Output format (default: table).",
    )
    parser.add_argument("--pricing", default=None, help="Optional path to pricing JSON file (or 'auto').")
    parser.add_argument("--no-subagents", action="store_true", help="Skip recursive child subagent aggregation.")
    parser.add_argument("--cwd", default=".", help="Working directory used for session auto-discovery.")
    parser.add_argument(
        "--phase-summary",
        choices=["P0", "P1", "P2", "P3", "P4"],
        default=None,
        help="Emit stateless compact Gate summary for target phase (fail-open exit 0 when transcript missing).",
    )

    args = parser.parse_args(argv)

    if args.hook_mode:
        return run_hook_mode()

    try:
        pricing = load_pricing(args.pricing)
    except (FileNotFoundError, ValueError, json.JSONDecodeError) as exc:
        print(f"[ERROR] Invalid pricing configuration: {exc}", file=sys.stderr)
        return 2

    try:
        tpath, harness = discover_transcript(args.session, args.harness, Path(args.cwd))
        result = analyze_session(
            transcript_path=tpath,
            harness=harness,
            include_subagents=not args.no_subagents,
            pricing=pricing,
        )
    except (FileNotFoundError, ValueError, OSError) as exc:
        if args.phase_summary:
            if args.format == "json":
                print(json.dumps({"status": "unavailable", "target_phase": args.phase_summary}, ensure_ascii=False))
            else:
                print("tstack usage: unavailable")
            return 0
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1

    if args.phase_summary:
        print(format_phase_summary(result, args.phase_summary, args.format))
    else:
        print(format_report(result, args.format))
    return 0


if __name__ == "__main__":
    sys.exit(main())
