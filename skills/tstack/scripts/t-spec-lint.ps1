param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$SpecPath,

    [ValidateSet("Small", "Project")]
    [string]$Size = "Project",

    [ValidateSet("Spec", "PR", "Verify", "QA")]
    [string]$Mode = "Spec"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $SpecPath)) {
    Write-Host "[ERROR] FileNotFound: '$SpecPath' does not exist." -ForegroundColor Red
    exit 1
}

$resolvedSpec = (Resolve-Path -LiteralPath $SpecPath).Path
$specDir = Split-Path -Parent $resolvedSpec
$lines = Get-Content -LiteralPath $resolvedSpec -Encoding UTF8

if ($null -eq $lines -or $lines.Count -eq 0) {
    Write-Host "[ERROR] EmptyFile: '$SpecPath' is empty." -ForegroundColor Red
    exit 1
}

$maxLines = if ($Mode -eq "PR") { 40 } elseif ($Mode -eq "Verify") { 200 } elseif ($Mode -eq "QA") { 220 } elseif ($Size -eq "Small") { 60 } else { 150 }
$budgetLabel = if ($Mode -eq "PR") { "PR" } elseif ($Mode -eq "Verify") { "Verify" } elseif ($Mode -eq "QA") { "QA" } else { $Size }
$errors = New-Object System.Collections.Generic.List[string]

# 1. Line budget check (+ 16 KB byte budget for Verify & QA modes)
if ($lines.Count -gt $maxLines) {
    $errors.Add("[ERROR] LineBudget: $($lines.Count) lines exceeds $budgetLabel limit ($maxLines lines).")
}
if ($Mode -eq "Verify" -or $Mode -eq "QA") {
    $byteLen = (Get-Item -LiteralPath $resolvedSpec).Length
    if ($byteLen -gt 16384) {
        $errors.Add("[ERROR] ByteBudget: $byteLen bytes exceeds $Mode limit (16384 bytes).")
    }
}

# 2. Required H2 headings (Spec & Verify modes)
$requiredHeadings = @(
    @{ Pattern = '^##\s+1\.\s+Objective & Scope\s*$';         Label = '## 1. Objective & Scope' },
    @{ Pattern = '^##\s+2\.\s+Approaches & Trade-offs\s*$';   Label = '## 2. Approaches & Trade-offs' },
    @{ Pattern = '^##\s+3\.\s+Data & API Contracts\s*$';      Label = '## 3. Data & API Contracts' },
    @{ Pattern = '^##\s+4\.\s+Edge Cases & Failure Modes\s*$'; Label = '## 4. Edge Cases & Failure Modes' },
    @{ Pattern = '^##\s+5\.\s+Acceptance Criteria\s*$';       Label = '## 5. Acceptance Criteria' }
)
$requiredVerifyHeadings = @(
    @{ Pattern = '^##\s+Launch\s*$';   Label = '## Launch' },
    @{ Pattern = '^##\s+Doctor\s*$';   Label = '## Doctor' },
    @{ Pattern = '^##\s+Drive\s*$';    Label = '## Drive' },
    @{ Pattern = '^##\s+Evidence\s*$'; Label = '## Evidence' },
    @{ Pattern = '^##\s+Cleanup\s*$';  Label = '## Cleanup' }
)
$requiredQaHeadings = @(
    @{ Pattern = '^##\s+1\.\s+Test Scope & Risk Profile\s*$';                   Label = '## 1. Test Scope & Risk Profile' },
    @{ Pattern = '^##\s+2\.\s+Test Design Matrix \(ISTQB Techniques\)\s*$';     Label = '## 2. Test Design Matrix (ISTQB Techniques)' },
    @{ Pattern = '^##\s+3\.\s+Regression Selection & Test Pyramid Tiers\s*$';   Label = '## 3. Regression Selection & Test Pyramid Tiers' },
    @{ Pattern = '^##\s+4\.\s+Flaky Test Triage & Quarantine Policy\s*$';       Label = '## 4. Flaky Test Triage & Quarantine Policy' },
    @{ Pattern = '^##\s+5\.\s+Entry/Exit Criteria & Traceability \(RTM\)\s*$';  Label = '## 5. Entry/Exit Criteria & Traceability (RTM)' }
)

