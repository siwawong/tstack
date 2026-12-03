param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("init", "status", "done", "ruling", "minor", "review", "clean")]
    [string]$Action,
    [Parameter(Mandatory = $true)]
    [string]$PlanFile,
    [string]$RepoPath = ".",
    [int]$TaskNumber = 0,
    [string]$BaseSha = "",
    [string]$Summary = "",
    [string]$Note = ""
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $RepoPath)) {
    Write-Host "ERROR: Repository path not found: '$RepoPath'" -ForegroundColor Red
    exit 1
}

Push-Location $RepoPath
try {
    $null = git rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR: '$RepoPath' is not a Git repository." -ForegroundColor Red
        exit 1
    }

    $repoTop = (Resolve-Path (git rev-parse --show-toplevel)).Path
    $gitCommonDir = (Resolve-Path (git rev-parse --git-common-dir)).Path
    $gitDir = (Resolve-Path (git rev-parse --git-dir)).Path
    $superproject = (git rev-parse --show-superproject-working-tree 2>$null)
    $isLinkedWorktree = ($gitDir -ne $gitCommonDir) -and [string]::IsNullOrWhiteSpace($superproject)
    $commonRoot = if ($isLinkedWorktree) { Split-Path -Parent $gitCommonDir } else { $repoTop }

    $planLeaf = [System.IO.Path]::GetFileNameWithoutExtension($PlanFile)
    $slug = ($planLeaf -replace '-plan$', '') -replace '[^a-zA-Z0-9._-]', '-'
    if ([string]::IsNullOrWhiteSpace($slug)) {
        Write-Host "ERROR: Could not derive slug from PlanFile '$PlanFile'." -ForegroundColor Red
        exit 2
    }

    $planNorm = $PlanFile.Replace('\', '/')
    $headerLine = "# tstack ledger - plan: $planNorm"

    # Auto-exclude .tstack/ via .git/info/exclude so ledger files never dirty git status
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $null = git check-ignore -q .tstack 2>$null
    $ignoreExit = $LASTEXITCODE
    $ErrorActionPreference = $prevPref
    if ($ignoreExit -ne 0) {
        $excludeFile = Join-Path $gitCommonDir "info\exclude"
        $excludeDir = Split-Path -Parent $excludeFile
        if (-not (Test-Path -LiteralPath $excludeDir)) { New-Item -ItemType Directory -Path $excludeDir -Force | Out-Null }
        $excludeContent = if (Test-Path -LiteralPath $excludeFile) { Get-Content -LiteralPath $excludeFile -Raw } else { "" }
        if ($excludeContent -notmatch '(?m)^\.tstack/?$') {
            Add-Content -LiteralPath $excludeFile -Value "`n.tstack/"
        }
    }

    $tstackDir = Join-Path $commonRoot ".tstack"
    $ledgerPath = Join-Path $tstackDir "$slug-progress.md"

    function Assert-LedgerIdentity {
        if (-not (Test-Path -LiteralPath $ledgerPath)) { return $false }
        $firstLine = (Get-Content -LiteralPath $ledgerPath -TotalCount 1 -Encoding UTF8)
        if ($firstLine -ne $headerLine) {
            Write-Host "ERROR: Ledger plan mismatch at '$ledgerPath'." -ForegroundColor Red
            Write-Host "  Expected: $headerLine" -ForegroundColor Yellow
            Write-Host "  Found   : $firstLine" -ForegroundColor Yellow
            exit 3
        }
        return $true
    }

    switch ($Action) {
        "init" {
            if (-not (Test-Path -LiteralPath $tstackDir)) { New-Item -ItemType Directory -Path $tstackDir -Force | Out-Null }
            if (Test-Path -LiteralPath $ledgerPath) {
                [void](Assert-LedgerIdentity)
                Write-Host "=== TSTACK LEDGER READY (RESUMED) ===" -ForegroundColor Cyan
            } else {
                [System.IO.File]::WriteAllText($ledgerPath, "$headerLine`n", (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "=== TSTACK LEDGER READY (CREATED) ===" -ForegroundColor Cyan
            }
            Write-Host ("Ledger  : {0}" -f $ledgerPath)
            Write-Host ("Plan    : {0}" -f $planNorm)
            exit 0
        }

        "status" {
            if (-not (Test-Path -LiteralPath $ledgerPath)) {
                Write-Host "=== TSTACK LEDGER STATUS (NOT INITIALIZED) ===" -ForegroundColor Yellow
                Write-Host ("Ledger  : {0}" -f $ledgerPath)
                Write-Host "Completed: none"
                Write-Host "Rulings  : 0"
                exit 0
            }
            [void](Assert-LedgerIdentity)
            $lines = Get-Content -LiteralPath $ledgerPath -Encoding UTF8
            $doneTasks = @()
            $rulings = @()
            $minors = @()
            $reviewedStr = "none"
            foreach ($ln in $lines) {
                if ($ln -match '^Task\s+(\d+):\s+complete\b') { $doneTasks += [int]$Matches[1] }
                elseif ($ln -match '^Phase3-Review:\s+sha=(\S+)\s+verdict=(\S+)') { $reviewedStr = "$($Matches[1]) ($($Matches[2]))" }
                elseif ($ln -match 'Ruling:') { $rulings += $ln }
                elseif ($ln -match 'minor \(deferred\):') { $minors += $ln }
            }
            $doneUnique = $doneTasks | Sort-Object -Unique
            $doneStr = if ($doneUnique.Count -gt 0) { ($doneUnique -join ", ") } else { "none" }
            $nextTask = if ($doneUnique.Count -gt 0) { ([int]($doneUnique | Select-Object -Last 1)) + 1 } else { 1 }
            Write-Host "=== TSTACK LEDGER STATUS ===" -ForegroundColor Cyan
            Write-Host ("Ledger   : {0}" -f $ledgerPath)
            Write-Host ("Completed: {0}" -f $doneStr)
            Write-Host ("NextTask : {0}" -f $nextTask)
            Write-Host ("Rulings  : {0}" -f $rulings.Count)
            Write-Host ("Minors   : {0}" -f $minors.Count)
            Write-Host ("Reviewed : {0}" -f $reviewedStr)
            foreach ($r in $rulings) { Write-Host ("  - {0}" -f $r) }
            exit 0
        }

        "done" {
            if ($TaskNumber -le 0) {
                Write-Host "ERROR: -TaskNumber (> 0) is required for -Action done." -ForegroundColor Red
                exit 2
            }
            if (-not (Test-Path -LiteralPath $tstackDir)) { New-Item -ItemType Directory -Path $tstackDir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $ledgerPath)) {
                [System.IO.File]::WriteAllText($ledgerPath, "$headerLine`n", (New-Object System.Text.UTF8Encoding($false)))
            } else {
                [void](Assert-LedgerIdentity)
            }
            $headShort = (git rev-parse --short=7 HEAD 2>$null).Trim()
            $rangeStr = if (-not [string]::IsNullOrWhiteSpace($BaseSha)) {
                $bShort = (git rev-parse --short=7 $BaseSha 2>$null).Trim()
                "$bShort..$headShort"
            } else {
                $headShort
            }
            $detail = if (-not [string]::IsNullOrWhiteSpace($Summary)) { $Summary.Trim() } else { "verified" }
            $entry = "Task ${TaskNumber}: complete (commits $rangeStr, $detail)"
            Add-Content -LiteralPath $ledgerPath -Value $entry -Encoding UTF8
            Write-Host ("ledger: {0}" -f $entry)
            exit 0
        }

        "ruling" {
            if ([string]::IsNullOrWhiteSpace($Note)) {
                Write-Host "ERROR: -Note is required for -Action ruling." -ForegroundColor Red
                exit 2
            }
            if (-not (Test-Path -LiteralPath $tstackDir)) { New-Item -ItemType Directory -Path $tstackDir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $ledgerPath)) {
                [System.IO.File]::WriteAllText($ledgerPath, "$headerLine`n", (New-Object System.Text.UTF8Encoding($false)))
            } else {
                [void](Assert-LedgerIdentity)
            }
            $prefix = if ($TaskNumber -gt 0) { "Task ${TaskNumber}: " } else { "" }
            $entry = "${prefix}Ruling: $($Note.Trim())"
            Add-Content -LiteralPath $ledgerPath -Value $entry -Encoding UTF8
            Write-Host ("ledger: {0}" -f $entry)
            exit 0
        }

        "minor" {
            if ([string]::IsNullOrWhiteSpace($Note)) {
                Write-Host "ERROR: -Note is required for -Action minor." -ForegroundColor Red
                exit 2
            }
            if (-not (Test-Path -LiteralPath $tstackDir)) { New-Item -ItemType Directory -Path $tstackDir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $ledgerPath)) {
                [System.IO.File]::WriteAllText($ledgerPath, "$headerLine`n", (New-Object System.Text.UTF8Encoding($false)))
            } else {
                [void](Assert-LedgerIdentity)
            }
            $prefix = if ($TaskNumber -gt 0) { "Task ${TaskNumber}: " } else { "Final: " }
            $entry = "${prefix}minor (deferred): $($Note.Trim())"
            Add-Content -LiteralPath $ledgerPath -Value $entry -Encoding UTF8
            Write-Host ("ledger: {0}" -f $entry)
            exit 0
        }

        "review" {
            $targetRef = if (-not [string]::IsNullOrWhiteSpace($BaseSha)) { $BaseSha.Trim() } else { "HEAD" }
            $prevPref2 = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $revFull = (git rev-parse --verify --quiet "$targetRef^{commit}" 2>$null)
            $revExit = $LASTEXITCODE
            $ErrorActionPreference = $prevPref2
            if ($revExit -ne 0 -or [string]::IsNullOrWhiteSpace($revFull)) {
                Write-Host "ERROR: Invalid commit ref '$targetRef' for -Action review." -ForegroundColor Red
                exit 2
            }
            $revShort = (git rev-parse --short=7 $revFull.Trim() 2>$null).Trim()
            if (-not (Test-Path -LiteralPath $tstackDir)) { New-Item -ItemType Directory -Path $tstackDir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $ledgerPath)) {
                [System.IO.File]::WriteAllText($ledgerPath, "$headerLine`n", (New-Object System.Text.UTF8Encoding($false)))
            } else {
                [void](Assert-LedgerIdentity)
            }
            $verdict = if (-not [string]::IsNullOrWhiteSpace($Summary)) { ($Summary.Trim() -replace '\s+', '_') } else { "reviewed" }
            $findingsSuffix = if (-not [string]::IsNullOrWhiteSpace($Note)) { " findings=$($Note.Trim())" } else { "" }
            $entry = "Phase3-Review: sha=$revShort verdict=$verdict$findingsSuffix"
            Add-Content -LiteralPath $ledgerPath -Value $entry -Encoding UTF8
            Write-Host ("ledger: {0}" -f $entry)
            exit 0
        }

        "clean" {
            if (Test-Path -LiteralPath $ledgerPath) {
                [void](Assert-LedgerIdentity)
                Remove-Item -LiteralPath $ledgerPath -Force
                Write-Host ("Removed ledger: {0}" -f $ledgerPath)
            } else {
                Write-Host ("Ledger already absent: {0}" -f $ledgerPath)
            }
            exit 0
        }
    }
} finally {
    Pop-Location
}
