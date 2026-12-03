param(
    [string[]]$RepoPath = @("."),
    [switch]$CheckOnly,
    [switch]$Force,
    [switch]$NoCluster
)

$ErrorActionPreference = "Stop"

# Support comma-separated paths in a single argument as well as array args
$expandedRepos = @()
foreach ($rp in $RepoPath) {
    foreach ($part in ($rp -split ',')) {
        $trimmed = $part.Trim()
        if ($trimmed) { $expandedRepos += $trimmed }
    }
}
if ($expandedRepos.Count -eq 0) { $expandedRepos = @(".") }

function Invoke-ExecCapture {
    param(
        [string]$Exe,
        [string[]]$ExecArgs
    )
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $global:LASTEXITCODE = 0
        $out = @(& $Exe @ExecArgs 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
        return @{ Output = $out; ExitCode = $code }
    } finally {
        $ErrorActionPreference = $prevPref
    }
}

function Find-GraphifyBin {
    $cmd = Get-Command graphify -ErrorAction SilentlyContinue
    if ($cmd) { return @{ Bin = $cmd.Source; Status = "INSTALLED" } }

    $localBin = "$env:USERPROFILE\.local\bin\graphify.exe"
    if (Test-Path -LiteralPath $localBin) { return @{ Bin = $localBin; Status = "INSTALLED (Unlinked)" } }

    return @{ Bin = $null; Status = "MISSING" }
}

function Resolve-MainRepoTarget {
    param([string]$InputPath)

    if (-not (Test-Path -LiteralPath $InputPath)) {
        return $null
    }
    $resolved = (Resolve-Path -LiteralPath $InputPath).Path
    if (Test-Path -LiteralPath $resolved -PathType Leaf) {
        $resolved = Split-Path -Parent $resolved
    }

    Push-Location $resolved
    try {
        $gitCheck = Invoke-ExecCapture -Exe "git" -ExecArgs @("rev-parse", "--is-inside-work-tree")
        if ($gitCheck.ExitCode -ne 0) {
            return @{
                Root       = $resolved
                Name       = (Split-Path -Leaf $resolved)
                IsGit      = $false
                GitCommon  = $null
                FromWt     = $false
                HeadSha    = ""
                HeadEpoch  = 0
            }
        }

        $topRaw = (Invoke-ExecCapture -Exe "git" -ExecArgs @("rev-parse", "--show-toplevel")).Output[0].Trim()
        $topDir = (Resolve-Path -LiteralPath $topRaw).Path
        $gitDirRaw = (Invoke-ExecCapture -Exe "git" -ExecArgs @("rev-parse", "--git-dir")).Output[0].Trim()
        $commonRaw = (Invoke-ExecCapture -Exe "git" -ExecArgs @("rev-parse", "--git-common-dir")).Output[0].Trim()
        $gitDir = (Resolve-Path -LiteralPath $gitDirRaw).Path
        $commonDir = (Resolve-Path -LiteralPath $commonRaw).Path

        $mainRoot = $topDir
        $fromWt = $false
        if ($gitDir -ne $commonDir) {
            if ((Split-Path -Leaf $commonDir) -eq ".git") {
                $mainRoot = Split-Path -Parent $commonDir
                $fromWt = $true
            }
        }

        $headRes = Invoke-ExecCapture -Exe "git" -ExecArgs @("-C", $mainRoot, "rev-parse", "HEAD")
        $headSha = if ($headRes.ExitCode -eq 0 -and $headRes.Output.Count -gt 0) { $headRes.Output[0].Trim() } else { "" }

        $epochRes = Invoke-ExecCapture -Exe "git" -ExecArgs @("-C", $mainRoot, "log", "-1", "--format=%ct")
        $headEpoch = 0
        if ($epochRes.ExitCode -eq 0 -and $epochRes.Output.Count -gt 0) {
            [long]::TryParse($epochRes.Output[0].Trim(), [ref]$headEpoch) | Out-Null
        }

        return @{
            Root       = $mainRoot
            Name       = (Split-Path -Leaf $mainRoot)
            IsGit      = $true
            GitCommon  = $commonDir
            FromWt     = $fromWt
            HeadSha    = $headSha
            HeadEpoch  = $headEpoch
        }
    } finally {
        Pop-Location
    }
}

