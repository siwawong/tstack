param(
    [string[]]$Tools = @(),
    [switch]$All,
    [switch]$LinkPath,
    [switch]$ConfigureMcp,
    [switch]$ConfigureModels,
    [ValidateSet("small", "medium", "large", "inherit-parent")]
    [string]$ModelBudget = "medium",
    [switch]$ConfigureRtkHook,
    [switch]$EnableJev,
    [switch]$DisableJev,
    [switch]$EnableCodexMultiAgent,
    [switch]$WarmGraph,
    [switch]$DryRun,
    [switch]$SkipVerify
)

$ErrorActionPreference = "Stop"

if ($EnableJev -and $DisableJev) {
    Write-Host "[ERROR] -EnableJev and -DisableJev are mutually exclusive." -ForegroundColor Red
    exit 2
}

# Expand comma-separated tool names
$selectedTools = New-Object System.Collections.Generic.List[string]
foreach ($item in $Tools) {
    foreach ($part in ($item -split ',')) {
        $norm = $part.Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($norm)) { continue }
        switch ($norm) {
            "wt" { $norm = "worktrunk" }
            "git-wt" { $norm = "worktrunk" }
        }
        if ($norm -eq "all") {
            $All = $true
        } elseif ($norm -in @("worktrunk", "graphify", "rtk", "headroom", "forge")) {
            if (-not $selectedTools.Contains($norm)) { $selectedTools.Add($norm) }
        } else {
            Write-Host "[ERROR] Unknown tool '$part'. Supported: worktrunk (wt), graphify, rtk, headroom, forge, all" -ForegroundColor Red
            exit 1
        }
    }
}

# Safe default: if no mutating flags were provided, switch to -DryRun preview of -All
if (-not $All -and $selectedTools.Count -eq 0 -and -not $LinkPath -and -not $ConfigureMcp -and -not $ConfigureModels -and -not $ConfigureRtkHook -and -not $EnableJev -and -not $DisableJev -and -not $EnableCodexMultiAgent -and -not $WarmGraph) {
    $DryRun = $true
    $All = $true
}

if ($All) {
    foreach ($core in @("worktrunk", "graphify", "rtk")) {
        if (-not $selectedTools.Contains($core)) { $selectedTools.Add($core) }
    }
    $LinkPath = $true
    $ConfigureMcp = $true
}

