param(
    [string]$RepoPath = ".",
    [string]$BaseBranch = "",
    [ValidateSet("auto", "github", "gitlab", "azure", "bitbucket")]
    [string]$Forge = "auto",
    [switch]$SyncBase,
    [switch]$SkipFetch,
    [switch]$VerifyOnly,
    [switch]$DryRun,
    [string]$Title = "",
    [string]$BodyFile = "",
    [switch]$Draft,
    [string]$LintCommand = "",
    [string]$BuildCommand = "",
    [string]$TestCommand = "",
    [switch]$SkipLint,
    [switch]$SkipBuild,
    [switch]$SkipTests,
    [int]$TailLines = 35
)

$ErrorActionPreference = "Stop"

if ($TailLines -lt 5) { $TailLines = 5 }

if (-not (Test-Path -LiteralPath $RepoPath)) {
    Write-Host "[ERROR] RepoPath not found: '$RepoPath'" -ForegroundColor Red
    exit 1
}

$resolvedBodyFile = ""
if (-not [string]::IsNullOrWhiteSpace($BodyFile)) {
    if (-not (Test-Path -LiteralPath $BodyFile)) {
        Write-Host "[ERROR] BodyFile not found: '$BodyFile'" -ForegroundColor Red
        exit 1
    }
    $resolvedBodyFile = (Resolve-Path -LiteralPath $BodyFile).Path
}

$resolvedRepo = (Resolve-Path -LiteralPath $RepoPath).Path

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

function Invoke-GitCapture {
    param([string[]]$GitArgs)
    return Invoke-ExecCapture -Exe "git" -ExecArgs $GitArgs
}

function Resolve-BaseBranchRef {
    param([string]$Requested)

    if (-not [string]::IsNullOrWhiteSpace($Requested)) {
        $clean = $Requested.Trim() -replace '^origin/', ''
        $checkRemote = Invoke-GitCapture @("rev-parse", "--verify", "--quiet", "refs/remotes/origin/$clean")
        if ($checkRemote.ExitCode -eq 0) { return @{ Name = $clean; Ref = "origin/$clean"; HasRemoteRef = $true } }
        $checkLocal = Invoke-GitCapture @("rev-parse", "--verify", "--quiet", "refs/heads/$clean")
        if ($checkLocal.ExitCode -eq 0) { return @{ Name = $clean; Ref = $clean; HasRemoteRef = $false } }
        return $null
    }

    $originHead = Invoke-GitCapture @("symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    if ($originHead.ExitCode -eq 0 -and $originHead.Output.Count -gt 0) {
        $rawRef = $originHead.Output[0].Trim()
        if ($rawRef -match '^origin/(.+)$') {
            return @{ Name = $Matches[1]; Ref = $rawRef; HasRemoteRef = $true }
        }
    }

    foreach ($candidate in @("main", "master")) {
        $checkRemote = Invoke-GitCapture @("rev-parse", "--verify", "--quiet", "refs/remotes/origin/$candidate")
        if ($checkRemote.ExitCode -eq 0) { return @{ Name = $candidate; Ref = "origin/$candidate"; HasRemoteRef = $true } }
        $checkLocal = Invoke-GitCapture @("rev-parse", "--verify", "--quiet", "refs/heads/$candidate")
        if ($checkLocal.ExitCode -eq 0) { return @{ Name = $candidate; Ref = $candidate; HasRemoteRef = $false } }
    }
    return $null
}

function Detect-ForgeFromUrl {
    param(
        [string]$RemoteUrl,
        [string]$RequestedForge
    )
    if ($RequestedForge -ne "auto") { return $RequestedForge }
    if ([string]::IsNullOrWhiteSpace($RemoteUrl)) { return "unknown" }

    if ($RemoteUrl -match '(?i)github\.com') { return "github" }
    if ($RemoteUrl -match '(?i)(dev\.azure\.com|visualstudio\.com)') { return "azure" }
    if ($RemoteUrl -match '(?i)(gitlab\.com|gitlab\.)') { return "gitlab" }
    if ($RemoteUrl -match '(?i)(bitbucket\.org|bitbucket\.)') { return "bitbucket" }
    return "unknown"
}

