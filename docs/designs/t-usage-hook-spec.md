# t-usage CLI & AGY Usage Hook Specification

- **Status:** APPROVED
- **Author:** tstack-design | **Date:** 2026-11-30
- **Target Repo:** `tstack` (Single-Repo, `Size: Project`)

## 1. Objective & Scope

ผู้ใช้งาน `tstack` ไม่สามารถดูจำนวน token ที่ใช้จริงแยกตาม Phase 0–4 และไม่สามารถเห็นต้นทุนของ subagent (Goldfish Critic, Builder Check, Phase 3 `--subagent`/Whole-Branch Reviewer, Phase 4 Goldfish Diff Audit/Browser) ได้จากเครื่องมือที่มีอยู่ (`t-ledger` เก็บเฉพาะ task/commit, `headroom_stats` แสดงเฉพาะ token ที่ประหยัดได้)

- **In-Scope Goals:**
  1. สร้าง CLI read-only `skills/tstack/scripts/t-usage.ps1` และ `t-usage.sh` (เรียก core เดียว `t-usage-core.py`) เพื่อสรุป `input`, `cache_read`, `cache_write`, `output` และ `cache_hit_pct` แยกตาม Phase 0–4 รวม child subagents
  2. เพิ่มคำสั่ง `/tstack usage [session-id|path] [--json]` ใน `skills/tstack/SKILL.md` และ `references/help-guide.md` โดยไม่เกิน line budget (`<= 80` lines) และไม่สร้าง skill folder ใหม่
  3. เพิ่ม AGY lifecycle hook `hooks/agy-usage-summary` (ผูกกับ `PostInvocation` ใน `.antigravity-plugin/hooks.json`) แสดงสรุป token ใน UI ผ่าน `metadata.user_markdown` โดยส่ง `systemMessage: ""` (0 extra model tokens) เมื่อเปลี่ยน Phase หรือจบ `t-ship`
  4. เพิ่ม deterministic eval fixture ใน `evals/run_evals.py` และ invariant check ใน `t-skill-check.ps1`/`.sh`
- **Non-Goals:**
  - ไม่สร้าง pricing table แบบ hardcode (ห้ามเดาราคา USD; แสดงค่าใช้จ่ายเฉพาะเมื่อผู้ใช้ส่ง `--pricing <json>` หรือมี `~/.gemini/config/tstack-pricing.json`)
  - ไม่เพิ่ม hook แสดง UI บน Claude Code (ให้ใช้ CLI `t-usage` หรือ `/cost` แทน เพื่อไม่กระทบ `hooks/hooks.json` `SessionStart` compact hook) และไม่เพิ่ม hook บน Codex (ไม่มี plugin hook)
  - ไม่แก้ไข `evals/run_evals.py` โหมด `--mode agent` ในสเปกนี้ (แยกเป็นงานถัดไป)
- **Anti-Goals:**
  - ห้ามพิมพ์ข้อความรบกวนใน session ที่ไม่ได้รัน `tstack` (Zero Ambient Noise)
  - ห้ามส่งข้อความสรุป token เข้า model context และห้ามทำให้ `PostInvocation` ช้ากว่า `300 ms` ในกรณีปกติ

## 2. Approaches & Trade-offs

| Approach | Shape | Trade-offs | Failure Condition |
| :--- | :--- | :--- | :--- |
| **A. แยกเขียน Parser ใน `.ps1` + `.sh` + Bash Hook** | 3 parser แยกกัน | ไม่ต้องพึ่ง Python | Logic drift 3 ที่; PS 5.1 `ConvertFrom-Json` ช้ามากกับบรรทัด JSONL > 1 MB |
| **B. Single Stdlib Python Core (`t-usage-core.py`) + Thin Wrappers + AGY Hook (Selected)** | `t-usage-core.py` (stdlib only) เป็น Single State Owner; `.ps1`/`.sh` และ `hooks/agy-usage-summary` เรียกตัวเดียว | Zero parser drift, streaming อ่านทีละบรรทัดเร็ว, ใช้ `byte_offset` cache สำหรับ hook | เครื่องไม่มี Python 3 (แก้ด้วย fail-open คืน `{}` ใน hook และ exit `2` พร้อมข้อความชัดใน CLI) |
| **C. ให้ LLM นับ/สรุป token ใน skill prompt** | เพิ่มคำสั่งใน `references/phase*.md` | ไม่ต้องเขียนสคริปต์ | กิน token ทุก turn, โมเดลไม่เห็น `cache_read_tokens`/subagent และเสี่ยงสร้างตัวเลขเท็จ |

