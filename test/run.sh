#!/usr/bin/env bash
# End-to-end tests with a fake Claude Code. Needs tmux and jq.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
work=$(mktemp -d)
export FAKE_LOG="$work/fake.log"
fail=0
check() { if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fail=1; fi; }

# 1. claude-nudge types into the pane when the retry banner appears.
sock="nudge-test-$$"
tmux -L "$sock" new-session -d -x 120 -y 30 \
  "CLAUDE_NUDGE_CLAUDE='$root/test/fake-claude' CLAUDE_NUDGE_INTERVAL=1 \
   CLAUDE_NUDGE_COOLDOWN=2 CLAUDE_NUDGE_LOG='$work/nudge.log' FAKE_LOG='$FAKE_LOG' \
   '$root/claude-nudge'"
for _ in $(seq 1 20); do grep -q "all good" "$FAKE_LOG" 2>/dev/null && break; sleep 1; done
check "both banners were nudged" '[ "$(grep -c "^got: continue$" "$FAKE_LOG" 2>/dev/null)" = 2 ]'
check "session recovered"        'grep -q "all good" "$FAKE_LOG"'
sleep 3
check "no nudges after recovery" '[ "$(grep -c nudged "$work/nudge.log")" = 2 ]'
tmux -L "$sock" kill-server 2>/dev/null
sleep 2
check "watcher stops with claude" '! pgrep -f "$root/claude-nudge" >/dev/null'

# 2. The StopFailure hook pings, then resumes the failed session.
: >"$FAKE_LOG"
echo '{"session_id":"test-123","cwd":"'"$work"'","error":"server_error"}' |
  CLAUDE_AUTORESUME_INTERVAL=1 CLAUDE_AUTORESUME_CLAUDE="$root/test/fake-claude" \
  "$root/hooks/on-api-failure.sh"
echo '{"session_id":"test-123","cwd":"'"$work"'","error":"server_error"}' |
  CLAUDE_AUTORESUME_INTERVAL=1 CLAUDE_AUTORESUME_CLAUDE="$root/test/fake-claude" \
  "$root/hooks/on-api-failure.sh"                 # duplicate: lock should stop it
sleep 3
check "hook pinged first"        'head -1 "$FAKE_LOG" | grep -q -- "--model haiku"'
check "hook resumed the session" 'grep -q -- "--resume test-123" "$FAKE_LOG"'
check "only one watcher ran"     '[ "$(grep -c -- --resume "$FAKE_LOG")" = 1 ]'
check "lock removed afterwards"  '[ ! -d "${TMPDIR:-/tmp}/claude-autoresume-test-123.lock" ]'

rm -rf "$work"
exit $fail
