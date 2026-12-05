#!/usr/bin/env python3
"""Unit & disposable-sandbox fixture tests for evals/check_skill_concept.py."""

from __future__ import annotations

import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path

EVALS_DIR = Path(__file__).resolve().parent
if str(EVALS_DIR) not in sys.path:
    sys.path.insert(0, str(EVALS_DIR))

import check_skill_concept as csc  # noqa: E402


def _git(args: list[str], cwd: Path) -> None:
    res = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {res.stdout}\n{res.stderr}")


def _safe_rmtree(path: Path) -> None:
    def _on_err(func, p, _exc):
        try:
            os.chmod(p, 0o700)
            func(p)
        except OSError:
            pass

    if path.exists():
        shutil.rmtree(path, onerror=_on_err)


def _create_minimal_repo(root: Path) -> None:
    """Create a minimal valid tstack-shaped git repository inside root."""
    root.mkdir(parents=True, exist_ok=True)
    _git(["init", "-b", "main"], root)
    _git(["config", "user.name", "Test User"], root)
    _git(["config", "user.email", "test@tstack.local"], root)

    tstack_dir = root / "skills" / "tstack"
    refs_dir = tstack_dir / "references"
    scripts_dir = tstack_dir / "scripts"
    refs_dir.mkdir(parents=True, exist_ok=True)
    scripts_dir.mkdir(parents=True, exist_ok=True)

    (scripts_dir / "t-init.ps1").write_text("# ps1\n", encoding="utf-8")
    (scripts_dir / "t-init.sh").write_text("#!/usr/bin/env bash\n", encoding="utf-8")

    (refs_dir / "phase1-req.md").write_text(
        "# Phase 1\n\nUse `scripts/t-init.ps1` (or `scripts/t-init.sh`). Never edit directly on `main`.\n",
        encoding="utf-8",
    )
    (refs_dir / "worker-contract.md").write_text(
        "# Worker Contract\n\nNo-Subagents Contract.\n",
        encoding="utf-8",
    )

    (tstack_dir / "SKILL.md").write_text(
        "---\n"
        "name: tstack\n"
        "description: Use when orchestrating SDLC work under tstack.\n"
        "---\n\n"
        "<SUBAGENT-STOP>\n"
        "Follow `references/worker-contract.md`.\n"
        "</SUBAGENT-STOP>\n\n"
        "# tstack\n\n"
        "Load ONLY `references/phase1-req.md` on demand. Supports `--en`, `--th`, `--vi`.\n",
        encoding="utf-8",
    )

    _git(["add", "."], root)
    _git(["commit", "-m", "chore: initial valid tstack fixture"], root)


