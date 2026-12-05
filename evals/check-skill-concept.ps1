param(
    [switch]$Changed,
    [string]$Base = "",
    [string[]]$Target = @(),
    [switch]$All,
    [string]$RepoRoot = "",
    [switch]$Strict,
    [switch]$SkipSkillCheck,
    [switch]$Json,
    [switch]$NoColor,

    # Layer 2 (--semantic) options
    [switch]$Semantic,
    [ValidateSet("agy", "claude", "codex", "openai-compat")]
    [string]$Runner = "agy",
    [string]$Model = "",
    [string]$ApiBase = "",
    [string]$ApiKey = "",
    [int]$TimeoutSeconds = 120,
    [string]$Charter = "",
    [switch]$ForceSemantic,
    [switch]$FailOnDrift,
    [switch]$StrictSemantic,
    [ValidateSet("none", "jev")]
    [string]$Judge = "none",
    [string]$JevApiUrl = "",
    [string]$JevThreshold = "",
    [string]$ReportDir = "",
    [switch]$NoReport
)

$ErrorActionPreference = "Stop"

$pyScript = Join-Path $PSScriptRoot "check_skill_concept.py"
if (-not (Test-Path -LiteralPath $pyScript)) {
    Write-Host "[ERROR] Concept checker not found: '$pyScript'" -ForegroundColor Red
    exit 1
}

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] Python 3 is required to run tstack skill concept check." -ForegroundColor Red
    exit 1
}

$pyArgs = @($pyScript)
if ($Changed)        { $pyArgs += "--changed" }
if ($Base)           { $pyArgs += @("--base", $Base) }
foreach ($t in $Target) {
    if ($t)          { $pyArgs += @("--target", $t) }
}
if ($All)            { $pyArgs += "--all" }
if ($RepoRoot)       { $pyArgs += @("--repo-root", $RepoRoot) }
if ($Strict)         { $pyArgs += "--strict" }
if ($SkipSkillCheck) { $pyArgs += "--skip-skill-check" }
if ($Json)           { $pyArgs += "--json" }
if ($NoColor)        { $pyArgs += "--no-color" }

if ($Semantic) {
    $pyArgs += @("--semantic", "--runner", $Runner, "--timeout", "$TimeoutSeconds", "--judge", $Judge)
    if ($Model)          { $pyArgs += @("--model", $Model) }
    if ($ApiBase)        { $pyArgs += @("--api-base", $ApiBase) }
    if ($ApiKey)         { $pyArgs += @("--api-key", $ApiKey) }
    if ($Charter)        { $pyArgs += @("--charter", $Charter) }
    if ($ForceSemantic)  { $pyArgs += "--force-semantic" }
    if ($FailOnDrift)    { $pyArgs += "--fail-on-drift" }
    if ($StrictSemantic) { $pyArgs += "--strict-semantic" }
    if ($JevApiUrl)      { $pyArgs += @("--jev-api-url", $JevApiUrl) }
    if ($JevThreshold)   { $pyArgs += @("--jev-threshold", $JevThreshold) }
    if ($ReportDir)      { $pyArgs += @("--report-dir", $ReportDir) }
    if ($NoReport)       { $pyArgs += "--no-report" }
}

& python @pyArgs
exit $LASTEXITCODE
