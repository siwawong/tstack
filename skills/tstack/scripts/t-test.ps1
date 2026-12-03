param(
    [string]$RepoPath = ".",
    [string]$Command = "",
    [switch]$ExpectFail,
    [switch]$RevertVerify,
    [switch]$UseRtk,
    [string]$BaseRef = "",
    [string]$RevertFiles = "",
    [int]$TailLines = 35
)

$ErrorActionPreference = "Stop"

if ($ExpectFail -and $RevertVerify) {
    Write-Host "[ERROR] -ExpectFail and -RevertVerify are mutually exclusive." -ForegroundColor Red
    exit 2
}

if ($TailLines -lt 5) { $TailLines = 5 }

if (-not (Test-Path -LiteralPath $RepoPath)) {
    Write-Host "[ERROR] RepoPath not found: '$RepoPath'" -ForegroundColor Red
    exit 1
}

$resolvedRepo = (Resolve-Path -LiteralPath $RepoPath).Path

function Detect-TestCommand {
    if ((Get-ChildItem -Filter "*.sln" -ErrorAction SilentlyContinue) -or (Get-ChildItem -Filter "*.csproj" -ErrorAction SilentlyContinue)) {
        return @{ Cmd = "dotnet test --nologo --verbosity minimal"; Runner = "dotnet test" }
    }
    if (Test-Path "package.json") {
        $pkg = Get-Content "package.json" -Raw | ConvertFrom-Json -ErrorAction SilentlyContinue
        if ($pkg.scripts -and $pkg.scripts.test -and ($pkg.scripts.test -notmatch "no test specified")) {
            if (Test-Path "pnpm-lock.yaml") { return @{ Cmd = "pnpm test"; Runner = "pnpm test" } }
            if (Test-Path "yarn.lock") { return @{ Cmd = "yarn test"; Runner = "yarn test" } }
            return @{ Cmd = "npm test"; Runner = "npm test" }
        }
    }
    if ((Test-Path "pyproject.toml") -or (Test-Path "pytest.ini") -or (Test-Path "tests")) {
        if (Get-Command pytest -ErrorAction SilentlyContinue) {
            return @{ Cmd = "pytest -q"; Runner = "pytest" }
        }
    }
    if (Test-Path "Cargo.toml") {
        return @{ Cmd = "cargo test --quiet"; Runner = "cargo test" }
    }
    if (Test-Path "go.mod") {
        return @{ Cmd = "go test ./..."; Runner = "go test" }
    }
    return $null
}

function Select-ActionableLines {
    param(
        [string[]]$Lines,
        [int]$MaxLines
    )
    if (-not $Lines -or $Lines.Count -eq 0) { return @() }
    if ($Lines.Count -le $MaxLines) { return $Lines }

    $errorRegex = '(?i)(FAIL|FAILED|ERROR|EXCEPTION|ASSERT|EXPECTED|ACTUAL|PANIC|TRACEBACK|^\s*at\s+|^\s*E\s+)'
    $matched = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match $errorRegex) {
            $matched.Add($Lines[$i])
        }
    }

    if ($matched.Count -gt 0 -and $matched.Count -le $MaxLines) {
        $tailBudget = [Math]::Max(5, $MaxLines - $matched.Count)
        $tail = $Lines | Select-Object -Last $tailBudget
        $combined = New-Object System.Collections.Generic.List[string]
        foreach ($l in $matched) { $combined.Add($l) }
        $combined.Add("--- tail ---")
        foreach ($t in $tail) { $combined.Add($t) }
        return $combined | Select-Object -Last $MaxLines
    }

    return $Lines | Select-Object -Last $MaxLines
}

