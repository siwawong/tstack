#!/usr/bin/env bash
set -u

SPEC_PATH=""
SIZE="project"
MODE="spec"

while [ $# -gt 0 ]; do
  case "$1" in
    --size|-s)
      SIZE="$(echo "${2:-project}" | tr '[:upper:]' '[:lower:]')"
      shift 2
      ;;
    --mode|-m)
      MODE="$(echo "${2:-spec}" | tr '[:upper:]' '[:lower:]')"
      shift 2
      ;;
    *)
      if [ -z "$SPEC_PATH" ]; then
        SPEC_PATH="$1"
      fi
      shift
      ;;
  esac
done

if [ "$MODE" != "spec" ] && [ "$MODE" != "pr" ] && [ "$MODE" != "verify" ] && [ "$MODE" != "qa" ]; then
  echo "[ERROR] InvalidMode: '$MODE' (expected 'spec', 'pr', 'verify', or 'qa')."
  exit 1
fi

if [ -z "$SPEC_PATH" ] || [ ! -f "$SPEC_PATH" ]; then
  echo "[ERROR] FileNotFound: '${SPEC_PATH:-<missing>}' does not exist."
  exit 1
fi

MAX_LINES=150
BUDGET_LABEL="$SIZE"
if [ "$MODE" = "pr" ]; then
  MAX_LINES=40
  BUDGET_LABEL="pr"
elif [ "$MODE" = "verify" ]; then
  MAX_LINES=200
  BUDGET_LABEL="verify"
elif [ "$MODE" = "qa" ]; then
  MAX_LINES=220
  BUDGET_LABEL="qa"
elif [ "$SIZE" = "small" ]; then
  MAX_LINES=60
fi

LINE_COUNT=$(wc -l < "$SPEC_PATH" | tr -d ' ')
if [ "$LINE_COUNT" -eq 0 ]; then
  echo "[ERROR] EmptyFile: '$SPEC_PATH' is empty."
  exit 1
fi

ERRORS=()
if [ "$LINE_COUNT" -gt "$MAX_LINES" ]; then
  ERRORS+=("[ERROR] LineBudget: $LINE_COUNT lines exceeds $BUDGET_LABEL limit ($MAX_LINES lines).")
fi
if [ "$MODE" = "verify" ] || [ "$MODE" = "qa" ]; then
  BYTE_COUNT=$(wc -c < "$SPEC_PATH" | tr -d ' ')
  if [ "$BYTE_COUNT" -gt 16384 ]; then
    ERRORS+=("[ERROR] ByteBudget: $BYTE_COUNT bytes exceeds $MODE limit (16384 bytes).")
  fi
fi

SPEC_DIR="$(cd "$(dirname "$SPEC_PATH")" && pwd)"
IN_CODE=0
IN_FM=0
FM_CHECKED=0
HAS_V_NAME=0; HAS_V_DESC=0
HAS_V_LAUNCH=0; HAS_V_DOCTOR=0; HAS_V_DRIVE=0; HAS_V_EVIDENCE=0; HAS_V_CLEANUP=0
HAS_Q1=0; HAS_Q2=0; HAS_Q3=0; HAS_Q4=0; HAS_Q5=0
QA_AC_COUNT=0
IN_SEC5=0
AC_COUNT=0
HAS_H1=0; HAS_H2=0; HAS_H3=0; HAS_H4=0; HAS_H5=0
HAS_PR_WHY=0
HAS_STATUS=0; HAS_DIST=0; HAS_CREV=0; HAS_REPOS=0
LINE_NO=0

has_verify_secret() {
  local s="$1"
  echo "$s" | grep -qiE 'BEGIN[[:space:]]+(RSA|EC|OPENSSH|DSA|PGP)?[[:space:]]*PRIVATE KEY|(^|[^[:alnum:]_])(AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|glpat-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{20,})([^[:alnum:]_]|$)|(^|[^[:alnum:]_])(password|passwd|api[_-]?key|client[_-]?secret|access[_-]?token)[[:space:]]*[:=][[:space:]]*["'\''][^"'\''${[:space:]]{8,}["'\'']|(^|[^[:alnum:]_])Bearer[[:space:]]+[A-Za-z0-9._-]{20,}'
}

