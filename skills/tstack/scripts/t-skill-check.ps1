param(
    [string]$SkillsRoot = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($SkillsRoot)) {
    # scripts -> tstack -> skills
    $tstackDir = Split-Path -Parent $PSScriptRoot
    $SkillsRoot = Split-Path -Parent $tstackDir
}

if (-not (Test-Path -LiteralPath $SkillsRoot)) {
    Write-Host "[ERROR] SkillsRoot not found: $SkillsRoot" -ForegroundColor Red
    exit 1
}

$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]
$skillDirs = Get-ChildItem -LiteralPath $SkillsRoot -Directory
$tstackRoot = Join-Path $SkillsRoot "tstack"

if ($skillDirs.Count -eq 0) {
    $errors.Add("[ERROR] No skill directories found under '$SkillsRoot'.")
}

foreach ($dir in $skillDirs) {
    $skillMd = Join-Path $dir.FullName "SKILL.md"
    if (-not (Test-Path -LiteralPath $skillMd)) {
        $errors.Add("[ERROR] Missing SKILL.md in '$($dir.Name)'.")
        continue
    }

    $raw = Get-Content -LiteralPath $skillMd -Raw -Encoding UTF8
    $lines = Get-Content -LiteralPath $skillMd -Encoding UTF8
    $byteLen = (Get-Item -LiteralPath $skillMd).Length
    if ($byteLen -gt 20480) {
        $errors.Add("[ERROR] ByteBudget ($($dir.Name)/SKILL.md): $byteLen bytes exceeds 20 KB compaction hard limit.")
    } elseif ($byteLen -gt 16384) {
        $warnings.Add("[WARN] ByteBudget ($($dir.Name)/SKILL.md): $byteLen bytes exceeds 16 KB soft warning threshold.")
    }

    # 1. Frontmatter validation
    if ($raw -notmatch '(?s)^---\r?\n(.*?)\r?\n---') {
        $errors.Add("[ERROR] Frontmatter ($($dir.Name)/SKILL.md): Missing YAML frontmatter.")
    } else {
        $fm = $Matches[1]
        if ($fm -notmatch '(?m)^name:\s*(\S+)\s*$') {
            $errors.Add("[ERROR] Frontmatter ($($dir.Name)/SKILL.md): Missing 'name' field.")
        } elseif ($Matches[1] -ne $dir.Name) {
            $errors.Add("[ERROR] Frontmatter ($($dir.Name)/SKILL.md): name '$($Matches[1])' does not match folder '$($dir.Name)'.")
        }
        if ($fm -notmatch '(?m)^description:\s*\S+') {
            $errors.Add("[ERROR] Frontmatter ($($dir.Name)/SKILL.md): Missing 'description' field.")
        } elseif ($fm -notmatch '(?m)^description:\s*"?Use when\b') {
            $errors.Add("[ERROR] Frontmatter ($($dir.Name)/SKILL.md): description must start with 'Use when...' (SDO triggering condition, not workflow summary).")
        }
        if ($fm -match '(?m)^model:\s*') {
            $errors.Add("[ERROR] ModelPinning ($($dir.Name)/SKILL.md): YAML frontmatter must not hardcode 'model:' (use references/model-routing.md + tstack-models.md instead).")
        }
        if ($dir.Name -in @("tstack-phase1", "tstack-phase2", "tstack-phase3", "tstack-phase4")) {
            if ($fm -notmatch '(?m)^disable-model-invocation:\s*true\s*$') {
                $errors.Add("[ERROR] InvocationPolicy ($($dir.Name)/SKILL.md): Wrapper skill must declare 'disable-model-invocation: true'.")
            }
            if ($raw -notmatch '\.gemini/config/plugins/t-stack') {
                $errors.Add("[ERROR] PathFallback ($($dir.Name)/SKILL.md): Wrapper skill missing AGY plugin fallback path resolution.")
            }
        }
    }

    # 2. Check referenced relative skill files (references/*, scripts/*, ../tstack/*)
    $refMatches = [regex]::Matches($raw, '`((?:\.\./tstack/)?(?:SKILL\.md|references/[a-zA-Z0-9._-]+\.md|scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh)))`')
    foreach ($m in $refMatches) {
        $rel = $m.Groups[1].Value
        $resolvedLocal = Join-Path $dir.FullName $rel
        $resolvedSibling = Join-Path $tstackRoot $rel
        $exists = (Test-Path -LiteralPath $resolvedLocal) -or (($dir.Name -ne "tstack") -and (Test-Path -LiteralPath $resolvedSibling))
        if (-not $exists) {
            $errors.Add("[ERROR] BrokenRef ($($dir.Name)/SKILL.md): Referenced path '$rel' does not exist.")
        }
    }

    # 3. Micro-footprint budget & global invariants on orchestrator SKILL.md
    if ($dir.Name -eq "tstack") {
        if ($lines.Count -gt 80) {
            $errors.Add("[ERROR] SizeBudget (tstack/SKILL.md): $($lines.Count) lines exceeds 80-line micro-footprint budget.")
        }
        if ($raw -notmatch '(?i)Artifact-Only Handoff') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): Required guardrail 'Artifact-Only Handoff' missing.")
        }
        if ($raw -notmatch '--th' -or $raw -notmatch '--vi') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): Language options '--th' and '--vi' missing.")
        }
        if ($raw -notmatch 'references/harness-tools\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/harness-tools.md' missing.")
        }
        if ($raw -notmatch 'references/pr-feedback\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/pr-feedback.md' missing.")
        }
        if ($raw -notmatch 'references/diagnose-session\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/diagnose-session.md' missing.")
        }
        if ($raw -notmatch 'references/drift-check\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/drift-check.md' missing.")
        }
        if ($raw -notmatch 'references/verify-harness\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/verify-harness.md' missing.")
        }
        if ($raw -notmatch 'references/qa-e2e\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/qa-e2e.md' missing.")
        }
        if ($raw -notmatch '<SUBAGENT-STOP>') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): Required '<SUBAGENT-STOP>' guard missing.")
        }
        if ($raw -notmatch 'references/worker-contract\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/worker-contract.md' missing.")
        }
        if ($raw -notmatch 'references/multi-repo\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/multi-repo.md' missing.")
        }
        if ($raw -notmatch 'references/help-guide\.md') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): On-demand reference 'references/help-guide.md' missing.")
        }
        if ($raw -notmatch '(?i)Precedence') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): User Instructions Precedence rule missing.")
        }
        if ($raw -notmatch '(?i)Disk-State Recovery') {
            $errors.Add("[ERROR] MissingInvariant (tstack/SKILL.md): Disk-State Recovery guardrail missing.")
        }
    }

    # 4. Runtime hygiene guard: forbid offline eval/test artifacts inside deployed skill directories
    $forbiddenItems = Get-ChildItem -LiteralPath $dir.FullName -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
        ($_.PSIsContainer -and $_.Name -in @("evals", "tests", "__tests__")) -or
        (-not $_.PSIsContainer -and $_.Name -match '^(test_scenarios\.ya?ml|EVAL_CHECKLIST\.md|.*\.eval\.ya?ml)$')
    }
    foreach ($item in $forbiddenItems) {
        $relBad = $item.FullName.Substring($dir.FullName.Length).TrimStart('\', '/')
        $errors.Add("[ERROR] HygieneViolation ($($dir.Name)/$relBad): Offline eval/test artifacts must live under repo-root 'evals/', not inside runtime skills.")
    }
}