Push-Location $resolvedRepo
try {
    $branch = "(non-git)"
    $repoName = Split-Path -Leaf $resolvedRepo
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $null = git rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -eq 0) {
        $branch = (git branch --show-current 2>$null)
        if ([string]::IsNullOrWhiteSpace($branch)) { $branch = "(detached)" }
        $repoTop = (git rev-parse --show-toplevel 2>$null)
        if ($repoTop) { $repoName = Split-Path -Leaf $repoTop }
    }
    $ErrorActionPreference = $prevPref

    $effectiveCmd = $Command.Trim()
    $runnerLabel = "custom"
    if ([string]::IsNullOrWhiteSpace($effectiveCmd)) {
        $detected = Detect-TestCommand
        if ($null -eq $detected) {
            Write-Host "[ERROR] No test runner detected in '$resolvedRepo'. Pass -Command '<test command>'." -ForegroundColor Red
            exit 1
        }
        $effectiveCmd = $detected.Cmd
        $runnerLabel = $detected.Runner
    }

    if ($branch -in @("main", "master")) {
        Write-Host "[WARN] Running tests on protected branch '$branch' in '$repoName'. Ensure edits stay in a feat/<slug> worktree." -ForegroundColor DarkYellow
    }

    function Invoke-TestCmd {
        param([string]$CmdString)
        $outLines = @()
        $code = 0
        $savedPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $global:LASTEXITCODE = 0
            $outLines = @(Invoke-Expression "$CmdString 2>&1" | ForEach-Object { "$_" })
            if ($LASTEXITCODE -ne 0) {
                $code = $LASTEXITCODE
            } elseif (-not $?) {
                $code = 1
            }
        } catch {
            $outLines += "$_"
            $code = 1
        } finally {
            $ErrorActionPreference = $savedPref
        }
        return @{ Output = $outLines; ExitCode = $code }
    }

    if ($RevertVerify) {
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $null = git rev-parse --is-inside-work-tree 2>$null
        $inGit = ($LASTEXITCODE -eq 0)
        $ErrorActionPreference = $prevPref
        if (-not $inGit) {
            Write-Host "[ERROR] -RevertVerify requires a Git repository." -ForegroundColor Red
            exit 2
        }

        $headSha = ""
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $headSha = (git rev-parse HEAD 2>$null)
        $headOk = ($LASTEXITCODE -eq 0)
        $ErrorActionPreference = $prevPref
        if (-not $headOk -or [string]::IsNullOrWhiteSpace($headSha)) {
            Write-Host "[ERROR] -RevertVerify requires at least one commit (HEAD)." -ForegroundColor Red
            exit 2
        }

        $resolvedBase = ""
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        if (-not [string]::IsNullOrWhiteSpace($BaseRef)) {
            $null = git rev-parse --verify --quiet "$BaseRef^{commit}" 2>$null
            if ($LASTEXITCODE -eq 0) { $resolvedBase = $BaseRef.Trim() }
        } else {
            foreach ($cand in @("origin/main", "origin/master", "main", "master", "HEAD~1")) {
                $candSha = (git rev-parse --verify --quiet "$cand^{commit}" 2>$null)
                if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($candSha) -and $candSha.Trim() -ne $headSha.Trim()) {
                    $resolvedBase = $cand
                    break
                }
            }
        }
        $ErrorActionPreference = $prevPref

        if ([string]::IsNullOrWhiteSpace($resolvedBase)) {
            Write-Host "[ERROR] Could not resolve a valid -BaseRef distinct from HEAD. Pass -BaseRef '<ref>'." -ForegroundColor Red
            exit 2
        }

        $targetFiles = New-Object System.Collections.Generic.List[string]
        if (-not [string]::IsNullOrWhiteSpace($RevertFiles)) {
            foreach ($rf in ($RevertFiles -split ',')) {
                $cleanRf = $rf.Trim().Replace('\', '/')
                if (-not [string]::IsNullOrWhiteSpace($cleanRf)) { $targetFiles.Add($cleanRf) }
            }
        } else {
            $prevPref = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $changedFiles = @(git diff --name-only $resolvedBase 2>$null)
            $ErrorActionPreference = $prevPref
            $nonProdRegex = '(?i)(^|/)((tests?|__tests__|spec|specs|evals|docs)/|.*\.(test|spec)\.[^/]+$|test_[^/]+$|.*_test\.[^/]+$|.*\.md$)'
            foreach ($cf in $changedFiles) {
                $cleanCf = "$cf".Trim().Replace('\', '/')
                if (-not [string]::IsNullOrWhiteSpace($cleanCf) -and ($cleanCf -notmatch $nonProdRegex)) {
                    $targetFiles.Add($cleanCf)
                }
            }
        }

        if ($targetFiles.Count -eq 0) {
            Write-Host "[ERROR] No production files found to revert against '$resolvedBase'. Pass -RevertFiles '<path1,path2>'." -ForegroundColor Red
            exit 2
        }

        # Step A: Verify tests are currently GREEN
        $preRun = Invoke-TestCmd -CmdString $effectiveCmd
        Write-Host "=== TSTACK TEST RUN ($repoName | $branch | REVERT VERIFY) ===" -ForegroundColor Cyan
        Write-Host ("Command : {0}" -f $effectiveCmd)
        Write-Host ("BaseRef : {0}" -f $resolvedBase)
        Write-Host ("Revert  : {0}" -f ($targetFiles -join ", "))
        if ($preRun.ExitCode -ne 0) {
            Write-Host ("Result  : FAIL [REVERT PRECONDITION] Current tests failed before revert (exit {0})." -f $preRun.ExitCode) -ForegroundColor Red
            Select-ActionableLines -Lines $preRun.Output -MaxLines $TailLines | ForEach-Object { Write-Host $_ }
            exit 1
        }

        # Step B: Non-destructive disposable detached worktree revert check
        $tmpParent = Join-Path ([System.IO.Path]::GetTempPath()) ("tstack-revert-" + [guid]::NewGuid().ToString("N").Substring(0, 10))
        $tmpWt = Join-Path $tmpParent "wt"
        $null = New-Item -ItemType Directory -Path $tmpParent -Force
        $revRun = $null
        try {
            $prevPref = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $wtOut = @(git worktree add --detach $tmpWt HEAD 2>&1)
            $wtCode = $LASTEXITCODE
            $ErrorActionPreference = $prevPref
            if ($wtCode -ne 0) {
                Write-Host "[ERROR] Failed to create disposable temp worktree for -RevertVerify: $($wtOut -join ' ')" -ForegroundColor Red
                exit 1
            }

            # Sync uncommitted non-reverted files (e.g. uncommitted new/edited tests) into temp worktree
            $prevPref = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $porcelain = @(git status --porcelain 2>$null)
            $ErrorActionPreference = $prevPref
            foreach ($pLine in $porcelain) {
                if ([string]::IsNullOrWhiteSpace($pLine) -or $pLine.Length -lt 4) { continue }
                $statusCode = $pLine.Substring(0, 2)
                $relPath = $pLine.Substring(3).Trim().Trim('"').Replace('\', '/')
                if ($relPath -match ' -> ') { $relPath = ($relPath -split ' -> ')[-1].Trim().Trim('"') }
                if ($targetFiles.Contains($relPath)) { continue }
                $srcFull = Join-Path $resolvedRepo $relPath
                $dstFull = Join-Path $tmpWt $relPath
                if ($statusCode -match 'D') {
                    if (Test-Path -LiteralPath $dstFull) { Remove-Item -LiteralPath $dstFull -Force -ErrorAction SilentlyContinue }
                } elseif (Test-Path -LiteralPath $srcFull -PathType Leaf) {
                    $dstDir = Split-Path -Parent $dstFull
                    if (-not (Test-Path -LiteralPath $dstDir)) { $null = New-Item -ItemType Directory -Path $dstDir -Force }
                    Copy-Item -LiteralPath $srcFull -Destination $dstFull -Force
                }
            }

            # Revert ONLY target production files inside disposable temp worktree
            Push-Location $tmpWt
            try {
                foreach ($tf in $targetFiles) {
                    $prevPref = $ErrorActionPreference
                    $ErrorActionPreference = "Continue"
                    $null = git cat-file -e "${resolvedBase}:${tf}" 2>$null
                    $existsInBase = ($LASTEXITCODE -eq 0)
                    if ($existsInBase) {
                        $null = git checkout $resolvedBase -- $tf 2>$null
                    } else {
                        $tfFull = Join-Path $tmpWt $tf
                        if (Test-Path -LiteralPath $tfFull) { Remove-Item -LiteralPath $tfFull -Force -ErrorAction SilentlyContinue }
                    }
                    $ErrorActionPreference = $prevPref
                }
                $revRun = Invoke-TestCmd -CmdString $effectiveCmd
            } finally {
                Pop-Location
            }
        } finally {
            $prevPref = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $null = git worktree remove --force $tmpWt 2>$null
            $null = git worktree prune 2>$null
            $ErrorActionPreference = $prevPref
            if (Test-Path -LiteralPath $tmpParent) {
                Remove-Item -LiteralPath $tmpParent -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        Write-Host ("Lines   : {0} total (reverted run)" -f $revRun.Output.Count)
        if ($revRun.ExitCode -ne 0) {
            Write-Host ("Result  : PASS [REVERT VERIFIED] (exit {0})" -f $revRun.ExitCode) -ForegroundColor Green
            Write-Host ("--- Reverted Failure Summary (max {0} lines) ---" -f $TailLines) -ForegroundColor Yellow
            Select-ActionableLines -Lines $revRun.Output -MaxLines $TailLines | ForEach-Object { Write-Host $_ }
            exit 0
        } else {
            Write-Host "Result  : FAIL [REVERT VIOLATION] Tests still passed after reverting production files (exit 0)." -ForegroundColor Red
            $revRun.Output | Select-Object -Last ([Math]::Min(10, $TailLines)) | ForEach-Object { Write-Host $_ }
            exit 1
        }
    }

    function Test-CanWrapWithRtk {
        param([string]$CmdString)
        if ([string]::IsNullOrWhiteSpace($CmdString)) { return $false }
        $trimmed = $CmdString.Trim()
        if ($trimmed -match '(?i)^rtk(?:\s|$)') { return $false }
        if ($trimmed -match '(?i)^[A-Za-z_][A-Za-z0-9_]*=') { return $false }
        if ($trimmed -match '(&&|\|\||[;|><&`]|[\r\n]|\$\()') { return $false }
        if ($trimmed -notmatch '^(pytest|cargo test|go test|npm test|pnpm test|yarn test|dotnet test)(?:\s|$)') { return $false }
        if (-not (Get-Command rtk -ErrorAction SilentlyContinue)) { return $false }
        return $true
    }

    $execCmd = $effectiveCmd
    if ($UseRtk -and -not $RevertVerify -and (Test-CanWrapWithRtk -CmdString $effectiveCmd)) {
        $execCmd = "rtk " + $effectiveCmd.Trim()
    }

    $runRes = Invoke-TestCmd -CmdString $execCmd
    $rawOutput = $runRes.Output
    $exitCode = $runRes.ExitCode

    $modeLabel = if ($ExpectFail) { "RED (ExpectFail)" } else { "GREEN/SUITE" }
    Write-Host "=== TSTACK TEST RUN ($repoName | $branch | $modeLabel) ===" -ForegroundColor Cyan
    Write-Host ("Command : {0}" -f $execCmd)
    Write-Host ("Lines   : {0} total" -f $rawOutput.Count)

    if ($ExpectFail) {
        if ($exitCode -ne 0) {
            Write-Host ("Result  : PASS [RED VERIFIED] (exit {0})" -f $exitCode) -ForegroundColor Green
            Write-Host ("--- Failure Summary (max {0} lines) ---" -f $TailLines) -ForegroundColor Yellow
            Select-ActionableLines -Lines $rawOutput -MaxLines $TailLines | ForEach-Object { Write-Host $_ }
            exit 0
        } else {
            Write-Host "Result  : FAIL [RED VIOLATION] Test passed before implementation (exit 0)." -ForegroundColor Red
            $rawOutput | Select-Object -Last ([Math]::Min(10, $TailLines)) | ForEach-Object { Write-Host $_ }
            exit 1
        }
    }

    if ($exitCode -eq 0) {
        Write-Host ("Result  : PASS ({0}, exit 0)" -f $runnerLabel) -ForegroundColor Green
        $summaryTail = $rawOutput | Select-Object -Last ([Math]::Min(8, $TailLines))
        if ($summaryTail.Count -gt 0) {
            Write-Host "--- Summary Tail ---" -ForegroundColor DarkGray
            $summaryTail | ForEach-Object { Write-Host $_ }
        }
        exit 0
    } else {
        Write-Host ("Result  : FAIL ({0}, exit {1})" -f $runnerLabel, $exitCode) -ForegroundColor Red
        Write-Host ("--- Failure Summary (max {0} lines) ---" -f $TailLines) -ForegroundColor Yellow
        Select-ActionableLines -Lines $rawOutput -MaxLines $TailLines | ForEach-Object { Write-Host $_ }
        exit $exitCode
    }
} finally {
    Pop-Location
}
