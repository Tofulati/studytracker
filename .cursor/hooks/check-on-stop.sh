#!/usr/bin/env bash
# stop hook: re-run ./scripts/check.sh --no-build after a completed agent turn.
# Uses --no-build so a missing Development Team (xcodebuild signing) does not
# create an unfixable agent loop; run ./scripts/check.sh fully before calling
# a task done. On failure, return followup_message so the agent must fix the gate.
# On success / abort / loop budget exhausted, return {} (do not loop).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

input="$(cat || true)"
status="$(printf '%s' "$input" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("status") or "")' 2>/dev/null || true)"
loop_count="$(printf '%s' "$input" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(int(d.get("loop_count") or 0))' 2>/dev/null || echo 0)"

if [ "$status" != "completed" ]; then
  printf '%s\n' '{}'
  exit 0
fi

# Match hooks.json loop_limit; avoid burning turns after the budget is gone.
if [ "${loop_count:-0}" -ge 3 ]; then
  printf '%s\n' '{}'
  exit 0
fi

tmp="$(mktemp -t studytracker-check.XXXXXX)"
trap 'rm -f "$tmp"' EXIT

set +e
./scripts/check.sh --no-build >"$tmp" 2>&1
code=$?
set -e

if [ "$code" -eq 0 ]; then
  printf '%s\n' '{}'
  exit 0
fi

python3 - "$code" "$tmp" <<'PY'
import json, sys
from pathlib import Path

code = int(sys.argv[1])
raw = Path(sys.argv[2]).read_text(errors="replace")
# Keep the follow-up small enough for the next turn context.
out = raw[-12000:] if len(raw) > 12000 else raw
msg = (
    "The stop hook re-ran `./scripts/check.sh --no-build` and it failed "
    f"(exit {code}). Fix the failures below, then continue. "
    "Do not weaken lint rules or tests to make it pass.\n\n"
    f"```text\n{out}\n```"
)
print(json.dumps({"followup_message": msg}, ensure_ascii=False))
PY
exit 0