# 2b. Byte-Size Gate across all references/*.md under skills/tstack/references
$refsDir = Join-Path $tstackRoot "references"
if (Test-Path -LiteralPath $refsDir) {
    Get-ChildItem -LiteralPath $refsDir -Filter "*.md" -File | ForEach-Object {
        if ($_.Length -gt 20480) {
            $errors.Add("[ERROR] ByteBudget (references/$($_.Name)): $($_.Length) bytes exceeds 20 KB compaction hard limit.")
        } elseif ($_.Length -gt 16384) {
            $warnings.Add("[WARN] ByteBudget (references/$($_.Name)): $($_.Length) bytes exceeds 16 KB soft warning threshold.")
        }
    }
}

# 2c. New Wave 0/1/2 on-demand references (multi-repo, worker-contract, help-guide)
$mrPath = Join-Path $tstackRoot "references\multi-repo.md"
if (-not (Test-Path -LiteralPath $mrPath)) {
    $errors.Add("[ERROR] MissingFile: '$mrPath' not found.")
} else {
    $mrRaw = Get-Content -LiteralPath $mrPath -Raw -Encoding UTF8
    if ($mrRaw -notmatch '--handoff' -or $mrRaw -notmatch '--refine' -or $mrRaw -notmatch '--resync-from') {
        $errors.Add("[ERROR] MissingInvariant (multi-repo.md): Multi-repo flags (--handoff/--refine/--resync-from) missing.")
    }
}

$wcPath = Join-Path $tstackRoot "references\worker-contract.md"
if (-not (Test-Path -LiteralPath $wcPath)) {
    $errors.Add("[ERROR] MissingFile: '$wcPath' not found.")
} else {
    $wcLines = Get-Content -LiteralPath $wcPath -Encoding UTF8
    $wcRaw = Get-Content -LiteralPath $wcPath -Raw -Encoding UTF8
    if ($wcLines.Count -gt 20) {
        $errors.Add("[ERROR] SizeBudget (worker-contract.md): $($wcLines.Count) lines exceeds 20-line budget.")
    }
    if ($wcRaw -notmatch '(?i)No-Subagents Contract' -or $wcRaw -notmatch '(?i)Coordinator-Only External Boundary' -or $wcRaw -notmatch '(?i)Bounded Scope & Read Budget') {
        $errors.Add("[ERROR] MissingInvariant (worker-contract.md): Required worker contract invariants missing.")
    }
}

$hgPath = Join-Path $tstackRoot "references\help-guide.md"
if (-not (Test-Path -LiteralPath $hgPath)) {
    $errors.Add("[ERROR] MissingFile: '$hgPath' not found.")
} else {
    $hgLines = Get-Content -LiteralPath $hgPath -Encoding UTF8
    $hgRaw = Get-Content -LiteralPath $hgPath -Raw -Encoding UTF8
    if ($hgLines.Count -gt 80) {
        $errors.Add("[ERROR] SizeBudget (help-guide.md): $($hgLines.Count) lines exceeds 80-line budget.")
    }
    if ($hgRaw -notmatch '(?i)Help != Execute' -or $hgRaw -notmatch '(?i)Troubleshooting Matrix') {
        $errors.Add("[ERROR] MissingInvariant (help-guide.md): Required help-guide invariants missing.")
    }
}

