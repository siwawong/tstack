# Clean Docker Evaluation Harness (`t-stack`)

Runs `t-stack` skill tests inside **fresh ephemeral (`--rm`) Linux containers** with zero host config leakage (`~/.gemini`, `~/.claude`, `~/.codex`, `~/.agents`, MCP servers, or hooks).

Supports testing **any single CLI** (`agy`, `claude`, or `codex`) or **all 3 CLIs** on **Linux**, **macOS**, and **Windows**.

---

## 1. Setup Credentials (Pick One Mode)

### Mode A: API Keys (Recommended — Cleanest & CI-ready)
Copy the template and fill in **only** the key(s) for the CLI(s) you plan to test:

```bash
cp evals/docker/.env.eval.example evals/docker/.env.eval
```

`evals/docker/.env.eval` is git-ignored. Each container receives **only** the API key matching the active `--runner`.

### Mode B: OAuth Subscription Login (No API Billing)
Authenticate once into a dedicated Docker volume (the entrypoint copies **only** credential files into each fresh `$HOME`, never skills/settings/history):

```bash
# Linux / macOS
./evals/docker/run-docker-eval.sh --login agy
./evals/docker/run-docker-eval.sh --login claude
./evals/docker/run-docker-eval.sh --login codex
```

```powershell
# Windows (PowerShell)
.\evals\docker\run-docker-eval.ps1 -Login agy
```

Then pass `--use-auth-volume` (Linux/macOS) or `-UseAuthVolume` (Windows) when running tests.

---

## 2. Usage Examples

### Linux / macOS (`run-docker-eval.sh`)

```bash
chmod +x evals/docker/run-docker-eval.sh evals/docker/entrypoint.sh

# 1. Zero-token deterministic suite (install.sh + shell scripts + YAML schema)
./evals/docker/run-docker-eval.sh --profile bare --mode deterministic

# 2. Test ONLY AGY CLI (automatically builds lightweight agy-only image without Node.js)
./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner agy --scenarios P1-01,P1-03,P4-02

# 3. Test ONLY Claude CLI or ONLY Codex CLI
./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner claude --scenarios P1-01,P4-02
./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner codex  --scenarios P1-01,P4-02

# 4. Test ALL 3 CLIs (launches 3 separate fresh --rm containers)
./evals/docker/run-docker-eval.sh --profile bare --mode agent --runner all --scenarios all

# 5. Open an interactive clean sandbox shell with ONLY AGY installed
./evals/docker/run-docker-eval.sh --profile bare --runner agy --shell

# 6. Test with full toolset (uv + graphifyy + headroom-ai)
./evals/docker/run-docker-eval.sh --profile full --mode agent --runner agy --scenarios P0-02,P1-01
```

### Windows PowerShell (`run-docker-eval.ps1`)

```powershell
# 1. Zero-token deterministic suite
.\evals\docker\run-docker-eval.ps1 -Profile bare -Mode deterministic

# 2. Test ONLY AGY CLI
.\evals\docker\run-docker-eval.ps1 -Profile bare -Mode agent -Runner agy -Scenarios P1-01,P1-03,P4-02

# 3. Test ONLY Claude CLI or ONLY Codex CLI
.\evals\docker\run-docker-eval.ps1 -Profile bare -Mode agent -Runner claude -Scenarios P1-01,P4-02
.\evals\docker\run-docker-eval.ps1 -Profile bare -Mode agent -Runner codex  -Scenarios P1-01,P4-02

# 4. Test ALL 3 CLIs sequentially in separate --rm containers
.\evals\docker\run-docker-eval.ps1 -Profile bare -Mode agent -Runner all -Scenarios all

# 5. Open an interactive clean sandbox shell with ONLY AGY installed
.\evals\docker\run-docker-eval.ps1 -Profile bare -Runner agy -Shell
```

---

## 3. Reports & Cross-Platform Notes

- Scorecards (`.md` + `.json`) are written directly to `evals/results/` on your host.
- Windows-only scenarios (`setup_context.os == "windows-11"`, e.g. `P0-01` Windows Terminal `wt.exe` shadowing) are automatically marked `SKIPPED` when running inside Linux containers — run `.\evals\run-evals.ps1` on Windows to verify Windows-specific `.ps1` checks.
- Also works with **Podman** automatically if `docker` is not installed (or set `CONTAINER_ENGINE=podman`).