function Has-Cmd {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Find-ToolBinary {
    param(
        [string[]]$Commands,
        [string[]]$ExtraPaths,
        [string]$IgnorePattern = ""
    )
    foreach ($cmd in $Commands) {
        $foundAll = Get-Command $cmd -All -ErrorAction SilentlyContinue
        foreach ($item in $foundAll) {
            if ($IgnorePattern -and ($item.Source -match $IgnorePattern)) { continue }
            return @{ Status = "INSTALLED"; Path = $item.Source }
        }
    }
    foreach ($path in $ExtraPaths) {
        if (Test-Path -LiteralPath $path) {
            return @{ Status = "UNLINKED"; Path = $path }
        }
    }
    return @{ Status = "MISSING"; Path = $null }
}

function Resolve-InstallCommand {
    param([string]$ToolName)

    switch ($ToolName) {
        "worktrunk" {
            if (Has-Cmd "winget") {
                return @{ Exe = "winget"; Args = @("install", "--id", "max-sixty.worktrunk", "-e", "--accept-package-agreements", "--accept-source-agreements"); Display = "winget install --id max-sixty.worktrunk -e"; Fallback = "git worktree add -b feat/<slug> .worktrees/<slug>" }
            }
            if (Has-Cmd "cargo") {
                return @{ Exe = "cargo"; Args = @("install", "worktrunk"); Display = "cargo install worktrunk"; Fallback = "git worktree add -b feat/<slug> .worktrees/<slug>" }
            }
            return @{ Exe = $null; Args = @(); Display = "winget install max-sixty.worktrunk  OR  cargo install worktrunk"; Fallback = "git worktree add -b feat/<slug> .worktrees/<slug>" }
        }
        "graphify" {
            if (Has-Cmd "uv") {
                return @{ Exe = "uv"; Args = @("tool", "install", "graphifyy"); Display = "uv tool install graphifyy"; Fallback = "targeted rg / symbol search" }
            }
            if (Has-Cmd "pipx") {
                return @{ Exe = "pipx"; Args = @("install", "graphifyy"); Display = "pipx install graphifyy"; Fallback = "targeted rg / symbol search" }
            }
            return @{ Exe = $null; Args = @(); Display = "uv tool install graphifyy  OR  pipx install graphifyy"; Fallback = "targeted rg / symbol search" }
        }
        "rtk" {
            if (Has-Cmd "winget") {
                return @{ Exe = "winget"; Args = @("install", "--id", "rtk-ai.rtk", "-e", "--accept-package-agreements", "--accept-source-agreements"); Display = "winget install --id rtk-ai.rtk -e"; Fallback = "script line filters in t-test / t-ship" }
            }
            if (Has-Cmd "cargo") {
                return @{ Exe = "cargo"; Args = @("install", "--git", "https://github.com/rtk-ai/rtk", "--branch", "master", "rtk"); Display = "cargo install --git https://github.com/rtk-ai/rtk --branch master rtk"; Fallback = "script line filters in t-test / t-ship" }
            }
            return @{ Exe = $null; Args = @(); Display = "winget install --id rtk-ai.rtk -e  OR  cargo install --git https://github.com/rtk-ai/rtk --branch master rtk"; Fallback = "script line filters in t-test / t-ship" }
        }
        "headroom" {
            if (Has-Cmd "uv") {
                return @{ Exe = "uv"; Args = @("tool", "install", "headroom-ai"); Display = "uv tool install headroom-ai"; Fallback = "script line filters in t-test / t-ship" }
            }
            if (Has-Cmd "pipx") {
                return @{ Exe = "pipx"; Args = @("install", "headroom-ai"); Display = "pipx install headroom-ai"; Fallback = "script line filters in t-test / t-ship" }
            }
            return @{ Exe = $null; Args = @(); Display = "uv tool install headroom-ai  OR  pipx install headroom-ai"; Fallback = "script line filters in t-test / t-ship" }
        }
        "forge" {
            $remoteUrl = (git remote get-url origin 2>$null)
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($remoteUrl)) {
                return @{ Exe = $null; Args = @(); Display = "No origin remote detected (local-only repo)"; Fallback = "Use Phase 4 Option 2 (Merge Locally)" }
            }
            if ($remoteUrl -match '(?i)github\.com') {
                if (Has-Cmd "gh") { return @{ AlreadyInstalled = $true; Display = "gh already installed (run 'gh auth login' if unauthenticated)" } }
                if (Has-Cmd "winget") { return @{ Exe = "winget"; Args = @("install", "--id", "GitHub.cli", "-e", "--accept-package-agreements", "--accept-source-agreements"); Display = "winget install --id GitHub.cli -e"; Fallback = "Push branch and open PR via GitHub web UI" } }
                return @{ Exe = $null; Args = @(); Display = "Install GitHub CLI: https://cli.github.com"; Fallback = "Push branch and open PR via GitHub web UI" }
            }
            if ($remoteUrl -match '(?i)gitlab') {
                if (Has-Cmd "glab") { return @{ AlreadyInstalled = $true; Display = "glab already installed (run 'glab auth login' if unauthenticated)" } }
                if (Has-Cmd "winget") { return @{ Exe = "winget"; Args = @("install", "--id", "GLab.GLab", "-e", "--accept-package-agreements", "--accept-source-agreements"); Display = "winget install --id GLab.GLab -e"; Fallback = "Push branch and open MR via GitLab web UI" } }
                return @{ Exe = $null; Args = @(); Display = "Install GitLab CLI: https://gitlab.com/gitlab-org/cli"; Fallback = "Push branch and open MR via GitLab web UI" }
            }
            if ($remoteUrl -match '(?i)(dev\.azure\.com|visualstudio\.com)') {
                if (Has-Cmd "az") {
                    $ext = (az extension list --query "[?name=='azure-devops'].name" -o tsv 2>$null)
                    if (-not [string]::IsNullOrWhiteSpace($ext)) { return @{ AlreadyInstalled = $true; Display = "az + azure-devops extension already installed" } }
                    return @{ Exe = "az"; Args = @("extension", "add", "--name", "azure-devops"); Display = "az extension add --name azure-devops"; Fallback = "Push branch and open PR via Azure DevOps web UI" }
                }
                if (Has-Cmd "winget") { return @{ Exe = "winget"; Args = @("install", "--id", "Microsoft.AzureCLI", "-e", "--accept-package-agreements", "--accept-source-agreements"); Display = "winget install --id Microsoft.AzureCLI -e"; Fallback = "Push branch and open PR via Azure DevOps web UI" } }
                return @{ Exe = $null; Args = @(); Display = "Install Azure CLI + azure-devops extension"; Fallback = "Push branch and open PR via Azure DevOps web UI" }
            }
            if ($remoteUrl -match '(?i)bitbucket') {
                if ((Has-Cmd "bkt") -or (-not [string]::IsNullOrWhiteSpace($env:BITBUCKET_TOKEN))) {
                    return @{ AlreadyInstalled = $true; Display = "Bitbucket CLI/token already configured" }
                }
                return @{ Exe = $null; Args = @(); Display = "Set BITBUCKET_TOKEN env var or install bkt (https://github.com/avivsinai/bitbucket-cli)"; Fallback = "Push branch and open PR via Bitbucket web UI" }
            }
            return @{ Exe = $null; Args = @(); Display = "Custom remote ($remoteUrl)"; Fallback = "Open PR manually or merge locally" }
        }
    }
}