function Get-GraphFreshness {
    param([hashtable]$Target)

    $outDir = Join-Path $Target.Root "graphify-out"
    $graphJson = Join-Path $outDir "graph.json"
    $revFile = Join-Path $outDir ".tstack_graph_rev"

    if (-not (Test-Path -LiteralPath $graphJson)) {
        return @{ State = "MISSING"; Reason = "graphify-out/graph.json not found" }
    }

    $graphMtimeUtc = (Get-Item -LiteralPath $graphJson).LastWriteTimeUtc
    $graphEpoch = [DateTimeOffset]::new($graphMtimeUtc).ToUnixTimeSeconds()

    if ($Target.IsGit) {
        if (-not [string]::IsNullOrWhiteSpace($Target.HeadSha)) {
            if (Test-Path -LiteralPath $revFile) {
                $savedSha = (Get-Content -LiteralPath $revFile -Raw -ErrorAction SilentlyContinue).Trim()
                if ($savedSha -and ($savedSha -ne $Target.HeadSha)) {
                    return @{ State = "STALE"; Reason = "HEAD moved since last AST sync" }
                }
            } elseif ($Target.HeadEpoch -gt ($graphEpoch + 2)) {
                return @{ State = "STALE"; Reason = "latest commit is newer than graph.json" }
            }
        }

        $codeExtRegex = '\.(py|ts|tsx|js|jsx|mjs|cjs|cs|go|rs|java|kt|kts|rb|php|c|h|cpp|cc|cxx|hpp|swift|scala|lua)$'
        $stRes = Invoke-ExecCapture -Exe "git" -ExecArgs @("-C", $Target.Root, "status", "--porcelain")
        if ($stRes.ExitCode -eq 0) {
            foreach ($line in $stRes.Output) {
                if ([string]::IsNullOrWhiteSpace($line) -or $line.Length -lt 4) { continue }
                $rel = $line.Substring(3).Trim()
                if ($rel -match ' -> ') { $rel = ($rel -split ' -> ')[-1].Trim() }
                $rel = $rel.Trim('"')
                if ($rel -match '^graphify-out(/|\\)') { continue }
                if ($rel -notmatch $codeExtRegex) { continue }
                $full = Join-Path $Target.Root $rel
                if (-not (Test-Path -LiteralPath $full)) {
                    return @{ State = "STALE"; Reason = "working tree deleted code file ($rel)" }
                }
                $fEpoch = [DateTimeOffset]::new((Get-Item -LiteralPath $full).LastWriteTimeUtc).ToUnixTimeSeconds()
                if ($fEpoch -gt $graphEpoch) {
                    return @{ State = "STALE"; Reason = "working tree code modified ($rel)" }
                }
            }
        }
    }

    return @{ State = "FRESH"; Reason = "up-to-date" }
}

function Ensure-GraphifyIgnored {
    param(
        [hashtable]$Target,
        [bool]$ReadOnly
    )
    if (-not $Target.IsGit) {
        return "N/A (non-git directory)"
    }

    $chk = Invoke-ExecCapture -Exe "git" -ExecArgs @("-C", $Target.Root, "check-ignore", "-q", "graphify-out")
    if ($chk.ExitCode -eq 0) {
        return "Ignored"
    }

    if ($ReadOnly) {
        return "NOT IGNORED (will auto-exclude via .git/info/exclude on sync)"
    }

    $excludeFile = Join-Path $Target.GitCommon "info\exclude"
    $excludeDir = Split-Path -Parent $excludeFile
    if (-not (Test-Path -LiteralPath $excludeDir)) {
        New-Item -ItemType Directory -Path $excludeDir -Force | Out-Null
    }
    $existing = if (Test-Path -LiteralPath $excludeFile) { Get-Content -LiteralPath $excludeFile -Raw } else { "" }
    if ($existing -notmatch '(?m)^graphify-out/?$') {
        Add-Content -LiteralPath $excludeFile -Value "`ngraphify-out/"
    }
    return "Auto-excluded (.git/info/exclude)"
}

$gInfo = Find-GraphifyBin
$hadHardError = $false

