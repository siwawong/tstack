param(
    [string]$RepoPath = ".",
    [string]$BaseRef = "",
    [string]$HeadRef = "HEAD",
    [string]$OutFile = "",
    [string]$PrevAuditedRef = "",
    [string]$ContextLines = "3",
    [switch]$IncludeAll
)

$ErrorActionPreference = "Stop"

# Validate ContextLines as non-negative integer (exit 2 for parity with t-diff-pack.sh)
$ctxVal = 0
if ([string]::IsNullOrWhiteSpace($ContextLines) -or -not [int]::TryParse($ContextLines.Trim(), [ref]$ctxVal) -or $ctxVal -lt 0) {
    Write-Host "ERROR: Invalid ContextLines '$ContextLines'. Must be a non-negative integer." -ForegroundColor Red
    exit 2
}

if (-not (Test-Path -LiteralPath $RepoPath)) {
    Write-Host "ERROR: Repository path not found: '$RepoPath'" -ForegroundColor Red
    exit 1
}

# Preserve caller-relative OutFile before changing directory to RepoPath / repoTop
$resolvedOutFile = $OutFile
if (-not [string]::IsNullOrWhiteSpace($resolvedOutFile) -and -not [System.IO.Path]::IsPathRooted($resolvedOutFile)) {
    $resolvedOutFile = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $resolvedOutFile))
}