function Invoke-Installer {
    param(
        [string]$Label,
        [hashtable]$Spec,
        [bool]$IsDryRun
    )
    if ($Spec.AlreadyInstalled) {
        Write-Host ("[SKIP] {0,-12} -> {1}" -f $Label, $Spec.Display) -ForegroundColor DarkGray
        return $true
    }
    if (-not $Spec.Exe) {
        Write-Host ("[MANUAL] {0,-10} -> No supported package manager found. Install manually: {1}" -f $Label, $Spec.Display) -ForegroundColor Yellow
        Write-Host ("         Fallback   : {0}" -f $Spec.Fallback) -ForegroundColor DarkYellow
        return $false
    }
    if ($IsDryRun) {
        Write-Host ("[DRY-RUN] {0,-9} -> {1}" -f $Label, $Spec.Display) -ForegroundColor Cyan
        return $true
    }

    Write-Host ("[INSTALL] {0,-9} -> {1}" -f $Label, $Spec.Display) -ForegroundColor Cyan
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $global:LASTEXITCODE = 0
        & $Spec.Exe @($Spec.Args)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }

    if ($code -eq 0) {
        Write-Host ("[OK] {0,-14} -> Installed successfully" -f $Label) -ForegroundColor Green
        return $true
    }
    Write-Host ("[WARN] {0,-12} -> Installer exited {1}. Fallback: {2}" -f $Label, $code, $Spec.Fallback) -ForegroundColor Yellow
    return $false
}

