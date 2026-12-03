param(
    [string]$Session = "",
    [ValidateSet("auto", "agy", "claude", "codex")]
    [string]$Harness = "auto",
    [ValidateSet("table", "json", "md")]
    [string]$Format = "table",
    [string]$Pricing = "",
    [ValidateSet("", "P0", "P1", "P2", "P3", "P4")]
    [string]$PhaseSummary = "",
    [switch]$NoSubagents,
    [string]$RepoPath = "."
)

$ErrorActionPreference = "Stop"

$coreScript = Join-Path $PSScriptRoot "t-usage-core.py"
if (-not (Test-Path -LiteralPath $coreScript)) {
    Write-Host "[ERROR] Missing core analyzer script: $coreScript" -ForegroundColor Red
    exit 2
}

$pyCmd = $null
$pyPrefixArgs = @()
foreach ($candidate in @("python", "python3", "py")) {
    $allFound = @(Get-Command $candidate -All -ErrorAction SilentlyContinue)
    foreach ($found in $allFound) {
        $src = $found.Source
        if ([string]::IsNullOrWhiteSpace($src) -or $src -match 'WindowsApps') { continue }
        $prefix = if ([System.IO.Path]::GetFileNameWithoutExtension($src).Equals("py", [System.StringComparison]::OrdinalIgnoreCase)) { @("-3") } else { @() }
        $pyCmd = $src
        $pyPrefixArgs = $prefix
        break
    }
    if (-not [string]::IsNullOrWhiteSpace($pyCmd)) { break }
}

if ([string]::IsNullOrWhiteSpace($pyCmd)) {
    Write-Host "[ERROR] Python 3.9+ is required to run t-usage.ps1." -ForegroundColor Red
    exit 2
}

$pyArgs = New-Object System.Collections.Generic.List[string]
foreach ($pa in $pyPrefixArgs) { $pyArgs.Add($pa) }
$pyArgs.Add($coreScript)
$pyArgs.Add("--harness")
$pyArgs.Add($Harness)
$pyArgs.Add("--format")
$pyArgs.Add($Format)
$pyArgs.Add("--cwd")
$pyArgs.Add($RepoPath)

if (-not [string]::IsNullOrWhiteSpace($Session)) {
    $pyArgs.Add("--session")
    $pyArgs.Add($Session)
}
if (-not [string]::IsNullOrWhiteSpace($Pricing)) {
    $pyArgs.Add("--pricing")
    $pyArgs.Add($Pricing)
}
if (-not [string]::IsNullOrWhiteSpace($PhaseSummary)) {
    $pyArgs.Add("--phase-summary")
    $pyArgs.Add($PhaseSummary)
}
if ($NoSubagents) {
    $pyArgs.Add("--no-subagents")
}

$ErrorActionPreference = "Continue"
& $pyCmd @pyArgs
exit $LASTEXITCODE
