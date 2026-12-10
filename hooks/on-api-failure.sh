#!/usr/bin/env bash
# Optional StopFailure hook: if a turn ends on an API error, wait in the
# background until the API answers again, then resume the session headlessly.
# This covers the case claude-nudge can't: the turn already gave up.
[ -n "${CLAUDE_AUTORESUME:-}" ] && exit 0   # ignore failures from our own pings/resumes

input=$(cat)
session_id=$(jq -r .session_id <<<"$input")
cwd=$(jq -r .cwd <<<"$input")
error=$(jq -r '.error // "unknown"' <<<"$input")
[ -n "$session_id" ] && [ "$session_id" != null ] || exit 0

lock="${TMPDIR:-/tmp}/claude-autoresume-$session_id.lock"
mkdir "$lock" 2>/dev/null || exit 0         # a watcher is already running for this session

if [ "$error" = "rate_limit" ]; then interval=900; tries=24   # every 15 min, up to 6 h
else interval=120; tries=30; fi                                # every 2 min, up to 1 h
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