while IFS= read -r line || [ -n "$line" ]; do
  LINE_NO=$((LINE_NO + 1))
  line="${line%$'\r'}"

  if [ "$MODE" = "verify" ]; then
    if [ "$LINE_NO" -eq 1 ] && [[ "$line" =~ ^---[[:space:]]*$ ]]; then
      IN_FM=1
      continue
    fi
    if [ "$IN_FM" -eq 1 ]; then
      if [[ "$line" =~ ^---[[:space:]]*$ ]]; then
        IN_FM=0
        FM_CHECKED=1
        continue
      fi
      [[ "$line" =~ ^name:[[:space:]]*verify-[a-z0-9][a-z0-9-]*[[:space:]]*$ ]] && HAS_V_NAME=1
      [[ "$line" =~ ^description:[[:space:]]*\"?Use\ when([^[:alnum:]_]|$) ]] && HAS_V_DESC=1
      if has_verify_secret "$line"; then
        ERRORS+=("[ERROR] SecretLeak (L${LINE_NO}): Hardcoded secret or credential literal detected; use environment variables or isolated session state.")
      fi
      continue
    fi

    if has_verify_secret "$line"; then
      ERRORS+=("[ERROR] SecretLeak (L${LINE_NO}): Hardcoded secret or credential literal detected; use environment variables or isolated session state.")
    fi
  fi

  if [[ "$line" =~ ^[[:space:]]*\`\`\` ]]; then
    IN_CODE=$((1 - IN_CODE))
    continue
  fi
  [ "$IN_CODE" -eq 1 ] && continue

  if [ "$MODE" = "spec" ]; then
    if echo "$line" | grep -qiE '^[[:space:]]*(-[[:space:]]*)?(\*\*)?Status:(\*\*)?[[:space:]]*(DRAFT_PENDING_GATE1|APPROVED)([^[:alnum:]_]|$)'; then
      HAS_STATUS=1
    fi
    if echo "$line" | grep -qiE '^[[:space:]]*(-[[:space:]]*)?(\*\*)?Ownership Mode:(\*\*)?[[:space:]]*Distributed([^[:alnum:]_]|$)'; then
      HAS_DIST=1
    fi
    if echo "$line" | grep -qiE '^[[:space:]]*(-[[:space:]]*)?(\*\*)?Contract-Rev:(\*\*)?[[:space:]]*v[0-9]+([^[:alnum:]_]|$)'; then
      HAS_CREV=1
    fi
    if echo "$line" | grep -qiE '^[[:space:]]*(-[[:space:]]*)?(\*\*)?Affected Repos:(\*\*)?[[:space:]]*[^[:space:]]+'; then
      HAS_REPOS=1
    fi

    if [[ "$line" =~ ^##[[:space:]]+ ]]; then
      IN_SEC5=0
      [[ "$line" =~ ^##[[:space:]]+1\.[[:space:]]+Objective\ \&\ Scope[[:space:]]*$ ]] && HAS_H1=1
      [[ "$line" =~ ^##[[:space:]]+2\.[[:space:]]+Approaches\ \&\ Trade-offs[[:space:]]*$ ]] && HAS_H2=1
      [[ "$line" =~ ^##[[:space:]]+3\.[[:space:]]+Data\ \&\ API\ Contracts[[:space:]]*$ ]] && HAS_H3=1
      [[ "$line" =~ ^##[[:space:]]+4\.[[:space:]]+Edge\ Cases\ \&\ Failure\ Modes[[:space:]]*$ ]] && HAS_H4=1
      if [[ "$line" =~ ^##[[:space:]]+5\.[[:space:]]+Acceptance\ Criteria[[:space:]]*$ ]]; then
        HAS_H5=1
        IN_SEC5=1
      fi
    fi

    if [ "$IN_SEC5" -eq 1 ] && [[ "$line" =~ ^[[:space:]]*(-\ )?(\*\*)?(AC-[0-9]+[:.]?|[0-9]+\.)(\*\*)?[[:space:]]+[^[:space:]] ]]; then
      AC_COUNT=$((AC_COUNT + 1))
    fi
  elif [ "$MODE" = "verify" ]; then
    if [[ "$line" =~ ^##[[:space:]]+ ]]; then
      [[ "$line" =~ ^##[[:space:]]+Launch[[:space:]]*$ ]] && HAS_V_LAUNCH=1
      [[ "$line" =~ ^##[[:space:]]+Doctor[[:space:]]*$ ]] && HAS_V_DOCTOR=1
      [[ "$line" =~ ^##[[:space:]]+Drive[[:space:]]*$ ]] && HAS_V_DRIVE=1
      [[ "$line" =~ ^##[[:space:]]+Evidence[[:space:]]*$ ]] && HAS_V_EVIDENCE=1
      [[ "$line" =~ ^##[[:space:]]+Cleanup[[:space:]]*$ ]] && HAS_V_CLEANUP=1
    fi
    if echo "$line" | grep -qiE '<your-[^>]+>|(^|[^[:alnum:]_])REPLACE_ME([^[:alnum:]_]|$)'; then
      ERRORS+=("[ERROR] Placeholder (L${LINE_NO}): Unresolved verify placeholder found.")
    fi
  elif [ "$MODE" = "qa" ]; then
    if [[ "$line" =~ ^##[[:space:]]+ ]]; then
      [[ "$line" =~ ^##[[:space:]]+1\.[[:space:]]+Test\ Scope\ \&\ Risk\ Profile[[:space:]]*$ ]] && HAS_Q1=1
      [[ "$line" =~ ^##[[:space:]]+2\.[[:space:]]+Test\ Design\ Matrix\ \(ISTQB\ Techniques\)[[:space:]]*$ ]] && HAS_Q2=1
      [[ "$line" =~ ^##[[:space:]]+3\.[[:space:]]+Regression\ Selection\ \&\ Test\ Pyramid\ Tiers[[:space:]]*$ ]] && HAS_Q3=1
      [[ "$line" =~ ^##[[:space:]]+4\.[[:space:]]+Flaky\ Test\ Triage\ \&\ Quarantine\ Policy[[:space:]]*$ ]] && HAS_Q4=1
      [[ "$line" =~ ^##[[:space:]]+5\.[[:space:]]+Entry/Exit\ Criteria\ \&\ Traceability\ \(RTM\)[[:space:]]*$ ]] && HAS_Q5=1
    fi
    ac_hits=$(echo "$line" | grep -oE '(^|[^[:alnum:]_])AC-[0-9]+([^[:alnum:]_]|$)' | wc -l | tr -d ' ')
    QA_AC_COUNT=$((QA_AC_COUNT + ac_hits))
    if echo "$line" | grep -qiE '<your-[^>]+>|(^|[^[:alnum:]_])REPLACE_ME([^[:alnum:]_]|$)'; then
      ERRORS+=("[ERROR] Placeholder (L${LINE_NO}): Unresolved QA placeholder found.")
    fi
  else
    [[ "$line" =~ ^##[[:space:]]+Why[[:space:]]*$ ]] && HAS_PR_WHY=1
  fi

  if echo "$line" | grep -qiE '(^|[^[:alnum:]_])(TBD|TODO|FIXME|XXX|lorem ipsum)([^[:alnum:]_]|$)|\?\?\?'; then
    ERRORS+=("[ERROR] Placeholder (L${LINE_NO}): Unresolved placeholder found.")
  fi

  # Selective Unslop (excludes real technical nouns: vector, primitive, surface, harness, scaffolding, substrate)
  if echo "$line" | grep -qiE '(^|[^[:alnum:]_])(seamless|seamlessly|robust|leverage|leveraging|utilize|utilizing|delve|pivotal|showcase|testament|underscore|vibrant|blazingly fast|effortlessly|additionally|crucial|foster|fostering|paradigm|flywheel|north star|synergistic|nexus|serves as|stands as|boasts|in order to|it is important to note|i hope this helps|let me know if)([^[:alnum:]_]|$)|(^|[^[:alnum:]_])etc\.|ฯลฯ|เป็นต้น|อย่างราบรื่น|อย่างไร้รอยต่อ|ทรงพลัง|ยกระดับ|ครบวงจร|ตอบโจทย์|อย่างมีประสิทธิภาพ'; then
    ERRORS+=("[ERROR] TechnicalWriting/Unslop (L${LINE_NO}): Banned vague/slop term found.")
  fi

  # Em-dash chain check (2+ em-dashes in one line)
  if [[ "$line" == *—*—* ]]; then
    ERRORS+=("[ERROR] TechnicalWriting/Unslop (L${LINE_NO}): Multiple em-dashes in one sentence; split with periods.")
  fi

  # Decorative emoji check (UTF-8 astral emojis 0xF0 0x9F or common BMP decorative symbols via alternation for C-locale safety)
  if printf '%s' "$line" | LC_ALL=C grep -q $'\xf0\x9f' || echo "$line" | grep -qE '(✅|❌|✨|⚡|⚠|❤|⭐|❗)'; then
    ERRORS+=("[ERROR] TechnicalWriting/Unslop (L${LINE_NO}): Decorative emoji found; use plain text or standard tags.")
  fi

  # Local markdown links
  while IFS= read -r target; do
    [ -z "$target" ] && continue
    [[ "$target" =~ ^(https?://|mailto:|#|file://) ]] && continue
    target_path="${target%%#*}"
    [ -z "$target_path" ] && continue
    if [ ! -e "$SPEC_DIR/$target_path" ] && [ ! -e "$target_path" ]; then
      ERRORS+=("[ERROR] BrokenLink (L${LINE_NO}): Target '$target_path' not found.")
    fi
  done < <(echo "$line" | grep -oE '\[[^]]+\]\([^)]+\)' | sed -E 's/^\[[^]]+\]\(([^)]+)\)$/\1/')
done < "$SPEC_PATH"

if [ "$MODE" = "spec" ]; then
  [ "$HAS_STATUS" -eq 0 ] && ERRORS+=("[ERROR] MissingHeader: Required '- **Status:** DRAFT_PENDING_GATE1 | APPROVED' header not found.")
  if [ "$HAS_DIST" -eq 1 ]; then
    [ "$HAS_CREV" -eq 0 ] && ERRORS+=("[ERROR] MultiRepoHeader: 'Ownership Mode: Distributed' requires '- **Contract-Rev:** vN'.")
    [ "$HAS_REPOS" -eq 0 ] && ERRORS+=("[ERROR] MultiRepoHeader: 'Ownership Mode: Distributed' requires '- **Affected Repos:** ...'.")
  fi

  [ "$HAS_H1" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required heading '## 1. Objective & Scope' not found.")
  [ "$HAS_H2" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required heading '## 2. Approaches & Trade-offs' not found.")
  [ "$HAS_H3" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required heading '## 3. Data & API Contracts' not found.")
  [ "$HAS_H4" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required heading '## 4. Edge Cases & Failure Modes' not found.")
  [ "$HAS_H5" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required heading '## 5. Acceptance Criteria' not found.")

  if [ "$HAS_H5" -eq 1 ] && [ "$AC_COUNT" -eq 0 ]; then
    ERRORS+=("[ERROR] AcceptanceCriteria: Section 5 must contain at least one numbered criterion (e.g. 'AC-1' or '1.').")
  fi
elif [ "$MODE" = "verify" ]; then
  if [ "$FM_CHECKED" -eq 0 ]; then
    ERRORS+=("[ERROR] Frontmatter: Verify skill requires YAML frontmatter ('---' ... '---').")
  else
    [ "$HAS_V_NAME" -eq 0 ] && ERRORS+=("[ERROR] Frontmatter: Verify skill requires 'name: verify-<app>'.")
    [ "$HAS_V_DESC" -eq 0 ] && ERRORS+=("[ERROR] Frontmatter: Verify skill description must start with 'Use when...' (SDO trigger).")
  fi
  [ "$HAS_V_LAUNCH" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required verify heading '## Launch' not found.")
  [ "$HAS_V_DOCTOR" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required verify heading '## Doctor' not found.")
  [ "$HAS_V_DRIVE" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required verify heading '## Drive' not found.")
  [ "$HAS_V_EVIDENCE" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required verify heading '## Evidence' not found.")
  [ "$HAS_V_CLEANUP" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required verify heading '## Cleanup' not found.")
elif [ "$MODE" = "qa" ]; then
  [ "$HAS_Q1" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required QA heading '## 1. Test Scope & Risk Profile' not found.")
  [ "$HAS_Q2" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required QA heading '## 2. Test Design Matrix (ISTQB Techniques)' not found.")
  [ "$HAS_Q3" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required QA heading '## 3. Regression Selection & Test Pyramid Tiers' not found.")
  [ "$HAS_Q4" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required QA heading '## 4. Flaky Test Triage & Quarantine Policy' not found.")
  [ "$HAS_Q5" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: Required QA heading '## 5. Entry/Exit Criteria & Traceability (RTM)' not found.")
  if [ "$QA_AC_COUNT" -eq 0 ]; then
    ERRORS+=("[ERROR] Traceability: QA test plan must reference at least one Acceptance Criterion (e.g. 'AC-1').")
  fi
else
  [ "$HAS_PR_WHY" -eq 0 ] && ERRORS+=("[ERROR] MissingSection: PR briefing must contain '## Why' heading.")
fi

if [ "${#ERRORS[@]}" -gt 0 ]; then
  echo "=== TSTACK SPEC LINT: FAIL (${#ERRORS[@]} error(s)) ==="
  for err in "${ERRORS[@]}"; do
    echo "$err"
  done
  exit 1
fi

if [ "$MODE" = "pr" ]; then
  echo "PASS: $SPEC_PATH ($LINE_COUNT/$MAX_LINES lines, Mode=pr, 0 errors)"
elif [ "$MODE" = "verify" ]; then
  echo "PASS: $SPEC_PATH ($LINE_COUNT/$MAX_LINES lines, Mode=verify, 0 errors)"
elif [ "$MODE" = "qa" ]; then
  echo "PASS: $SPEC_PATH ($LINE_COUNT/$MAX_LINES lines, Mode=qa, AC-Refs=$QA_AC_COUNT, 0 errors)"
else
  echo "PASS: $SPEC_PATH ($LINE_COUNT/$MAX_LINES lines, Size=$SIZE, AC=$AC_COUNT, 0 errors)"
fi
exit 0
