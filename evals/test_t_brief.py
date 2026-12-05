#!/usr/bin/env python3
"""Deterministic unit & integration tests for skills/tstack-brief/scripts/t-brief*."""

from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
BRIEF_ROOT = REPO_ROOT / "skills" / "tstack-brief"
BRIEF_SCRIPTS = BRIEF_ROOT / "scripts"
BRIEF_CORE = BRIEF_SCRIPTS / "t-brief-core.py"
IS_WINDOWS = os.name == "nt"


def _safe_rmtree(path: Path) -> None:
    def _on_err(func, p, _exc):
        try:
            os.chmod(p, 0o700)
            func(p)
        except OSError:
            pass

    if path.exists():
        shutil.rmtree(path, onerror=_on_err)


def _run(args: list[str], cwd: Path, env: dict[str, str] | None = None, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    return subprocess.run(
        args,
        cwd=str(cwd),
        env=merged,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )


def _init_sample_repo(repo_dir: Path, commit: bool = True) -> None:
    repo_dir.mkdir(parents=True, exist_ok=True)
    _run(["git", "init", "-b", "main"], cwd=repo_dir)
    _run(["git", "config", "user.name", "Brief Test"], cwd=repo_dir)
    _run(["git", "config", "user.email", "brief@test.local"], cwd=repo_dir)
    (repo_dir / "src").mkdir(exist_ok=True)
    (repo_dir / "src" / "app.py").write_text(
        "def create_order(user_id: str) -> dict:\n    return {'user_id': user_id}\n",
        encoding="utf-8",
    )
    (repo_dir / "package.json").write_text(
        json.dumps({"name": "demo-svc", "scripts": {"test": "pytest", "build": "echo ok"}}),
        encoding="utf-8",
    )
    (repo_dir / ".env").write_text(
        "DB_HOST=localhost\nAPI_SECRET_KEY=super_top_secret_val_999\n",
        encoding="utf-8",
    )
    (repo_dir / ".env.example").write_text("DB_HOST=\nPUBLIC_APP_URL=\n", encoding="utf-8")
    (repo_dir / ".gitignore").write_text(".env\n", encoding="utf-8")
    if commit:
        _run(["git", "add", "src/app.py", "package.json", ".env.example", ".gitignore"], cwd=repo_dir)
        _run(["git", "commit", "-m", "chore: seed sample repo"], cwd=repo_dir)


def _create_mock_graphify(bin_dir: Path, payload_script: str) -> Path:
    bin_dir.mkdir(parents=True, exist_ok=True)
    py_script = bin_dir / "mock_graphify_impl.py"
    py_script.write_text(payload_script, encoding="utf-8")
    if IS_WINDOWS:
        cmd_path = bin_dir / "graphify.cmd"
        cmd_path.write_text(f'@echo off\n"{sys.executable}" "{py_script}" %*\n', encoding="utf-8")
        return cmd_path
    sh_path = bin_dir / "graphify"
    sh_path.write_text(f'#!/usr/bin/env sh\nexec "{sys.executable}" "{py_script}" "$@"\n', encoding="utf-8")
    sh_path.chmod(0o755)
    return sh_path


class TestTBriefCollect(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-brief-test-"))

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def _run_core(self, args: list[str], cwd: Path | None = None, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
        self.assertTrue(BRIEF_CORE.is_file(), f"Missing core script: {BRIEF_CORE}")
        return _run([sys.executable, str(BRIEF_CORE), *args], cwd=cwd or self.tmp, env=env)

    def test_collect_levels_and_env_keys_and_lang_th(self) -> None:
        """AC-1: L1/L2/L3 bundle allowlist, env key names only, Thai boilerplate with English H2s, clean git status."""
        repo = self.tmp / "sample-repo"
        _init_sample_repo(repo, commit=True)

        # L1
        out_l1 = self.tmp / "out-l1"
        r1 = self._run_core(["collect", "--repo", str(repo), "--level", "L1", "--out", str(out_l1), "--no-graphify", "--lang", "th"])
        self.assertEqual(r1.returncode, 0, r1.stdout + r1.stderr)
        self.assertEqual(sorted(p.name for p in out_l1.iterdir()), ["MANIFEST.json", "STUDY.md"])
        study_l1 = (out_l1 / "STUDY.md").read_text(encoding="utf-8")
        self.assertIn("## 1. System Overview & Disclosure Scope", study_l1)
        self.assertIn("## 9. Owner Review & Safety Audit", study_l1)
        self.assertIn("DB_HOST", study_l1)
        self.assertIn("API_SECRET_KEY", study_l1)
        self.assertNotIn("super_top_secret_val_999", study_l1)
        self.assertIn("ตรวจสอบ", study_l1)  # Thai checklist prose

        # L2 default output inside git repo must keep git status clean
        r2 = self._run_core(["collect", "--repo", str(repo), "--level", "L2", "--no-graphify"])
        self.assertEqual(r2.returncode, 0, r2.stdout + r2.stderr)
        default_out = repo / ".tstack" / "brief-out" / "sample-repo"
        self.assertEqual(sorted(p.name for p in default_out.iterdir()), ["GRAPH_REPORT.md", "MANIFEST.json", "STUDY.md"])
        git_st = _run(["git", "status", "--porcelain"], cwd=repo).stdout.strip()
        self.assertEqual(git_st, "", f"Working tree mutated: {git_st}")
        manifest = json.loads((default_out / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["disclosure_level"], "L2")
        self.assertEqual(manifest["audit_verdict"], "PASS")
        self.assertEqual(manifest["viz_skipped_reason"], "level<L3")

    def test_collect_fallback_git_non_git_and_unborn_head(self) -> None:
        """AC-2: L3 --no-graphify on git, unborn-HEAD git, and non-git folder (zero writes in non-git repo)."""
        # Non-git folder
        non_git = self.tmp / "exported-src"
        non_git.mkdir()
        (non_git / "main.py").write_text("def run():\n    return 1\n", encoding="utf-8")
        before_entries = sorted(p.name for p in non_git.iterdir())

        r_ng = self._run_core(["collect", "--repo", str(non_git), "--level", "L3", "--no-graphify"])
        self.assertEqual(r_ng.returncode, 0, r_ng.stdout + r_ng.stderr)
        after_entries = sorted(p.name for p in non_git.iterdir())
        self.assertEqual(before_entries, after_entries, "Must not write any files into non-git <repo>")

        out_ng = self.tmp / "exported-src-brief-out"
        self.assertTrue(out_ng.is_dir())
        m_ng = json.loads((out_ng / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(m_ng["source_commit"], "non-git")
        self.assertEqual(m_ng["graphify_mode"], "FALLBACK")
        self.assertEqual(m_ng["viz_skipped_reason"], "fallback")
        self.assertEqual(m_ng["audit_verdict"], "PASS")
        self.assertFalse((out_ng / "graph.json").exists())

        # Unborn HEAD git repo
        unborn = self.tmp / "unborn-repo"
        _init_sample_repo(unborn, commit=False)
        out_ub = self.tmp / "out-unborn"
        r_ub = self._run_core(["collect", "--repo", str(unborn), "--level", "L3", "--out", str(out_ub), "--no-graphify"])
        self.assertEqual(r_ub.returncode, 0, r_ub.stdout + r_ub.stderr)
        m_ub = json.loads((out_ub / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(m_ub["source_commit"], "no-commits")
        self.assertEqual(m_ub["audit_verdict"], "PASS")

    def test_collect_downgrade_overwrite_and_unsafe_out_guards(self) -> None:
        """AC-3: Downgrade preserves notes.txt; edited STUDY.md needs --force; unsafe --out exits 2."""
        repo = self.tmp / "guard-repo"
        _init_sample_repo(repo, commit=True)
        out_dir = self.tmp / "bundle"

        r_l2 = self._run_core(["collect", "--repo", str(repo), "--level", "L2", "--out", str(out_dir), "--no-graphify"])
        self.assertEqual(r_l2.returncode, 0, r_l2.stdout + r_l2.stderr)
        # Simulate extra managed + unmanaged files
        (out_dir / "graph.json").write_text("{}", encoding="utf-8")
        (out_dir / "graph.html").write_text("<html></html>", encoding="utf-8")
        (out_dir / "notes.txt").write_text("owner personal notes", encoding="utf-8")

        # Downgrade to L1 deletes ONLY managed files and preserves notes.txt
        r_l1 = self._run_core(["collect", "--repo", str(repo), "--level", "L1", "--out", str(out_dir), "--no-graphify"])
        self.assertEqual(r_l1.returncode, 0, r_l1.stdout + r_l1.stderr)
        self.assertFalse((out_dir / "GRAPH_REPORT.md").exists())
        self.assertFalse((out_dir / "graph.json").exists())
        self.assertFalse((out_dir / "graph.html").exists())
        self.assertTrue((out_dir / "notes.txt").exists())

        # Edited STUDY.md (marker removed) must fail exit 2 without --force
        study_p = out_dir / "STUDY.md"
        study_p.write_text(study_p.read_text(encoding="utf-8").replace("<!-- TSTACK-BRIEF-SCAFFOLD -->", ""), encoding="utf-8")
        r_no_force = self._run_core(["collect", "--repo", str(repo), "--level", "L1", "--out", str(out_dir), "--no-graphify"])
        self.assertEqual(r_no_force.returncode, 2, r_no_force.stdout + r_no_force.stderr)
        r_force = self._run_core(["collect", "--repo", str(repo), "--level", "L1", "--out", str(out_dir), "--no-graphify", "--force"])
        self.assertEqual(r_force.returncode, 0, r_force.stdout + r_force.stderr)

        # Unsafe --out targets must exit 2
        unsafe_targets = [
            repo,
            repo / "src",
            repo / ".tstack",
            repo / ".tstack" / "brief-scratch",
            BRIEF_ROOT / "sub-out",
        ]
        for bad_out in unsafe_targets:
            res = self._run_core(["collect", "--repo", str(repo), "--level", "L1", "--out", str(bad_out), "--no-graphify"])
            self.assertEqual(res.returncode, 2, f"Expected exit 2 for unsafe --out {bad_out}, got {res.returncode}: {res.stdout}{res.stderr}")

    def test_collect_mock_graphify_ast_sanitize_and_large_graph(self) -> None:
        """AC-5: Mock graphify verifies unset LLM keys, sensitive node filter, source_code scrub, and >5000 nodes viz skip."""
        repo = self.tmp / "ast-repo"
        _init_sample_repo(repo, commit=True)
        (repo / "src" / "db_secret.py").write_text("SECRET_TOKEN = 'x'\n", encoding="utf-8")
        mock_bin = self.tmp / "mock-bin"
        env_log = self.tmp / "mock-env.json"

        # Case A: Graph with sensitive node + absolute path + source_code
        mock_impl_sensitive = f'''
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
out_dir = Path(args[args.index("--out") + 1]) / "graphify-out"
out_dir.mkdir(parents=True, exist_ok=True)
Path({str(env_log)!r}).write_text(json.dumps({{k: os.environ.get(k) for k in ("OPENAI_API_KEY", "GEMINI_API_KEY", "ANTHROPIC_API_KEY")}}), encoding="utf-8")
repo_root = Path(args[1]).resolve()
g = {{
    "directed": False,
    "nodes": [
        {{"id": "n1", "label": "create_order", "source_file": str(repo_root / "src" / "app.py"), "source_code": "def create_order(): secret", "community": 0}},
        {{"id": "n2", "label": "load_db_secret", "source_file": str(repo_root / "src" / "db_secret.py"), "community": 0}},
    ],
    "links": [{{"source": "n1", "target": "n2", "relation": "calls"}}]
}}
(out_dir / "graph.json").write_text(json.dumps(g), encoding="utf-8")
(out_dir / "GRAPH_REPORT.md").write_text(f"# Graph Report\\n- Root: {{repo_root}}\\n- File: src/db_secret.py\\n- File: src/app.py\\n", encoding="utf-8")
(out_dir / "graph.html").write_text("<html><script>var x={{r:/abc/}};var p='src/db_secret.py';</script></html>", encoding="utf-8")
'''
        _create_mock_graphify(mock_bin, mock_impl_sensitive)
        env = {
            "PATH": str(mock_bin) + os.pathsep + os.environ.get("PATH", ""),
            "OPENAI_API_KEY": "sk-test-should-be-unset",
            "GEMINI_API_KEY": "AIzaSyShouldBeUnset1234567890",
            "ANTHROPIC_API_KEY": "sk-ant-should-be-unset",
        }
        out_sens = self.tmp / "out-ast-sens"
        r_sens = self._run_core(["collect", "--repo", str(repo), "--level", "L3", "--out", str(out_sens)], env=env)
        self.assertEqual(r_sens.returncode, 0, r_sens.stdout + r_sens.stderr)

        seen_env = json.loads(env_log.read_text(encoding="utf-8"))
        self.assertIsNone(seen_env["OPENAI_API_KEY"])
        self.assertIsNone(seen_env["GEMINI_API_KEY"])
        self.assertIsNone(seen_env["ANTHROPIC_API_KEY"])

        g_out = json.loads((out_sens / "graph.json").read_text(encoding="utf-8"))
        self.assertEqual([n["id"] for n in g_out["nodes"]], ["n1"])
        self.assertEqual(g_out["links"], [])
        self.assertNotIn("source_code", g_out["nodes"][0])
        self.assertEqual(g_out["nodes"][0]["source_file"], "src/app.py")
        self.assertFalse((out_sens / "graph.html").exists())
        m_sens = json.loads((out_sens / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(m_sens["graphify_mode"], "AST")
        self.assertEqual(m_sens["viz_skipped_reason"], "sensitive-nodes-filtered")
        self.assertEqual(m_sens["audit_verdict"], "PASS")
        report_txt = (out_sens / "GRAPH_REPORT.md").read_text(encoding="utf-8")
        self.assertNotIn("db_secret.py", report_txt)

        # Case B: Clean graph (0 sensitive nodes) copies sanitized graph.html with JS {r:/abc/} intact
        mock_impl_clean = '''
import json, sys
from pathlib import Path
args = sys.argv[1:]
out_dir = Path(args[args.index("--out") + 1]) / "graphify-out"
out_dir.mkdir(parents=True, exist_ok=True)
repo_root = Path(args[1]).resolve()
g = {
    "directed": False,
    "nodes": [{"id": "n1", "label": "create_order", "source_file": str(repo_root / "src" / "app.py"), "community": 0}],
    "links": []
}
(out_dir / "graph.json").write_text(json.dumps(g), encoding="utf-8")
(out_dir / "GRAPH_REPORT.md").write_text("# Graph Report\\n- Clean node: create_order\\n", encoding="utf-8")
(out_dir / "graph.html").write_text(f"<html><script>var re={{r:/abc/}};var p={json.dumps(str(repo_root / 'src' / 'app.py'))};</script></html>", encoding="utf-8")
'''
        _create_mock_graphify(mock_bin, mock_impl_clean)
        out_clean = self.tmp / "out-ast-clean"
        r_clean = self._run_core(["collect", "--repo", str(repo), "--level", "L3", "--out", str(out_clean)], env=env)
        self.assertEqual(r_clean.returncode, 0, r_clean.stdout + r_clean.stderr)
        self.assertTrue((out_clean / "graph.html").exists())
        m_clean = json.loads((out_clean / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertIsNone(m_clean["viz_skipped_reason"])
        self.assertEqual(m_clean["audit_verdict"], "PASS")

        # Case C: Large graph (>5000 nodes) skips graph.html with viz_skipped_reason="nodes>5000"
        mock_impl_large = '''
import json, sys
from pathlib import Path
args = sys.argv[1:]
out_dir = Path(args[args.index("--out") + 1]) / "graphify-out"
out_dir.mkdir(parents=True, exist_ok=True)
g = {
    "directed": False,
    "nodes": [{"id": f"n{i}", "label": f"fn_{i}", "source_file": "src/app.py", "community": 0} for i in range(5005)],
    "links": []
}
(out_dir / "graph.json").write_text(json.dumps(g), encoding="utf-8")
(out_dir / "GRAPH_REPORT.md").write_text("# Graph Report\\n- 5005 nodes\\n", encoding="utf-8")
(out_dir / "graph.html").write_text("<html>huge</html>", encoding="utf-8")
'''
        _create_mock_graphify(mock_bin, mock_impl_large)
        out_large = self.tmp / "out-ast-large"
        r_large = self._run_core(["collect", "--repo", str(repo), "--level", "L3", "--out", str(out_large)], env=env)
        self.assertEqual(r_large.returncode, 0, r_large.stdout + r_large.stderr)
        self.assertFalse((out_large / "graph.html").exists())
        m_large = json.loads((out_large / "MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(m_large["viz_skipped_reason"], "nodes>5000")
        self.assertEqual(m_large["audit_verdict"], "PASS")


        # Case D: Repo under parent dir named 'secret' + nested graph metadata + full Windows path scrub
        secret_parent_repo = self.tmp / "secret" / "my-app"
        _init_sample_repo(secret_parent_repo, commit=True)
        mock_impl_nested = '''
import json, sys
from pathlib import Path
args = sys.argv[1:]
out_dir = Path(args[args.index("--out") + 1]) / "graphify-out"
out_dir.mkdir(parents=True, exist_ok=True)
repo_root = Path(args[1]).resolve()
g = {
    "directed": False,
    "graph": {"root_dir": str(repo_root), "nested_meta": {"leak_path": r"C:\\Users\\alice\\private\\x.py", "source_code": "raw body"}},
    "nodes": [{
        "id": "n1",
        "label": "create_order",
        "source_file": str(repo_root / "src" / "app.py"),
        "details": {"origin": r"C:\\Users\\alice\\private\\y.py", "body": "secret impl"},
        "community": 0,
    }],
    "links": []
}
(out_dir / "graph.json").write_text(json.dumps(g), encoding="utf-8")
(out_dir / "GRAPH_REPORT.md").write_text("# Report\\n- Foreign: C:\\\\Users\\\\alice\\\\private\\\\z.py\\n", encoding="utf-8")
'''
        _create_mock_graphify(mock_bin, mock_impl_nested)
        out_nested = self.tmp / "out-nested"
        r_nested = self._run_core(["collect", "--repo", str(secret_parent_repo), "--level", "L3", "--out", str(out_nested)], env=env)
        self.assertEqual(r_nested.returncode, 0, r_nested.stdout + r_nested.stderr)
        g_nested = json.loads((out_nested / "graph.json").read_text(encoding="utf-8"))
        self.assertEqual(len(g_nested["nodes"]), 1, "Parent dir named 'secret' must not drop repo nodes")
        g_nested_txt = (out_nested / "graph.json").read_text(encoding="utf-8")
        rep_nested_txt = (out_nested / "GRAPH_REPORT.md").read_text(encoding="utf-8")
        for leaked_seg in ("alice", "private", "raw body", "secret impl"):
            self.assertNotIn(leaked_seg, g_nested_txt)
            self.assertNotIn(leaked_seg, rep_nested_txt)


class TestTBriefVerifyAndPack(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-brief-vp-"))

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def _run_core(self, args: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
        return _run([sys.executable, str(BRIEF_CORE), *args], cwd=cwd or self.tmp)

    def _seed_l2_bundle(self, bundle_dir: Path) -> None:
        bundle_dir.mkdir(parents=True, exist_ok=True)
        (bundle_dir / "STUDY.md").write_text(
            "<!-- TSTACK-BRIEF-SCAFFOLD -->\n# Study\n\n## 1. System Overview & Disclosure Scope\nClean summary.\n\n"
            "## 9. Owner Review & Safety Audit\n<!-- TSTACK-BRIEF-AUDIT:START -->\n- Pending\n<!-- TSTACK-BRIEF-AUDIT:END -->\n",
            encoding="utf-8",
        )
        (bundle_dir / "GRAPH_REPORT.md").write_text("# Graph Report\n- Clean report\n", encoding="utf-8")
        manifest = {
            "schema_version": 1,
            "project_name": "demo",
            "disclosure_level": "L2",
            "generated_at_utc": "2026-12-04T00:00:00Z",
            "source_commit": "abc1234",
            "graphify_mode": "AST",
            "graph_stats": {"files": 1, "nodes": 2, "edges": 1, "communities": 1},
            "files": ["STUDY.md", "GRAPH_REPORT.md", "MANIFEST.json"],
            "viz_skipped_reason": "level<L3",
            "audit_verdict": "PENDING",
            "audit_findings": 0,
        }
        (bundle_dir / "MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    def test_verify_catches_all_4_rules_with_zero_raw_echo(self) -> None:
        """AC-4: Verify flags SECRET_LEAK, ABS_PATH_LEAK, RAW_CODE_VIOLATION, LEVEL_VIOLATION with zero raw echo."""
        bundle = self.tmp / "bad-bundle"
        self._seed_l2_bundle(bundle)

        fake_gh = "ghp_" + "AbCdEfGhIjKlMnOpQrStUvWx1234"
        fake_aws = "AKIA" + "IOSFODNN7EXAMPLE"
        fake_cookie = "session=super_secret_cookie_987654"
        fake_pwd = "Pwd=MySuperSecretSqlPass!99"
        win_path = r"C:\Works\secret\a.py"
        json_path = r"C:\\Users\\alice\\a.py"
        unix_path = "/home/alice/a.py"

        study_bad = (
            "# Study\n\n"
            f"Leak 1: {fake_gh}\n"
            f"Leak 2: {fake_aws}\n"
            f"Leak 3: Cookie: {fake_cookie}\n"
            f"Leak 4: {fake_pwd}\n"
            f"Path 1: {win_path}\n"
            f"Path 2: {unix_path}\n"
            "~~~Python\n"
            "def f1():\n    x = 1\n    y = 2\n    z = 3\n    w = 4\n    a = 5\n    b = 6\n    return x + y\n"
            "~~~\n"
            "## 9. Owner Review & Safety Audit\n"
            "<!-- TSTACK-BRIEF-AUDIT:START -->\n<!-- TSTACK-BRIEF-AUDIT:END -->\n"
        )
        (bundle / "STUDY.md").write_text(study_bad, encoding="utf-8")
        (bundle / "GRAPH_REPORT.md").write_text(f'{{"path": "{json_path}"}}\n', encoding="utf-8")
        (bundle / "graph.json").write_text("{}", encoding="utf-8")  # forbidden in L2
        # Nested non-allowlisted text file must also be scanned recursively
        sub_dir = bundle / "nested"
        sub_dir.mkdir()
        (sub_dir / "extra.log").write_text(f"nested leak {fake_gh}\n", encoding="utf-8")

        res = self._run_core(["verify", "--out", str(bundle), "--json"])
        self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
        payload = json.loads(res.stdout)
        self.assertEqual(payload["audit_verdict"], "FAIL")
        findings = payload["findings"]
        rule_ids = {f["rule_id"] for f in findings}
        self.assertTrue(
            {"SECRET_LEAK", "ABS_PATH_LEAK", "RAW_CODE_VIOLATION", "LEVEL_VIOLATION"}.issubset(rule_ids),
            f"Missing rules: {rule_ids}",
        )
        # Verify EVERY distinct secret type and BOTH Windows & Unix paths + nested extra.log were caught
        previews = " | ".join(f["masked_preview"] for f in findings)
        for expected_label in ("GitHub Token", "AWS Access Key", "Cookie/Header Secret", "Connection Secret"):
            self.assertIn(expected_label, previews, f"Missing secret detector: {expected_label}")
        abs_lines = {(f["file"], f["line"]) for f in findings if f["rule_id"] == "ABS_PATH_LEAK"}
        self.assertIn(("STUDY.md", 7), abs_lines)
        self.assertIn(("STUDY.md", 8), abs_lines)
        self.assertIn(("GRAPH_REPORT.md", 1), abs_lines)
        self.assertTrue(any(f["file"].endswith("extra.log") and f["rule_id"] == "SECRET_LEAK" for f in findings), findings)

        # No-echo redaction guard: raw secrets/paths must NEVER appear in stdout or STUDY.md audit block
        audit_block = (bundle / "STUDY.md").read_text(encoding="utf-8").split("<!-- TSTACK-BRIEF-AUDIT:START -->")[1]
        for leaked in (fake_gh, fake_aws, "super_secret_cookie_987654", "MySuperSecretSqlPass!99", win_path, json_path, unix_path):
            self.assertNotIn(leaked, res.stdout, f"Raw leak echoed to stdout: {leaked}")
            self.assertNotIn(leaked, audit_block, f"Raw leak echoed into STUDY.md audit block: {leaked}")

        # Explicit --level mismatching MANIFEST.json also raises LEVEL_VIOLATION
        clean_b = self.tmp / "mismatch-bundle"
        self._seed_l2_bundle(clean_b)
        r_mis = self._run_core(["verify", "--out", str(clean_b), "--level", "L1", "--json"])
        self.assertEqual(r_mis.returncode, 1)
        mis_rules = {f["rule_id"] for f in json.loads(r_mis.stdout)["findings"]}
        self.assertIn("LEVEL_VIOLATION", mis_rules)

    def test_verify_no_false_positives_and_non_mutation_on_broken_bundle(self) -> None:
        """AC-4: Normal API/JS patterns pass; missing STUDY.md or corrupt MANIFEST.json are never mutated."""
        bundle = self.tmp / "clean-l3"
        bundle.mkdir(parents=True)
        study_ok = (
            "# Study\n\n"
            "- Endpoint: `GET /Users/profile` and `GET /api/home/status`\n"
            "- Frontend route: `src/pages/home/index.tsx` and https://example.com/home/docs\n"
            "```mermaid\nflowchart TD\n" + "\n".join(f"  N{i} --> N{i+1}" for i in range(16)) + "\n```\n"
            "```py\ndef sign(x: int) -> int:\n    ...\n```\n"
            "## 9. Owner Review & Safety Audit\n"
            "<!-- TSTACK-BRIEF-AUDIT:START -->\n<!-- TSTACK-BRIEF-AUDIT:END -->\n"
        )
        (bundle / "STUDY.md").write_text(study_ok, encoding="utf-8")
        (bundle / "GRAPH_REPORT.md").write_text("# Report\n- ok\n", encoding="utf-8")
        (bundle / "graph.json").write_text(json.dumps({"nodes": [], "links": []}), encoding="utf-8")
        (bundle / "graph.html").write_text("<html><script>const m={r:/abc/};</script></html>", encoding="utf-8")
        (bundle / "MANIFEST.json").write_text(
            json.dumps({
                "schema_version": 1, "project_name": "ok", "disclosure_level": "L3",
                "generated_at_utc": "2026-12-04T00:00:00Z", "source_commit": "abc1234",
                "graphify_mode": "AST", "graph_stats": {"files": 1, "nodes": 0, "edges": 0, "communities": 0},
                "files": ["STUDY.md", "GRAPH_REPORT.md", "graph.json", "graph.html", "MANIFEST.json"],
                "viz_skipped_reason": None, "audit_verdict": "PENDING", "audit_findings": 0,
            }),
            encoding="utf-8",
        )
        r_ok = self._run_core(["verify", "--out", str(bundle), "--json"])
        self.assertEqual(r_ok.returncode, 0, r_ok.stdout + r_ok.stderr)

        # Missing STUDY.md must FAIL without creating empty STUDY.md
        missing_study = self.tmp / "missing-study"
        self._seed_l2_bundle(missing_study)
        (missing_study / "STUDY.md").unlink()
        r_ms = self._run_core(["verify", "--out", str(missing_study)])
        self.assertEqual(r_ms.returncode, 1)
        self.assertFalse((missing_study / "STUDY.md").exists())

        # Corrupt MANIFEST.json must FAIL without overwriting MANIFEST.json
        corrupt_b = self.tmp / "corrupt-manifest"
        corrupt_b.mkdir()
        (corrupt_b / "MANIFEST.json").write_text("{broken json", encoding="utf-8")
        r_cm = self._run_core(["verify", "--out", str(corrupt_b)])
        self.assertEqual(r_cm.returncode, 1)
        self.assertEqual((corrupt_b / "MANIFEST.json").read_text(encoding="utf-8"), "{broken json")

    def test_pack_zip_layout_lf_posix_mode_and_self_zip_guard(self) -> None:
        """AC-6: pack wraps under tstack-brief/, normalizes LF + 0755, excludes __pycache__, blocks self-zip."""
        bad_zip = BRIEF_ROOT / "self.zip"
        r_bad = self._run_core(["pack", "--out", str(bad_zip)])
        self.assertEqual(r_bad.returncode, 2, r_bad.stdout + r_bad.stderr)
        self.assertFalse(bad_zip.exists())

        # Copy BRIEF_ROOT to self.tmp so __pycache__ test never mutates the repo working tree
        skill_copy = self.tmp / "skill-copy"
        shutil.copytree(BRIEF_ROOT, skill_copy)
        pycache_dir = skill_copy / "scripts" / "__pycache__"
        pycache_dir.mkdir(exist_ok=True)
        (pycache_dir / "junk.pyc").write_bytes(b"pyc")
        out_dir = self.tmp / "dist"
        out_dir.mkdir()
        r_ok = _run([sys.executable, str(skill_copy / "scripts" / "t-brief-core.py"), "pack", "--out", str(out_dir), "--json"], cwd=self.tmp)
        self.assertEqual(r_ok.returncode, 0, r_ok.stdout + r_ok.stderr)
        payload = json.loads(r_ok.stdout)
        zip_path = Path(payload["zip_path"])
        self.assertTrue(zip_path.is_file())
        self.assertEqual(len(payload["sha256"]), 64)

        with zipfile.ZipFile(zip_path, "r") as zf:
            names = zf.namelist()
            self.assertTrue(all(n.startswith("tstack-brief/") for n in names), names)
            for req_entry in (
                "tstack-brief/SKILL.md",
                "tstack-brief/README.md",
                "tstack-brief/references/brief-template.md",
                "tstack-brief/scripts/t-brief-core.py",
                "tstack-brief/scripts/t-brief.ps1",
                "tstack-brief/scripts/t-brief.sh",
                "tstack-brief/agents/openai.yaml",
                "tstack-brief/assets/logo.svg",
                "tstack-brief/assets/logo.png",
            ):
                self.assertIn(req_entry, names)
            self.assertFalse(any("__pycache__" in n or n.endswith(".pyc") for n in names), names)
            py_info = zf.getinfo("tstack-brief/scripts/t-brief-core.py")
            self.assertEqual(py_info.create_system, 3)
            self.assertEqual((py_info.external_attr >> 16) & 0o777, 0o755)
            self.assertNotIn(b"\r\n", zf.read(py_info))


class TestTBriefWrappers(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-brief-wrap-"))

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def test_ps1_and_sh_wrappers_and_standalone_unzipped_collect(self) -> None:
        """AC-1 & AC-6: t-brief.ps1 and t-brief.sh parity + standalone unzipped execution outside TSTACK."""
        ps1 = BRIEF_SCRIPTS / "t-brief.ps1"
        sh = BRIEF_SCRIPTS / "t-brief.sh"
        self.assertTrue(ps1.is_file(), f"Missing PowerShell wrapper: {ps1}")
        self.assertTrue(sh.is_file(), f"Missing Bash wrapper: {sh}")

        repo = self.tmp / "ext-repo"
        _init_sample_repo(repo, commit=True)

        # Pack via wrapper
        zip_out = self.tmp / "portable.zip"
        if IS_WINDOWS:
            r_pack = _run(
                ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps1), "-Action", "pack", "-Out", str(zip_out)],
                cwd=self.tmp,
            )
            self.assertEqual(r_pack.returncode, 0, r_pack.stdout + r_pack.stderr)
        else:
            r_pack = _run(["bash", str(sh), "pack", "--out", str(zip_out)], cwd=self.tmp)
            self.assertEqual(r_pack.returncode, 0, r_pack.stdout + r_pack.stderr)

        self.assertTrue(zip_out.is_file())
        with zipfile.ZipFile(zip_out, "r") as zf:
            sh_info = zf.getinfo("tstack-brief/scripts/t-brief.sh")
            self.assertEqual(sh_info.create_system, 3)
            self.assertEqual((sh_info.external_attr >> 16) & 0o777, 0o755)
            self.assertNotIn(b"\r\n", zf.read(sh_info))
            unzipped = self.tmp / "standalone-unzip"
            zf.extractall(unzipped)

        standalone_root = unzipped / "tstack-brief"
        standalone_ps1 = standalone_root / "scripts" / "t-brief.ps1"
        standalone_sh = standalone_root / "scripts" / "t-brief.sh"

        if IS_WINDOWS:
            out_ps = self.tmp / "bundle-ps1"
            r_ps = _run(
                [
                    "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(standalone_ps1),
                    "-Action", "collect", "-RepoPath", str(repo), "-Level", "L2", "-Out", str(out_ps), "-NoGraphify", "-Json",
                ],
                cwd=self.tmp,
            )
            self.assertEqual(r_ps.returncode, 0, r_ps.stdout + r_ps.stderr)
            ps_json = json.loads(r_ps.stdout)
            self.assertEqual(ps_json["audit_verdict"], "PASS")
            self.assertEqual(sorted(ps_json["files"]), ["GRAPH_REPORT.md", "MANIFEST.json", "STUDY.md"])

            r_vp = _run(
                [
                    "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(standalone_ps1),
                    "-Action", "verify", "-Out", str(out_ps), "-Json",
                ],
                cwd=self.tmp,
            )
            self.assertEqual(r_vp.returncode, 0, r_vp.stdout + r_vp.stderr)
            self.assertEqual(json.loads(r_vp.stdout)["audit_verdict"], "PASS")

        bash_bin = Path(r"C:\Program Files\Git\bin\bash.exe") if IS_WINDOWS else Path("/bin/bash")
        if bash_bin.is_file():
            out_sh = self.tmp / "bundle-sh"
            r_sh = _run(
                [
                    str(bash_bin), str(standalone_sh),
                    "collect", "--repo", str(repo), "--level", "L2", "--out", str(out_sh), "--no-graphify", "--json",
                ],
                cwd=self.tmp,
            )
            self.assertEqual(r_sh.returncode, 0, r_sh.stdout + r_sh.stderr)
            sh_json = json.loads(r_sh.stdout)
            self.assertEqual(sh_json["audit_verdict"], "PASS")
            self.assertEqual(sorted(sh_json["files"]), ["GRAPH_REPORT.md", "MANIFEST.json", "STUDY.md"])

            r_vs = _run(
                [str(bash_bin), str(standalone_sh), "verify", "--out", str(out_sh), "--json"],
                cwd=self.tmp,
            )
            self.assertEqual(r_vs.returncode, 0, r_vs.stdout + r_vs.stderr)
            self.assertEqual(json.loads(r_vs.stdout)["audit_verdict"], "PASS")


class TestEvalSuiteRegistration(unittest.TestCase):
    def test_run_evals_registers_brief_01(self) -> None:
        """AC-7: evals/run_evals.py exposes det_brief_bundle and wires BRIEF-01."""
        src = (REPO_ROOT / "evals" / "run_evals.py").read_text(encoding="utf-8")
        self.assertIn("def det_brief_bundle(", src)
        self.assertIn('("BRIEF-01", det_brief_bundle)', src)


if __name__ == "__main__":
    unittest.main()