$foundHeadings = @{}
$foundVerifyHeadings = @{}
$foundQaHeadings = @{}
$qaAcCount = 0
$hasPrWhy = $false
$inCodeBlock = $false
$inFrontmatter = $false
$fmChecked = $false
$hasVerifyName = $false
$hasVerifyDesc = $false
$inSection5 = $false
$acCount = 0
$hasValidStatus = $false
$hasDistributedMode = $false
$hasContractRev = $false
$hasAffectedRepos = $false

$placeholderPattern = '(?i)\b(TBD|TODO|FIXME|XXX|lorem ipsum)\b|\?\?\?'
$verifyPlaceholderPattern = '(?i)<your-[^>]+>|\bREPLACE_ME\b'
$verifySecretPattern = '(?i)(BEGIN\s+(?:RSA|EC|OPENSSH|DSA|PGP)?\s*PRIVATE KEY|\b(?:AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|glpat-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{20,})\b|\b(?:password|passwd|api[_-]?key|client[_-]?secret|access[_-]?token)\b\s*[:=]\s*["''][^"''$\{\s]{8,}["'']|\bBearer\s+[A-Za-z0-9._-]{20,})'
# Selective Unslop English + Thai terms (Thai encoded via \uXXXX for PowerShell 5.1 BOM-free safety).
# Intentionally excludes real technical nouns (vector, primitive, surface, harness, scaffolding, substrate).
# Thai: ฯลฯ, เป็นต้น, อย่างราบรื่น, อย่างไร้รอยต่อ, ทรงพลัง, ยกระดับ, ครบวงจร, ตอบโจทย์, อย่างมีประสิทธิภาพ
$slopPattern = '(?i)\b(seamless|seamlessly|robust|leverage|leveraging|utilize|utilizing|delve|pivotal|showcase|testament|underscore|vibrant|blazingly fast|effortlessly|additionally|crucial|foster|fostering|paradigm|flywheel|north star|synergistic|nexus|serves as|stands as|boasts|in order to|it is important to note|i hope this helps|let me know if)\b|(?i)\betc\.|\u0E2F\u0E25\u0E2F|\u0E40\u0E1B\u0E47\u0E19\u0E15\u0E49\u0E19|\u0E2D\u0E22\u0E48\u0E32\u0E07\u0E23\u0E32\u0E1A\u0E23\u0E37\u0E48\u0E19|\u0E2D\u0E22\u0E48\u0E32\u0E07\u0E44\u0E23\u0E49\u0E23\u0E2D\u0E22\u0E15\u0E48\u0E2D|\u0E17\u0E23\u0E07\u0E1E\u0E25\u0E31\u0E07|\u0E22\u0E01\u0E23\u0E30\u0E14\u0E31\u0E1A|\u0E04\u0E23\u0E1A\u0E27\u0E07\u0E08\u0E23|\u0E15\u0E2D\u0E1A\u0E42\u0E08\u0E17\u0E22\u0E4C|\u0E2D\u0E22\u0E48\u0E32\u0E07\u0E21\u0E35\u0E1B\u0E23\u0E30\u0E2A\u0E34\u0E17\u0E18\u0E34\u0E20\u0E32\u0E1E'
# Decorative emojis (astral U+1F000-U+1FAFF surrogate pairs + common BMP decorative emoji symbols)
$emojiPattern = '[\uD83C-\uD83E][\uDC00-\uDFFF]|[\u2600-\u26FF\u2705\u2728\u274C\u2757\u2764\u2B50]'
$mdLinkRegex = [regex]'\[[^\]]+\]\(([^)]+)\)'

