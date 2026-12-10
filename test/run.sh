#!/usr/bin/env bash
# End-to-end tests with a fake Claude Code. Needs tmux and jq.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
work=$(mktemp -d)
export FAKE_LOG="$work/fake.log"
fail=0
check() { if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fail=1; fi; }

# run_nudger SCENARIO SECONDS [ENV...]: run claude-nudge on the fake for a while.
run_nudger() {
  local scenario=$1 secs=$2; shift 2
  : >"$FAKE_LOG"; : >"$work/nudge.log"
  local sock="nudge-test-$$-$scenario"
  tmux -L "$sock" new-session -d -x 120 -y 30 \
    "env CLAUDE_NUDGE_CLAUDE='$root/test/fake-claude' CLAUDE_NUDGE_INTERVAL=1 \
     CLAUDE_NUDGE_COOLDOWN=1 CLAUDE_NUDGE_LOG='$work/nudge.log' \
     FAKE_LOG='$FAKE_LOG' FAKE_SCENARIO=$scenario FAKE_HOOK='$root/hooks/claude-nudge-hook.sh' \
     $* '$root/claude-nudge'"
  for _ in $(seq 1 "$secs"); do grep -q "all good" "$FAKE_LOG" 2>/dev/null && break; sleep 1; done
  sleep 3                                 # anything sent after recovery would show up now
  tmux -L "$sock" kill-server 2>/dev/null
  sleep 1
}
nudges() { grep -c "nudged" "$work/nudge.log"; }

echo "-- retry banner that clears when nudged"
run_nudger banner 20
check "both banners were nudged"  '[ "$(grep -c "^got: continue$" "$FAKE_LOG")" = 2 ]'
check "session recovered"         'grep -q "all good" "$FAKE_LOG"'
check "no nudges after recovery"  '[ "$(nudges)" = 2 ]'
check "watcher stops with claude" '! pgrep -f "$root/claude-nudge" >/dev/null'

echo "-- retry banner that never clears: quick nudges, then slower, never stops"
run_nudger stuck 12 CLAUDE_NUDGE_QUICK=3 CLAUDE_NUDGE_RETRY=3
n=$(nudges)
check "kept nudging after the quick ones ($n nudges in ~15s)" '[ "$n" -ge 5 ] && [ "$n" -le 8 ]'

echo "-- turn failed on an API error: re-nudge on a timer until a turn succeeds"
run_nudger failure 20 CLAUDE_NUDGE_RETRY=3
check "nudged twice (one failed resume, one good)" '[ "$(grep -c "^got: continue" "$FAKE_LOG")" = 2 ]'
check "session recovered"                          'grep -q "all good" "$FAKE_LOG"'
t1=$(sed -n 's/^got: continue //p' "$FAKE_LOG" | sed -n 1p)
t2=$(sed -n 's/^got: continue //p' "$FAKE_LOG" | sed -n 2p)
check "waited the retry interval between nudges"   '[ -n "$t2" ] && [ $((t2 - t1)) -ge 3 ]'
check "no nudges after recovery"                   '[ "$(nudges)" = 2 ]'
check "failure state file cleaned up"              '! ls "${TMPDIR:-/tmp}"/claude-nudge-*.failed >/dev/null 2>&1'

echo "-- hook without claude-nudge: ping, then headless resume"
: >"$FAKE_LOG"
payload='{"hook_event_name":"StopFailure","session_id":"test-123","cwd":"'"$work"'","error":"server_error"}'
for _ in 1 2; do                          # second call: lock should stop a duplicate watcher
  echo "$payload" | env -u CLAUDE_NUDGE_STATE CLAUDE_AUTORESUME_INTERVAL=1 \
    CLAUDE_AUTORESUME_CLAUDE="$root/test/fake-claude" "$root/hooks/claude-nudge-hook.sh"
done
sleep 3
check "hook pinged first"        'head -1 "$FAKE_LOG" | grep -q -- "--model haiku"'
check "hook resumed the session" 'grep -q -- "--resume test-123" "$FAKE_LOG"'
check "only one watcher ran"     '[ "$(grep -c -- --resume "$FAKE_LOG")" = 1 ]'
check "lock removed afterwards"  '[ ! -d "${TMPDIR:-/tmp}/claude-autoresume-test-123.lock" ]'
echo '{"hook_event_name":"Stop","session_id":"x"}' | env -u CLAUDE_NUDGE_STATE \
  CLAUDE_AUTORESUME_CLAUDE="$root/test/fake-claude" "$root/hooks/claude-nudge-hook.sh"
sleep 1
check "other events do nothing"  '[ "$(wc -l <"$FAKE_LOG")" -eq 2 ]'

rm -rf "$work"
exit $fail