$mrRoutePath = Join-Path $tstackRoot "references\model-routing.md"
if (-not (Test-Path -LiteralPath $mrRoutePath)) {
    $errors.Add("[ERROR] MissingFile: '$mrRoutePath' not found.")
} else {
    $mrRouteLines = Get-Content -LiteralPath $mrRoutePath -Encoding UTF8
    $mrRouteRaw = Get-Content -LiteralPath $mrRoutePath -Raw -Encoding UTF8
    if ($mrRouteLines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (model-routing.md): $($mrRouteLines.Count) lines exceeds 120-line budget.")
    }
    if ($mrRouteRaw -notmatch '(?i)Abstract Capability Tiers' -or $mrRouteRaw -notmatch '(?i)R2\+ Re-Audit Cap' -or $mrRouteRaw -notmatch '(?i)Phase-to-Role Routing Matrix' -or $mrRouteRaw -notmatch '(?i)Next-Phase Model Hint') {
        $errors.Add("[ERROR] MissingInvariant (model-routing.md): Required model-routing invariants missing.")
    }
}

$jevRoutePath = Join-Path $tstackRoot "references\jev-routing.md"
if (-not (Test-Path -LiteralPath $jevRoutePath)) {
    $errors.Add("[ERROR] MissingFile: '$jevRoutePath' not found.")
} else {
    $jevRouteLines = Get-Content -LiteralPath $jevRoutePath -Encoding UTF8
    $jevRouteRaw = Get-Content -LiteralPath $jevRoutePath -Raw -Encoding UTF8
    if ($jevRouteLines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (jev-routing.md): $($jevRouteLines.Count) lines exceeds 120-line budget.")
    }
    if ($jevRouteRaw -notmatch '(?i)Universal Secret Redaction Guard' -or $jevRouteRaw -notmatch '(?i)Hard Boundary' -or $jevRouteRaw -notmatch '--judge') {
        $errors.Add("[ERROR] MissingInvariant (jev-routing.md): Required jev-routing invariants missing.")
    }
}

# 2d. Repo-level hook manifests & scripts (when SkillsRoot is inside the plugin repo)
$repoCandidate = Split-Path -Parent $SkillsRoot
if (Test-Path -LiteralPath (Join-Path $repoCandidate ".antigravity-plugin\plugin.json")) {
    foreach ($hookFile in @(".antigravity-plugin\hooks.json", "hooks\hooks.json", "hooks\run-hook.cmd", "hooks\agy-session-resume", "hooks\agy-usage-summary", "hooks\post-compact")) {
        $fullHook = Join-Path $repoCandidate $hookFile
        if (-not (Test-Path -LiteralPath $fullHook)) {
            $errors.Add("[ERROR] MissingHook: '$hookFile' not found at plugin root.")
        } elseif ($hookFile -like "*.json") {
            try { $null = (Get-Content -LiteralPath $fullHook -Raw -Encoding UTF8) | ConvertFrom-Json } catch {
                $errors.Add("[ERROR] InvalidJson ($hookFile): $($_.Exception.Message)")
            }
        }
    }
}

foreach ($usageScript in @("scripts\t-usage-core.py", "scripts\t-usage.ps1", "scripts\t-usage.sh")) {
    $fullUsage = Join-Path $tstackRoot $usageScript
    if (-not (Test-Path -LiteralPath $fullUsage)) {
        $errors.Add("[ERROR] MissingScript: '$usageScript' not found under skills/tstack/.")
    }
}

