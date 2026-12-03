param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Slug,
    [string[]]$RepoPath = @("."),
    [string]$BaseBranch = "",
    [switch]$SkipTests,
    [switch]$SkipCollisionCheck,
    [switch]$FailOnCollision
)

$ErrorActionPreference = "Stop"

# Normalize slug (strip optional leading feat/ and validate)
$cleanSlug = $Slug.Trim() -replace '^feat/', ''
if ($cleanSlug -notmatch '^[a-zA-Z0-9._-]+$') {
    Write-Host "ERROR: Invalid slug '$Slug'. Use letters, digits, '.', '_', or '-'." -ForegroundColor Red
    exit 1
}
$branchName = "feat/$cleanSlug"

# Support comma-separated paths in a single argument as well as array args
$expandedRepos = @()
foreach ($rp in $RepoPath) {
    foreach ($part in ($rp -split ',')) {
        $trimmed = $part.Trim()
        if ($trimmed) { $expandedRepos += $trimmed }
    }
}
if ($expandedRepos.Count -eq 0) { $expandedRepos = @(".") }

function Find-Worktrunk {
    $localBin = "$env:USERPROFILE\.local\bin"
    $wingetLinks = "$env:LOCALAPPDATA\Microsoft\WinGet\Links"

    foreach ($cmd in @("git-wt", "wt")) {
        $foundAll = Get-Command $cmd -All -ErrorAction SilentlyContinue
        foreach ($item in $foundAll) {
            if ($item.Source -match "WindowsApps\\wt\.exe$") { continue }
            return $item.Source
        }
    }
    foreach ($path in @("$wingetLinks\git-wt.exe", "$localBin\git-wt.exe")) {
        if (Test-Path $path) { return $path }
    }
    return $null
}

function Get-WorktreePathForBranch {
    param([string]$Branch)
    $lines = git worktree list --porcelain 2>$null
    $currentPath = $null
    foreach ($line in $lines) {
        if ($line -match '^worktree (.+)$') {
            $currentPath = $Matches[1].Trim()
        } elseif ($line -match "^branch refs/heads/$([regex]::Escape($Branch))$") {
            return $currentPath
        }
    }
    return $null
}

function Find-CompetingWork {
    param(
        [string]$SlugToken,
        [string]$TargetBranch,
        [string]$RequestedBase
    )
    $findings = New-Object System.Collections.Generic.List[string]
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        # 1. Local read-only check: recent base commits already mentioning this slug
        $baseRef = "HEAD"
        if (-not [string]::IsNullOrWhiteSpace($RequestedBase)) {
            $baseRef = $RequestedBase
        } else {
            foreach ($cand in @("origin/main", "origin/master", "main", "master")) {
                $null = git rev-parse --verify --quiet $cand 2>$null
                if ($LASTEXITCODE -eq 0) { $baseRef = $cand; break }
            }
        }
        $logHits = @(git log -n 15 --fixed-strings -i --grep=$SlugToken --oneline $baseRef 2>$null)
        if ($LASTEXITCODE -eq 0 -and $logHits.Count -gt 0) {
            foreach ($hit in ($logHits | Select-Object -First 3)) {
                if (-not [string]::IsNullOrWhiteSpace($hit)) {
                    $findings.Add("Recent commit on ${baseRef}: $hit")
                }
            }
        }

        # 2. Optional read-only forge check (only when origin matches a known forge and CLI is present)
        $remoteUrl = (git remote get-url origin 2>$null)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($remoteUrl)) {
            if ($remoteUrl -match '(?i)github\.com' -and (Get-Command gh -ErrorAction SilentlyContinue)) {
                $ghOut = @(gh pr list --state open --search $SlugToken --json number,title,headRefName,url --limit 3 2>$null)
                if ($LASTEXITCODE -eq 0 -and $ghOut.Count -gt 0) {
                    $prs = ($ghOut -join "`n") | ConvertFrom-Json -ErrorAction SilentlyContinue
                    foreach ($pr in $prs) {
                        if ($pr -and $pr.number) {
                            $findings.Add("Open GitHub PR #$($pr.number) ($($pr.headRefName)): $($pr.title) [$($pr.url)]")
                        }
                    }
                }
            } elseif ($remoteUrl -match '(?i)(gitlab\.com|gitlab\.)' -and (Get-Command glab -ErrorAction SilentlyContinue)) {
                $glOut = @(glab mr list --search $SlugToken --per-page 3 2>$null)
                if ($LASTEXITCODE -eq 0) {
                    foreach ($line in ($glOut | Where-Object { $_ -match '^!\d+' } | Select-Object -First 3)) {
                        $findings.Add("Open GitLab MR: $($line.Trim())")
                    }
                }
            } elseif ($remoteUrl -match '(?i)(dev\.azure\.com|visualstudio\.com)' -and (Get-Command az -ErrorAction SilentlyContinue)) {
                $azOut = @(az repos pr list --status active --source-branch $TargetBranch --output json 2>$null)
                if ($LASTEXITCODE -eq 0 -and $azOut.Count -gt 0) {
                    $azPrs = ($azOut -join "`n") | ConvertFrom-Json -ErrorAction SilentlyContinue
                    foreach ($pr in ($azPrs | Select-Object -First 3)) {
                        if ($pr -and $pr.pullRequestId) {
                            $findings.Add("Open Azure PR #$($pr.pullRequestId): $($pr.title)")
                        }
                    }
                }
            }
        }
    } finally {
        $ErrorActionPreference = $prevPref
    }
    return $findings
}