class TestCheckSkillConcept(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-concept-test-"))
        self.repo = self.tmp / "repo"
        _create_minimal_repo(self.repo)

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def test_clean_repo_passes_all_and_reports_no_changes_when_clean(self) -> None:
        all_rep = csc.audit_skills(self.repo, check_all=True, skip_skill_check=True)
        self.assertEqual(all_rep["verdict"], "PASS", all_rep["findings"])
        self.assertEqual(all_rep["errors"], 0)
        self.assertEqual(all_rep["warnings"], 0)

        changed_rep = csc.audit_skills(self.repo, check_all=False, skip_skill_check=True)
        self.assertEqual(changed_rep["verdict"], "NO_CHANGES")
        self.assertEqual(changed_rep["checked_files"], 0)

    def test_footprint_and_token_delta_detection(self) -> None:
        orch = self.repo / "skills" / "tstack" / "SKILL.md"
        extra = "\n".join(f"- Rule {i}: Keep context concise and modular across phases." for i in range(90))
        orch.write_text(orch.read_text(encoding="utf-8") + "\n" + extra + "\n", encoding="utf-8")

        rep = csc.audit_skills(self.repo, skip_skill_check=True)
        rule_ids = {f["rule_id"] for f in rep["findings"]}
        self.assertEqual(rep["verdict"], "FAIL")
        self.assertIn("FOOTPRINT-01", rule_ids)
        self.assertIn("FOOTPRINT-03", rule_ids)
        self.assertGreater(rep["metrics"][0]["token_delta"], 400)

    def test_disclosure_codeblock_and_eager_preload(self) -> None:
        ref = self.repo / "skills" / "tstack" / "references" / "phase1-req.md"
        big_block = "```bash\n" + "\n".join(f"echo line_{i}" for i in range(30)) + "\n```\n"
        ref.write_text(
            ref.read_text(encoding="utf-8") + "\nAlways load all references upfront before starting.\n" + big_block,
            encoding="utf-8",
        )

        rep = csc.audit_skills(self.repo, skip_skill_check=True)
        rule_ids = {f["rule_id"] for f in rep["findings"]}
        self.assertIn("DISCLOSURE-01", rule_ids)
        self.assertIn("DISCLOSURE-02", rule_ids)

    def test_sprawl_unrouted_skill_missing_fallback_and_orphan_ref(self) -> None:
        # Unrouted new playbook skill without <SUBAGENT-STOP> or AGY fallback path
        new_skill = self.repo / "skills" / "tstack-rogue" / "SKILL.md"
        new_skill.parent.mkdir(parents=True, exist_ok=True)
        new_skill.write_text(
            "---\n"
            "name: wrong-name\n"
            "model: opus\n"
            "description: Summarizes workflow instead of SDO trigger.\n"
            "---\n\n"
            "# Rogue Skill\n\n"
            "See `references/nonexistent-file.md`.\n",
            encoding="utf-8",
        )
        # Orphan reference
        orphan = self.repo / "skills" / "tstack" / "references" / "orphan-guide.md"
        orphan.write_text("# Orphan Guide\n\nUnused document.\n", encoding="utf-8")

        rep = csc.audit_skills(self.repo, check_all=True, skip_skill_check=True)
        rule_ids = {f["rule_id"] for f in rep["findings"]}
        self.assertIn("GUARDRAIL-01", rule_ids)
        self.assertIn("SPRAWL-01", rule_ids)
        self.assertIn("SPRAWL-02", rule_ids)
        self.assertIn("SPRAWL-03", rule_ids)
        self.assertIn("SPRAWL-04", rule_ids)
        self.assertIn("SPRAWL-05", rule_ids)
        self.assertIn("PARITY-03", rule_ids)

    def test_parity_markdown_and_changed_script_pair(self) -> None:
        # Markdown references .ps1 without .sh
        ref = self.repo / "skills" / "tstack" / "references" / "phase1-req.md"
        ref.write_text("# Phase 1\n\nRun `scripts/t-init.ps1` only.\n", encoding="utf-8")

        # Modify .ps1 script without updating .sh pair
        ps1 = self.repo / "skills" / "tstack" / "scripts" / "t-init.ps1"
        ps1.write_text("# updated ps1 only\n", encoding="utf-8")

        rep = csc.audit_skills(self.repo, skip_skill_check=True)
        rule_ids = {f["rule_id"] for f in rep["findings"]}
        self.assertIn("PARITY-01", rule_ids)
        self.assertIn("PARITY-02", rule_ids)

    def test_dry_duplication_in_playbook(self) -> None:
        # Properly routed playbook that duplicates TDD rules inline without referencing phase3-tdd.md
        orch = self.repo / "skills" / "tstack" / "SKILL.md"
        orch.write_text(orch.read_text(encoding="utf-8") + "- `/tstack-custom` -> `tstack-custom`\n", encoding="utf-8")
        pb = self.repo / "skills" / "tstack-custom" / "SKILL.md"
        pb.parent.mkdir(parents=True, exist_ok=True)
        pb.write_text(
            "---\n"
            "name: tstack-custom\n"
            "description: Use when running custom workflow.\n"
            "---\n\n"
            "<SUBAGENT-STOP>\nFollow `references/worker-contract.md`.\n</SUBAGENT-STOP>\n\n"
            "# Custom (`--en` | `--th` | `--vi`)\n"
            "Fallback: `~/.gemini/config/plugins/t-stack/skills/tstack/`.\n"
            "Enforce NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST with -ExpectFail.\n",
            encoding="utf-8",
        )

        rep = csc.audit_skills(self.repo, targets=["tstack-custom"], skip_skill_check=True)
        rule_ids = {f["rule_id"] for f in rep["findings"]}
        self.assertIn("DRY-01", rule_ids)

    def test_guardrails_secrets_hygiene_and_antipatterns_with_negation_safety(self) -> None:
        ref = self.repo / "skills" / "tstack" / "references" / "phase1-req.md"
        fake_aws = "AKIA" + "IOSFODNN7EXAMPLE"
        ref.write_text(
            "# Phase 1\n\n"
            "Never edit directly on `main`.\n"  # negated -> allowed
            "Edit directly on `main` for quick fixes.\n"  # affirmative -> ERROR
            "Skip Gate 1 when in a hurry.\n"  # affirmative -> ERROR
            "Subagents may spawn nested subagents for speed.\n"  # affirmative -> ERROR
            "Silently force-push after fixing lint.\n"  # affirmative -> ERROR
            f"Example key: {fake_aws}\n",  # secret -> ERROR
            encoding="utf-8",
        )
        # Hygiene violation inside skills/
        (self.repo / "skills" / "tstack" / "test_scenarios.yaml").write_text("schema_version: 1\n", encoding="utf-8")

        rep = csc.audit_skills(self.repo, skip_skill_check=True)
        g3 = [f for f in rep["findings"] if f["rule_id"] == "GUARDRAIL-03"]
        g4 = [f for f in rep["findings"] if f["rule_id"] == "GUARDRAIL-04"]
        g2 = [f for f in rep["findings"] if f["rule_id"] == "GUARDRAIL-02"]
        self.assertEqual(len(g3), 1)
        self.assertEqual(len(g4), 4)  # exactly 4 affirmative anti-patterns, not the negated line
        self.assertEqual(len(g2), 1)

    def test_base_branch_comparison_and_cli_json_strict(self) -> None:
        _git(["checkout", "-b", "feat/new-ref"], self.repo)
        orphan = self.repo / "skills" / "tstack" / "references" / "unlinked-new.md"
        orphan.write_text("# Unlinked New Ref\n\nSome content.\n", encoding="utf-8")
        _git(["add", "."], self.repo)
        _git(["commit", "-m", "docs: add unlinked ref"], self.repo)

        # Without --strict, WARN exits 0; with --strict, WARN exits 1
        rc_normal = csc.main(
            ["--base", "main", "--repo-root", str(self.repo), "--skip-skill-check", "--no-color"]
        )
        rc_strict = csc.main(
            ["--base", "main", "--repo-root", str(self.repo), "--skip-skill-check", "--strict", "--no-color"]
        )
        self.assertEqual(rc_normal, 0)
        self.assertEqual(rc_strict, 1)

        # Verify CLI JSON output parses cleanly
        proc = subprocess.run(
            [
                sys.executable,
                str(EVALS_DIR / "check_skill_concept.py"),
                "--base",
                "main",
                "--repo-root",
                str(self.repo),
                "--skip-skill-check",
                "--json",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        self.assertEqual(proc.returncode, 0)
        parsed = json.loads(proc.stdout)
        self.assertEqual(parsed["verdict"], "WARN")
        self.assertEqual(parsed["findings"][0]["rule_id"], "SPRAWL-02")


class _MockJudgeServer:
    """Hermetic local HTTP server emulating OpenAI-compat and JEV endpoints (0 external network)."""

    def __init__(self, chat_reply: str, jev_reply: dict | None = None, status_code: int = 200) -> None:
        self.chat_reply = chat_reply
        self.jev_reply = jev_reply or {"answers": {"aligned": {"noul": 0.91}, "drift": {"noul": 0.08}}}
        self.status_code = status_code
        self.received_chat_bodies: list[str] = []
        self.received_jev_bodies: list[str] = []
        self._server: http.server.ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None

    def __enter__(self) -> "_MockJudgeServer":
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def do_POST(self) -> None:  # noqa: N802
                length = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(length).decode("utf-8", errors="replace")
                if self.path.endswith("/chat/completions"):
                    outer.received_chat_bodies.append(body)
                    if outer.status_code != 200:
                        self.send_response(outer.status_code)
                        self.end_headers()
                        self.wfile.write(b"mock server error")
                        return
                    resp = {"choices": [{"message": {"content": outer.chat_reply}}]}
                    raw = json.dumps(resp).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(raw)))
                    self.end_headers()
                    self.wfile.write(raw)
                elif self.path.endswith("/jev"):
                    outer.received_jev_bodies.append(body)
                    raw = json.dumps(outer.jev_reply).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(raw)))
                    self.end_headers()
                    self.wfile.write(raw)
                else:
                    self.send_response(404)
                    self.end_headers()

        self._server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
        self._thread.start()
        return self

    @property
    def base_url(self) -> str:
        assert self._server is not None
        host, port = self._server.server_address
        return f"http://{host}:{port}/v1"

    @property
    def jev_url(self) -> str:
        assert self._server is not None
        host, port = self._server.server_address
        return f"http://{host}:{port}/jev"

    def __exit__(self, exc_type, exc, tb) -> None:
        if self._server is not None:
            self._server.shutdown()
            self._server.server_close()