- **Author Decisions (Approved):**
  1. AGY Hook default: แสดงเฉพาะตอน **เปลี่ยน Phase + จบ `t-ship`** (override ผ่าน `TSTACK_USAGE_HOOK=turn|off`)
  2. Harness scope: รองรับ parser ทั้ง **AGY + Claude Code + Codex** ใน `t-usage-core.py` พร้อม deterministic fixtures
- **Agent Calls:**
  - ใช้ `PostInvocation` แทน `Stop` ใน `.antigravity-plugin/hooks.json` เพราะ `Stop` hook contract ของ AGY ไม่รองรับ `injectSteps` / `metadata.user_markdown`
  - เก็บ incremental cache ไว้ใต้ `$PLUGIN_DATA/usage-cache/<conversationId>.json` (fallback: OS temp dir) เพื่อไม่สร้างไฟล์ใน repo ผู้ใช้
  - ปิดการทำงานของ hook ได้ทันทีด้วย env `TSTACK_USAGE_HOOK=off` (หรือเปิดโหมดทุก turn ด้วย `TSTACK_USAGE_HOOK=turn`)
- **Left to Builder:** การจัดความกว้างคอลัมน์ตาราง Markdown/ASCII และรูปแบบ formatting ตัวเลขคั่นหลักพัน

## 3. Data & API Contracts

### 3.1 CLI Interface (`t-usage.ps1` / `t-usage.sh` -> `t-usage-core.py`)
```text
t-usage.ps1 [-Session <id|path>] [-Harness auto|agy|claude|codex] [-Format table|json|md] [-Pricing <path>] [-NoSubagents]
t-usage.sh  [--session <id|path>] [--harness auto|agy|claude|codex] [--format table|json|md] [--pricing <path>] [--no-subagents]
```
- **Auto-discovery (เมื่อไม่ส่ง `-Session`):** หา transcript ล่าสุดที่ตรงกับ `cwd` ปัจจุบัน (AGY: `<appDataDir>/brain/<id>/.system_generated/logs/transcript.jsonl`, Claude: `~/.claude/projects/<slug>/*.jsonl`, Codex: `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` กรองด้วย `payload.cwd`)
- **Exit Codes:** `0` สำเร็จ, `1` ไม่พบ transcript/ไฟล์เสียทั้งหมด, `2` ไม่มี Python 3 หรือ argument ไม่ถูกต้อง

### 3.2 Phase State Machine & Attribution Rules
- **Phase Buckets (Enum):** `PRE`, `P0`, `P1`, `P2`, `P3`, `P4`, `AUX` (`review`/`diagnose`/`drift`/`verify`/`qa`).
- **Transition Triggers (ตรวจจาก parent transcript ตามลำดับ `step_index`):**
  - `read_file` / `view_file` ที่มี path ลงท้ายด้วย `references/phase([0-4])-[a-z-]+\.md` -> เปลี่ยนเป็น `P<N>`
  - `run_command` ที่เรียก `t-doctor`, `t-init`, `t-ship` -> fallback marker สำหรับ `P0`, `P2`, `P4` ตามลำดับ
  - User prompt ที่ขึ้นต้นด้วย `/tstack-phase([1-4])`, `/tstack phase ([1-4])`, `/tstack doctor` -> เปลี่ยน bucket ทันทีใน turn นั้น
