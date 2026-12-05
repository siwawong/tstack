#!/usr/bin/env python3
"""Deterministic unit & integration tests for skills/tstack/scripts/t-smoke*."""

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

REPO_ROOT = Path(__file__).resolve().parent.parent
TSTACK_SCRIPTS = REPO_ROOT / "skills" / "tstack" / "scripts"
SMOKE_CORE = TSTACK_SCRIPTS / "t-smoke-core.py"
SMOKE_PS1 = TSTACK_SCRIPTS / "t-smoke.ps1"
SMOKE_SH = TSTACK_SCRIPTS / "t-smoke.sh"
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


def _run(
    args: list[str],
    cwd: Path,
    env: dict[str, str] | None = None,
    timeout: int = 60,
) -> subprocess.CompletedProcess[str]:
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


def _init_git_repo_with_pr_branch(repo_dir: Path) -> None:
    repo_dir.mkdir(parents=True, exist_ok=True)
    _run(["git", "init", "-b", "main"], cwd=repo_dir)
    _run(["git", "config", "user.name", "Smoke Test"], cwd=repo_dir)
    _run(["git", "config", "user.email", "smoke@test.local"], cwd=repo_dir)
    (repo_dir / "src" / "routes").mkdir(parents=True, exist_ok=True)
    (repo_dir / "src" / "routes" / "health.py").write_text("STATUS = 'ok'\n", encoding="utf-8")
    (repo_dir / "package.json").write_text(
        json.dumps({"name": "demo-app", "scripts": {"test:smoke": f'"{sys.executable}" -c "print(\'SMOKE_OK\')"'}}),
        encoding="utf-8",
    )
    _run(["git", "add", "."], cwd=repo_dir)
    _run(["git", "commit", "-m", "chore: initial"], cwd=repo_dir)

    _run(["git", "checkout", "-b", "feat/smoke-demo"], cwd=repo_dir)
    (repo_dir / "src" / "routes" / "orders.py").write_text("def list_orders(): return []\n", encoding="utf-8")
    _run(["git", "add", "."], cwd=repo_dir)
    _run(["git", "commit", "-m", "feat: add orders route"], cwd=repo_dir)


class _MockSmokeHandler(http.server.BaseHTTPRequestHandler):
    expected_token = "secret_smoke_token_abc123"
    flaky_attempts = 0

    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/health":
            payload = json.dumps({"status": "healthy", "version": "1.2.3"}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path == "/secure":
            auth = self.headers.get("Authorization", "")
            if auth == f"Bearer {self.expected_token}":
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b'{"authorized": true}')
            else:
                self.send_response(401)
                self.end_headers()
                self.wfile.write(b'{"error": "unauthorized"}')
            return
        if self.path == "/flaky":
            _MockSmokeHandler.flaky_attempts += 1
            if _MockSmokeHandler.flaky_attempts == 1:
                self.send_response(503)
                self.end_headers()
                self.wfile.write(b"warming up")
            else:
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"ready")
            return
        self.send_response(404)
        self.end_headers()
        self.wfile.write(b"not found")