function Invoke-PreShipBaseSync {
    param(
        [string]$BaseName,
        [bool]$HasOrigin,
        [bool]$DoSync,
        [bool]$NoFetch
    )
    if (-not $HasOrigin) {
        return @{ Status = "SKIPPED (no origin remote)"; ExitCode = 0; Ref = $BaseName; Conflicts = @() }
    }

    $remoteRef = "origin/$BaseName"
    if (-not $NoFetch) {
        $fetchRes = Invoke-GitCapture @("fetch", "--quiet", "origin", $BaseName)
        if ($fetchRes.ExitCode -ne 0) {
            if ($DoSync) {
                return @{
                    Status    = "FAIL (git fetch origin $BaseName failed; pass -SkipFetch to allow offline local refs)"
                    ExitCode  = 1
                    Ref       = $BaseName
                    Conflicts = @($fetchRes.Output | Select-Object -Last 10)
                }
            }
            return @{ Status = "WARN (git fetch origin $BaseName failed; using local refs)"; ExitCode = 0; Ref = $BaseName; Conflicts = @() }
        }
    }

    $verifyRemote = Invoke-GitCapture @("rev-parse", "--verify", "--quiet", "refs/remotes/$remoteRef")
    if ($verifyRemote.ExitCode -ne 0) {
        return @{ Status = "SKIPPED (no $remoteRef ref)"; ExitCode = 0; Ref = $BaseName; Conflicts = @() }
    }

    $behindRes = Invoke-GitCapture @("rev-list", "--count", "HEAD..$remoteRef")
    $behind = if ($behindRes.ExitCode -eq 0 -and $behindRes.Output.Count -gt 0) { [int]$behindRes.Output[0].Trim() } else { 0 }

    if ($behind -le 0) {
        return @{ Status = "PASS (up-to-date with $remoteRef)"; ExitCode = 0; Ref = $remoteRef; Conflicts = @() }
    }

    # Non-destructive merge conflict check (Git 2.38+ merge-tree --write-tree)
    $mtRes = Invoke-GitCapture @("merge-tree", "--write-tree", "--name-only", "HEAD", $remoteRef)
    if ($mtRes.ExitCode -eq 1) {
        $conflictLines = @($mtRes.Output | Where-Object { $_ -match '^CONFLICT' -or ($_ -notmatch '^[0-9a-f]{40}$' -and -not [string]::IsNullOrWhiteSpace($_)) })
        return @{
            Status    = "FAIL ($behind behind $remoteRef; merge conflict detected)"
            ExitCode  = 1
            Ref       = $remoteRef
            Conflicts = $conflictLines
        }
    }

    if ($DoSync) {
        $mergeRes = Invoke-GitCapture @("merge", "--no-edit", $remoteRef)
        if ($mergeRes.ExitCode -ne 0) {
            $null = Invoke-GitCapture @("merge", "--abort")
            return @{
                Status    = "FAIL (merge $remoteRef conflicted; aborted cleanly)"
                ExitCode  = 1
                Ref       = $remoteRef
                Conflicts = ($mergeRes.Output | Select-Object -Last 15)
            }
        }
        return @{ Status = "SYNCED (merged $behind commit(s) from $remoteRef)"; ExitCode = 0; Ref = $remoteRef; Conflicts = @() }
    }

    return @{ Status = "WARN ($behind commit(s) behind $remoteRef; clean merge — pass -SyncBase to sync)"; ExitCode = 0; Ref = $remoteRef; Conflicts = @() }
}

function Detect-StackCommands {
    $lint = $null
    $build = $null
    $test = $null

    if ((Get-ChildItem -Filter "*.sln" -ErrorAction SilentlyContinue) -or (Get-ChildItem -Filter "*.csproj" -ErrorAction SilentlyContinue)) {
        $build = "dotnet build --nologo --verbosity minimal"
        $test  = "dotnet test --nologo --verbosity minimal"
    } elseif (Test-Path "package.json") {
        $pkg = Get-Content "package.json" -Raw | ConvertFrom-Json -ErrorAction SilentlyContinue
        $pm = if (Test-Path "pnpm-lock.yaml") { "pnpm" } elseif (Test-Path "yarn.lock") { "yarn" } else { "npm" }
        $runPrefix = if ($pm -eq "npm") { "npm run" } else { $pm }
        if ($pkg.scripts) {
            if ($pkg.scripts.lint)  { $lint  = "$runPrefix lint" }
            if ($pkg.scripts.build) { $build = "$runPrefix build" }
            if ($pkg.scripts.test -and ($pkg.scripts.test -notmatch "no test specified")) {
                $test = "$pm test"
            }
        }
    } elseif ((Test-Path "pyproject.toml") -or (Test-Path "pytest.ini") -or (Test-Path "tests")) {
        if (Get-Command ruff -ErrorAction SilentlyContinue) { $lint = "ruff check ." }
        if (Get-Command pytest -ErrorAction SilentlyContinue) { $test = "pytest -q" }
    } elseif (Test-Path "Cargo.toml") {
        $build = "cargo check --quiet"
        $test  = "cargo test --quiet"
        if (Get-Command cargo-clippy -ErrorAction SilentlyContinue) { $lint = "cargo clippy -- -D warnings" }
    } elseif (Test-Path "go.mod") {
        $lint  = "go vet ./..."
        $build = "go build ./..."
        $test  = "go test ./..."
    }

    return @{ Lint = $lint; Build = $build; Test = $test }
}

