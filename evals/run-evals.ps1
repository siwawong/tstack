param(
    [ValidateSet("deterministic", "agent")]
    [string]$Mode = "deterministic",

    [ValidateSet("local-scripts", "agy", "claude", "codex", "openai-compat")]
    [string]$Runner = "local-scripts",

    [string]$Model = "",
    [string]$Scenarios = "all",
    [string]$ApiBase = "",
    [string]$ApiKey = "",
    [int]$TimeoutSeconds = 180,
    [switch]$NoReport
)

$ErrorActionPreference = "Stop"

$pyScript = Join-Path $PSScriptRoot "run_evals.py"
if (-not (Test-Path -LiteralPath $pyScript)) {
    Write-Host "[ERROR] Eval runner not found: '$pyScript'" -ForegroundColor Red
    exit 1
}

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] Python 3 is required to run tstack evals." -ForegroundColor Red
    exit 1
}

$pyArgs = @($pyScript, "--mode", $Mode, "--runner", $Runner, "--scenarios", $Scenarios, "--timeout", "$TimeoutSeconds")
if ($Model)   { $pyArgs += @("--model", $Model) }
if ($ApiBase) { $pyArgs += @("--api-base", $ApiBase) }
if ($ApiKey)  { $pyArgs += @("--api-key", $ApiKey) }
if ($NoReport) { $pyArgs += "--no-report" }

& python @pyArgs
exit $LASTEXITCODE
