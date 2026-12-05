param(
    [ValidateSet("Global", "Workspace")]
    [string]$Scope = "Global",
    [string]$TargetWorkspace = (Get-Location).Path,
    [switch]$CreateZipForClaudeDesktop
)

$ErrorActionPreference = "Stop"

# Resolve canonical plugin & skill paths relative to this script
$repoRoot = Split-Path -Parent $PSScriptRoot
$pluginName = "t-stack"
$sourceSkillsRoot = Join-Path $repoRoot "skills"
$sourceAssetsDir = Join-Path $repoRoot "assets"
$agyManifest = Join-Path $repoRoot ".antigravity-plugin\plugin.json"
$agyHooksManifest = Join-Path $repoRoot ".antigravity-plugin\hooks.json"
$sourceHooksDir = Join-Path $repoRoot "hooks"
$claudeManifest = Join-Path $repoRoot ".claude-plugin\plugin.json"
$sourceReadme = Join-Path $repoRoot "README.md"

if (-not (Test-Path $sourceSkillsRoot)) {
    Write-Host "ERROR: Source skills directory not found at '$sourceSkillsRoot'" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $agyManifest)) {
    Write-Host "ERROR: AGY plugin manifest not found at '$agyManifest'" -ForegroundColor Red
    exit 1
}

# Discover all valid skill directories (containing SKILL.md)
$skills = Get-ChildItem -Path $sourceSkillsRoot -Directory | Where-Object {
    Test-Path (Join-Path $_.FullName "SKILL.md")
}

if (-not $skills -or $skills.Count -eq 0) {
    Write-Host "ERROR: No valid skills (with SKILL.md) found under '$sourceSkillsRoot'" -ForegroundColor Red
    exit 1
}

function Sync-SkillLogos {
    param([string]$DestSkillDir)
    if (-not (Test-Path $sourceAssetsDir)) { return }
    $destAssets = Join-Path $DestSkillDir "assets"
    if (-not (Test-Path $destAssets)) {
        New-Item -ItemType Directory -Path $destAssets -Force | Out-Null
    }
    foreach ($logoFile in @("logo.png", "logo.svg")) {
        $srcLogo = Join-Path $sourceAssetsDir $logoFile
        if (Test-Path $srcLogo) {
            Copy-Item -Path $srcLogo -Destination (Join-Path $destAssets $logoFile) -Force
        }
    }
}