foreach ($rp in $expandedRepos) {
    $target = Resolve-MainRepoTarget -InputPath $rp
    if ($null -eq $target) {
        Write-Host "[ERROR] RepoPath not found: '$rp'" -ForegroundColor Red
        $hadHardError = $true
        continue
    }

    $fresh = Get-GraphFreshness -Target $target
    $ignoreStatus = Ensure-GraphifyIgnored -Target $target -ReadOnly ([bool]$CheckOnly)
    $modeLabel = if ($CheckOnly) { "CHECK-ONLY" } elseif ($Force) { "SYNC-FORCE" } else { "AUTO-SYNC" }
    $wtNote = if ($target.FromWt) { " (resolved from worktree -> main root)" } else { "" }

    Write-Host ("=== TSTACK GRAPHIFY ({0} | {1}) ===" -f $target.Name, $modeLabel) -ForegroundColor Cyan
    Write-Host ("Repo     : {0}{1}" -f $target.Root, $wtNote)
    Write-Host ("Tool     : {0}" -f $gInfo.Status)
    Write-Host ("GitIgnore: {0}" -f $ignoreStatus)

    if ($CheckOnly) {
        $color = if ($fresh.State -eq "FRESH") { "Green" } else { "Yellow" }
        Write-Host ("Graph    : {0} ({1})" -f $fresh.State, $fresh.Reason) -ForegroundColor $color
        if ($fresh.State -ne "FRESH") {
            Write-Host "Hint     : Run scripts/t-graph.ps1 (auto-run in Phase 1 Step 0 & Phase 4 local merge)" -ForegroundColor DarkGray
        }
        continue
    }

    if (-not $gInfo.Bin) {
        Write-Host ("Graph    : {0} ({1})" -f $fresh.State, $fresh.Reason) -ForegroundColor Yellow
        Write-Host "Result   : FALLBACK (graphify binary missing; use targeted rg / symbol search)" -ForegroundColor Yellow
        continue
    }

    if ($fresh.State -eq "FRESH" -and -not $Force) {
        Write-Host "Graph    : FRESH (up-to-date)" -ForegroundColor Green
        Write-Host "Result   : PASS (skipped rebuild)" -ForegroundColor Green
        continue
    }

    $updateArgs = @("update", ".")
    if ($Force) { $updateArgs += "--force" }
    if ($NoCluster) { $updateArgs += "--no-cluster" }

    $prevNoTips = $env:GRAPHIFY_NO_TIPS
    $env:GRAPHIFY_NO_TIPS = "1"
    Push-Location $target.Root
    try {
        $res = Invoke-ExecCapture -Exe $gInfo.Bin -ExecArgs $updateArgs
    } finally {
        Pop-Location
        if ($null -eq $prevNoTips) {
            Remove-Item Env:\GRAPHIFY_NO_TIPS -ErrorAction SilentlyContinue
        } else {
            $env:GRAPHIFY_NO_TIPS = $prevNoTips
        }
    }

    $joined = ($res.Output -join "`n")
    $graphJsonPath = Join-Path $target.Root "graphify-out\graph.json"

    if ($res.ExitCode -eq 0 -and (Test-Path -LiteralPath $graphJsonPath)) {
        if ($target.IsGit -and -not [string]::IsNullOrWhiteSpace($target.HeadSha)) {
            $revPath = Join-Path $target.Root "graphify-out\.tstack_graph_rev"
            Set-Content -LiteralPath $revPath -Value $target.HeadSha -Encoding UTF8 -NoNewline
        }
        $summaryLine = ($res.Output | Where-Object { $_ -match 'Rebuilt:' } | Select-Object -Last 1)
        if (-not $summaryLine) { $summaryLine = "AST code graph updated" }
        Write-Host ("Graph    : UPDATED ({0})" -f $summaryLine.Trim()) -ForegroundColor Green
        Write-Host "Result   : PASS (0 LLM tokens — AST only)" -ForegroundColor Green
    } elseif ($joined -match '(?i)(no code files|nothing to update|graph is empty)') {
        Write-Host "Graph    : SKIPPED (no AST-supported code files to index)" -ForegroundColor Yellow
        Write-Host "Result   : FALLBACK (use targeted rg / symbol search)" -ForegroundColor Yellow
    } else {
        Write-Host ("Graph    : WARN (graphify update exited {0})" -f $res.ExitCode) -ForegroundColor Yellow
        $res.Output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 6 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkYellow }
        Write-Host "Result   : FALLBACK (proceed with targeted rg / symbol search; retry with -Force if files were deleted)" -ForegroundColor Yellow
    }
}

if ($hadHardError) { exit 1 }
exit 0