- **Boundary Rule:** เมื่อ `PLANNER_RESPONSE` เรียก `read_file` เพื่อโหลด `phase<N>-*.md` ให้นับ token ของ step นั้นเข้า phase เดิม แล้วเปลี่ยน `current_phase = P<N>` สำหรับ step ถัดไป; การย้อนกลับ phase เดิม (เช่น `--resync-from`) ให้บวกสะสมใน bucket เดิมและเพิ่ม `visits`
- **Subagent Linking:**
  - **AGY (Verified):** จับ pattern `Created the following subagent:\s*\{[^}]*"conversationId"\s*:\s*"([a-f0-9-]+)"` ใน step `type == "GENERIC"` แล้ว resolve `<brain_root>/<child_id>/.system_generated/logs/transcript.jsonl` แบบ recursive พร้อม `visited` set กัน cycle; บวก token ของลูกเข้ากับ `current_phase` ณ จุดที่ parent spawn
  - **Claude Code `[UNVERIFIED]`:** อ่าน `message.usage` (`input_tokens`, `cache_read_input_tokens`, `cache_creation_input_tokens`, `output_tokens`) และสแกน sibling `subagents/agent-*.jsonl` ที่อ้างถึง session เดียวกัน
  - **Codex `[UNVERIFIED]`:** อ่าน event `payload.type == "token_count"` โดยคำนวณ delta จาก `total_token_usage` หรือใช้ `last_token_usage`

### 3.3 JSON Output Schema (`--format json`)
```json
{
  "harness": "agy",
  "session_id": "<uuid>",
  "transcript_path": "<abs-path>",
  "phases": {
    "P1": {
      "visits": 1,
      "parent": {"input": 12400, "cache_read": 48000, "cache_write": 0, "output": 2100},
      "subagents": {"count": 2, "partial": 0, "input": 8200, "cache_read": 12000, "cache_write": 0, "output": 1450},
      "models": {"gemini-4-neon-high": {"input": 20600, "cache_read": 60000, "cache_write": 0, "output": 3550}}
    }
  },
  "totals": {"input": 20600, "cache_read": 60000, "cache_write": 0, "output": 3550, "cache_hit_pct": 74.4, "cost_usd": null}
}
```

### 3.4 AGY Hook Contract (`.antigravity-plugin/hooks.json` -> `hooks/agy-usage-summary`)
- **Event:** `PostInvocation` (`timeout: 5`), เรียกผ่าน `"hooks/run-hook.cmd" agy-usage-summary`
- **Input (stdin):** AGY camelCase JSON ที่มี `conversationId`, `transcriptPath`, `cwd`
- **Output (stdout):**
  - กรณีไม่ใช่ session `tstack`, `TSTACK_USAGE_HOOK=off`, ไม่มีการเปลี่ยน phase/จบ `t-ship`, หรือเกิด error ใดๆ -> คืน `{}` และ exit `0` เสมอ (fail-open)
  - กรณีเปลี่ยน phase หรือจบ `t-ship` -> คืน `{"injectSteps":[{"systemMessage":{"systemMessage":"","metadata":{"user_markdown":"<compact-markdown-summary>"}}}]}`
- **Incremental Cache:** `$PLUGIN_DATA/usage-cache/<conversationId>.json` เก็บ `byte_offset`, `current_phase`, `is_tstack`, `emitted_transitions`, `phase_totals`, `child_offsets`

## 4. Edge Cases & Failure Modes