class TestTSmokeCore(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="tstack-smoke-test-"))

    def tearDown(self) -> None:
        _safe_rmtree(self.tmp)

    def _run_core(
        self,
        args: list[str],
        cwd: Path | None = None,
        env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        self.assertTrue(SMOKE_CORE.is_file(), f"Missing core script: {SMOKE_CORE}")
        return _run([sys.executable, str(SMOKE_CORE), *args], cwd=cwd or self.tmp, env=env)

    def test_plan_is_readonly_and_detects_changed_files_and_package_smoke(self) -> None:
        repo = self.tmp / "repo-plan"
        _init_git_repo_with_pr_branch(repo)

        res = self._run_core(["plan", "--repo", str(repo), "--json"])
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["status"], "PENDING_CONFIRMATION")
        self.assertEqual(data["mode"], "post-pr")
        self.assertIn("src/routes/orders.py", data["changedFiles"])
        self.assertIn("api", data["impactAreas"])
        self.assertEqual(data["totalChecks"], 1)
        self.assertIn("test:smoke", data["commands"][0]["cmd"])

    def test_run_fails_closed_without_yes_and_executes_with_yes_and_clean_git_status(self) -> None:
        repo = self.tmp / "repo-confirm"
        _init_git_repo_with_pr_branch(repo)
        marker = repo / "ran.txt"
        cmd = f'"{sys.executable}" -c "import os, pathlib; pathlib.Path(r\'{marker}\').write_text(os.environ.get(\'SMOKE_MODE\', \'\'))"'

        # 1. Fail-closed without --yes (non-TTY)
        blocked = self._run_core(["run", "--repo", str(repo), "--cmd", cmd, "--json"])
        self.assertEqual(blocked.returncode, 2, blocked.stdout + blocked.stderr)
        blocked_json = json.loads(blocked.stdout)
        self.assertEqual(blocked_json["status"], "CONFIRMATION_REQUIRED")
        self.assertFalse(marker.exists(), "Command must NOT run before confirmation")

        # 2. Executes after explicit --yes
        ok = self._run_core(["run", "--repo", str(repo), "--cmd", cmd, "--yes", "--json"])
        self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
        ok_json = json.loads(ok.stdout)
        self.assertEqual(ok_json["status"], "PASS")
        self.assertTrue(marker.exists())
        self.assertEqual(marker.read_text(encoding="utf-8"), "post-pr")
        self.assertTrue(Path(ok_json["reportPath"]).is_file())

        # Remove marker and confirm .tstack/evidence report does NOT pollute git status
        marker.unlink()
        st = _run(["git", "status", "--porcelain"], cwd=repo)
        self.assertEqual(st.stdout.strip(), "", f"Unexpected dirty git status: {st.stdout}")

    def test_post_merge_detects_merged_commit_files(self) -> None:
        repo = self.tmp / "repo-merge"
        _init_git_repo_with_pr_branch(repo)
        _run(["git", "checkout", "main"], cwd=repo)
        _run(["git", "merge", "--no-ff", "feat/smoke-demo", "-m", "Merge PR #42"], cwd=repo)

        res = self._run_core(["plan", "--repo", str(repo), "--json"])
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["mode"], "post-merge")
        self.assertIn("src/routes/orders.py", data["changedFiles"])

    def test_post_deploy_http_auth_retry_and_secret_redaction(self) -> None:
        repo = self.tmp / "repo-deploy"
        _init_git_repo_with_pr_branch(repo)
        _MockSmokeHandler.flaky_attempts = 0
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _MockSmokeHandler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            base_url = f"http://127.0.0.1:{port}"
            # 1. Health + JSON key check
            r1 = self._run_core([
                "run", "--repo", str(repo), "--mode", "post-deploy",
                "--url", base_url, "--paths", "/health",
                "--expect-json-key", "status", "--yes", "--json",
            ])
            self.assertEqual(r1.returncode, 0, r1.stdout + r1.stderr)
            d1 = json.loads(r1.stdout)
            self.assertEqual(d1["status"], "PASS")

            # 2. Auth via env var — succeeds and NEVER leaks raw token into output or report
            r2 = self._run_core(
                [
                    "run", "--repo", str(repo), "--mode", "post-deploy",
                    "--url", base_url, "--paths", "/secure",
                    "--auth-env", "TEST_SMOKE_TOKEN", "--yes", "--json",
                ],
                env={"TEST_SMOKE_TOKEN": _MockSmokeHandler.expected_token},
            )
            self.assertEqual(r2.returncode, 0, r2.stdout + r2.stderr)
            self.assertNotIn(_MockSmokeHandler.expected_token, r2.stdout)
            report_text = Path(json.loads(r2.stdout)["reportPath"]).read_text(encoding="utf-8")
            self.assertNotIn(_MockSmokeHandler.expected_token, report_text)

            # 3. Retry recovery on 503 -> 200
            r3 = self._run_core([
                "run", "--repo", str(repo), "--mode", "post-deploy",
                "--url", base_url, "--paths", "/flaky",
                "--retries", "2", "--yes", "--json",
            ])
            self.assertEqual(r3.returncode, 0, r3.stdout + r3.stderr)
            self.assertEqual(json.loads(r3.stdout)["status"], "PASS")

            # 4. Mutating HTTP method blocked by default on post-deploy
            r4 = self._run_core([
                "run", "--repo", str(repo), "--mode", "post-deploy",
                "--url", base_url, "--paths", "/health",
                "--method", "POST", "--yes", "--json",
            ])
            self.assertEqual(r4.returncode, 2, r4.stdout + r4.stderr)
            self.assertEqual(json.loads(r4.stdout)["status"], "BLOCKED_MUTATION")
        finally:
            server.shutdown()
            server.server_close()

    def test_production_target_requires_double_confirmation(self) -> None:
        repo = self.tmp / "repo-prod"
        _init_git_repo_with_pr_branch(repo)

        # --yes alone on prod URL MUST fail closed with PROD_CONFIRMATION_REQUIRED
        res = self._run_core([
            "run", "--repo", str(repo), "--mode", "post-deploy",
            "--env", "prod", "--url", "https://api.example.com",
            "--paths", "/health", "--yes", "--json",
        ])
        self.assertEqual(res.returncode, 2, res.stdout + res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["status"], "PROD_CONFIRMATION_REQUIRED")

    def test_init_scaffolds_config_and_refuses_overwrite_without_force(self) -> None:
        repo = self.tmp / "repo-init"
        _init_git_repo_with_pr_branch(repo)

        r1 = self._run_core(["init", "--repo", str(repo), "--json"])
        self.assertEqual(r1.returncode, 0, r1.stdout + r1.stderr)
        cfg_path = Path(json.loads(r1.stdout)["configPath"])
        self.assertTrue(cfg_path.is_file())

        r2 = self._run_core(["init", "--repo", str(repo)])
        self.assertEqual(r2.returncode, 2)

        r3 = self._run_core(["init", "--repo", str(repo), "--force"])
        self.assertEqual(r3.returncode, 0)

    @unittest.skipUnless(IS_WINDOWS, "PowerShell wrapper test runs on Windows")
    def test_ps1_wrapper_plan_and_fail_closed_run(self) -> None:
        repo = self.tmp / "repo-ps1"
        _init_git_repo_with_pr_branch(repo)
        r_plan = _run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(SMOKE_PS1), "-Action", "plan", "-RepoPath", str(repo), "-Json"],
            cwd=repo,
        )
        self.assertEqual(r_plan.returncode, 0, r_plan.stdout + r_plan.stderr)
        self.assertEqual(json.loads(r_plan.stdout)["status"], "PENDING_CONFIRMATION")

        r_run = _run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(SMOKE_PS1), "-Action", "run", "-RepoPath", str(repo), "-Json"],
            cwd=repo,
        )
        self.assertEqual(r_run.returncode, 2, r_run.stdout + r_run.stderr)
        self.assertEqual(json.loads(r_run.stdout)["status"], "CONFIRMATION_REQUIRED")


if __name__ == "__main__":
    unittest.main()
