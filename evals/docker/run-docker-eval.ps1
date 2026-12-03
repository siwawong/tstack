param(
    [ValidateSet("bare", "full")]
    [string]$Profile = "bare",

    [ValidateSet("deterministic", "agent")]
    [string]$Mode = "deterministic",

    [ValidateSet("local-scripts", "agy", "claude", "codex", "all")]
    [string]$Runner = "local-scripts",

    [string]$Clis = "",
    [string]$Model = "",
    [string]$Scenarios = "all",
    [int]$TimeoutSeconds = 180,

    [ValidateSet("global", "workspace")]
    [string]$Scope = "global",

    [string]$EnvFile = "",
    [switch]$UseAuthVolume,
    [string]$AuthVolume = "tstack-eval-auth",

    [ValidateSet("", "agy", "claude", "codex")]
    [string]$Login = "",

    [switch]$Shell,
    [switch]$Rebuild,
    [switch]$WithWorktrunk,
    [switch]$NoReport
)

$ErrorActionPreference = "Stop"

# Detect container engine (docker preferred, podman fallback)
$Engine = $env:CONTAINER_ENGINE
if (-not $Engine) {
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        $Engine = "docker"
    } elseif (Get-Command podman -ErrorAction SilentlyContinue) {
        $Engine = "podman"
    } else {
        Write-Host "[ERROR] Neither 'docker' nor 'podman' was found in PATH." -ForegroundColor Red
        Write-Host "        Install Docker Desktop (WSL2 backend) or Podman Desktop first." -ForegroundColor Yellow
        exit 1
    }
}

$ScriptDir  = $PSScriptRoot
$RepoRoot   = (Resolve-Path (Join-Path $ScriptDir "..\..")).Path
$Dockerfile = Join-Path $ScriptDir "Dockerfile"
$ResultsDir = Join-Path $RepoRoot "evals\results"
New-Item -ItemType Directory -Force -Path $ResultsDir | Out-Null

if (-not $EnvFile) {
    $DefaultEnv = Join-Path $ScriptDir ".env.eval"
    if (Test-Path -LiteralPath $DefaultEnv) {
        $EnvFile = $DefaultEnv
    }
}

# Determine which CLIs to include in the Docker image build
if (-not $Clis) {
    if ($Login) {
        $Clis = $Login.ToLowerInvariant()
    } elseif ($Runner -in @("agy", "claude", "codex")) {
        $Clis = $Runner.ToLowerInvariant()
    } elseif ($Mode -eq "deterministic" -and -not $Shell) {
        $Clis = "none"
    } else {
        $Clis = "agy,claude,codex"
    }
} else {
    $Clis = $Clis.ToLowerInvariant()
}

$CliTag = $Clis -replace ",", "-"
$ImageTag = if ($Clis -eq "agy,claude,codex") {
    "tstack-eval:$Profile"
} else {
    "tstack-eval:$Profile-$CliTag"
}

$WorktrunkArg = if ($WithWorktrunk) { "1" } else { "0" }

function Ensure-Image {
    $exists = $false
    if (-not $Rebuild) {
        & $Engine image inspect $ImageTag *> $null
        if ($LASTEXITCODE -eq 0) { $exists = $true }
    }
    if (-not $exists) {
        Write-Host "=== Building Docker image: $ImageTag (target=$Profile, CLIS=$Clis) ===" -ForegroundColor Cyan
        & $Engine build `
            --target $Profile `
            --build-arg "CLIS=$Clis" `
            --build-arg "INSTALL_WORKTRUNK=$WorktrunkArg" `
            -t $ImageTag `
            -f $Dockerfile `
            $RepoRoot
        if ($LASTEXITCODE -ne 0) {
            throw "Docker build failed with exit code $LASTEXITCODE"
        }
    }
}