function Invoke-DiffSecretAudit {
    param([string]$BaseRef)

    $findings = New-Object System.Collections.Generic.List[string]

    $filesRes = Invoke-GitCapture @("diff", "--name-only", "--diff-filter=AM", "$BaseRef..HEAD")
    if ($filesRes.ExitCode -ne 0) {
        $findings.Add("diff:0 [GitDiffError] Could not inspect changed files against '$BaseRef'.")
        return $findings
    }

    foreach ($file in $filesRes.Output) {
        $f = $file.Trim()
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        if ($f -match '(?i)(^|/)\.env(\.(example|sample|template|test))?$') {
            if ($f -notmatch '(?i)\.(example|sample|template|test)$') {
                $findings.Add("${f}:0 [SensitiveFile] Committed .env file detected")
            }
            continue
        }
        if ($f -match '(?i)(^|/)\.env\.(local|prod|production|staging|dev|secret)$') {
            $findings.Add("${f}:0 [SensitiveFile] Committed environment secret file detected")
        } elseif ($f -match '(?i)\.(pem|key|p12|pfx|jks)$') {
            $findings.Add("${f}:0 [SensitiveFile] Private key or certificate bundle detected")
        } elseif ($f -match '(?i)(^|/)(id_rsa|id_ed25519|id_dsa|credentials\.json|service-account.*\.json)$') {
            $findings.Add("${f}:0 [SensitiveFile] Credential/key file detected")
        } elseif ($f -match '(?i)(^|/)(graphify-out|\.tstack)/') {
            $findings.Add("${f}:0 [GeneratedArtifact] Committed graphify-out/ or .tstack/ artifact detected (add to .gitignore or .git/info/exclude)")
        }
    }

    $diffRes = Invoke-GitCapture @("diff", "--no-color", "-U0", "$BaseRef..HEAD")
    if ($diffRes.ExitCode -ne 0) {
        $findings.Add("diff:0 [GitDiffError] Could not inspect diff against '$BaseRef'.")
        return $findings
    }

    $rules = @(
        @{ Name = "PrivateKey";      Pattern = '-----BEGIN (RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----' },
        @{ Name = "AwsAccessKey";    Pattern = '\bAKIA[0-9A-Z]{16}\b' },
        @{ Name = "GitHubToken";     Pattern = '\b(gh[pousr]_[A-Za-z0-9_]{36,}|github_pat_[A-Za-z0-9_]{22,})\b' },
        @{ Name = "SlackToken";      Pattern = '\bxox[baprs]-[A-Za-z0-9-]{10,}\b' },
        @{ Name = "ProviderApiKey";  Pattern = '\bsk-(proj-|ant-api|live_)[A-Za-z0-9_-]{20,}\b' },
        @{ Name = "GoogleApiKey";    Pattern = '\bAIza[0-9A-Za-z\-_]{35}\b' },
        @{ Name = "CredentialedUrl"; Pattern = '(?i)(mongodb(\+srv)?|postgres(ql)?|mysql|redis|amqp)://[^/\s:@]+:[^/\s@]{6,}@' },
        @{ Name = "ConflictMarker";  Pattern = '^(<<<<<<< |=======$|>>>>>>> )' }
    )
    $genericSecretRegex = '(?i)(api[_-]?key|secret[_-]?key|access[_-]?token|private[_-]?key|client[_-]?secret)\s*[:=]\s*["'']([A-Za-z0-9_\-/+=]{16,})["'']'
    $placeholderRegex   = '(?i)(example|dummy|sample|fake|placeholder|changeme|your[_-]|xxxx|test[_-]?key|redacted)'

    $currentFile = "(unknown)"
    $currentLine = 0

    foreach ($line in $diffRes.Output) {
        if ($line -match '^\+\+\+ b/(.+)$') {
            $currentFile = $Matches[1]
            continue
        }
        if ($line -match '^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@') {
            $currentLine = [int]$Matches[1]
            continue
        }
        if ($line.StartsWith("+") -and -not $line.StartsWith("+++")) {
            $added = $line.Substring(1)
            foreach ($rule in $rules) {
                if ($added -match $rule.Pattern) {
                    $findings.Add("${currentFile}:${currentLine} [$($rule.Name)] Potential secret or conflict marker (redacted)")
                }
            }
            if ($added -match $genericSecretRegex) {
                $val = $Matches[2]
                if ($val -notmatch $placeholderRegex) {
                    $findings.Add("${currentFile}:${currentLine} [HardcodedSecret] Potential hardcoded secret assignment (redacted)")
                }
            }
            $currentLine++
        }
    }

    return $findings
}

function Invoke-QualityStep {
    param(
        [string]$Cmd,
        [bool]$Skip,
        [int]$MaxLines
    )
    if ($Skip) { return @{ Status = "SKIPPED (flag)"; ExitCode = 0; Lines = @() } }
    if ([string]::IsNullOrWhiteSpace($Cmd)) { return @{ Status = "SKIPPED (none detected)"; ExitCode = 0; Lines = @() } }

    $rawOutput = @()
    $exitCode = 0
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $global:LASTEXITCODE = 0
        $rawOutput = @(Invoke-Expression "$Cmd 2>&1" | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { $exitCode = $LASTEXITCODE } elseif (-not $?) { $exitCode = 1 }
    } catch {
        $rawOutput += "$_"
        $exitCode = 1
    } finally {
        $ErrorActionPreference = $prevPref
    }

    if ($exitCode -eq 0) { return @{ Status = "PASS ($Cmd)"; ExitCode = 0; Lines = @() } }
    return @{ Status = "FAIL ($Cmd, exit $exitCode)"; ExitCode = $exitCode; Lines = (Select-ActionableLines -Lines $rawOutput -MaxLines $MaxLines) }
}

