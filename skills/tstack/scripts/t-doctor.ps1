$ErrorActionPreference = "SilentlyContinue"

function Test-RtkIdentity {
    param([string]$BinaryPath)
    if ([string]::IsNullOrWhiteSpace($BinaryPath)) { return $false }
    try {
        $null = & $BinaryPath gain --help 2>$null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Check-Tool {
    param(
        [string]$Name,
        [string]$Tier,
        [string[]]$Commands,
        [string[]]$ExtraPaths,
        [string]$IgnorePattern = "",
        [switch]$VerifyRtk
    )

    foreach ($cmd in $Commands) {
        $foundAll = Get-Command $cmd -All -ErrorAction SilentlyContinue
        foreach ($item in $foundAll) {
            if ($IgnorePattern -and ($item.Source -match $IgnorePattern)) {
                continue
            }
            if ($VerifyRtk -and -not (Test-RtkIdentity -BinaryPath $item.Source)) {
                return [PSCustomObject]@{ Tier = $Tier; Tool = $Name; Status = "WARN (not rtk-ai)"; Location = $item.Source }
            }
            return [PSCustomObject]@{ Tier = $Tier; Tool = $Name; Status = "INSTALLED"; Location = $item.Source }
        }
    }

    foreach ($path in $ExtraPaths) {
        if (Test-Path $path) {
            if ($VerifyRtk -and -not (Test-RtkIdentity -BinaryPath $path)) {
                return [PSCustomObject]@{ Tier = $Tier; Tool = $Name; Status = "WARN (not rtk-ai)"; Location = $path }
            }
            return [PSCustomObject]@{ Tier = $Tier; Tool = $Name; Status = "INSTALLED (Unlinked)"; Location = $path }
        }
    }

    return [PSCustomObject]@{ Tier = $Tier; Tool = $Name; Status = "MISSING"; Location = "-" }
}

function Get-DetectedPackageManagers {
    $candidates = @("winget", "uv", "pipx", "cargo", "scoop", "choco")
    $found = @()
    foreach ($pm in $candidates) {
        if (Get-Command $pm -ErrorAction SilentlyContinue) {
            $found += $pm
        }
    }
    return $found
}

function Get-ForgeStatus {
    param([bool]$InGitRepo)

    if (-not $InGitRepo) {
        return $null
    }

    $remoteUrl = (git remote get-url origin 2>$null)
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($remoteUrl)) {
        return [PSCustomObject]@{ Forge = "Local-only"; CLI = "-"; Status = "N/A"; Auth = "No origin remote" }
    }

    $url = $remoteUrl.Trim()
    if ($url -match '(?i)github\.com') {
        $cli = Get-Command gh -ErrorAction SilentlyContinue
        if (-not $cli) {
            return [PSCustomObject]@{ Forge = "GitHub"; CLI = "gh"; Status = "MISSING"; Auth = "-" }
        }
        $null = gh auth status 2>$null
        $auth = if ($LASTEXITCODE -eq 0) { "Authenticated" } else { "Not logged in (run: gh auth login)" }
        return [PSCustomObject]@{ Forge = "GitHub"; CLI = "gh"; Status = "INSTALLED"; Auth = $auth }
    }

    if ($url -match '(?i)gitlab') {
        $cli = Get-Command glab -ErrorAction SilentlyContinue
        if (-not $cli) {
            return [PSCustomObject]@{ Forge = "GitLab"; CLI = "glab"; Status = "MISSING"; Auth = "-" }
        }
        $null = glab auth status 2>$null
        $auth = if ($LASTEXITCODE -eq 0) { "Authenticated" } else { "Not logged in (run: glab auth login)" }
        return [PSCustomObject]@{ Forge = "GitLab"; CLI = "glab"; Status = "INSTALLED"; Auth = $auth }
    }

    if ($url -match '(?i)(dev\.azure\.com|visualstudio\.com)') {
        $cli = Get-Command az -ErrorAction SilentlyContinue
        if (-not $cli) {
            return [PSCustomObject]@{ Forge = "Azure DevOps"; CLI = "az"; Status = "MISSING"; Auth = "-" }
        }
        $ext = (az extension list --query "[?name=='azure-devops'].name" -o tsv 2>$null)
        $hasExt = -not [string]::IsNullOrWhiteSpace($ext)
        $auth = if ($hasExt) { "azure-devops ext ready" } else { "Missing ext (run: az extension add --name azure-devops)" }
        return [PSCustomObject]@{ Forge = "Azure DevOps"; CLI = "az"; Status = "INSTALLED"; Auth = $auth }
    }

    if ($url -match '(?i)bitbucket') {
        $cli = Get-Command bkt -ErrorAction SilentlyContinue
        $hasToken = -not [string]::IsNullOrWhiteSpace($env:BITBUCKET_TOKEN)
        if ($cli) {
            $auth = if ($hasToken) { "bkt + BITBUCKET_TOKEN set" } else { "bkt installed (verify auth)" }
            return [PSCustomObject]@{ Forge = "Bitbucket"; CLI = "bkt"; Status = "INSTALLED"; Auth = $auth }
        }
        if ($hasToken) {
            return [PSCustomObject]@{ Forge = "Bitbucket"; CLI = "BITBUCKET_TOKEN"; Status = "INSTALLED"; Auth = "Env token set" }
        }
        return [PSCustomObject]@{ Forge = "Bitbucket"; CLI = "bkt / BITBUCKET_TOKEN"; Status = "MISSING"; Auth = "Set BITBUCKET_TOKEN or install bkt" }
    }

    return [PSCustomObject]@{ Forge = "Custom"; CLI = "-"; Status = "N/A"; Auth = $url }
}

$localBin = "$env:USERPROFILE\.local\bin"
$cargoBin = "$env:USERPROFILE\.cargo\bin"
$wingetLinks = "$env:LOCALAPPDATA\Microsoft\WinGet\Links"
$mcpConfigs = @(
    "$env:USERPROFILE\.gemini\antigravity\mcp_config.json",
    "$env:USERPROFILE\.claude.json",
    "$env:USERPROFILE\.codex\config.toml"
)

# 1. Check Core Binaries (Ignore WindowsApps\wt.exe which is Windows Terminal)
$results = @(
    (Check-Tool -Name "Git"                -Tier "Required"    -Commands @("git")           -ExtraPaths @()),
    (Check-Tool -Name "Worktrunk (git-wt)" -Tier "Recommended" -Commands @("git-wt", "wt")  -ExtraPaths @("$wingetLinks\git-wt.exe", "$localBin\git-wt.exe", "$cargoBin\wt.exe") -IgnorePattern "WindowsApps\\wt\.exe$"),
    (Check-Tool -Name "Graphify"           -Tier "Recommended" -Commands @("graphify")      -ExtraPaths @("$localBin\graphify.exe")),
    (Check-Tool -Name "RTK"                -Tier "Recommended" -Commands @("rtk")           -ExtraPaths @("$wingetLinks\rtk.exe", "$localBin\rtk.exe", "$cargoBin\rtk.exe") -VerifyRtk),
    (Check-Tool -Name "Headroom"           -Tier "Optional"    -Commands @("headroom")      -ExtraPaths @("$localBin\headroom.exe"))
)

# 1b. Git identity health check (read-only)
$gitIdentity = "N/A"
if (($results | Where-Object { $_.Tool -eq "Git" }).Status -eq "INSTALLED") {
    $gitName = (git config user.name 2>$null)
    $gitEmail = (git config user.email 2>$null)
    if ([string]::IsNullOrWhiteSpace($gitName) -or [string]::IsNullOrWhiteSpace($gitEmail)) {
        $gitIdentity = "WARN (user.name or user.email not set)"
    } else {
        $gitIdentity = "OK ($gitName <$gitEmail>)"
    }
}

$pkgManagers = Get-DetectedPackageManagers
$pmSummary = if ($pkgManagers.Count -gt 0) { $pkgManagers -join ", " } else { "none detected" }

# 2. Check MCP / Config Registration
$mcpStatus = @()
$hasUnconfiguredMcp = $false
$anyJevMcp = $false
foreach ($cfg in $mcpConfigs) {
    if (Test-Path $cfg) {
        $raw = Get-Content $cfg -Raw
        $hasGraphify = $false
        $hasHeadroom = $false
        $hasJev = $false
        if ($cfg -match '\.json$') {
            try {
                $parsed = $raw | ConvertFrom-Json
                if ($null -ne $parsed.mcpServers) {
                    $hasGraphify = ($null -ne $parsed.mcpServers.graphify)
                    $hasHeadroom = ($null -ne $parsed.mcpServers.headroom)
                    $hasJev = ($null -ne $parsed.mcpServers.'jev-proxy')
                }
            } catch {
                $hasGraphify = $raw -match '"graphify"\s*:'
                $hasHeadroom = $raw -match '"headroom"\s*:'
                $hasJev = $raw -match '"jev-proxy"\s*:'
            }
        } else {
            $hasGraphify = $raw -match '(?m)^\[mcp_servers\.graphify\]'
            $hasHeadroom = $raw -match '(?m)^\[mcp_servers\.headroom\]'
            $hasJev = $raw -match '(?m)^\[mcp_servers\.jev-proxy\]'
        }
        if (-not $hasGraphify) { $hasUnconfiguredMcp = $true }
        if ($hasJev) { $anyJevMcp = $true }
        $mcpStatus += [PSCustomObject]@{
            Config   = (Split-Path $cfg -Leaf)
            Graphify = if ($hasGraphify) { "Configured" } else { "Not set" }
            Headroom = if ($hasHeadroom) { "Configured (optional)" } else { "Not set (optional)" }
            JevProxy = if ($hasJev) { "Configured (opt-in)" } else { "Not set (optional)" }
        }
    }
}
$jevMcpStatus = if ($anyJevMcp) { "Configured (opt-in)" } else { "Not set (optional)" }

# 3. Check Git repo & Forge CLI (read-only)
$inGitRepo = $false
$null = git rev-parse --is-inside-work-tree 2>$null
if ($LASTEXITCODE -eq 0) { $inGitRepo = $true }
$forgeInfo = Get-ForgeStatus -InGitRepo $inGitRepo

# 3b. Harness / Agentic Readiness Checks (read-only: AGY hooks, Codex multi_agent, Model Profile, Project Test Runner)
$agyPluginRoot = "$env:USERPROFILE\.gemini\config\plugins\t-stack"
$agyHooksOk = (Test-Path "$agyPluginRoot\plugin.json") -and (Test-Path "$agyPluginRoot\hooks.json")
$agyShadowed = Test-Path "$env:USERPROFILE\.gemini\config\skills\tstack\SKILL.md"
$agyStatus = if ($agyHooksOk -and -not $agyShadowed) {
    "OK (plugin + hooks.json ready)"
} elseif ($agyShadowed) {
    "WARN (shadowed standalone skill in ~/.gemini/config/skills/tstack)"
} elseif (Test-Path "$agyPluginRoot\plugin.json") {
    "WARN (plugin installed, missing root hooks.json — re-run scripts/install.ps1)"
} else {
    "Not installed globally"
}

$codexCfg = "$env:USERPROFILE\.codex\config.toml"
$codexAgentStatus = "N/A (no ~/.codex/config.toml)"
if (Test-Path $codexCfg) {
    $cRaw = Get-Content $codexCfg -Raw
    $hasMultiAgent = $cRaw -match '(?m)^\s*multi_agent\s*=\s*true\b'
    $hasDefaultSubModel = $cRaw -match '(?m)^\s*default_subagent_model\s*='
    $codexAgentStatus = if ($hasMultiAgent -and $hasDefaultSubModel) {
        "OK (multi_agent=true, default_subagent_model set)"
    } elseif ($hasMultiAgent) {
        "OK (multi_agent=true; default_subagent_model optional)"
    } else {
        "Not set (enable [features] multi_agent = true via /t-setup -EnableCodexMultiAgent)"
    }
}

function Get-ModelProfileStatus {
    $envOverride = $env:TSTACK_MODELS_FILE
    $candidatePaths = if (-not [string]::IsNullOrWhiteSpace($envOverride)) {
        @($envOverride.Trim())
    } else {
        @(
            "$env:USERPROFILE\.gemini\config\tstack-models.md",
            "$env:USERPROFILE\.agents\tstack-models.md"
        )
    }

    $targetPath = $null
    foreach ($mp in $candidatePaths) {
        if (Test-Path -LiteralPath $mp) {
            $targetPath = $mp
            break
        }
    }
    if (-not $targetPath) {
        return "Default (medium; optional via /t-setup -ConfigureModels)"
    }

    $validBudgets = @("small", "medium", "large", "inherit-parent")
    $validJev = @("disabled", "enabled")
    $v2Keys = @(
        "phase0-main", "phase1-main", "phase2-main", "phase3-main", "phase4-main",
        "builder-check", "goldfish-critic", "arena-candidate", "arena-judge",
        "task-implementer-mechanical", "task-implementer-standard", "task-review",
        "fix-escalation", "final-review", "browser-verify", "goldfish-diff-audit"
    )
    $v1Keys = @("goldfish-audit", "final-review", "browser-verify", "subagent-implementer")

    $rawText = [System.IO.File]::ReadAllText($targetPath, [System.Text.Encoding]::UTF8)
    if ($rawText.Length -gt 0 -and $rawText[0] -eq [char]0xFEFF) {
        $rawText = $rawText.Substring(1)
    }
    $rawLines = $rawText -replace "`r", "" -split "`n"

    $isV2 = $false
    $budgetVal = $null
    $jevVal = "disabled"
    $malformed = $false

    foreach ($ln in $rawLines) {
        if ($ln.Trim() -match '^#\s*schema:\s*v2\s*$') { $isV2 = $true; break }
    }

    foreach ($ln in $rawLines) {
        $t = $ln.Trim()
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        if ($t -match '^#\s*schema:\s*(.*)$') {
            if ($Matches[1].Trim().ToLowerInvariant() -eq "v2") { $isV2 = $true } else { $malformed = $true }
            continue
        }
        if ($t -match '^#\s*budget:\s*(.*)$') {
            $b = $Matches[1].Trim().ToLowerInvariant()
            if ($validBudgets -contains $b) { $budgetVal = $b } else { $malformed = $true }
            continue
        }
        if ($t -match '^#\s*jev:\s*(.*)$') {
            $j = $Matches[1].Trim().ToLowerInvariant()
            if ($validJev -contains $j) { $jevVal = $j } else { $malformed = $true }
            continue
        }
        if ($t.StartsWith("#")) { continue }

        if ($t -match '^([a-zA-Z0-9_-]+)\s*:\s*(.*)$') {
            $k = $Matches[1].Trim().ToLowerInvariant()
            $v = $Matches[2].Trim()
            if (-not $isV2) {
                $vLow = $v.ToLowerInvariant()
                switch ($vLow) {
                    "pro (high reasoning)" { $v = "high" }
                    "pro"                  { $v = "high" }
                    "flash"                { $v = "fast" }
                    "flash_lite"           { $v = "lite" }
                    "inherit-parent"       { $v = "inherit" }
                    "auto"                 { $v = "inherit" }
                }
                if (($v2Keys -notcontains $k) -and ($v1Keys -notcontains $k)) {
                    $malformed = $true
                }
            } else {
                if ($v2Keys -notcontains $k) {
                    $malformed = $true
                }
            }
            if ([string]::IsNullOrWhiteSpace($v) -or ($v -notmatch '^[a-zA-Z0-9._:/-]+$')) {
                $malformed = $true
            }
        } else {
            $malformed = $true
        }
    }

    if (-not $budgetVal) { $malformed = $true }
    if ($malformed) {
        return "WARN (malformed budget/values/keys; using fallback @ $targetPath)"
    }
    $schemaLabel = if ($isV2) { "v2" } else { "v1 compat" }
    return "Configured (budget: $budgetVal, schema: $schemaLabel, jev: $jevVal @ $targetPath)"
}

$modelProfileStatus = Get-ModelProfileStatus

$detectedRunners = @()
if (Test-Path "package.json") { $detectedRunners += "Node (package.json)" }
if ((Test-Path "pyproject.toml") -or (Test-Path "pytest.ini") -or (Test-Path "setup.py")) { $detectedRunners += "Python (pytest)" }
if ((Get-ChildItem -Filter "*.csproj" -ErrorAction SilentlyContinue) -or (Get-ChildItem -Filter "*.sln" -ErrorAction SilentlyContinue)) { $detectedRunners += ".NET (dotnet test)" }
if (Test-Path "go.mod") { $detectedRunners += "Go (go test ./...)" }
if (Test-Path "Cargo.toml") { $detectedRunners += "Rust (cargo test)" }
if (Test-Path "Makefile") { $detectedRunners += "Make (Makefile)" }
if (Test-Path "evals\run_evals.py") { $detectedRunners += "Repo evals (evals/run_evals.py)" }

$verifySkills = @()
foreach ($vRoot in @(".agents/skills", ".gemini/skills", ".claude/skills", ".cursor/skills")) {
    $vRootNative = $vRoot.Replace("/", "\")
    if (Test-Path $vRootNative) {
        $foundDirs = Get-ChildItem -Path $vRootNative -Filter "verify-*" -Directory -ErrorAction SilentlyContinue
        foreach ($vd in $foundDirs) {
            if (Test-Path (Join-Path $vd.FullName "SKILL.md")) {
                $verifySkills += ("{0} @ {1}/{0}" -f $vd.Name, $vRoot)
            }
        }
    }
}
if ($verifySkills.Count -gt 0) {
    $detectedRunners += ("Project verify harness ({0})" -f ($verifySkills -join "; "))
}
$hasWebMarkers = (Test-Path "package.json") -or ($null -ne (Get-ChildItem -Filter "playwright.config.*" -ErrorAction SilentlyContinue | Select-Object -First 1)) -or ($null -ne (Get-ChildItem -Filter "cypress.config.*" -ErrorAction SilentlyContinue | Select-Object -First 1))
$runnerSummary = if ($detectedRunners.Count -gt 0) { $detectedRunners -join ", " } else { "None auto-detected" }
if ($hasWebMarkers -and $verifySkills.Count -eq 0) {
    $runnerSummary += " | No verify-* skill found (optional: run /tstack verify init for UI/E2E proof)"
}

Write-Host "=== TSTACK ENVIRONMENT DOCTOR ===" -ForegroundColor Cyan
$results | Format-Table -AutoSize
Write-Host ("Git Identity    : {0}" -f $gitIdentity)
Write-Host ("Package Managers: {0}" -f $pmSummary)
Write-Host ("AGY Plugin/Hooks: {0}" -f $agyStatus)
Write-Host ("Codex MultiAgent: {0}" -f $codexAgentStatus)
Write-Host ("Model Profile   : {0}" -f $modelProfileStatus)
Write-Host ("JEV Proxy MCP   : {0}" -f $jevMcpStatus)
Write-Host ("Project Verifier: {0}" -f $runnerSummary)

if ($null -ne $forgeInfo) {
    Write-Host ""
    Write-Host "=== FORGE CLI STATUS (PHASE 4) ===" -ForegroundColor Cyan
    @($forgeInfo) | Format-Table -AutoSize
}

if ($mcpStatus.Count -gt 0) {
    Write-Host "=== MCP / AGENT CONFIG STATUS ===" -ForegroundColor Cyan
    $mcpStatus | Format-Table -AutoSize
}

# 4. Read-Only Workspace Graphify Freshness & GitIgnore Check
$tGraphScript = Join-Path $PSScriptRoot "t-graph.ps1"
if (($inGitRepo -or (Test-Path "graphify-out")) -and (Test-Path $tGraphScript)) {
    & $tGraphScript -CheckOnly
}

$nonOptionalMissing = @($results | Where-Object { $_.Tier -ne "Optional" -and $_.Status -eq "MISSING" })
$nonOptionalUnlinked = @($results | Where-Object { $_.Tier -ne "Optional" -and $_.Status -eq "INSTALLED (Unlinked)" })
$needsSetup = ($nonOptionalMissing.Count -gt 0) -or ($nonOptionalUnlinked.Count -gt 0) -or $hasUnconfiguredMcp
if ($needsSetup) {
    Write-Host ""
    Write-Host "Hint: Reply to the setup menu above or run /t-setup anytime to install/fix missing items." -ForegroundColor Yellow
}

if ($nonOptionalMissing.Count -gt 0) {
    exit 1
}
exit 0