function Initialize-RepoWorktree {
    param([string]$TargetRepo)

    if (-not (Test-Path $TargetRepo)) {
        Write-Host "ERROR: Repository path not found: '$TargetRepo'" -ForegroundColor Red
        return 1
    }

    Push-Location $TargetRepo
    try {
        $null = git rev-parse --is-inside-work-tree 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "ERROR: '$TargetRepo' is not a Git repository. Pass -RepoPath <repo1>,<repo2> for multi-repo workspaces." -ForegroundColor Red
            return 1
        }

        $repoTop = (Resolve-Path (git rev-parse --show-toplevel)).Path
        $repoName = Split-Path -Leaf $repoTop

        # Step 0: Detect if already inside a linked worktree (excluding git submodules)
        $gitDir = (Resolve-Path (git rev-parse --git-dir)).Path
        $gitCommonDir = (Resolve-Path (git rev-parse --git-common-dir)).Path
        $superproject = (git rev-parse --show-superproject-working-tree 2>$null)
        $currentBranch = (git branch --show-current 2>$null)
        $isSubmodule = -not [string]::IsNullOrWhiteSpace($superproject)
        $isLinkedWorktree = ($gitDir -ne $gitCommonDir) -and (-not $isSubmodule)
        $worktreeBaseRoot = if ($isLinkedWorktree) { Split-Path -Parent $gitCommonDir } else { $repoTop }

        $worktreePath = $null
        $method = ""
        $reportedBranch = $branchName
        $collisionStatus = if ($SkipCollisionCheck) { "SKIPPED (-SkipCollisionCheck)" } else { "SKIPPED (existing/tracked branch)" }
        $collisionMatches = New-Object System.Collections.Generic.List[string]

        if ($isLinkedWorktree -and ($currentBranch -eq $branchName)) {
            $worktreePath = $repoTop
            $method = "Existing worktree"
        } elseif ($isLinkedWorktree -and [string]::IsNullOrWhiteSpace($currentBranch)) {
            $worktreePath = $repoTop
            $method = "Existing worktree (detached HEAD, externally managed)"
            $reportedBranch = "HEAD (detached; target $branchName)"
        } else {
            $existingPath = Get-WorktreePathForBranch -Branch $branchName
            if ($existingPath) {
                $worktreePath = $existingPath
                $method = "Existing worktree"
            } else {
                $wtBin = Find-Worktrunk
                $branchExists = $false
                $trackedRemote = $false
                $null = git show-ref --verify --quiet "refs/heads/$branchName" 2>$null
                if ($LASTEXITCODE -eq 0) { $branchExists = $true }

                if (-not $branchExists) {
                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = "Continue"
                    $null = git remote get-url origin 2>$null
                    $hasOrigin = ($LASTEXITCODE -eq 0)
                    if ($hasOrigin) {
                        $null = git fetch --quiet origin $branchName 2>$null
                        $null = git show-ref --verify --quiet "refs/remotes/origin/$branchName" 2>$null
                        if ($LASTEXITCODE -eq 0) {
                            $null = git branch --track $branchName "refs/remotes/origin/$branchName" 2>$null
                            if ($LASTEXITCODE -eq 0) {
                                $branchExists = $true
                                $trackedRemote = $true
                            }
                        }
                    }
                    $ErrorActionPreference = $prevPref
                }

                # Read-only competing work check before creating a brand-new branch
                if (-not $SkipCollisionCheck -and -not $branchExists -and -not $trackedRemote) {
                    $collisionMatches = Find-CompetingWork -SlugToken $cleanSlug -TargetBranch $branchName -RequestedBase $BaseBranch
                    if ($collisionMatches.Count -gt 0) {
                        $collisionStatus = "WARN ($($collisionMatches.Count) match(es): $($collisionMatches[0]))"
                        if ($FailOnCollision) {
                            Write-Host "=== TSTACK COLLISION DETECTED ($repoName) ===" -ForegroundColor Red
                            Write-Host ("Repo     : {0}" -f $repoName)
                            Write-Host ("Slug     : {0}" -f $cleanSlug)
                            foreach ($cm in $collisionMatches) {
                                Write-Host ("Match    : {0}" -f $cm) -ForegroundColor Yellow
                            }
                            Write-Host "Action   : Verify/review existing work first, or omit -FailOnCollision / pass -SkipCollisionCheck to override." -ForegroundColor Yellow
                            return 2
                        }
                    } else {
                        $collisionStatus = "NONE"
                    }
                }

                if ($wtBin) {
                    $wtArgs = @("switch")
                    if (-not $branchExists) {
                        $wtArgs += "-c"
                        if ($BaseBranch) { $wtArgs += @("--base", $BaseBranch) }
                    }
                    $wtArgs += @($branchName, "--no-cd", "--yes")

                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = "Continue"
                    $wtOut = & $wtBin @wtArgs 2>&1
                    $wtExit = $LASTEXITCODE
                    $ErrorActionPreference = $prevPref
                    if ($wtExit -ne 0) {
                        Write-Host "ERROR: Worktrunk failed in '$repoName' for '$branchName'." -ForegroundColor Red
                        $wtOut | ForEach-Object { Write-Host $_ }
                        return 1
                    }
                    $worktreePath = Get-WorktreePathForBranch -Branch $branchName
                    $method = if ($trackedRemote) { "Worktrunk ($wtBin, tracked origin/$branchName)" } else { "Worktrunk ($wtBin)" }
                } else {
                    # Fallback: standard git worktree under .worktrees/<slug>
                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = "Continue"
                    $null = git check-ignore -q .worktrees 2>$null
                    $ignoreExit = $LASTEXITCODE
                    $ErrorActionPreference = $prevPref
                    if ($ignoreExit -ne 0) {
                        $excludeFile = Join-Path $gitCommonDir "info\exclude"
                        $excludeDir = Split-Path -Parent $excludeFile
                        if (-not (Test-Path $excludeDir)) { New-Item -ItemType Directory -Path $excludeDir -Force | Out-Null }
                        $excludeContent = if (Test-Path $excludeFile) { Get-Content $excludeFile -Raw } else { "" }
                        if ($excludeContent -notmatch '(?m)^\.worktrees/?$') {
                            Add-Content -Path $excludeFile -Value "`n.worktrees/"
                        }
                    }

                    $targetPath = Join-Path $worktreeBaseRoot ".worktrees\$cleanSlug"
                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = "Continue"
                    if ($branchExists) {
                        $gitOut = git worktree add $targetPath $branchName 2>&1
                    } elseif ($BaseBranch) {
                        $gitOut = git worktree add -b $branchName $targetPath $BaseBranch 2>&1
                    } else {
                        $gitOut = git worktree add -b $branchName $targetPath 2>&1
                    }
                    $gitExit = $LASTEXITCODE
                    $ErrorActionPreference = $prevPref
                    if ($gitExit -ne 0) {
                        Write-Host "ERROR: git worktree add failed in '$repoName' for '$branchName'." -ForegroundColor Red
                        $gitOut | ForEach-Object { Write-Host $_ }
                        return 1
                    }
                    $worktreePath = (Resolve-Path $targetPath).Path
                    $method = if ($trackedRemote) { "git worktree (fallback, tracked origin/$branchName)" } else { "git worktree (fallback)" }
                }
            }
        }

        if (-not $worktreePath -or -not (Test-Path $worktreePath)) {
            Write-Host "ERROR: Could not resolve isolated worktree path in '$repoName' for '$branchName'." -ForegroundColor Red
            return 1
        }

        # Step 1: Run baseline tests inside the isolated worktree (compressed output)
        $baselineStatus = "SKIPPED (--SkipTests)"
        $baselineExit = 0
        $testOutput = @()

        if (-not $SkipTests) {
            Push-Location $worktreePath
            try {
                $testCmd = $null
                if ((Get-ChildItem -Filter "*.sln" -ErrorAction SilentlyContinue) -or (Get-ChildItem -Filter "*.csproj" -ErrorAction SilentlyContinue)) {
                    $testCmd = { dotnet test --nologo --verbosity quiet 2>&1 }
                    $runnerName = "dotnet test"
                } elseif (Test-Path "package.json") {
                    $pkg = Get-Content "package.json" -Raw | ConvertFrom-Json -ErrorAction SilentlyContinue
                    if ($pkg.scripts -and $pkg.scripts.test -and ($pkg.scripts.test -notmatch "no test specified")) {
                        if (Test-Path "pnpm-lock.yaml") {
                            $testCmd = { pnpm test 2>&1 }; $runnerName = "pnpm test"
                        } elseif (Test-Path "yarn.lock") {
                            $testCmd = { yarn test 2>&1 }; $runnerName = "yarn test"
                        } else {
                            $testCmd = { npm test 2>&1 }; $runnerName = "npm test"
                        }
                    }
                } elseif ((Test-Path "pyproject.toml") -or (Test-Path "pytest.ini") -or (Test-Path "tests")) {
                    if (Get-Command pytest -ErrorAction SilentlyContinue) {
                        $testCmd = { pytest -q 2>&1 }; $runnerName = "pytest"
                    }
                } elseif (Test-Path "Cargo.toml") {
                    $testCmd = { cargo test --quiet 2>&1 }; $runnerName = "cargo test"
                } elseif (Test-Path "go.mod") {
                    $testCmd = { go test ./... 2>&1 }; $runnerName = "go test"
                }

                if ($testCmd) {
                    $ErrorActionPreference = "Continue"
                    $testOutput = & $testCmd
                    $baselineExit = $LASTEXITCODE
                    $ErrorActionPreference = "Stop"
                    $baselineStatus = if ($baselineExit -eq 0) { "PASS ($runnerName)" } else { "FAIL ($runnerName, exit $baselineExit)" }
                } else {
                    $baselineStatus = "SKIPPED (no test suite detected)"
                }
            } finally {
                Pop-Location
            }
        }

        Write-Host "=== TSTACK WORKTREE READY ($repoName) ===" -ForegroundColor Cyan
        Write-Host ("Repo     : {0}" -f $repoName)
        Write-Host ("Branch   : {0}" -f $reportedBranch)
        Write-Host ("Worktree : {0}" -f $worktreePath)
        Write-Host ("PlanFile : {0}" -f (Join-Path $worktreePath "docs\plans\$cleanSlug-plan.md"))
        Write-Host ("Method   : {0}" -f $method)
        Write-Host ("Collision: {0}" -f $collisionStatus)
        Write-Host ("Baseline : {0}" -f $baselineStatus)

        if ($collisionMatches.Count -gt 0) {
            Write-Host "--- Competing Work Warning [$repoName] ---" -ForegroundColor Yellow
            foreach ($cm in $collisionMatches) { Write-Host ("  {0}" -f $cm) -ForegroundColor Yellow }
        }

        if ($baselineExit -ne 0) {
            Write-Host "--- Baseline Failure Tail [$repoName] (max 30 lines) ---" -ForegroundColor Yellow
            $testOutput | Select-Object -Last 30 | ForEach-Object { Write-Host $_ }
            return $baselineExit
        }

        return 0
    } finally {
        Pop-Location
    }
}

$overallExit = 0
foreach ($repo in $expandedRepos) {
    $rc = Initialize-RepoWorktree -TargetRepo $repo
    if ($rc -ne 0) { $overallExit = $rc }
}

exit $overallExit