for ($i = 0; $i -lt $lines.Count; $i++) {
    $lineNo = $i + 1
    $line = $lines[$i]

    if ($Mode -eq "Verify") {
        if ($lineNo -eq 1 -and $line -match '^---\s*$') {
            $inFrontmatter = $true
            continue
        }
        if ($inFrontmatter) {
            if ($line -match '^---\s*$') {
                $inFrontmatter = $false
                $fmChecked = $true
                continue
            }
            if ($line -match '^name:\s*verify-[a-z0-9][a-z0-9-]*\s*$') {
                $hasVerifyName = $true
            }
            if ($line -match '^description:\s*"?Use when\b') {
                $hasVerifyDesc = $true
            }
            if ([regex]::IsMatch($line, $verifySecretPattern)) {
                $errors.Add("[ERROR] SecretLeak (L${lineNo}): Hardcoded secret or credential literal detected; use environment variables or isolated session state.")
            }
            continue
        }

        if ([regex]::IsMatch($line, $verifySecretPattern)) {
            $errors.Add("[ERROR] SecretLeak (L${lineNo}): Hardcoded secret or credential literal detected; use environment variables or isolated session state.")
        }
    }

    if ($line -match '^\s*```') {
        $inCodeBlock = -not $inCodeBlock
        continue
    }
    if ($inCodeBlock) { continue }

    if ($Mode -eq "Spec") {
        # Header metadata checks
        if ($line -match '(?i)^\s*(-\s*)?(\*\*)?Status:(\*\*)?\s*(DRAFT_PENDING_GATE1|APPROVED)\b') {
            $hasValidStatus = $true
        }
        if ($line -match '(?i)^\s*(-\s*)?(\*\*)?Ownership Mode:(\*\*)?\s*Distributed\b') {
            $hasDistributedMode = $true
        }
        if ($line -match '(?i)^\s*(-\s*)?(\*\*)?Contract-Rev:(\*\*)?\s*v\d+\b') {
            $hasContractRev = $true
        }
        if ($line -match '(?i)^\s*(-\s*)?(\*\*)?Affected Repos:(\*\*)?\s*\S+') {
            $hasAffectedRepos = $true
        }

        # Track headings
        if ($line -match '^##\s+') {
            $inSection5 = ($line -match '^##\s+5\.\s+Acceptance Criteria\s*$')
            foreach ($req in $requiredHeadings) {
                if ($line -match $req.Pattern) {
                    $foundHeadings[$req.Label] = $lineNo
                }
            }
        }

        # Count deterministic acceptance criteria in Section 5
        if ($inSection5 -and ($line -match '^\s*(-\s*)?(\*\*)?(AC-\d+[:.]?|\d+\.)(\*\*)?\s+\S+')) {
            $acCount++
        }
    } elseif ($Mode -eq "Verify") {
        if ($line -match '^##\s+') {
            foreach ($req in $requiredVerifyHeadings) {
                if ($line -match $req.Pattern) {
                    $foundVerifyHeadings[$req.Label] = $lineNo
                }
            }
        }
        foreach ($vphMatch in [regex]::Matches($line, $verifyPlaceholderPattern)) {
            $errors.Add("[ERROR] Placeholder (L${lineNo}): Unresolved token '$($vphMatch.Value)'.")
        }
    } elseif ($Mode -eq "QA") {
        if ($line -match '^##\s+') {
            foreach ($req in $requiredQaHeadings) {
                if ($line -match $req.Pattern) {
                    $foundQaHeadings[$req.Label] = $lineNo
                }
            }
        }
        $qaAcCount += ([regex]::Matches($line, '\bAC-\d+\b')).Count
        foreach ($vphMatch in [regex]::Matches($line, $verifyPlaceholderPattern)) {
            $errors.Add("[ERROR] Placeholder (L${lineNo}): Unresolved token '$($vphMatch.Value)'.")
        }
    } else {
        if ($line -match '^##\s+Why\s*$') {
            $hasPrWhy = $true
        }
    }

    # 3. Placeholder check
    foreach ($phMatch in [regex]::Matches($line, $placeholderPattern)) {
        $errors.Add("[ERROR] Placeholder (L${lineNo}): Unresolved token '$($phMatch.Value)'.")
    }

    # 4. AI slop / promotional vocabulary check
    foreach ($slopMatch in [regex]::Matches($line, $slopPattern)) {
        $errors.Add("[ERROR] TechnicalWriting/Unslop (L${lineNo}): Banned vague/slop term '$($slopMatch.Value)'.")
    }

    # 5. Em-dash chain check (2+ em-dashes in one line)
    if (([regex]::Matches($line, [char]0x2014)).Count -ge 2) {
        $errors.Add("[ERROR] TechnicalWriting/Unslop (L${lineNo}): Multiple em-dashes in one sentence; split with periods.")
    }

    # 5b. Decorative emoji check
    if ([regex]::IsMatch($line, $emojiPattern)) {
        $errors.Add("[ERROR] TechnicalWriting/Unslop (L${lineNo}): Decorative emoji found; use plain text or standard tags.")
    }

    # 6. Local markdown link verification
    foreach ($m in $mdLinkRegex.Matches($line)) {
        $rawTarget = $m.Groups[1].Value.Trim()
        if ($rawTarget -match '^(https?://|mailto:|#|file://)') { continue }

        $targetPath = ($rawTarget -split '#')[0]
        if ([string]::IsNullOrWhiteSpace($targetPath)) { continue }

        $relToSpec = Join-Path $specDir $targetPath
        $relToCwd = Join-Path (Get-Location).Path $targetPath
        if (-not (Test-Path -LiteralPath $relToSpec) -and -not (Test-Path -LiteralPath $relToCwd)) {
            $errors.Add("[ERROR] BrokenLink (L${lineNo}): Target '$targetPath' not found.")
        }
    }
}