function Install-SkillSet {
    param(
        [string]$Platform,
        [string]$TargetRoot
    )
    if (-not (Test-Path $TargetRoot)) {
        New-Item -ItemType Directory -Path $TargetRoot -Force | Out-Null
    }

    $resolvedTargetRoot = (Resolve-Path $TargetRoot).Path.TrimEnd("\")

    foreach ($skill in $skills) {
        $sourceSkill = (Resolve-Path $skill.FullName).Path.TrimEnd("\")
        $dest = Join-Path $resolvedTargetRoot $skill.Name

        # Guard against overwriting source when TargetWorkspace is this repo
        if ($dest.Equals($sourceSkill, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-Host ("[SKIP] {0,-26} ({1}) -> already at source" -f $Platform, $skill.Name) -ForegroundColor DarkGray
            continue
        }

        if (Test-Path $dest) {
            Remove-Item -Path $dest -Recurse -Force
        }

        Copy-Item -Path $sourceSkill -Destination $dest -Recurse -Force
        Sync-SkillLogos -DestSkillDir $dest
        Write-Host ("[OK] {0,-28} ({1}) -> {2}" -f $Platform, $skill.Name, $dest) -ForegroundColor Green
    }
}

function Install-AgyPlugin {
    param(
        [string]$Platform,
        [string]$PluginRoot
    )
    $parentDir = Split-Path -Parent $PluginRoot
    if (-not (Test-Path $parentDir)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    if (Test-Path $PluginRoot) {
        Remove-Item -Path $PluginRoot -Recurse -Force
    }
    New-Item -ItemType Directory -Path $PluginRoot -Force | Out-Null

    # Copy plugin manifest, native hooks.json + hooks/, README, assets (logo.png / logo.svg), and skills/
    Copy-Item -Path $agyManifest -Destination (Join-Path $PluginRoot "plugin.json") -Force
    if (Test-Path $agyHooksManifest) {
        Copy-Item -Path $agyHooksManifest -Destination (Join-Path $PluginRoot "hooks.json") -Force
    }
    if (Test-Path $sourceHooksDir) {
        Copy-Item -Path $sourceHooksDir -Destination (Join-Path $PluginRoot "hooks") -Recurse -Force
    }
    if (Test-Path $sourceReadme) {
        Copy-Item -Path $sourceReadme -Destination (Join-Path $PluginRoot "README.md") -Force
    }
    if (Test-Path $sourceAssetsDir) {
        Copy-Item -Path $sourceAssetsDir -Destination (Join-Path $PluginRoot "assets") -Recurse -Force
    }

    $pluginSkillsRoot = Join-Path $PluginRoot "skills"
    New-Item -ItemType Directory -Path $pluginSkillsRoot -Force | Out-Null
    foreach ($skill in $skills) {
        $dest = Join-Path $pluginSkillsRoot $skill.Name
        Copy-Item -Path $skill.FullName -Destination $dest -Recurse -Force
        Sync-SkillLogos -DestSkillDir $dest
    }

    Write-Host ("[OK] {0,-28} ({1}) -> {2}" -f $Platform, $pluginName, $PluginRoot) -ForegroundColor Green
}

Write-Host ("=== INSTALLING T-STACK PLUGIN & SKILLS ({0} SCOPE: {1}) ===" -f $Scope.ToUpper(), (($skills.Name) -join ", ")) -ForegroundColor Cyan

if ($Scope -eq "Global") {
    # 1. AGY Desktop -> Native Plugin bundle (enables custom logo & plugin management)
    Install-AgyPlugin -Platform "AGY Desktop (Plugin)" -PluginRoot "$env:USERPROFILE\.gemini\config\plugins\$pluginName"

    # 2. Claude Code / Claude Co-work -> User skills
    Install-SkillSet -Platform "Claude Code (Skills)" -TargetRoot "$env:USERPROFILE\.claude\skills"

    # 3. Codex Desktop -> User skills (with agents/openai.yaml + assets/logo.*)
    Install-SkillSet -Platform "Codex Desktop (Skills)" -TargetRoot "$env:USERPROFILE\.codex\skills"

    # Clean up legacy standalone AGY skills so they do not shadow the AGY plugin icon
    $legacyAgySkillsDir = "$env:USERPROFILE\.gemini\config\skills"
    $legacyWorkflowDirs = @("$env:USERPROFILE\.gemini\antigravity\global_workflows")
    $stalePluginsSkillsDir = "$env:USERPROFILE\.gemini\config\plugins\skills"
} else {
    $resolvedWorkspace = (Resolve-Path $TargetWorkspace).Path.TrimEnd("\")
    $resolvedRepoRoot = (Resolve-Path $repoRoot).Path.TrimEnd("\")
    if ($resolvedWorkspace.Equals($resolvedRepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "[WARN] TargetWorkspace is the t-stack source repository itself; skipping workspace install to avoid shadowing global plugin." -ForegroundColor Yellow
        exit 0
    }

    # 1. AGY Desktop (Workspace Plugin bundle)
    Install-AgyPlugin -Platform "AGY Workspace (Plugin)" -PluginRoot "$resolvedWorkspace\.agents\plugins\$pluginName"

    # 2. Claude Code (Workspace Skills)
    Install-SkillSet -Platform "Claude Workspace (Skills)" -TargetRoot "$resolvedWorkspace\.claude\skills"

    # 3. Codex Desktop (Workspace Skills — isolated under .codex/skills so .agents/skills does not shadow AGY plugin)
    Install-SkillSet -Platform "Codex Workspace (Skills)" -TargetRoot "$resolvedWorkspace\.codex\skills"

    $legacyAgySkillsDir = "$resolvedWorkspace\.agents\skills"
    $legacyWorkflowDirs = @("$resolvedWorkspace\.agents\workflows")
    $stalePluginsSkillsDir = ""
}

# Remove legacy loose AGY skill copies (prevents standalone skills from overriding the AGY plugin)
if ($legacyAgySkillsDir -and (Test-Path $legacyAgySkillsDir)) {
    foreach ($skill in $skills) {
        $legacySkillDir = Join-Path $legacyAgySkillsDir $skill.Name
        if (Test-Path $legacySkillDir) {
            $resolvedLegacy = (Resolve-Path $legacySkillDir).Path.TrimEnd("\")
            $resolvedSrc = (Resolve-Path $skill.FullName).Path.TrimEnd("\")
            if (-not $resolvedLegacy.Equals($resolvedSrc, [System.StringComparison]::OrdinalIgnoreCase)) {
                Remove-Item -Path $legacySkillDir -Recurse -Force
                Write-Host ("[CLEAN] Removed shadowed AGY standalone skill -> {0}" -f $legacySkillDir) -ForegroundColor DarkYellow
            }
        }
    }
}

# Remove stale misplaced plugins/skills/<skill> directory if present
if ($stalePluginsSkillsDir -and (Test-Path $stalePluginsSkillsDir)) {
    foreach ($skill in $skills) {
        $staleDir = Join-Path $stalePluginsSkillsDir $skill.Name
        if (Test-Path $staleDir) {
            Remove-Item -Path $staleDir -Recurse -Force
            Write-Host ("[CLEAN] Removed stale directory -> {0}" -f $staleDir) -ForegroundColor DarkYellow
        }
    }
    if ((Get-ChildItem -Force $stalePluginsSkillsDir).Count -eq 0) {
        Remove-Item -Path $stalePluginsSkillsDir -Force
        Write-Host ("[CLEAN] Removed empty directory -> {0}" -f $stalePluginsSkillsDir) -ForegroundColor DarkYellow
    }
}

# Clean up deprecated AGY legacy workflow files (slash commands now come from SKILL.md)
foreach ($wfDir in $legacyWorkflowDirs) {
    if (Test-Path $wfDir) {
        foreach ($skill in $skills) {
            $legacyFile = Join-Path $wfDir "$($skill.Name).md"
            if (Test-Path $legacyFile) {
                Remove-Item -Path $legacyFile -Force
                Write-Host ("[CLEAN] Removed legacy workflow -> {0}" -f $legacyFile) -ForegroundColor DarkYellow
            }
        }
    }
}

# Optional: Package .zip bundles for Claude Desktop / Claude Co-work UI upload
if ($CreateZipForClaudeDesktop) {
    # 1. Complete Claude Plugin bundle zip (includes .claude-plugin/plugin.json + assets/logo.* + skills/)
    $pluginZipOut = Join-Path $repoRoot "$pluginName-claude-plugin.zip"
    if (Test-Path $pluginZipOut) { Remove-Item $pluginZipOut -Force }
    $stagingDir = Join-Path ([System.IO.Path]::GetTempPath()) ("tstack-claude-plugin-" + [guid]::NewGuid().ToString("N"))
    try {
        New-Item -ItemType Directory -Path (Join-Path $stagingDir ".claude-plugin") -Force | Out-Null
        if (Test-Path $claudeManifest) {
            Copy-Item -Path $claudeManifest -Destination (Join-Path $stagingDir ".claude-plugin\plugin.json") -Force
        }
        if (Test-Path $sourceReadme) {
            Copy-Item -Path $sourceReadme -Destination (Join-Path $stagingDir "README.md") -Force
        }
        if (Test-Path $sourceAssetsDir) {
            Copy-Item -Path $sourceAssetsDir -Destination (Join-Path $stagingDir "assets") -Recurse -Force
        }
        if (Test-Path $sourceHooksDir) {
            Copy-Item -Path $sourceHooksDir -Destination (Join-Path $stagingDir "hooks") -Recurse -Force
        }
        Copy-Item -Path $sourceSkillsRoot -Destination (Join-Path $stagingDir "skills") -Recurse -Force
        Compress-Archive -Path (Join-Path $stagingDir "*") -DestinationPath $pluginZipOut -Force
        Write-Host ("[ZIP] Claude Desktop Plugin Bundle (Recommended) -> {0}" -f $pluginZipOut) -ForegroundColor Yellow
    } finally {
        if (Test-Path $stagingDir) { Remove-Item -Path $stagingDir -Recurse -Force }
    }

    # 2. Per-skill zips (for Customize -> Skills -> Upload)
    Write-Host "[WARN] Sibling/wrapper skills (t-setup, tstack-architect, tstack-maintain, tstack-unslop, tstack-phase1..4) require the sibling 'tstack' skill; prefer '$pluginName-claude-plugin.zip' over standalone skill zips." -ForegroundColor DarkYellow
    foreach ($skill in $skills) {
        $zipOut = Join-Path $repoRoot "$($skill.Name)-claude-desktop.zip"
        if (Test-Path $zipOut) { Remove-Item $zipOut -Force }
        Compress-Archive -Path $skill.FullName -DestinationPath $zipOut -Force
        Write-Host ("[ZIP] Claude Desktop Skill Package ({0}) -> {1}" -f $skill.Name, $zipOut) -ForegroundColor Yellow
    }
}

$cmdList = ($skills.Name | ForEach-Object { "/$_" }) -join ", "
Write-Host "`nDone! Restart or open a new session in your agent app. Available commands: $cmdList" -ForegroundColor Cyan
Write-Host "Tip (Claude Code plugin with logo): run 'claude --plugin-dir `"$repoRoot`"' or upload '$pluginName-claude-plugin.zip' via -CreateZipForClaudeDesktop." -ForegroundColor DarkCyan