function Invoke-CreateBitbucketPr {
    param(
        [string]$RemoteUrl,
        [string]$BaseName,
        [string]$HeadBranch,
        [string]$PrTitle,
        [string]$PrBody,
        [bool]$IsDraft
    )
    # 1. Prefer bkt CLI if installed
    if (Get-Command bkt -ErrorAction SilentlyContinue) {
        $bktArgs = @("pr", "create", "--source", $HeadBranch, "--target", $BaseName, "--title", $PrTitle, "--description", $PrBody)
        $res = Invoke-ExecCapture -Exe "bkt" -ExecArgs $bktArgs
        if ($res.ExitCode -eq 0) {
            $url = ($res.Output | Select-String -Pattern 'https?://\S+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1)
            return @{ Ok = $true; Url = $(if ($url) { $url } else { ($res.Output -join " ").Trim() }); Note = "created via bkt" }
        }
        return @{ Ok = $false; Reason = "bkt pr create failed: $(($res.Output | Select-Object -Last 3) -join ' ')" }
    }

    # 2. REST API (Bitbucket Cloud or Bitbucket Server/Data Center)
    $headers = @{ "Accept" = "application/json"; "Content-Type" = "application/json" }
    if ($env:BITBUCKET_TOKEN) {
        $headers["Authorization"] = "Bearer $($env:BITBUCKET_TOKEN)"
    } elseif ($env:BITBUCKET_USERNAME -and ($env:BITBUCKET_APP_PASSWORD -or $env:BITBUCKET_PASSWORD)) {
        $pw = if ($env:BITBUCKET_APP_PASSWORD) { $env:BITBUCKET_APP_PASSWORD } else { $env:BITBUCKET_PASSWORD }
        $pair = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($env:BITBUCKET_USERNAME):$pw"))
        $headers["Authorization"] = "Basic $pair"
    } else {
        return @{ Ok = $false; Manual = $true; Reason = "install 'bkt' CLI or set BITBUCKET_TOKEN (or BITBUCKET_USERNAME + BITBUCKET_APP_PASSWORD)" }
    }

    # Bitbucket Cloud: bitbucket.org/<workspace>/<repo>
    if ($RemoteUrl -match 'bitbucket\.org[:/]([^/]+)/([^/\s]+?)(?:\.git)?$') {
        $ws = $Matches[1]
        $repoSlug = $Matches[2]
        $apiBase = "https://api.bitbucket.org/2.0/repositories/$ws/$repoSlug/pullrequests"
        try {
            $q = [Uri]::EscapeDataString("source.branch.name=""$HeadBranch"" AND destination.branch.name=""$BaseName""")
            $existing = Invoke-RestMethod -Method Get -Uri "${apiBase}?state=OPEN&q=${q}" -Headers $headers -ErrorAction Stop
            if ($existing.values -and $existing.values.Count -gt 0) {
                return @{ Ok = $true; Url = $existing.values[0].links.html.href; Note = "existing" }
            }
            $payload = @{
                title       = $PrTitle
                description = $PrBody
                source      = @{ branch = @{ name = $HeadBranch } }
                destination = @{ branch = @{ name = $BaseName } }
            }
            if ($IsDraft) { $payload["draft"] = $true }
            $created = Invoke-RestMethod -Method Post -Uri $apiBase -Headers $headers -Body ($payload | ConvertTo-Json -Depth 6) -ErrorAction Stop
            return @{ Ok = $true; Url = $created.links.html.href; Note = "created via Bitbucket Cloud API" }
        } catch {
            return @{ Ok = $false; Reason = "Bitbucket Cloud API error: $($_.Exception.Message)" }
        }
    }

    # Bitbucket Server / Data Center: https://<host>/scm/<project>/<repo>.git or ssh://git@<host>[:port]/<project>/<repo>.git
    if ($RemoteUrl -match '^(?:https?://(?:[^@]+@)?([^/]+)(?:/scm)?|ssh://[^@]+@([^:/]+)(?::\d+)?)/([^/]+)/([^/\s]+?)(?:\.git)?$') {
        $bbHost = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
        $proj = $Matches[3]
        $repoSlug = $Matches[4]
        $apiBase = "https://$bbHost/rest/api/1.0/projects/$proj/repos/$repoSlug/pull-requests"
        try {
            $existing = Invoke-RestMethod -Method Get -Uri "${apiBase}?state=OPEN&at=refs/heads/${BaseName}" -Headers $headers -ErrorAction Stop
            if ($existing.values) {
                $matchPr = $existing.values | Where-Object { $_.fromRef.displayId -eq $HeadBranch } | Select-Object -First 1
                if ($matchPr) {
                    return @{ Ok = $true; Url = $matchPr.links.self[0].href; Note = "existing" }
                }
            }
            $payload = @{
                title       = $PrTitle
                description = $PrBody
                fromRef     = @{ id = "refs/heads/$HeadBranch" }
                toRef       = @{ id = "refs/heads/$BaseName" }
            }
            $created = Invoke-RestMethod -Method Post -Uri $apiBase -Headers $headers -Body ($payload | ConvertTo-Json -Depth 6) -ErrorAction Stop
            return @{ Ok = $true; Url = $created.links.self[0].href; Note = "created via Bitbucket Server API" }
        } catch {
            return @{ Ok = $false; Reason = "Bitbucket Server API error: $($_.Exception.Message)" }
        }
    }

    return @{ Ok = $false; Manual = $true; Reason = "could not parse Bitbucket workspace/project from '$RemoteUrl'" }
}

Push-Location $resolvedRepo
try {
    $gitCheck = Invoke-GitCapture @("rev-parse", "--is-inside-work-tree")
    if ($gitCheck.ExitCode -ne 0) {
        Write-Host "[ERROR] '$resolvedRepo' is not a Git repository." -ForegroundColor Red
        exit 1
    }

    $repoTop = (Resolve-Path (Invoke-GitCapture @("rev-parse", "--show-toplevel")).Output[0].Trim()).Path
    $repoName = Split-Path -Leaf $repoTop
    $branch = ((Invoke-GitCapture @("branch", "--show-current")).Output -join "").Trim()

    if ([string]::IsNullOrWhiteSpace($branch)) {
        Write-Host "[ERROR] Detached HEAD in '$repoName'. Checkout a named feat/<slug> branch before shipping." -ForegroundColor Red
        exit 1
    }
    if ($branch -in @("main", "master")) {
        Write-Host "[ERROR] Refusing to ship from protected branch '$branch' in '$repoName'. Use an isolated feat/<slug> worktree." -ForegroundColor Red
        exit 1
    }

    $dirty = Invoke-GitCapture @("status", "--porcelain")
    $dirtyLines = @($dirty.Output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($dirtyLines.Count -gt 0) {
        Write-Host "[ERROR] Dirty working tree in '$repoName' ($($dirtyLines.Count) uncommitted item(s)). Commit or clean before shipping:" -ForegroundColor Red
        $dirtyLines | Select-Object -First 15 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        exit 1
    }

    $remoteRes = Invoke-GitCapture @("remote", "get-url", "origin")
    $hasOrigin = ($remoteRes.ExitCode -eq 0 -and $remoteRes.Output.Count -gt 0)
    $remoteUrl = if ($hasOrigin) { $remoteRes.Output[0].Trim() } else { "" }
    $detectedForge = Detect-ForgeFromUrl -RemoteUrl $remoteUrl -RequestedForge $Forge

    $baseInfo = Resolve-BaseBranchRef -Requested $BaseBranch
    if ($null -eq $baseInfo) {
        Write-Host "[ERROR] Could not determine base branch in '$repoName'. Pass -BaseBranch <branch>." -ForegroundColor Red
        exit 1
    }

    # 1. Pre-Ship Base Sync (Claude /ship style)
    $syncRes = Invoke-PreShipBaseSync -BaseName $baseInfo.Name -HasOrigin $hasOrigin -DoSync ([bool]$SyncBase) -NoFetch ([bool]$SkipFetch)
    $diffBaseRef = if ($syncRes.Ref) { $syncRes.Ref } else { $baseInfo.Ref }

    $aheadRes = Invoke-GitCapture @("rev-list", "--count", "$diffBaseRef..HEAD")
    $commitsAhead = if ($aheadRes.ExitCode -eq 0 -and $aheadRes.Output.Count -gt 0) { [int]$aheadRes.Output[0].Trim() } else { 0 }
    if ($commitsAhead -le 0 -and $syncRes.ExitCode -eq 0) {
        Write-Host "[ERROR] Branch '$branch' has 0 commits ahead of '$diffBaseRef' in '$repoName'." -ForegroundColor Red
        exit 1
    }

    # 2. Secret & Diff Hygiene Audit
    $secretFindings = if ($syncRes.ExitCode -eq 0) { Invoke-DiffSecretAudit -BaseRef $diffBaseRef } else { New-Object System.Collections.Generic.List[string] }
    $secretStatus = if ($syncRes.ExitCode -ne 0) { "SKIPPED (base conflict)" } elseif ($secretFindings.Count -eq 0) { "PASS (0 findings)" } else { "FAIL ($($secretFindings.Count) finding(s))" }

    # 3. Lint, Build, Full Test Suite
    $detected = Detect-StackCommands
    $effLint  = if (-not [string]::IsNullOrWhiteSpace($LintCommand))  { $LintCommand.Trim() }  else { $detected.Lint }
    $effBuild = if (-not [string]::IsNullOrWhiteSpace($BuildCommand)) { $BuildCommand.Trim() } else { $detected.Build }
    $effTest  = if (-not [string]::IsNullOrWhiteSpace($TestCommand))  { $TestCommand.Trim() }  else { $detected.Test }

    if ($syncRes.ExitCode -eq 0) {
        $lintRes  = Invoke-QualityStep -Cmd $effLint  -Skip ([bool]$SkipLint)  -MaxLines $TailLines
        $buildRes = Invoke-QualityStep -Cmd $effBuild -Skip ([bool]$SkipBuild) -MaxLines $TailLines
        $testRes  = Invoke-QualityStep -Cmd $effTest  -Skip ([bool]$SkipTests) -MaxLines $TailLines
    } else {
        $lintRes  = @{ Status = "SKIPPED (base conflict)"; ExitCode = 0; Lines = @() }
        $buildRes = @{ Status = "SKIPPED (base conflict)"; ExitCode = 0; Lines = @() }
        $testRes  = @{ Status = "SKIPPED (base conflict)"; ExitCode = 0; Lines = @() }
    }

    $modeLabel = if ($VerifyOnly) { "VERIFY-ONLY" } elseif ($DryRun) { "DRY-RUN" } else { "SHIP" }
    Write-Host "=== TSTACK SHIP ($repoName | $branch -> $($baseInfo.Name) | $detectedForge | $modeLabel) ===" -ForegroundColor Cyan
    Write-Host ("BaseSync: {0}" -f $syncRes.Status)
    Write-Host ("Commits : {0} ahead of {1}" -f $commitsAhead, $diffBaseRef)
    Write-Host ("Secrets : {0}" -f $secretStatus)
    Write-Host ("Lint    : {0}" -f $lintRes.Status)
    Write-Host ("Build   : {0}" -f $buildRes.Status)
    Write-Host ("Tests   : {0}" -f $testRes.Status)

    $failed = $false
    if ($syncRes.ExitCode -ne 0) {
        $failed = $true
        Write-Host "--- Base Sync Conflict Details ---" -ForegroundColor Red
        $syncRes.Conflicts | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    }
    if ($secretFindings.Count -gt 0) {
        $failed = $true
        Write-Host "--- Secret / Hygiene Findings ---" -ForegroundColor Red
        $secretFindings | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    }
    if ($lintRes.ExitCode -ne 0) { $failed = $true; Write-Host "--- Lint Failure Tail ---" -ForegroundColor Red; $lintRes.Lines | ForEach-Object { Write-Host $_ } }
    if ($buildRes.ExitCode -ne 0) { $failed = $true; Write-Host "--- Build Failure Tail ---" -ForegroundColor Red; $buildRes.Lines | ForEach-Object { Write-Host $_ } }
    if ($testRes.ExitCode -ne 0) { $failed = $true; Write-Host "--- Test Failure Tail ---" -ForegroundColor Red; $testRes.Lines | ForEach-Object { Write-Host $_ } }

    if ($failed) {
        Write-Host "Result  : FAIL (pre-ship checks blocked push/PR)" -ForegroundColor Red
        exit 1
    }

    if ($VerifyOnly) {
        Write-Host "Result  : PASS (verified; no push or PR created)" -ForegroundColor Green
        exit 0
    }

    $prTitle = $Title.Trim()
    if ([string]::IsNullOrWhiteSpace($prTitle)) {
        $subjRes = Invoke-GitCapture @("log", "-1", "--pretty=%s")
        $prTitle = if ($subjRes.ExitCode -eq 0 -and $subjRes.Output.Count -gt 0) { $subjRes.Output[0].Trim() } else { "feat: $branch" }
    }

    $commitList = (Invoke-GitCapture @("log", "--oneline", "$diffBaseRef..HEAD")).Output -join "`n"
    $prBodyText = if ($resolvedBodyFile) {
        Get-Content -LiteralPath $resolvedBodyFile -Raw -Encoding UTF8
    } else {
@"
## Why
Changes on branch ``$branch`` targeting ``$($baseInfo.Name)``.

## What changed
$commitList

## Verification
- BaseSync: $($syncRes.Status)
- Secrets: $secretStatus
- Lint: $($lintRes.Status)
- Build: $($buildRes.Status)
- Tests: $($testRes.Status)
"@
    }

    if ($DryRun) {
        Write-Host "--- Dry-Run Plan ($detectedForge) ---" -ForegroundColor Yellow
        Write-Host ("Would run: git push -u origin {0}" -f $branch)
        $draftFlag = if ($Draft) { " --draft" } else { "" }
        switch ($detectedForge) {
            "github"    { Write-Host ("Would run: gh pr create --base {0} --head {1} --title `"{2}`"{3}" -f $baseInfo.Name, $branch, $prTitle, $draftFlag) }
            "gitlab"    { Write-Host ("Would run: glab mr create --source-branch {0} --target-branch {1} --title `"{2}`"{3} --yes" -f $branch, $baseInfo.Name, $prTitle, $draftFlag) }
            "azure"     { Write-Host ("Would run: az repos pr create --source-branch {0} --target-branch {1} --title `"{2}`"{3}" -f $branch, $baseInfo.Name, $prTitle, $(if ($Draft) { " --draft true" } else { "" })) }
            "bitbucket" { Write-Host ("Would run: Bitbucket PR create (bkt CLI or REST API) {0} -> {1} title=`"{2}`"{3}" -f $branch, $baseInfo.Name, $prTitle, $draftFlag) }
            default     { Write-Host "Would prompt: Manual PR creation (unrecognized forge)" }
        }
        Write-Host "Result  : PASS (dry-run complete; no remote changes made)" -ForegroundColor Green
        exit 0
    }

    # 4. Push Branch Safely (never force-push)
    if (-not $hasOrigin) {
        Write-Host "[ERROR] No 'origin' remote configured in '$repoName'." -ForegroundColor Red
        exit 1
    }

    $pushRes = Invoke-GitCapture @("push", "-u", "origin", $branch)
    if ($pushRes.ExitCode -ne 0) {
        Write-Host "[ERROR] git push failed in '$repoName'. Never force-push automatically; inspect remote divergence." -ForegroundColor Red
        $pushRes.Output | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
        exit $pushRes.ExitCode
    }
    Write-Host ("Push    : PASS (origin/{0})" -f $branch) -ForegroundColor Green
    $forgePushUrl = ($pushRes.Output | Select-String -Pattern 'https?://\S+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -First 1)

    # 5. Multi-Forge Pull/Merge Request Creation
    switch ($detectedForge) {
        "github" {
            if ((Get-Command gh -ErrorAction SilentlyContinue) -and ((Invoke-ExecCapture -Exe "gh" -ExecArgs @("auth", "status")).ExitCode -eq 0)) {
                $ex = Invoke-ExecCapture -Exe "gh" -ExecArgs @("pr", "view", $branch, "--json", "url", "--jq", ".url")
                if ($ex.ExitCode -eq 0 -and ($ex.Output -join "").Trim()) {
                    Write-Host ("PR URL  : {0} (existing)" -f ($ex.Output -join "").Trim()) -ForegroundColor Green
                    Write-Host "Result  : PASS (pushed & existing GitHub PR verified)" -ForegroundColor Green
                    exit 0
                }
                $ghArgs = @("pr", "create", "--base", $baseInfo.Name, "--head", $branch, "--title", $prTitle)
                if ($resolvedBodyFile) { $ghArgs += @("--body-file", $resolvedBodyFile) } else { $ghArgs += @("--body", $prBodyText) }
                if ($Draft) { $ghArgs += "--draft" }
                $prRes = Invoke-ExecCapture -Exe "gh" -ExecArgs $ghArgs
                if ($prRes.ExitCode -ne 0) {
                    Write-Host "[ERROR] gh pr create failed (branch already pushed):" -ForegroundColor Red
                    $prRes.Output | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
                    exit $prRes.ExitCode
                }
                $url = ($prRes.Output | Where-Object { $_ -match 'https?://' } | Select-Object -Last 1)
                Write-Host ("PR URL  : {0}" -f $(if ($url) { $url.Trim() } else { ($prRes.Output -join " ").Trim() })) -ForegroundColor Green
                Write-Host "Result  : PASS (pushed & GitHub PR created)" -ForegroundColor Green
                exit 0
            }
            Write-Host "PR URL  : MANUAL (gh CLI missing or unauthenticated)" -ForegroundColor Yellow
            if ($forgePushUrl) { Write-Host ("Create  : {0}" -f $forgePushUrl) -ForegroundColor Cyan }
            Write-Host "Result  : PASS (branch pushed; open PR in GitHub UI)" -ForegroundColor Green
            exit 0
        }
        "gitlab" {
            if ((Get-Command glab -ErrorAction SilentlyContinue) -and ((Invoke-ExecCapture -Exe "glab" -ExecArgs @("auth", "status")).ExitCode -eq 0)) {
                $ex = Invoke-ExecCapture -Exe "glab" -ExecArgs @("mr", "view", $branch)
                $exUrl = ($ex.Output | Select-String -Pattern 'https?://\S+/merge_requests/\d+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -First 1)
                if ($ex.ExitCode -eq 0 -and $exUrl) {
                    Write-Host ("PR URL  : {0} (existing)" -f $exUrl) -ForegroundColor Green
                    Write-Host "Result  : PASS (pushed & existing GitLab MR verified)" -ForegroundColor Green
                    exit 0
                }
                $glArgs = @("mr", "create", "--source-branch", $branch, "--target-branch", $baseInfo.Name, "--title", $prTitle, "--description", $prBodyText, "--yes")
                if ($Draft) { $glArgs += "--draft" }
                $mrRes = Invoke-ExecCapture -Exe "glab" -ExecArgs $glArgs
                if ($mrRes.ExitCode -ne 0) {
                    Write-Host "[ERROR] glab mr create failed (branch already pushed):" -ForegroundColor Red
                    $mrRes.Output | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
                    exit $mrRes.ExitCode
                }
                $url = ($mrRes.Output | Select-String -Pattern 'https?://\S+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1)
                Write-Host ("PR URL  : {0}" -f $(if ($url) { $url } else { ($mrRes.Output -join " ").Trim() })) -ForegroundColor Green
                Write-Host "Result  : PASS (pushed & GitLab MR created)" -ForegroundColor Green
                exit 0
            }
            Write-Host "PR URL  : MANUAL (glab CLI missing or unauthenticated)" -ForegroundColor Yellow
            if ($forgePushUrl) { Write-Host ("Create  : {0}" -f $forgePushUrl) -ForegroundColor Cyan }
            Write-Host "Result  : PASS (branch pushed; open MR in GitLab UI)" -ForegroundColor Green
            exit 0
        }
        "azure" {
            if ((Get-Command az -ErrorAction SilentlyContinue) -and ((Invoke-ExecCapture -Exe "az" -ExecArgs @("account", "show")).ExitCode -eq 0)) {
                $ex = Invoke-ExecCapture -Exe "az" -ExecArgs @("repos", "pr", "list", "--source-branch", $branch, "--target-branch", $baseInfo.Name, "--status", "active", "--output", "json")
                if ($ex.ExitCode -eq 0) {
                    $exList = ($ex.Output -join "`n") | ConvertFrom-Json -ErrorAction SilentlyContinue
                    if ($exList -and $exList.Count -gt 0) {
                        $prObj = $exList[0]
                        $exUrl = if ($prObj.repository.webUrl) { "$($prObj.repository.webUrl)/pullrequest/$($prObj.pullRequestId)" } else { "PR #$($prObj.pullRequestId)" }
                        Write-Host ("PR URL  : {0} (existing)" -f $exUrl) -ForegroundColor Green
                        Write-Host "Result  : PASS (pushed & existing Azure DevOps PR verified)" -ForegroundColor Green
                        exit 0
                    }
                }
                $azArgs = @("repos", "pr", "create", "--source-branch", $branch, "--target-branch", $baseInfo.Name, "--title", $prTitle, "--description", $prBodyText, "--output", "json")
                if ($Draft) { $azArgs += @("--draft", "true") }
                $prRes = Invoke-ExecCapture -Exe "az" -ExecArgs $azArgs
                if ($prRes.ExitCode -ne 0) {
                    Write-Host "[ERROR] az repos pr create failed (branch already pushed):" -ForegroundColor Red
                    $prRes.Output | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
                    exit $prRes.ExitCode
                }
                $createdObj = ($prRes.Output -join "`n") | ConvertFrom-Json -ErrorAction SilentlyContinue
                $prUrl = if ($createdObj -and $createdObj.repository.webUrl) { "$($createdObj.repository.webUrl)/pullrequest/$($createdObj.pullRequestId)" } elseif ($createdObj) { "PR #$($createdObj.pullRequestId)" } else { ($prRes.Output -join " ").Trim() }
                Write-Host ("PR URL  : {0}" -f $prUrl) -ForegroundColor Green
                Write-Host "Result  : PASS (pushed & Azure DevOps PR created)" -ForegroundColor Green
                exit 0
            }
            Write-Host "PR URL  : MANUAL (az CLI / azure-devops extension missing or unauthenticated)" -ForegroundColor Yellow
            if ($forgePushUrl) { Write-Host ("Create  : {0}" -f $forgePushUrl) -ForegroundColor Cyan }
            Write-Host "Result  : PASS (branch pushed; open PR in Azure DevOps UI)" -ForegroundColor Green
            exit 0
        }
        "bitbucket" {
            $bbRes = Invoke-CreateBitbucketPr -RemoteUrl $remoteUrl -BaseName $baseInfo.Name -HeadBranch $branch -PrTitle $prTitle -PrBody $prBodyText -IsDraft ([bool]$Draft)
            if ($bbRes.Ok) {
                Write-Host ("PR URL  : {0} ({1})" -f $bbRes.Url, $bbRes.Note) -ForegroundColor Green
                Write-Host "Result  : PASS (pushed & Bitbucket PR ready)" -ForegroundColor Green
                exit 0
            }
            if ($bbRes.Manual) {
                Write-Host ("PR URL  : MANUAL ({0})" -f $bbRes.Reason) -ForegroundColor Yellow
                if ($forgePushUrl) { Write-Host ("Create  : {0}" -f $forgePushUrl) -ForegroundColor Cyan }
                Write-Host "Result  : PASS (branch pushed; open PR in Bitbucket UI)" -ForegroundColor Green
                exit 0
            }
            Write-Host ("[ERROR] Bitbucket PR creation failed (branch already pushed): {0}" -f $bbRes.Reason) -ForegroundColor Red
            exit 1
        }
        default {
            Write-Host "PR URL  : MANUAL (unrecognized forge; pass -Forge github|gitlab|azure|bitbucket)" -ForegroundColor Yellow
            if ($forgePushUrl) { Write-Host ("Create  : {0}" -f $forgePushUrl) -ForegroundColor Cyan }
            Write-Host "Result  : PASS (branch pushed; open PR in forge UI)" -ForegroundColor Green
            exit 0
        }
    }
} finally {
    Pop-Location
}