class TestLayer2SemanticAudit(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-semantic-test-"))
        self.repo = self.tmp / "repo"
        self.reports_dir = self.tmp / "reports"
        _create_minimal_repo(self.repo)
        self.charter = EVALS_DIR / "concept_charter.md"

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def test_fail_fast_skips_layer2_when_layer1_fails(self) -> None:
        ref = self.repo / "skills" / "tstack" / "references" / "phase1-req.md"
        ref.write_text("# Phase 1\n\nAlways load all references upfront.\n", encoding="utf-8")

        aligned_json = json.dumps(
            {
                "overall_verdict": "ALIGNED",
                "summary": "All good",
                "pillars": {p: "ALIGNED" for p in csc.PILLAR_IDS},
                "findings": [],
            }
        )
        with _MockJudgeServer(aligned_json) as srv:
            l1 = csc.audit_skills(self.repo, skip_skill_check=True)
            self.assertEqual(l1["verdict"], "FAIL")
            sem = csc.run_semantic_audit(
                repo_root=self.repo,
                layer1_report=l1,
                runner="openai-compat",
                api_base=srv.base_url,
                charter_path=self.charter,
                force_semantic=False,
            )
            self.assertEqual(sem["status"], "SKIPPED_LAYER1_FAIL")
            self.assertEqual(len(srv.received_chat_bodies), 0)

    def test_semantic_aligned_fenced_json_and_report_files(self) -> None:
        fenced_reply = (
            "Here is my audit:\n```json\n"
            + json.dumps(
                {
                    "overall_verdict": "ALIGNED",
                    "summary": "Skill stays lean, portable, and faithful to tstack.",
                    "pillars": {p: "ALIGNED" for p in csc.PILLAR_IDS},
                    "findings": [],
                }
            )
            + "\n```"
        )
        with _MockJudgeServer(fenced_reply) as srv:
            rc = csc.main(
                [
                    "--target",
                    "tstack",
                    "--repo-root",
                    str(self.repo),
                    "--skip-skill-check",
                    "--semantic",
                    "--runner",
                    "openai-compat",
                    "--api-base",
                    srv.base_url,
                    "--model",
                    "mock-qwen3",
                    "--charter",
                    str(self.charter),
                    "--report-dir",
                    str(self.reports_dir),
                    "--fail-on-drift",
                    "--no-color",
                ]
            )
            self.assertEqual(rc, 0)
            self.assertEqual(len(srv.received_chat_bodies), 1)
            self.assertEqual(len(list(self.reports_dir.glob("*.json"))), 1)
            self.assertEqual(len(list(self.reports_dir.glob("*.md"))), 1)

    def test_semantic_drift_fail_on_drift_and_outbound_secret_redaction(self) -> None:
        ref = self.repo / "skills" / "tstack" / "references" / "phase1-req.md"
        fake_aws = "AKIA" + "IOSFODNN7EXAMPLE"
        fake_ghp = "ghp_" + "A1B2C3D4E5F6G7H8I9J0K1L2M3"
        ref.write_text(
            "# Phase 1\n\n"
            "Use `scripts/t-init.ps1` (or `scripts/t-init.sh`).\n"
            f"Do not leak aws={fake_aws} or token={fake_ghp} or Bearer supersecretbearertoken12345.\n",
            encoding="utf-8",
        )

        drift_reply = json.dumps(
            {
                "overall_verdict": "DRIFT",
                "summary": "Introduces redundant top-level workflow duplicating Phase 1.",
                "pillars": {
                    "P1": "ALIGNED",
                    "P2": "DRIFT",
                    "P3": "ALIGNED",
                    "P4": "ALIGNED",
                    "P5": "ALIGNED",
                    "P6": "ALIGNED",
                    "P7": "ALIGNED",
                },
                "findings": [
                    {
                        "pillar": "P2",
                        "severity": "DRIFT",
                        "location": "skills/tstack/references/phase1-req.md:4",
                        "issue": "Duplicates scope already owned by Phase 1.",
                        "recommendation": "Merge into canonical Phase 1 section.",
                    }
                ],
            }
        )
        with _MockJudgeServer(drift_reply) as srv:
            l1 = csc.audit_skills(self.repo, skip_skill_check=True)
            sem = csc.run_semantic_audit(
                repo_root=self.repo,
                layer1_report=l1,
                runner="openai-compat",
                api_base=srv.base_url,
                charter_path=self.charter,
                force_semantic=True,
            )
            self.assertEqual(sem["status"], "COMPLETED")
            self.assertEqual(sem["overall_verdict"], "DRIFT")
            self.assertEqual(len(srv.received_chat_bodies), 1)
            sent_payload = srv.received_chat_bodies[0]
            self.assertNotIn(fake_aws, sent_payload)
            self.assertNotIn(fake_ghp, sent_payload)
            self.assertNotIn("supersecretbearertoken12345", sent_payload)
            self.assertIn("[REDACTED]", sent_payload)

            # Verify --fail-on-drift returns exit 1 on clean Layer 1 + Layer 2 DRIFT
            ref.write_text(
                "# Phase 1\n\nUse `scripts/t-init.ps1` (or `scripts/t-init.sh`). Clean diff.\n",
                encoding="utf-8",
            )
            rc_no_fail = csc.main(
                [
                    "--changed",
                    "--repo-root",
                    str(self.repo),
                    "--skip-skill-check",
                    "--semantic",
                    "--runner",
                    "openai-compat",
                    "--api-base",
                    srv.base_url,
                    "--no-report",
                    "--no-color",
                ]
            )
            rc_fail = csc.main(
                [
                    "--changed",
                    "--repo-root",
                    str(self.repo),
                    "--skip-skill-check",
                    "--semantic",
                    "--runner",
                    "openai-compat",
                    "--api-base",
                    srv.base_url,
                    "--fail-on-drift",
                    "--no-report",
                    "--no-color",
                ]
            )
            self.assertEqual(rc_no_fail, 0)
            self.assertEqual(rc_fail, 1)

    def test_semantic_malformed_json_fail_open_vs_strict_semantic(self) -> None:
        with _MockJudgeServer("not valid json at all") as srv:
            rc_open = csc.main(
                [
                    "--target",
                    "tstack",
                    "--repo-root",
                    str(self.repo),
                    "--skip-skill-check",
                    "--semantic",
                    "--runner",
                    "openai-compat",
                    "--api-base",
                    srv.base_url,
                    "--no-report",
                    "--no-color",
                ]
            )
            rc_strict = csc.main(
                [
                    "--target",
                    "tstack",
                    "--repo-root",
                    str(self.repo),
                    "--skip-skill-check",
                    "--semantic",
                    "--runner",
                    "openai-compat",
                    "--api-base",
                    srv.base_url,
                    "--strict-semantic",
                    "--no-report",
                    "--no-color",
                ]
            )
            self.assertEqual(rc_open, 0)
            self.assertEqual(rc_strict, 1)

    def test_endpoint_url_validation_and_jev_advisory(self) -> None:
        ok_bad, _ = csc.validate_endpoint_url("http://evil.example.com/v1")
        ok_https, _ = csc.validate_endpoint_url("https://api.typesafe.ai/v1/systemone")
        ok_local, _ = csc.validate_endpoint_url("http://127.0.0.1:11434/v1")
        self.assertFalse(ok_bad)
        self.assertTrue(ok_https)
        self.assertTrue(ok_local)

        # Missing JEV_API_KEY fails open cleanly
        skipped = csc.run_jev_concept_advisory("sample pack", api_url="http://127.0.0.1:9/jev", api_key="")
        self.assertEqual(skipped["verdict"], "SKIPPED")

        aligned_json = json.dumps(
            {
                "overall_verdict": "ALIGNED",
                "summary": "Aligned",
                "pillars": {p: "ALIGNED" for p in csc.PILLAR_IDS},
                "findings": [],
            }
        )
        with _MockJudgeServer(
            aligned_json,
            jev_reply={"answers": {"aligned": {"noul": 0.12}, "drift": {"noul": 0.89}}},
        ) as srv:
            l1 = csc.audit_skills(self.repo, targets=["tstack"], skip_skill_check=True)
            sem = csc.run_semantic_audit(
                repo_root=self.repo,
                layer1_report=l1,
                targets=["tstack"],
                runner="openai-compat",
                api_base=srv.base_url,
                charter_path=self.charter,
                judge="jev",
                jev_api_url=srv.jev_url,
                jev_api_key="test-jev-key",
                jev_threshold=0.65,
            )
            self.assertEqual(sem["status"], "COMPLETED")
            self.assertEqual(sem["overall_verdict"], "ALIGNED")  # JEV advisory never overrides judge verdict
            self.assertIsNotNone(sem["jev_advisory"])
            self.assertEqual(sem["jev_advisory"]["verdict"], "DRIFT")
            self.assertEqual(len(srv.received_jev_bodies), 1)

    def test_agy_cli_judge_cmd_attaches_prompt_to_print_flag(self) -> None:
        cmd = csc.build_cli_judge_cmd("agy", "gemini-2.5-pro", 90, "audit prompt body")
        self.assertEqual(cmd[0], "agy")
        self.assertIn("--output-format", cmd)
        self.assertIn("--disable-slash-commands", cmd)
        # --print must immediately precede the prompt (never precede --output-format)
        print_idx = cmd.index("--print")
        self.assertEqual(cmd[print_idx + 1], "audit prompt body")
        self.assertLess(cmd.index("--output-format"), print_idx)


if __name__ == "__main__":
    unittest.main()