function Add-DirToUserPath {
    param(
        [string]$DirPath,
        [bool]$IsDryRun
    )
    if (-not (Test-Path -LiteralPath $DirPath)) { return $false }

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entries = @()
    if (-not [string]::IsNullOrWhiteSpace($userPath)) {
        $entries = $userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    }
    $normTarget = $DirPath.TrimEnd('\')
    $alreadyInUser = $false
    foreach ($e in $entries) {
        if ($e.TrimEnd('\').Equals($normTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
            $alreadyInUser = $true
            break
        }
    }

    if ($alreadyInUser) {
        if ($env:Path -notlike "*$normTarget*") {
            if (-not $IsDryRun) { $env:Path = "$normTarget;$env:Path" }
        }
        return $false
    }

    if ($IsDryRun) {
        Write-Host ("[DRY-RUN] PATH      -> Would add '$normTarget' to User PATH" -f $normTarget) -ForegroundColor Cyan
        return $true
    }

    $newPath = if ([string]::IsNullOrWhiteSpace($userPath)) { $normTarget } else { "$userPath;$normTarget" }
    [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
    if ($env:Path -notlike "*$normTarget*") {
        $env:Path = "$normTarget;$env:Path"
    }
    Write-Host ("[OK] PATH           -> Added '$normTarget' to User PATH (session refreshed)" -f $normTarget) -ForegroundColor Green
    return $true
}

function Patch-JsonMcpConfig {
    param(
        [string]$ConfigPath,
        [string]$GraphifyBin,
        [string]$HeadroomBin,
        [bool]$IsDryRun
    )
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return $false }

    $raw = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8
    try {
        $json = $raw | ConvertFrom-Json
    } catch {
        Write-Host ("[WARN] MCP Config   -> Could not parse JSON in '{0}'; skipping auto-patch." -f $ConfigPath) -ForegroundColor Yellow
        return $false
    }

    if ($null -eq $json.mcpServers) {
        $json | Add-Member -MemberType NoteProperty -Name "mcpServers" -Value ([PSCustomObject]@{})
    }

    $added = @()
    if ($GraphifyBin -and ($null -eq $json.mcpServers.graphify)) {
        $added += "graphify"
        $json.mcpServers | Add-Member -MemberType NoteProperty -Name "graphify" -Value ([PSCustomObject]@{
            command = $GraphifyBin
            args    = @("mcp")
        })
    }
    if ($HeadroomBin -and ($null -eq $json.mcpServers.headroom)) {
        $added += "headroom"
        $json.mcpServers | Add-Member -MemberType NoteProperty -Name "headroom" -Value ([PSCustomObject]@{
            command = $HeadroomBin
            args    = @("mcp", "serve")
        })
    }

    if ($added.Count -eq 0) {
        Write-Host ("[SKIP] MCP Config   -> {0} (already configured or binaries missing)" -f (Split-Path $ConfigPath -Leaf)) -ForegroundColor DarkGray
        return $false
    }

    if ($IsDryRun) {
        Write-Host ("[DRY-RUN] MCP       -> Would register [{0}] in {1} (with .bak backup)" -f ($added -join ", "), $ConfigPath) -ForegroundColor Cyan
        return $true
    }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backup = "$ConfigPath.bak.$stamp"
    Copy-Item -LiteralPath $ConfigPath -Destination $backup -Force
    $serialized = $json | ConvertTo-Json -Depth 12
    Set-Content -LiteralPath $ConfigPath -Value $serialized -Encoding UTF8
    Write-Host ("[OK] MCP Config     -> Registered [{0}] in {1} (backup: {2})" -f ($added -join ", "), (Split-Path $ConfigPath -Leaf), (Split-Path $backup -Leaf)) -ForegroundColor Green
    return $true
}

function Patch-CodexTomlMcpConfig {
    param(
        [string]$ConfigPath,
        [string]$GraphifyBin,
        [string]$HeadroomBin,
        [bool]$IsDryRun
    )
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return $false }

    $raw = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8
    $blocks = @()
    $added = @()

    if ($GraphifyBin -and ($raw -notmatch '(?m)^\[mcp_servers\.graphify\]')) {
        $added += "graphify"
        $blocks += "`n[mcp_servers.graphify]`ncommand = '$GraphifyBin'`nargs = [""mcp""]"
    }
    if ($HeadroomBin -and ($raw -notmatch '(?m)^\[mcp_servers\.headroom\]')) {
        $added += "headroom"
        $blocks += "`n[mcp_servers.headroom]`ncommand = '$HeadroomBin'`nargs = [""mcp"", ""serve""]"
    }

    if ($added.Count -eq 0) {
        Write-Host ("[SKIP] MCP Config   -> {0} (already configured or binaries missing)" -f (Split-Path $ConfigPath -Leaf)) -ForegroundColor DarkGray
        return $false
    }

    if ($IsDryRun) {
        Write-Host ("[DRY-RUN] MCP       -> Would append [{0}] to {1} (with .bak backup)" -f ($added -join ", "), $ConfigPath) -ForegroundColor Cyan
        return $true
    }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backup = "$ConfigPath.bak.$stamp"
    Copy-Item -LiteralPath $ConfigPath -Destination $backup -Force
    Add-Content -LiteralPath $ConfigPath -Value ($blocks -join "`n") -Encoding UTF8
    Write-Host ("[OK] MCP Config     -> Appended [{0}] to {1} (backup: {2})" -f ($added -join ", "), (Split-Path $ConfigPath -Leaf), (Split-Path $backup -Leaf)) -ForegroundColor Green
    return $true
}

$localBin = "$env:USERPROFILE\.local\bin"
$cargoBin = "$env:USERPROFILE\.cargo\bin"
$wingetLinks = "$env:LOCALAPPDATA\Microsoft\WinGet\Links"
$modeLabel = if ($DryRun) { "DRY-RUN (NO CHANGES)" } else { "APPLY" }

Write-Host ("=== TSTACK ENVIRONMENT SETUP ({0}) ===" -f $modeLabel) -ForegroundColor Cyan

$hadFailure = $false
$mcpModified = $false
$pathModified = $false

# Step 1: Install requested tools (skip if already installed)
foreach ($tool in $selectedTools) {
    $skipInstall = $false
    switch ($tool) {
        "worktrunk" {
            $state = Find-ToolBinary -Commands @("git-wt", "wt") -ExtraPaths @("$wingetLinks\git-wt.exe", "$localBin\git-wt.exe", "$cargoBin\wt.exe") -IgnorePattern "WindowsApps\\wt\.exe$"
            if ($state.Status -ne "MISSING") {
                Write-Host ("[SKIP] worktrunk    -> Already {0} ({1})" -f $state.Status, $state.Path) -ForegroundColor DarkGray
                $skipInstall = $true
            }
        }
        "graphify" {
            $state = Find-ToolBinary -Commands @("graphify") -ExtraPaths @("$localBin\graphify.exe")
            if ($state.Status -ne "MISSING") {
                Write-Host ("[SKIP] graphify     -> Already {0} ({1})" -f $state.Status, $state.Path) -ForegroundColor DarkGray
                $skipInstall = $true
            }
        }
        "rtk" {
            $state = Find-ToolBinary -Commands @("rtk") -ExtraPaths @("$wingetLinks\rtk.exe", "$localBin\rtk.exe", "$cargoBin\rtk.exe")
            if ($state.Status -ne "MISSING") {
                Write-Host ("[SKIP] rtk          -> Already {0} ({1})" -f $state.Status, $state.Path) -ForegroundColor DarkGray
                $skipInstall = $true
            }
        }
        "headroom" {
            $state = Find-ToolBinary -Commands @("headroom") -ExtraPaths @("$localBin\headroom.exe")
            if ($state.Status -ne "MISSING") {
                Write-Host ("[SKIP] headroom     -> Already {0} ({1})" -f $state.Status, $state.Path) -ForegroundColor DarkGray
                $skipInstall = $true
            }
        }
    }
    if ($skipInstall) { continue }

    $spec = Resolve-InstallCommand -ToolName $tool
    $ok = Invoke-Installer -Label $tool -Spec $spec -IsDryRun ([bool]$DryRun)
    if (-not $ok) { $hadFailure = $true }
}

# Step 2: Link unlinked binary paths into User PATH
if ($LinkPath) {
    $unlinkedDirs = New-Object System.Collections.Generic.List[string]
    $probes = @(
        (Find-ToolBinary -Commands @("git-wt", "wt") -ExtraPaths @("$wingetLinks\git-wt.exe", "$localBin\git-wt.exe", "$cargoBin\wt.exe") -IgnorePattern "WindowsApps\\wt\.exe$"),
        (Find-ToolBinary -Commands @("graphify") -ExtraPaths @("$localBin\graphify.exe")),
        (Find-ToolBinary -Commands @("rtk") -ExtraPaths @("$wingetLinks\rtk.exe", "$localBin\rtk.exe", "$cargoBin\rtk.exe")),
        (Find-ToolBinary -Commands @("headroom") -ExtraPaths @("$localBin\headroom.exe"))
    )
    foreach ($p in $probes) {
        if ($p.Status -eq "UNLINKED" -and $p.Path) {
            $dir = Split-Path -Parent $p.Path
            if (-not $unlinkedDirs.Contains($dir)) { $unlinkedDirs.Add($dir) }
        }
    }
    foreach ($dir in $unlinkedDirs) {
        if (Add-DirToUserPath -DirPath $dir -IsDryRun ([bool]$DryRun)) { $pathModified = $true }
    }
    if ($unlinkedDirs.Count -eq 0) {
        Write-Host "[SKIP] PATH         -> No unlinked core tool directories detected" -ForegroundColor DarkGray
    }
}

# Step 3: Register MCP entries for installed Graphify & Headroom
if ($ConfigureMcp) {
    $gBin = (Find-ToolBinary -Commands @("graphify") -ExtraPaths @("$localBin\graphify.exe")).Path
    $hBin = (Find-ToolBinary -Commands @("headroom") -ExtraPaths @("$localBin\headroom.exe")).Path

    if (Patch-JsonMcpConfig -ConfigPath "$env:USERPROFILE\.gemini\antigravity\mcp_config.json" -GraphifyBin $gBin -HeadroomBin $hBin -IsDryRun ([bool]$DryRun)) { $mcpModified = $true }
    if (Patch-JsonMcpConfig -ConfigPath "$env:USERPROFILE\.claude.json" -GraphifyBin $gBin -HeadroomBin $hBin -IsDryRun ([bool]$DryRun)) { $mcpModified = $true }
    if (Patch-CodexTomlMcpConfig -ConfigPath "$env:USERPROFILE\.codex\config.toml" -GraphifyBin $gBin -HeadroomBin $hBin -IsDryRun ([bool]$DryRun)) { $mcpModified = $true }
}

# Step 4: Optional workspace AST graph pre-warming (0 LLM tokens)
if ($WarmGraph) {
    $tGraph = Join-Path $PSScriptRoot "t-graph.ps1"
    if (Test-Path -LiteralPath $tGraph) {
        if ($DryRun) {
            Write-Host "[DRY-RUN] WarmGraph -> Would run scripts/t-graph.ps1 (AST-only, 0 LLM tokens)" -ForegroundColor Cyan
        } else {
            & $tGraph
        }
    }
}

# Step 4b: Opt-in Codex multi_agent enablement (~/.codex/config.toml with .bak backup)
if ($EnableCodexMultiAgent) {
    $codexCfg = "$env:USERPROFILE\.codex\config.toml"
    if (-not (Test-Path -LiteralPath $codexCfg)) {
        Write-Host "[SKIP] Codex        -> ~/.codex/config.toml not found" -ForegroundColor DarkGray
    } else {
        $cRaw = Get-Content -LiteralPath $codexCfg -Raw -Encoding UTF8
        if ($cRaw -match '(?m)^\s*multi_agent\s*=\s*true\b') {
            Write-Host "[SKIP] Codex        -> [features] multi_agent = true already set" -ForegroundColor DarkGray
        } elseif ($DryRun) {
            Write-Host ("[DRY-RUN] Codex     -> Would enable [features] multi_agent = true in {0} (with .bak backup)" -f $codexCfg) -ForegroundColor Cyan
        } else {
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $backup = "$codexCfg.bak.$stamp"
            Copy-Item -LiteralPath $codexCfg -Destination $backup -Force
            if ($cRaw -match '(?m)^\[features\]\s*$') {
                $patched = [regex]::Replace($cRaw, '(?m)^(\[features\]\s*\r?\n)', "`$1multi_agent = true`n", 1)
                Set-Content -LiteralPath $codexCfg -Value $patched -Encoding UTF8
            } else {
                Add-Content -LiteralPath $codexCfg -Value "`n[features]`nmulti_agent = true`n" -Encoding UTF8
            }
            Write-Host ("[OK] Codex          -> Enabled [features] multi_agent = true (backup: {0})" -f (Split-Path $backup -Leaf)) -ForegroundColor Green
            $mcpModified = $true
        }
    }
}

# Step 4b2: Opt-in global RTK hook configuration
if ($ConfigureRtkHook) {
    $rtkState = Find-ToolBinary -Commands @("rtk") -ExtraPaths @("$wingetLinks\rtk.exe", "$localBin\rtk.exe", "$cargoBin\rtk.exe")
    if ($rtkState.Status -eq "MISSING") {
        Write-Host "[WARN] RTK Hook     -> rtk binary not found; install via /t-setup -Tools rtk first." -ForegroundColor Yellow
        $hadFailure = $true
    } elseif ($DryRun) {
        Write-Host ("[DRY-RUN] RTK Hook  -> Would run '{0} init -g' (keep machine-parsed tstack scripts/git --porcelain/--json excluded from RTK rewrite)" -f $rtkState.Path) -ForegroundColor Cyan
    } else {
        Write-Host ("[INFO] RTK Hook     -> Running '{0} init -g' (note: keep machine-parsed tstack scripts/--json excluded from global rewrite)" -f $rtkState.Path) -ForegroundColor Cyan
        $savedPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & $rtkState.Path init -g
        $rc = $LASTEXITCODE
        $ErrorActionPreference = $savedPref
        if ($rc -ne 0) {
            Write-Host "[WARN] RTK Hook     -> rtk init -g exited $rc" -ForegroundColor Yellow
            $hadFailure = $true
        } else {
            Write-Host "[OK] RTK Hook       -> Global RTK hook initialized" -ForegroundColor Green
        }
    }
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Text)
    $parent = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Resolve-ModelsProfilePath {
    if (-not [string]::IsNullOrWhiteSpace($env:TSTACK_MODELS_FILE)) {
        return $env:TSTACK_MODELS_FILE.Trim()
    }
    $agyCfgDir = "$env:USERPROFILE\.gemini\config"
    if (Test-Path -LiteralPath $agyCfgDir) { return "$agyCfgDir\tstack-models.md" }
    return "$env:USERPROFILE\.agents\tstack-models.md"
}

function Build-ModelsV2Content {
    param([string]$Budget, [string]$JevState)
    $matrix = switch ($Budget) {
        "small" {
            [ordered]@{
                "phase0-main" = "fast"; "phase1-main" = "standard"; "phase2-main" = "fast"; "phase3-main" = "standard"; "phase4-main" = "fast";
                "builder-check" = "lite"; "goldfish-critic" = "fast"; "arena-candidate" = "fast"; "arena-judge" = "standard";
                "task-implementer-mechanical" = "lite"; "task-implementer-standard" = "fast"; "task-review" = "lite";
                "fix-escalation" = "standard"; "final-review" = "fast"; "browser-verify" = "fast"; "goldfish-diff-audit" = "fast"
            }
        }
        "medium" {
            [ordered]@{
                "phase0-main" = "fast"; "phase1-main" = "high"; "phase2-main" = "standard"; "phase3-main" = "standard"; "phase4-main" = "fast";
                "builder-check" = "fast"; "goldfish-critic" = "standard"; "arena-candidate" = "standard"; "arena-judge" = "high";
                "task-implementer-mechanical" = "fast"; "task-implementer-standard" = "standard"; "task-review" = "fast";
                "fix-escalation" = "high"; "final-review" = "standard"; "browser-verify" = "fast"; "goldfish-diff-audit" = "standard"
            }
        }
        "large" {
            [ordered]@{
                "phase0-main" = "fast"; "phase1-main" = "high"; "phase2-main" = "standard"; "phase3-main" = "standard"; "phase4-main" = "standard";
                "builder-check" = "standard"; "goldfish-critic" = "high"; "arena-candidate" = "standard"; "arena-judge" = "high";
                "task-implementer-mechanical" = "standard"; "task-implementer-standard" = "standard"; "task-review" = "standard";
                "fix-escalation" = "high"; "final-review" = "high"; "browser-verify" = "fast"; "goldfish-diff-audit" = "high"
            }
        }
        "inherit-parent" {
            [ordered]@{
                "phase0-main" = "inherit"; "phase1-main" = "inherit"; "phase2-main" = "inherit"; "phase3-main" = "inherit"; "phase4-main" = "inherit";
                "builder-check" = "inherit"; "goldfish-critic" = "inherit"; "arena-candidate" = "inherit"; "arena-judge" = "inherit";
                "task-implementer-mechanical" = "inherit"; "task-implementer-standard" = "inherit"; "task-review" = "inherit";
                "fix-escalation" = "inherit"; "final-review" = "inherit"; "browser-verify" = "inherit"; "goldfish-diff-audit" = "inherit"
            }
        }
    }
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add("# t-stack per-role model budget profile (opt-in; delete file to reset to defaults)")
    $out.Add("# Abstract tiers: lite | fast | standard | high | inherit (mapped via references/model-routing.md)")
    $out.Add("# schema: v2")
    $out.Add("# budget: $Budget")
    $out.Add("# jev: $JevState")
    foreach ($k in $matrix.Keys) {
        $out.Add(("{0}: {1}" -f $k, $matrix[$k]))
    }
    return (($out -join "`n") + "`n")
}

function Read-ExistingJevState {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return "disabled" }
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
    foreach ($ln in ($raw -replace "`r", "" -split "`n")) {
        if ($ln.Trim() -match '^#\s*jev:\s*(\S+)\s*$') {
            $jv = $Matches[1].Trim().ToLowerInvariant()
            if ($jv -in @("enabled", "disabled")) { return $jv }
        }
    }
    return "disabled"
}