- **Truncated / Partial JSONL Line:** ขณะ agent หรือ subagent กำลังเขียนไฟล์ บรรทัดสุดท้ายอาจยังไม่สมบูรณ์; parser ต้องข้ามบรรทัดที่ `json.loads` ไม่ผ่านโดยไม่ crash และติด flag `partial: true`
- **Subagent Transcript Missing or Still Running:** หาก parent เพิ่ง spawn subagent แต่ไฟล์ลูกยังไม่ถูกสร้าง ให้ข้ามไปก่อนโดยบันทึก `child_id` ไว้ใน cache เพื่ออ่านซ้ำเมื่อไฟล์พร้อมใน invocation ถัดไป
- **Large Transcript (> 20 MB / > 1 MB per line):** ห้ามโหลดทั้งไฟล์เข้า memory พร้อมกัน; CLI และ hook ต้องอ่านแบบ line streaming และ hook ต้อง `seek(byte_offset)` เฉพาะส่วนที่เพิ่มใหม่
- **Transcript Reset / Compaction Truncation:** หาก `file_size < cached_byte_offset` ให้รีเซ็ต `byte_offset = 0` แล้ว parse ใหม่ตั้งแต่ต้น
- **Non-tstack Session Noise:** หาก transcript ยังไม่เคยโหลด `tstack/SKILL.md` หรือ `references/phase*.md` และไม่มี `.tstack/` ใน `cwd` hook ต้องคืน `{}` ทันที
- **Missing Python / Hook Crash / Windows `bash.exe` Missing:** `hooks/run-hook.cmd` และ `hooks/agy-usage-summary` ต้องคืน `{}` และ exit `0` เสมอ เพื่อไม่ให้บล็อก agent loop ของ AGY
- **Duplicate Subagent Reference:** ใช้ `visited` set ของ `conversationId` ป้องกันการนับซ้ำเมื่อ `send_message` ปลุก subagent เดิมหลายครั้ง (ใน cache เก็บ `child_offsets[child_id]` เพื่อนับเฉพาะ delta ที่เพิ่มใหม่)
- **Windows Path & Encoding:** รองรับ UTF-8 BOM/no-BOM และ path ที่มี space/backslash ทั้งบน Windows PowerShell 5.1 และ POSIX sh

## 5. Acceptance Criteria

- **AC-1:** รัน `t-usage.ps1` และ `t-usage.sh` บน fixture AGY `transcript.jsonl` ที่มี Phase 0–4 และ 2 child subagents (รวม 1 subagent ที่ถูก `send_message` ซ้ำ) ต้องคืนผล `--format json` ตรงกันทุกฟิลด์ และนับยอด `parent` + `subagents` แยกตาม `P0`..`P4` ถูกต้องโดยไม่นับซ้ำ
- **AC-2:** รัน `t-usage` บน fixture ที่มีบรรทัด JSONL ขาดครึ่งที่ท้ายไฟล์และมี 1 `child_id` ที่ไฟล์ยังไม่มี ต้อง exit `0`, ไม่ crash และรายงาน `subagents.partial >= 1`
- **AC-3:** รัน `t-usage` โดยไม่ส่ง `--pricing` ต้องคืน `cost_usd: null` (ไม่เดาราคา); เมื่อส่ง `--pricing <valid.json>` ต้องคำนวณ `cost_usd` ตาม model tier ได้ถูกต้อง
- **AC-4:** รัน `hooks/agy-usage-summary` ด้วย stdin ของ non-tstack session หรือเมื่อตั้ง `TSTACK_USAGE_HOOK=off` ต้องคืน `{}` และ exit `0` ภายใน `< 100 ms`
- **AC-5:** รัน `hooks/agy-usage-summary` ต่อเนื่อง 2 ครั้งเมื่อมี event เปลี่ยนจาก `P1` -> `P2` ต้องคืน `injectSteps[0].systemMessage.systemMessage == ""` และมี `metadata.user_markdown` สรุปยอด `P1` ในครั้งที่เปลี่ยน phase และคืน `{}` ในครั้งถัดไปที่ยังไม่เปลี่ยน phase (ไม่พิมพ์ซ้ำ)
- **AC-6:** รัน `hooks/agy-usage-summary` เมื่อ `transcriptPath` ชี้ไปไฟล์ไม่มีอยู่ หรือ JSON stdin เสีย ต้อง fail-open คืน `{}` และ exit `0`
- **AC-7:** `t-skill-check.ps1`, `t-skill-check.sh` และ `evals/run_evals.py --mode deterministic` ต้องผ่าน 100% โดย `skills/tstack/SKILL.md` มีจำนวนบรรทัด `<= 80` และ `.antigravity-plugin/hooks.json` เป็น JSON ที่ถูกต้อง
- **AC-8:** `scripts/install.ps1` และ `scripts/install.sh` คัดลอก `hooks/agy-usage-summary` และ `skills/tstack/scripts/t-usage*` ไปยัง plugin root ของ AGY (`~/.gemini/config/plugins/t-stack/`) ครบถ้วน