# 3a. On-demand cross-harness tool mapping reference
$harnessPath = Join-Path $SkillsRoot "tstack\references\harness-tools.md"
if (-not (Test-Path -LiteralPath $harnessPath)) {
    $errors.Add("[ERROR] MissingFile: '$harnessPath' not found.")
} else {
    $htRaw = Get-Content -LiteralPath $harnessPath -Raw -Encoding UTF8
    $htLines = Get-Content -LiteralPath $harnessPath -Encoding UTF8
    if ($htLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (harness-tools.md): $($htLines.Count) lines exceeds 90-line budget.")
    }
    $htInvariants = @(
        @{ Name = "AGY Subagent";       Pattern = 'invoke_subagent' },
        @{ Name = "Codex Zero-Context"; Pattern = 'fork_turns:\s*"none"' },
        @{ Name = "Claude Worktree";    Pattern = 'EnterWorktree' },
        @{ Name = "Detached HEAD";      Pattern = '(?i)Detached HEAD' },
        @{ Name = "Audit Model Policy"; Pattern = '(?i)Audit Model Policy' },
        @{ Name = "R2+ Re-Audit Rule";  Pattern = '(?i)R2\+ Re-Audit Rule' },
        @{ Name = "R2 Delta Rubric";    Pattern = '(?i)R2 Delta Audit' },
        @{ Name = "Evidence Re-Check";  Pattern = '(?i)Evidence-Only Re-Check' },
        @{ Name = "Cross-Phase Delta";  Pattern = '(?i)Cross-Phase Delta Handoff' }
    )
    foreach ($inv in $htInvariants) {
        if ($htRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (harness-tools.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 3a2. On-demand test honesty & deep debugging reference
$tdPath = Join-Path $SkillsRoot "tstack\references\test-and-debug.md"
if (-not (Test-Path -LiteralPath $tdPath)) {
    $errors.Add("[ERROR] MissingFile: '$tdPath' not found.")
} else {
    $tdRaw = Get-Content -LiteralPath $tdPath -Raw -Encoding UTF8
    $tdLines = Get-Content -LiteralPath $tdPath -Encoding UTF8
    if ($tdLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (test-and-debug.md): $($tdLines.Count) lines exceeds 90-line budget.")
    }
    $tdInvariants = @(
        @{ Name = "Name the Break";      Pattern = '(?i)Name the Break' },
        @{ Name = "No Mirror Assertions"; Pattern = '(?i)No Mirror Assertions' },
        @{ Name = "Mutation Check";      Pattern = '(?i)Mutation Check' },
        @{ Name = "Root-Cause Tracing";  Pattern = '(?i)Backward Root-Cause Tracing' },
        @{ Name = "Condition Waiting";   Pattern = '(?i)Condition-Based Waiting' },
        @{ Name = "Defense-in-Depth";    Pattern = '(?i)Defense-in-Depth' },
        @{ Name = "Parallel Debugging";  Pattern = '(?i)Parallel Independent Debugging' },
        @{ Name = "2x Real-Artifact Repro"; Pattern = '(?i)2x Real-Artifact Repro Gate' },
        @{ Name = "Coordinator Boundary"; Pattern = '(?i)Coordinator-Only External Boundary' },
        @{ Name = "Edge-Case Analysis";  Pattern = '(?i)Edge-Case Analysis' },
        @{ Name = "Revert Verification"; Pattern = '(?i)Revert Verification' }
    )
    foreach ($inv in $tdInvariants) {
        if ($tdRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (test-and-debug.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 3a3. On-demand post-PR feedback protocol reference
$pfPath = Join-Path $SkillsRoot "tstack\references\pr-feedback.md"
if (-not (Test-Path -LiteralPath $pfPath)) {
    $errors.Add("[ERROR] MissingFile: '$pfPath' not found.")
} else {
    $pfRaw = Get-Content -LiteralPath $pfPath -Raw -Encoding UTF8
    $pfLines = Get-Content -LiteralPath $pfPath -Encoding UTF8
    if ($pfLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (pr-feedback.md): $($pfLines.Count) lines exceeds 90-line budget.")
    }
    $pfInvariants = @(
        @{ Name = "No Performative Agreement"; Pattern = '(?i)performative agreement' },
        @{ Name = "YAGNI Check";               Pattern = '(?i)YAGNI Check' },
        @{ Name = "Frozen Contract Guard";     Pattern = 'FROZEN Contract-Rev' },
        @{ Name = "Inline Thread Replies";     Pattern = '(?i)inline' }
    )
    foreach ($inv in $pfInvariants) {
        if ($pfRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (pr-feedback.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 3a4. On-demand Phase 3 subagent mode reference
$p3SubPath = Join-Path $SkillsRoot "tstack\references\phase3-subagent.md"
if (-not (Test-Path -LiteralPath $p3SubPath)) {
    $errors.Add("[ERROR] MissingFile: '$p3SubPath' not found.")
} else {
    $p3sRaw = Get-Content -LiteralPath $p3SubPath -Raw -Encoding UTF8
    $p3sLines = Get-Content -LiteralPath $p3SubPath -Encoding UTF8
    if ($p3sLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (phase3-subagent.md): $($p3sLines.Count) lines exceeds 90-line budget.")
    }
    $p3sInvariants = @(
        @{ Name = "Ledger Script PS1";    Pattern = 't-ledger\.ps1' },
        @{ Name = "Ledger Script SH";     Pattern = 't-ledger\.sh' },
        @{ Name = "Diff Pack Script";     Pattern = 't-diff-pack\.ps1' },
        @{ Name = "Model Selection";      Pattern = '(?i)Model Selection Tiers' },
        @{ Name = "No-Subagents Contract"; Pattern = '(?i)No-Subagents Contract' },
        @{ Name = "Coordinator Boundary"; Pattern = '(?i)Coordinator-Only External Boundary' },
        @{ Name = "Bounded Fix Loop";     Pattern = '(?i)Bounded Fix Loop' },
        @{ Name = "Audit Model Policy";   Pattern = '(?i)Audit Model Policy' }
    )
    foreach ($inv in $p3sInvariants) {
        if ($p3sRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase3-subagent.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 3a5. On-demand session diagnostics reference
$diagPath = Join-Path $SkillsRoot "tstack\references\diagnose-session.md"
if (-not (Test-Path -LiteralPath $diagPath)) {
    $errors.Add("[ERROR] MissingFile: '$diagPath' not found.")
} else {
    $dgRaw = Get-Content -LiteralPath $diagPath -Raw -Encoding UTF8
    $dgLines = Get-Content -LiteralPath $diagPath -Encoding UTF8
    if ($dgLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (diagnose-session.md): $($dgLines.Count) lines exceeds 90-line budget.")
    }
    $dgInvariants = @(
        @{ Name = "Citation Law";        Pattern = 'path:line' },
        @{ Name = "Read-Only Guard";     Pattern = '(?i)Strict Read-Only' },
        @{ Name = "Context Safety";      Pattern = '(?i)Context Safety' },
        @{ Name = "Eval Conversion";     Pattern = 'test_scenarios\.yaml' }
    )
    foreach ($inv in $dgInvariants) {
        if ($dgRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (diagnose-session.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 3b. Phase 0 protocol invariants & reference link integrity
$phase0Path = Join-Path $SkillsRoot "tstack\references\phase0-doctor.md"
if (-not (Test-Path -LiteralPath $phase0Path)) {
    $errors.Add("[ERROR] MissingFile: '$phase0Path' not found.")
} else {
    $p0Raw = Get-Content -LiteralPath $phase0Path -Raw -Encoding UTF8
    $p0Lines = Get-Content -LiteralPath $phase0Path -Encoding UTF8
    if ($p0Lines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (phase0-doctor.md): $($p0Lines.Count) lines exceeds 90-line budget.")
    }

    $p0Refs = [regex]::Matches($p0Raw, '`(scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh))`')
    foreach ($m in $p0Refs) {
        $rel = $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $tstackRoot $rel))) {
            $errors.Add("[ERROR] BrokenRef (phase0-doctor.md): Referenced script '$rel' does not exist.")
        }
    }

    $p0Invariants = @(
        @{ Name = "Doctor Script PS1";   Pattern = 't-doctor\.ps1' },
        @{ Name = "Doctor Script SH";    Pattern = 't-doctor\.sh' },
        @{ Name = "Setup Script PS1";    Pattern = 't-setup\.ps1' },
        @{ Name = "Setup Script SH";     Pattern = 't-setup\.sh' },
        @{ Name = "Read-Only Doctor";    Pattern = '(?i)Read-Only' },
        @{ Name = "Opt-In Consent";      Pattern = '(?i)Opt-In Consent' },
        @{ Name = "Graceful Fallback";   Pattern = '(?i)Fallback' }
    )
    foreach ($inv in $p0Invariants) {
        if ($p0Raw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase0-doctor.md): Required protocol invariant '$($inv.Name)' missing.")
        }
    }
}

# 4. Phase 1 protocol invariants & reference link integrity
$phase1Path = Join-Path $SkillsRoot "tstack\references\phase1-req.md"
if (-not (Test-Path -LiteralPath $phase1Path)) {
    $errors.Add("[ERROR] MissingFile: '$phase1Path' not found.")
} else {
    $p1Raw = Get-Content -LiteralPath $phase1Path -Raw -Encoding UTF8
    $p1Lines = Get-Content -LiteralPath $phase1Path -Encoding UTF8
    if ($p1Lines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (phase1-req.md): $($p1Lines.Count) lines exceeds 120-line budget.")
    }

    $p1Refs = [regex]::Matches($p1Raw, '`((?:references/[a-zA-Z0-9._-]+\.md|scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh)))`')
    foreach ($m in $p1Refs) {
        $rel = $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $tstackRoot $rel))) {
            $errors.Add("[ERROR] BrokenRef (phase1-req.md): Referenced path '$rel' does not exist.")
        }
    }

    $invariants = @(
        @{ Name = "Graphify-First";         Pattern = '(?i)Graphify' },
        @{ Name = "Graphify Sync PS1";      Pattern = 't-graph\.ps1' },
        @{ Name = "Graphify Sync SH";       Pattern = 't-graph\.sh' },
        @{ Name = "Multi-Repo Guard";       Pattern = '(?i)Multi-Repo' },
        @{ Name = "Distributed Mode";       Pattern = 'Distributed' },
        @{ Name = "Contract-Rev";           Pattern = 'Contract-Rev' },
        @{ Name = "Multi-Language Prose";   Pattern = '(?i)concise Thai' },
        @{ Name = "Non-Sycophantic";        Pattern = '(?i)Non-Sycophantic' },
        @{ Name = "Approaches Gate";        Pattern = '(?i)Approaches Gate' },
        @{ Name = "Arch Shape Rubric";      Pattern = '(?i)Architecture Shape Rubric' },
        @{ Name = "Failure Conditions";     Pattern = '(?i)Failure Conditions' },
        @{ Name = "Deep Ideation Ref";      Pattern = 'phase1-deep-ideation\.md' },
        @{ Name = "Left to Builder";        Pattern = '(?i)Left to Builder' },
        @{ Name = "Technical Writing";      Pattern = '(?i)Technical Writing' },
        @{ Name = "Unslop";                 Pattern = '(?i)Unslop' },
        @{ Name = "Claim Calibration";      Pattern = 'CALIBRATE' },
        @{ Name = "Predecessor Reconcile";  Pattern = '(?i)Predecessor Context Reconciliation' },
        @{ Name = "Spec Lint Script";       Pattern = 't-spec-lint\.ps1' },
        @{ Name = "Zero-Context Audit";     Pattern = '(?i)ZERO prior chat history' },
        @{ Name = "Worker Contract";        Pattern = 'worker-contract\.md' },
        @{ Name = "Gate 1 Draft State";     Pattern = 'DRAFT_PENDING_GATE1' },
        @{ Name = "Semantic Contract";      Pattern = '(?i)Semantic Contract' },
        @{ Name = "Fast-Track Align";       Pattern = '(?i)Task-Type Fast-Track' },
        @{ Name = "Harness Mapping";        Pattern = 'harness-tools\.md' },
        @{ Name = "Builder Check";          Pattern = '(?i)Builder Check' },
        @{ Name = "Paraphrase-First";       Pattern = '(?i)Paraphrase-First' },
        @{ Name = "4-Way Triage ESCALATE";  Pattern = 'ESCALATE' },
        @{ Name = "Throwaway Spike";        Pattern = '(?i)Throwaway Spike' },
        @{ Name = "Competing Work Check";   Pattern = '(?i)Existing PR / Competing Work Check' },
        @{ Name = "Red Flags";              Pattern = '(?i)Red Flags' },
        @{ Name = "Hard Gate 1";            Pattern = '(?i)HARD GATE' }
    )
    foreach ($inv in $invariants) {
        if ($p1Raw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase1-req.md): Required protocol invariant '$($inv.Name)' missing.")
        }
    }
}

# 4a. On-demand Phase 1 deep ideation reference (--reframe / --arena / TRIZ)
$p1DeepPath = Join-Path $SkillsRoot "tstack\references\phase1-deep-ideation.md"
if (-not (Test-Path -LiteralPath $p1DeepPath)) {
    $errors.Add("[ERROR] MissingFile: '$p1DeepPath' not found.")
} else {
    $p1dRaw = Get-Content -LiteralPath $p1DeepPath -Raw -Encoding UTF8
    $p1dLines = Get-Content -LiteralPath $p1DeepPath -Encoding UTF8
    if ($p1dLines.Count -gt 90) {
        $errors.Add("[ERROR] SizeBudget (phase1-deep-ideation.md): $($p1dLines.Count) lines exceeds 90-line budget.")
    }
    $p1dInvariants = @(
        @{ Name = "Reframe Flag";       Pattern = '--reframe' },
        @{ Name = "Arena Flag";         Pattern = '--arena' },
        @{ Name = "TRIZ Catalog";       Pattern = '(?i)TRIZ' },
        @{ Name = "Cross-Vendor Judge"; Pattern = '(?i)Cross-Vendor' }
    )
    foreach ($inv in $p1dInvariants) {
        if ($p1dRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase1-deep-ideation.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 4b. Phase 2 protocol invariants & reference link integrity
$phase2Path = Join-Path $SkillsRoot "tstack\references\phase2-plan.md"
if (-not (Test-Path -LiteralPath $phase2Path)) {
    $errors.Add("[ERROR] MissingFile: '$phase2Path' not found.")
} else {
    $p2Raw = Get-Content -LiteralPath $phase2Path -Raw -Encoding UTF8
    $p2Lines = Get-Content -LiteralPath $phase2Path -Encoding UTF8
    if ($p2Lines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (phase2-plan.md): $($p2Lines.Count) lines exceeds 120-line budget.")
    }

    $p2Refs = [regex]::Matches($p2Raw, '`(scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh))`')
    foreach ($m in $p2Refs) {
        $rel = $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $tstackRoot $rel))) {
            $errors.Add("[ERROR] BrokenRef (phase2-plan.md): Referenced script '$rel' does not exist.")
        }
    }

    $p2Invariants = @(
        @{ Name = "Init Script PS1";     Pattern = 't-init\.ps1' },
        @{ Name = "Init Script SH";      Pattern = 't-init\.sh' },
        @{ Name = "Handoff-Seed Mode";   Pattern = 'Handoff-Seed Mode' },
        @{ Name = "Dev Refine Mode";     Pattern = 'Dev Refine Mode' },
        @{ Name = "Contract-Rev";        Pattern = 'Contract-Rev' },
        @{ Name = "Dev Review Comments"; Pattern = 'Dev Review & Comments' },
        @{ Name = "Local Adjust Tag";    Pattern = '\[LOCAL-ADJUST\]' },
        @{ Name = "Question Tag";        Pattern = '\[QUESTION\]' },
        @{ Name = "CCR Tag";             Pattern = '\[CCR\]' },
        @{ Name = "Upstream Resync";     Pattern = '--resync-from' },
        @{ Name = "Upstream SHA Stamp";  Pattern = 'Upstream-SHA' },
        @{ Name = "Review Focus";        Pattern = '## Review Focus' },
        @{ Name = "Submodule Guard";     Pattern = 'show-superproject-working-tree' },
        @{ Name = "Collision Check";     Pattern = '-FailOnCollision' },
        @{ Name = "Gate 2";              Pattern = '(?i)Gate 2' }
    )
    foreach ($inv in $p2Invariants) {
        if ($p2Raw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase2-plan.md): Required protocol invariant '$($inv.Name)' missing.")
        }
    }
}

# 5. Phase 3 protocol invariants & reference link integrity
$phase3Path = Join-Path $SkillsRoot "tstack\references\phase3-tdd.md"
if (-not (Test-Path -LiteralPath $phase3Path)) {
    $errors.Add("[ERROR] MissingFile: '$phase3Path' not found.")
} else {
    $p3Raw = Get-Content -LiteralPath $phase3Path -Raw -Encoding UTF8
    $p3Lines = Get-Content -LiteralPath $phase3Path -Encoding UTF8
    if ($p3Lines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (phase3-tdd.md): $($p3Lines.Count) lines exceeds 120-line budget.")
    }

    $p3Refs = [regex]::Matches($p3Raw, '`(scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh))`')
    foreach ($m in $p3Refs) {
        $rel = $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $tstackRoot $rel))) {
            $errors.Add("[ERROR] BrokenRef (phase3-tdd.md): Referenced script '$rel' does not exist.")
        }
    }

    $p3Invariants = @(
        @{ Name = "Iron Law TDD";          Pattern = 'NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST' },
        @{ Name = "Iron Law Evidence";     Pattern = 'NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE' },
        @{ Name = "Systematic Debugging";  Pattern = '(?i)Systematic Debugging' },
        @{ Name = "Same-Session Cache";    Pattern = '(?i)same session' },
        @{ Name = "Graphify-First";        Pattern = '(?i)Graphify' },
        @{ Name = "Test Runner Script";    Pattern = 't-test\.ps1' },
        @{ Name = "Diff Pack PS1";         Pattern = 't-diff-pack\.ps1' },
        @{ Name = "Diff Pack SH";          Pattern = 't-diff-pack\.sh' },
        @{ Name = "Ledger Script PS1";     Pattern = 't-ledger\.ps1' },
        @{ Name = "Ledger Script SH";      Pattern = 't-ledger\.sh' },
        @{ Name = "Subagent Mode Ref";     Pattern = 'phase3-subagent\.md' },
        @{ Name = "Pre-Flight Scan";       Pattern = '(?i)Pre-Flight Interface Conflict Scan' },
        @{ Name = "Test & Debug Ref";      Pattern = 'test-and-debug\.md' },
        @{ Name = "RED ExpectFail Gate";   Pattern = '-ExpectFail' },
        @{ Name = "Full Test Suite";       Pattern = '(?i)full.*test suite' },
        @{ Name = "Fresh Whole-Branch";    Pattern = '(?i)ZERO prior chat history' },
        @{ Name = "Review Focus";          Pattern = 'Review Focus' },
        @{ Name = "Vision Document Rule";  Pattern = '(?i)Spec is a vision document' },
        @{ Name = "Declined To Judge";     Pattern = '(?i)Declined to judge' },
        @{ Name = "Read-Only Reviewer";    Pattern = '(?i)Read-Only & No-Subagents' },
        @{ Name = "Coordinator Boundary";  Pattern = '(?i)Coordinator-Only External Boundary' },
        @{ Name = "Red Flags";             Pattern = '(?i)Red Flags' },
        @{ Name = "Repo Scope Flag";       Pattern = '--repo' },
        @{ Name = "Staged Checkpoint";     Pattern = '--staged' },
        @{ Name = "Stale Downstream Guard"; Pattern = '(?i)Stale Downstream Guard' },
        @{ Name = "Audit Model Policy";    Pattern = '(?i)Audit Model Policy' },
        @{ Name = "Cross-Phase Delta";     Pattern = '(?i)Cross-Phase Delta Handoff' },
        @{ Name = "Gate 3";                Pattern = '(?i)Gate 3' }
    )
    foreach ($inv in $p3Invariants) {
        if ($p3Raw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase3-tdd.md): Required protocol invariant '$($inv.Name)' missing.")
        }
    }
}

# 6. Phase 4 protocol invariants & reference link integrity
$phase4Path = Join-Path $SkillsRoot "tstack\references\phase4-ship.md"
if (-not (Test-Path -LiteralPath $phase4Path)) {
    $errors.Add("[ERROR] MissingFile: '$phase4Path' not found.")
} else {
    $p4Raw = Get-Content -LiteralPath $phase4Path -Raw -Encoding UTF8
    $p4Lines = Get-Content -LiteralPath $phase4Path -Encoding UTF8
    if ($p4Lines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (phase4-ship.md): $($p4Lines.Count) lines exceeds 120-line budget.")
    }

    $p4Refs = [regex]::Matches($p4Raw, '`(scripts/[a-zA-Z0-9._-]+\.(?:ps1|sh))`')
    foreach ($m in $p4Refs) {
        $rel = $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $tstackRoot $rel))) {
            $errors.Add("[ERROR] BrokenRef (phase4-ship.md): Referenced script '$rel' does not exist.")
        }
    }

    $p4Invariants = @(
        @{ Name = "Prove It Works";       Pattern = '(?i)Prove It Works' },
        @{ Name = "AC Verification";      Pattern = '(?i)Acceptance Criteria' },
        @{ Name = "Inconclusive Rule";    Pattern = 'INCONCLUSIVE' },
        @{ Name = "Verify Harness Ref";   Pattern = 'references/verify-harness\.md' },
        @{ Name = "Auth Unreachable Tag"; Pattern = 'VERIFIED-UNREACHABLE' },
        @{ Name = "Goldfish Diff Audit";  Pattern = '(?i)Goldfish.*Diff Audit' },
        @{ Name = "Diff Pack PS1";        Pattern = 't-diff-pack\.ps1' },
        @{ Name = "Diff Pack SH";         Pattern = 't-diff-pack\.sh' },
        @{ Name = "Zero-Context Audit";   Pattern = '(?i)ZERO prior chat history' },
        @{ Name = "Vision Document Rule"; Pattern = '(?i)Spec is a vision document' },
        @{ Name = "Declined To Judge";    Pattern = '(?i)Declined to judge' },
        @{ Name = "Detached HEAD Menu";   Pattern = '(?i)Detached HEAD' },
        @{ Name = "PR Feedback Ref";      Pattern = 'pr-feedback\.md' },
        @{ Name = "Red Flags";            Pattern = '(?i)Red Flags' },
        @{ Name = "Base Sync Gate";       Pattern = '-SyncBase' },
        @{ Name = "Fail-Closed Draft PR"; Pattern = '(?i)Fail-Closed Draft PR' },
        @{ Name = "Partial-Ship Hygiene"; Pattern = '(?i)Partial-Ship Rollback Hygiene' },
        @{ Name = "Coordinator Boundary"; Pattern = '(?i)Coordinator-Only External Boundary' },
        @{ Name = "2x Runtime Verification"; Pattern = '(?i)2 consecutive clean passes' },
        @{ Name = "Secret Diff Audit";    Pattern = '(?i)Secret & Diff Hygiene' },
        @{ Name = "Ship Script PS1";      Pattern = 't-ship\.ps1' },
        @{ Name = "Ship Script SH";       Pattern = 't-ship\.sh' },
        @{ Name = "VerifyOnly Gate";      Pattern = '-VerifyOnly' },
        @{ Name = "Multi-Forge Support";  Pattern = '(?s)GitHub.*GitLab.*Azure DevOps.*Bitbucket' },
        @{ Name = "One-Minute PR Brief";  Pattern = '(?i)One-Minute PR Briefing' },
        @{ Name = "PR Body Lint PS1";     Pattern = 't-spec-lint\.ps1.*-Mode PR' },
        @{ Name = "PR Body Lint SH";      Pattern = 't-spec-lint\.sh.*--mode pr' },
        @{ Name = "Preserve Worktree";    Pattern = '(?i)Preserve worktree' },
        @{ Name = "Post-Merge Graph PS1"; Pattern = 't-graph\.ps1' },
        @{ Name = "Post-Merge Graph SH";  Pattern = 't-graph\.sh' },
        @{ Name = "Per-Repo Ship Scope";  Pattern = '--repo' },
        @{ Name = "Stale Downstream Check"; Pattern = '(?i)Stale Downstream Guard' },
        @{ Name = "Audit Model Policy";   Pattern = '(?i)Audit Model Policy' },
        @{ Name = "2-Round Cap";          Pattern = '(?i)2-Round Cap' },
        @{ Name = "Evidence Re-Check";    Pattern = '(?i)Evidence-Only Re-Check' },
        @{ Name = "Post-Step-3 Audit";    Pattern = '(?i)Post-Step-3 Audit' },
        @{ Name = "Cross-Phase Delta";    Pattern = '(?i)Cross-Phase Delta Handoff' },
        @{ Name = "Gate 4";               Pattern = '(?i)Gate 4' }
    )
    foreach ($inv in $p4Invariants) {
        if ($p4Raw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (phase4-ship.md): Required protocol invariant '$($inv.Name)' missing.")
        }
    }
}

# 6b. On-demand doc-vs-code drift check reference (/tstack drift)
$driftPath = Join-Path $SkillsRoot "tstack\references\drift-check.md"
if (-not (Test-Path -LiteralPath $driftPath)) {
    $errors.Add("[ERROR] MissingFile: '$driftPath' not found.")
} else {
    $drRaw = Get-Content -LiteralPath $driftPath -Raw -Encoding UTF8
    $drLines = Get-Content -LiteralPath $driftPath -Encoding UTF8
    if ($drLines.Count -gt 70) {
        $errors.Add("[ERROR] SizeBudget (drift-check.md): $($drLines.Count) lines exceeds 70-line budget.")
    }
    $drInvariants = @(
        @{ Name = "Graphify-First";          Pattern = '(?i)Graphify' },
        @{ Name = "Read-Only Guard";         Pattern = '(?i)Read-Only' },
        @{ Name = "Diff-Only Clean Signal";  Pattern = 'No drift detected' },
        @{ Name = "Breaking Drift Tag";      Pattern = 'Breaking Contract Drift' }
    )
    foreach ($inv in $drInvariants) {
        if ($drRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (drift-check.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 6c. On-demand runtime/UI verification harness reference (/tstack verify)
$verifyHarnessPath = Join-Path $SkillsRoot "tstack\references\verify-harness.md"
if (-not (Test-Path -LiteralPath $verifyHarnessPath)) {
    $errors.Add("[ERROR] MissingFile: '$verifyHarnessPath' not found.")
} else {
    $vhRaw = Get-Content -LiteralPath $verifyHarnessPath -Raw -Encoding UTF8
    $vhLines = Get-Content -LiteralPath $verifyHarnessPath -Encoding UTF8
    if ($vhLines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (verify-harness.md): $($vhLines.Count) lines exceeds 120-line budget.")
    }
    $vhInvariants = @(
        @{ Name = "Doctor Check";            Pattern = 'Doctor' },
        @{ Name = "Auth Unreachable Tag";    Pattern = 'VERIFIED-UNREACHABLE' },
        @{ Name = "Evidence Contract";       Pattern = 'Evidence' },
        @{ Name = "Scoped Cleanup";          Pattern = 'Cleanup' },
        @{ Name = "Playwright StorageState"; Pattern = 'storageState' },
        @{ Name = "Verify Lint Gate";        Pattern = 't-spec-lint' }
    )
    foreach ($inv in $vhInvariants) {
        if ($vhRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (verify-harness.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

# 6d. On-demand QA automation, unit retrofit, API regression & E2E review reference (/tstack qa)
$qaE2ePath = Join-Path $SkillsRoot "tstack\references\qa-e2e.md"
if (-not (Test-Path -LiteralPath $qaE2ePath)) {
    $errors.Add("[ERROR] MissingFile: '$qaE2ePath' not found.")
} else {
    $qaRaw = Get-Content -LiteralPath $qaE2ePath -Raw -Encoding UTF8
    $qaLines = Get-Content -LiteralPath $qaE2ePath -Encoding UTF8
    if ($qaLines.Count -gt 120) {
        $errors.Add("[ERROR] SizeBudget (qa-e2e.md): $($qaLines.Count) lines exceeds 120-line budget.")
    }
    $qaInvariants = @(
        @{ Name = "Retrofit Mode";         Pattern = '\bretrofit\b' },
        @{ Name = "API Regression Mode";   Pattern = 'api-regression' },
        @{ Name = "E2E Review Mode";       Pattern = 'e2e-review' },
        @{ Name = "QA Plan Mode";          Pattern = '\bplan\b' },
        @{ Name = "24 E2E Anti-Patterns";  Pattern = 'AP-24' },
        @{ Name = "ISTQB Alignment";       Pattern = 'ISTQB' },
        @{ Name = "Revert Verify Flag";    Pattern = 'RevertVerify' },
        @{ Name = "QA Lint Gate";          Pattern = 't-spec-lint' }
    )
    foreach ($inv in $qaInvariants) {
        if ($qaRaw -notmatch $inv.Pattern) {
            $errors.Add("[ERROR] MissingInvariant (qa-e2e.md): Required invariant '$($inv.Name)' missing.")
        }
    }
}

foreach ($w in $warnings) {
    Write-Host $w -ForegroundColor DarkYellow
}

if ($errors.Count -gt 0) {
    Write-Host "=== TSTACK SKILL CHECK: FAIL ($($errors.Count) error(s)) ===" -ForegroundColor Red
    foreach ($err in $errors) {
        Write-Host $err -ForegroundColor Yellow
    }
    exit 1
}

Write-Host "PASS: Checked $($skillDirs.Count) skills under '$SkillsRoot' (0 errors, $($warnings.Count) warning(s))" -ForegroundColor Green
exit 0