function Resolve-EnvKey([string]$KeyName) {
    if ($EnvFile -and (Test-Path -LiteralPath $EnvFile)) {
        foreach ($line in (Get-Content -LiteralPath $EnvFile)) {
            if ($line -match "^\s*$([regex]::Escape($KeyName))=(.*)$") {
                $val = $Matches[1].Trim().Trim('"').Trim("'")
                if ($val) { return $val }
            }
        }
    }
    return [Environment]::GetEnvironmentVariable($KeyName)
}

function Get-KeyArgs([string]$Target) {
    $argsList = @()
    if ($Target -in @("agy", "all")) {
        $v = Resolve-EnvKey "GEMINI_API_KEY"
        if ($v) { $argsList += @("-e", "GEMINI_API_KEY=$v") }
    }
    if ($Target -in @("claude", "all")) {
        $v = Resolve-EnvKey "ANTHROPIC_API_KEY"
        if ($v) { $argsList += @("-e", "ANTHROPIC_API_KEY=$v") }
    }
    if ($Target -in @("codex", "all")) {
        $v = Resolve-EnvKey "OPENAI_API_KEY"
        if ($v) { $argsList += @("-e", "OPENAI_API_KEY=$v") }
    }
    return $argsList
}

Ensure-Image

# 1. Interactive one-time login helper
if ($Login) {
    Write-Host "=== Interactive OAuth Login for '$Login' (stored in volume '$AuthVolume') ===" -ForegroundColor Cyan
    & $Engine run --rm -it -v "${AuthVolume}:/auth-store" $ImageTag --login $Login
    exit $LASTEXITCODE
}

# 2. Interactive clean sandbox shell
if ($Shell) {
    $runArgs = @(
        "run", "--rm", "-it",
        "-e", "TSTACK_RUNNER=$Runner",
        "-e", "TSTACK_INSTALL_SCOPE=$Scope"
    )
    $runArgs += (Get-KeyArgs $Runner)
    $runArgs += @("-v", "${RepoRoot}:/src:ro", "-v", "${ResultsDir}:/results")
    if ($UseAuthVolume) { $runArgs += @("-v", "${AuthVolume}:/auth-store:ro") }
    $runArgs += @($ImageTag, "--shell")
    & $Engine @runArgs
    exit $LASTEXITCODE
}

function Invoke-EvalContainer([string]$CurrentRunner, [string]$CurrentMode) {
    $runArgs = @(
        "run", "--rm",
        "-e", "TSTACK_RUNNER=$CurrentRunner",
        "-e", "TSTACK_INSTALL_SCOPE=$Scope"
    )
    $runArgs += (Get-KeyArgs $CurrentRunner)
    $runArgs += @("-v", "${RepoRoot}:/src:ro", "-v", "${ResultsDir}:/results")
    if ($UseAuthVolume) { $runArgs += @("-v", "${AuthVolume}:/auth-store:ro") }
    $runArgs += @(
        $ImageTag,
        "--mode", $CurrentMode,
        "--runner", $CurrentRunner,
        "--scenarios", $Scenarios,
        "--timeout", "$TimeoutSeconds",
        "--isolated"
    )
    if ($Model)    { $runArgs += @("--model", $Model) }
    if ($NoReport) { $runArgs += "--no-report" }

    Write-Host "=== Running Docker Eval (image=$ImageTag | mode=$CurrentMode | runner=$CurrentRunner | scenarios=$Scenarios) ===" -ForegroundColor Cyan
    & $Engine @runArgs
    return $LASTEXITCODE
}

if ($Mode -eq "deterministic") {
    exit (Invoke-EvalContainer "local-scripts" "deterministic")
}

if ($Runner -eq "local-scripts") {
    Write-Host "[ERROR] -Mode agent requires -Runner agy|claude|codex|all" -ForegroundColor Red
    exit 2
}

if ($Runner -eq "all") {
    $overall = 0
    foreach ($cli in @("agy", "claude", "codex")) {
        $rc = Invoke-EvalContainer $cli "agent"
        if ($rc -ne 0) { $overall = 1 }
    }
    exit $overall
} else {
    exit (Invoke-EvalContainer $Runner "agent")
}