function Patch-JevInPlace {
    param([string]$Path, [string]$NewState)
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
    $norm = $raw -replace "`r", ""
    if ($norm -match '(?m)^#\s*jev:.*$') {
        $patched = [regex]::Replace($norm, '(?im)^#\s*jev:.*$', "# jev: $NewState", 1)
    } elseif ($norm -match '(?m)^(#\s*budget:.*)$') {
        $patched = [regex]::Replace($norm, '(?im)^(#\s*budget:.*)$', "`$1`n# jev: $NewState", 1)
    } else {
        $patched = "# jev: $NewState`n" + $norm
    }
    if (-not $patched.EndsWith("`n")) { $patched += "`n" }
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backup = "$Path.bak.$stamp"
    Copy-Item -LiteralPath $Path -Destination $backup -Force
    Write-Utf8NoBom -Path $Path -Text $patched
    return $backup
}

# Step 4c: Opt-in Per-Role Model Budget Profile (schema v2, UTF-8 no-BOM) & JEV opt-in toggle
if ($ConfigureModels -or $EnableJev -or $DisableJev) {
    $profilePath = Resolve-ModelsProfilePath
    $existingJev = Read-ExistingJevState -Path $profilePath
    $targetJev = if ($EnableJev) { "enabled" } elseif ($DisableJev) { "disabled" } else { $existingJev }

    if ($EnableJev) {
        Write-Host "[NOTICE] JEV Opt-In -> Enabling JEV sends redacted spec/diff snippets (<= 4000 chars) to TypeSafe AI API when jev-proxy MCP is active." -ForegroundColor Yellow
    }

    if ($ConfigureModels) {
        $profileContent = Build-ModelsV2Content -Budget $ModelBudget -JevState $targetJev
        if ($DryRun) {
            Write-Host ("[DRY-RUN] Models    -> Would write schema v2 budget '{0}' (jev: {1}) to {2}" -f $ModelBudget, $targetJev, $profilePath) -ForegroundColor Cyan
        } else {
            if (Test-Path -LiteralPath $profilePath) {
                $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
                $backup = "$profilePath.bak.$stamp"
                Copy-Item -LiteralPath $profilePath -Destination $backup -Force
                Write-Host ("[OK] Models Backup  -> {0}" -f (Split-Path $backup -Leaf)) -ForegroundColor DarkGray
            }
            Write-Utf8NoBom -Path $profilePath -Text $profileContent
            Write-Host ("[OK] Models         -> Wrote schema v2 budget '{0}' (jev: {1}) to {2}" -f $ModelBudget, $targetJev, $profilePath) -ForegroundColor Green
        }
    } elseif ($EnableJev) {
        if ($DryRun) {
            Write-Host ("[DRY-RUN] JEV       -> Would enable '# jev: enabled' in {0}" -f $profilePath) -ForegroundColor Cyan
        } elseif (Test-Path -LiteralPath $profilePath) {
            $backup = Patch-JevInPlace -Path $profilePath -NewState "enabled"
            Write-Host ("[OK] JEV            -> Patched '# jev: enabled' in-place in {0} (backup: {1})" -f $profilePath, (Split-Path $backup -Leaf)) -ForegroundColor Green
        } else {
            $profileContent = Build-ModelsV2Content -Budget "medium" -JevState "enabled"
            Write-Utf8NoBom -Path $profilePath -Text $profileContent
            Write-Host ("[OK] JEV            -> Created schema v2 budget 'medium' with '# jev: enabled' at {0}" -f $profilePath) -ForegroundColor Green
        }
    } elseif ($DisableJev) {
        if (-not (Test-Path -LiteralPath $profilePath)) {
            Write-Host ("[SKIP] JEV          -> Profile not found at {0} (default is already disabled)" -f $profilePath) -ForegroundColor DarkGray
        } elseif ($DryRun) {
            Write-Host ("[DRY-RUN] JEV       -> Would set '# jev: disabled' in {0}" -f $profilePath) -ForegroundColor Cyan
        } else {
            $backup = Patch-JevInPlace -Path $profilePath -NewState "disabled"
            Write-Host ("[OK] JEV            -> Patched '# jev: disabled' in-place in {0} (backup: {1})" -f $profilePath, (Split-Path $backup -Leaf)) -ForegroundColor Green
        }
    }
}

if ($DryRun) {
    Write-Host ""
    Write-Host "Dry-run complete. Re-run with -All or -Tools <list> (without -DryRun) to apply." -ForegroundColor Cyan
    exit 0
}

if ($mcpModified -or $pathModified) {
    Write-Host ""
    Write-Host "Note: Restart or reload your agent app/terminal if newly linked PATH or MCP servers do not appear immediately." -ForegroundColor Yellow
}

# Step 5: Post-Install Re-Verify via t-doctor
if (-not $SkipVerify) {
    $tDoctor = Join-Path $PSScriptRoot "t-doctor.ps1"
    if (Test-Path -LiteralPath $tDoctor) {
        Write-Host ""
        Write-Host "=== POST-SETUP RE-VERIFICATION ===" -ForegroundColor Cyan
        & $tDoctor
        exit $LASTEXITCODE
    }
}

if ($hadFailure) { exit 1 }
exit 0