Push-Location $RepoPath
try {
    $null = git rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR: '$RepoPath' is not a Git repository." -ForegroundColor Red
        exit 1
    }

    $repoTop = (Resolve-Path (git rev-parse --show-toplevel)).Path
    $repoName = Split-Path -Leaf $repoTop
    $gitCommonDir = (Resolve-Path (git rev-parse --git-common-dir)).Path
    $superproject = (git rev-parse --show-superproject-working-tree 2>$null)
    $isSubmodule = -not [string]::IsNullOrWhiteSpace($superproject)
    $gitDir = (Resolve-Path (git rev-parse --git-dir)).Path
    $isLinkedWorktree = ($gitDir -ne $gitCommonDir) -and (-not $isSubmodule)
    $commonRoot = if ($isLinkedWorktree) { Split-Path -Parent $gitCommonDir } else { $repoTop }

    # Always execute git diff/log from repoTop so pathspecs and relative paths match repo root
    Set-Location $repoTop

    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    $headSha = (git rev-parse --verify --quiet "$HeadRef^{commit}" 2>$null)
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($headSha)) {
        Write-Host "ERROR: Invalid HEAD ref '$HeadRef'." -ForegroundColor Red
        exit 2
    }
    $headSha = $headSha.Trim()

    if ([string]::IsNullOrWhiteSpace($BaseRef)) {
        $detectedBase = $null
        foreach ($cand in @("origin/main", "main", "origin/master", "master")) {
            $null = git rev-parse --verify --quiet $cand 2>$null
            if ($LASTEXITCODE -eq 0) {
                $mb = (git merge-base $cand $headSha 2>$null)
                if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($mb)) {
                    $detectedBase = $mb.Trim()
                    break
                }
            }
        }
        if (-not $detectedBase) {
            Write-Host "ERROR: Could not auto-detect base merge-base. Pass -BaseRef <sha|branch>." -ForegroundColor Red
            exit 2
        }
        $baseSha = $detectedBase
    } else {
        $resolvedBase = (git rev-parse --verify --quiet "$BaseRef^{commit}" 2>$null)
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($resolvedBase)) {
            Write-Host "ERROR: Invalid BaseRef '$BaseRef'." -ForegroundColor Red
            exit 2
        }
        $resolvedBase = $resolvedBase.Trim()
        # If BaseRef is not an ancestor directly, resolve merge-base only for branch refs; fail for invalid SHA ranges
        $null = git merge-base --is-ancestor $resolvedBase $headSha 2>$null
        if ($LASTEXITCODE -ne 0) {
            $null = git show-ref --verify --quiet "refs/heads/$BaseRef" 2>$null
            $isLocalBranch = ($LASTEXITCODE -eq 0)
            $null = git show-ref --verify --quiet "refs/remotes/$BaseRef" 2>$null
            $isRemoteBranch = ($LASTEXITCODE -eq 0)
            if ($isLocalBranch -or $isRemoteBranch) {
                $mb = (git merge-base $resolvedBase $headSha 2>$null)
                if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($mb)) {
                    $baseSha = $mb.Trim()
                } else {
                    Write-Host "ERROR: HEAD ($HeadRef) has no common ancestor with '$BaseRef'." -ForegroundColor Red
                    exit 3
                }
            } else {
                Write-Host "ERROR: HEAD ($HeadRef) is not a descendant of BaseRef ($BaseRef)." -ForegroundColor Red
                exit 3
            }
        } else {
            $baseSha = $resolvedBase
        }
    }

    $null = git merge-base --is-ancestor $baseSha $headSha 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR: HEAD is not a descendant of BASE: $baseSha..$headSha" -ForegroundColor Red
        exit 3
    }

    $baseShort = (git rev-parse --short=7 $baseSha 2>$null).Trim()
    $headShort = (git rev-parse --short=7 $headSha 2>$null).Trim()

    $mode = "full"
    $rangeStartSha = $baseSha
    $rangeStartShort = $baseShort

    if (-not [string]::IsNullOrWhiteSpace($PrevAuditedRef)) {
        $prevSha = (git rev-parse --verify --quiet "$PrevAuditedRef^{commit}" 2>$null)
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($prevSha)) {
            Write-Host "ERROR: Invalid PrevAuditedRef '$PrevAuditedRef'." -ForegroundColor Red
            exit 2
        }
        $prevSha = $prevSha.Trim()
        $prevShort = (git rev-parse --short=7 $prevSha 2>$null).Trim()

        $null = git merge-base --is-ancestor $prevSha $headSha 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "ERROR: PrevAuditedRef ($prevShort) is not an ancestor of HEAD ($headShort). Re-run without -PrevAuditedRef for a full diff." -ForegroundColor Red
            exit 3
        }

        $null = git merge-base --is-ancestor $baseSha $prevSha 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "ERROR: Base ($baseShort) is not an ancestor of PrevAuditedRef ($prevShort). Re-run without -PrevAuditedRef against origin/<base>." -ForegroundColor Red
            exit 3
        }

        if ($prevSha -eq $baseSha) {
            Write-Host "ERROR: PrevAuditedRef equals BaseRef ($baseShort). Omit -PrevAuditedRef to use full mode." -ForegroundColor Red
            exit 3
        }

        $deltaCountRaw = (git rev-list --count "$prevSha..$headSha" 2>$null)
        $deltaCount = 0
        [void][int]::TryParse(($deltaCountRaw | Select-Object -First 1), [ref]$deltaCount)
        if ($deltaCount -le 0) {
            Write-Host "ERROR: No new commits in delta range ${prevShort}..${headShort} (0 commits). If only evidence artifacts changed, run Evidence-Only Re-Check." -ForegroundColor Red
            exit 3
        }

        $mode = "delta"
        $rangeStartSha = $prevSha
        $rangeStartShort = $prevShort
        $commitCount = $deltaCount
    } else {
        $commitCountRaw = (git rev-list --count "$baseSha..$headSha" 2>$null)
        $commitCount = 0
        [void][int]::TryParse(($commitCountRaw | Select-Object -First 1), [ref]$commitCount)
        if ($commitCount -le 0) {
            Write-Host "ERROR: Empty commit range: $baseSha..$headSha (0 commits)." -ForegroundColor Red
            exit 3
        }
    }

    if ([string]::IsNullOrWhiteSpace($resolvedOutFile)) {
        # Auto-exclude .tstack/ via .git/info/exclude so scratch artifacts never dirty git status
        $null = git check-ignore -q .tstack 2>$null
        if ($LASTEXITCODE -ne 0) {
            $excludeFile = Join-Path $gitCommonDir "info\exclude"
            $excludeDir = Split-Path -Parent $excludeFile
            if (-not (Test-Path -LiteralPath $excludeDir)) { New-Item -ItemType Directory -Path $excludeDir -Force | Out-Null }
            $excludeContent = if (Test-Path -LiteralPath $excludeFile) { Get-Content -LiteralPath $excludeFile -Raw } else { "" }
            if ($excludeContent -notmatch '(?m)^\.tstack/?$') {
                Add-Content -LiteralPath $excludeFile -Value "`n.tstack/"
            }
        }
        $packDir = Join-Path $commonRoot ".tstack"
        if (-not (Test-Path -LiteralPath $packDir)) { New-Item -ItemType Directory -Path $packDir -Force | Out-Null }
        $prefix = if ($mode -eq "delta") { "review-delta" } else { "review" }
        $resolvedOutFile = Join-Path $packDir "${prefix}-${rangeStartShort}..${headShort}.diff"
    } else {
        $parentDir = Split-Path -Parent $resolvedOutFile
        if (-not [string]::IsNullOrWhiteSpace($parentDir) -and -not (Test-Path -LiteralPath $parentDir)) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
    }

    $excludePathspecs = @(
        ":/",
        ":(top,glob,exclude)**/docs/plans/*-plan.md",
        ":(top,glob,exclude)**/docs/designs/*-spec.md",
        ":(top,glob,exclude)**/package-lock.json",
        ":(top,glob,exclude)**/pnpm-lock.yaml",
        ":(top,glob,exclude)**/yarn.lock",
        ":(top,glob,exclude)**/*.map"
    )

    $commitsText = (git log --oneline "$rangeStartSha..$headSha" 2>$null) -join "`n"
    $statText    = (git diff --no-color --stat "$rangeStartSha..$headSha" 2>$null) -join "`n"

    $excludedFiles = New-Object System.Collections.Generic.List[string]
    if ($IncludeAll) {
        $diffText = (git diff --no-color "-U$ctxVal" "$rangeStartSha..$headSha" 2>$null) -join "`n"
    } else {
        $allChanged = @(git diff --name-only "$rangeStartSha..$headSha" 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $includedChanged = @(git diff --name-only "$rangeStartSha..$headSha" -- @excludePathspecs 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $includedSet = New-Object System.Collections.Generic.HashSet[string]
        foreach ($f in $includedChanged) { [void]$includedSet.Add($f.Trim()) }
        foreach ($f in $allChanged) {
            $ft = $f.Trim()
            if (-not $includedSet.Contains($ft)) {
                $excludedFiles.Add($ft)
            }
        }
        $diffText = (git diff --no-color "-U$ctxVal" "$rangeStartSha..$headSha" -- @excludePathspecs 2>$null) -join "`n"
    }
    $ErrorActionPreference = $prevPref

    if ([string]::IsNullOrWhiteSpace($diffText)) {
        if ($excludedFiles.Count -gt 0) {
            $diffText = "All changed files matched default exclusions; re-run with -IncludeAll / --include-all to inspect."
        } else {
            $diffText = "Net diff is empty (0 effective line changes in range)."
        }
    }

    $headerLines = New-Object System.Collections.Generic.List[string]
    if ($mode -eq "delta") {
        $headerLines.Add("# Review package: ${rangeStartShort}..${headShort} ($repoName) [DELTA]")
        $headerLines.Add("Branch base: ${baseShort}..${headShort}")
    } else {
        $headerLines.Add("# Review package: ${rangeStartShort}..${headShort} ($repoName)")
    }

    $filesSectionLines = New-Object System.Collections.Generic.List[string]
    $filesSectionLines.Add($statText)
    if ($excludedFiles.Count -gt 0) {
        $filesSectionLines.Add("")
        $filesSectionLines.Add("Excluded from body:")
        foreach ($ef in $excludedFiles) {
            $filesSectionLines.Add("- $ef")
        }
    }

    $content = @(
        ($headerLines -join "`n")
        ""
        "## Commits"
        $commitsText
        ""
        "## Files changed"
        ($filesSectionLines -join "`n")
        ""
        "## Diff"
        $diffText
        ""
    ) -join "`n"

    [System.IO.File]::WriteAllText($resolvedOutFile, $content, (New-Object System.Text.UTF8Encoding($false)))
    $bytes = (Get-Item -LiteralPath $resolvedOutFile).Length

    Write-Host "=== TSTACK DIFF PACKAGE READY ($repoName) ===" -ForegroundColor Cyan
    Write-Host ("Range   : {0}..{1} ({2} commit(s))" -f $rangeStartShort, $headShort, $commitCount)
    Write-Host ("Mode    : {0}" -f $mode)
    Write-Host ("Path    : {0}" -f $resolvedOutFile)
    Write-Host ("Bytes   : {0}" -f $bytes)
    if ($excludedFiles.Count -gt 0) {
        Write-Host ("Excluded: {0} file(s)" -f $excludedFiles.Count)
    }
    exit 0
} finally {
    Pop-Location
}
