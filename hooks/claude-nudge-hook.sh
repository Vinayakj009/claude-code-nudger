#!/usr/bin/env bash
# Claude Code hook for claude-nudge. Register it for StopFailure,
# UserPromptSubmit and Stop (see README).
#
# Under claude-nudge (CLAUDE_NUDGE_STATE is set): record when a turn has
# failed on an API error, so the nudger keeps re-sending "continue" every few
# minutes until a turn gets through, even after Claude Code stops retrying.
#
# Outside claude-nudge: on StopFailure, start a background watcher that pings
# the API and resumes the session headlessly once it answers.
[ -n "${CLAUDE_AUTORESUME:-}" ] && exit 0   # ignore our own pings/resumes

input=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$input")
error=$(jq -r '.error // "unknown"' <<<"$input")

if [ -n "${CLAUDE_NUDGE_STATE:-}" ]; then
  case "$event" in
    StopFailure) echo "$error $(date +%s)" >"$CLAUDE_NUDGE_STATE" ;;
    UserPromptSubmit|Stop) rm -f "$CLAUDE_NUDGE_STATE" ;;
  esac
  exit 0
fi

[ "$event" = StopFailure ] || exit 0

# --- headless fallback (Claude Code not started through claude-nudge) ---
session_id=$(jq -r '.session_id // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$session_id" ] || exit 0

lock="${TMPDIR:-/tmp}/claude-autoresume-$session_id.lock"
mkdir "$lock" 2>/dev/null || exit 0         # a watcher is already running for this session

if [ "$error" = "rate_limit" ]; then interval=900; tries=24   # every 15 min, up to 6 h
else interval=300; tries=144; fi                               # every 5 min, up to 12 h
interval=${CLAUDE_AUTORESUME_INTERVAL:-$interval}
claude_bin=${CLAUDE_AUTORESUME_CLAUDE:-claude}

export CLAUDE_AUTORESUME=1 session_id cwd interval tries lock claude_bin
nohup bash -c '
  trap "rmdir \"$lock\"" EXIT
  cd "$cwd" || exit 1
  for i in $(seq 1 "$tries"); do
    sleep "$interval"
    "$claude_bin" -p --model haiku "Reply with OK" >/dev/null 2>&1 || continue
    "$claude_bin" -p --resume "$session_id" \
      "The API was unavailable and your last turn failed. Continue where you left off." \
      >/dev/null 2>&1 && exit 0
  done
' >/dev/null 2>&1 &
exit 0