if ($Mode -eq "Spec") {
    if (-not $hasValidStatus) {
        $errors.Add("[ERROR] MissingHeader: Required '- **Status:** DRAFT_PENDING_GATE1 | APPROVED' header not found.")
    }
    if ($hasDistributedMode) {
        if (-not $hasContractRev) {
            $errors.Add("[ERROR] MultiRepoHeader: 'Ownership Mode: Distributed' requires '- **Contract-Rev:** vN'.")
        }
        if (-not $hasAffectedRepos) {
            $errors.Add("[ERROR] MultiRepoHeader: 'Ownership Mode: Distributed' requires '- **Affected Repos:** ...'.")
        }
    }

    foreach ($req in $requiredHeadings) {
        if (-not $foundHeadings.ContainsKey($req.Label)) {
            $errors.Add("[ERROR] MissingSection: Required heading '$($req.Label)' not found.")
        }
    }

    if ($foundHeadings.ContainsKey('## 5. Acceptance Criteria') -and $acCount -eq 0) {
        $errors.Add("[ERROR] AcceptanceCriteria: Section 5 must contain at least one numbered criterion (e.g. 'AC-1' or '1.').")
    }
} elseif ($Mode -eq "Verify") {
    if (-not $fmChecked) {
        $errors.Add("[ERROR] Frontmatter: Verify skill requires YAML frontmatter ('---' ... '---').")
    } else {
        if (-not $hasVerifyName) {
            $errors.Add("[ERROR] Frontmatter: Verify skill requires 'name: verify-<app>'.")
        }
        if (-not $hasVerifyDesc) {
            $errors.Add("[ERROR] Frontmatter: Verify skill description must start with 'Use when...' (SDO trigger).")
        }
    }
    foreach ($req in $requiredVerifyHeadings) {
        if (-not $foundVerifyHeadings.ContainsKey($req.Label)) {
            $errors.Add("[ERROR] MissingSection: Required verify heading '$($req.Label)' not found.")
        }
    }
} elseif ($Mode -eq "QA") {
    foreach ($req in $requiredQaHeadings) {
        if (-not $foundQaHeadings.ContainsKey($req.Label)) {
            $errors.Add("[ERROR] MissingSection: Required QA heading '$($req.Label)' not found.")
        }
    }
    if ($qaAcCount -eq 0) {
        $errors.Add("[ERROR] Traceability: QA test plan must reference at least one Acceptance Criterion (e.g. 'AC-1').")
    }
} else {
    if (-not $hasPrWhy) {
        $errors.Add("[ERROR] MissingSection: PR briefing must contain '## Why' heading.")
    }
}

if ($errors.Count -gt 0) {
    Write-Host "=== TSTACK SPEC LINT: FAIL ($($errors.Count) error(s)) ===" -ForegroundColor Red
    foreach ($err in $errors) {
        Write-Host $err -ForegroundColor Yellow
    }
    exit 1
}

if ($Mode -eq "PR") {
    Write-Host "PASS: $SpecPath ($($lines.Count)/$maxLines lines, Mode=PR, 0 errors)" -ForegroundColor Green
} elseif ($Mode -eq "Verify") {
    Write-Host "PASS: $SpecPath ($($lines.Count)/$maxLines lines, Mode=Verify, 0 errors)" -ForegroundColor Green
} elseif ($Mode -eq "QA") {
    Write-Host "PASS: $SpecPath ($($lines.Count)/$maxLines lines, Mode=QA, AC-Refs=$qaAcCount, 0 errors)" -ForegroundColor Green
} else {
    Write-Host "PASS: $SpecPath ($($lines.Count)/$maxLines lines, Size=$Size, AC=$acCount, 0 errors)" -ForegroundColor Green
}
exit 0
