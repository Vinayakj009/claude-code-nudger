#!/usr/bin/env bash
# Tests for skill/install.sh against sample settings files. Needs jq and tmux.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
work=$(mktemp -d)
fail=0
check() { if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fail=1; fi; }

# The installer copies from its own folder, as laid out in the skill zip.
mkdir -p "$work/skill"
cp "$root/skill/install.sh" "$root/claude-nudge" "$root/hooks/claude-nudge-hook.sh" "$work/skill/"
export CLAUDE_NUDGER_HOME="$work/home/.claude-nudger" CLAUDE_SETTINGS="$work/home/.claude/settings.json"
hook="$CLAUDE_NUDGER_HOME/claude-nudge-hook.sh"
mkdir -p "$work/home/.claude"

cat >"$CLAUDE_SETTINGS" <<'EOF'
{
  "model": "opus",
  "permissions": { "allow": ["Bash(git status)"] },
  "hooks": {
    "PreToolUse": [{ "matcher": "Bash", "hooks": [{ "type": "command", "command": "/usr/local/bin/guard.sh" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "say done" }] }]
  }
}
EOF
cp "$CLAUDE_SETTINGS" "$work/original.json"
ours() { jq --arg c "$hook" --arg e "$1" '[.hooks[$e][]?.hooks[]? | select(.command == $c)] | length' "$CLAUDE_SETTINGS"; }

bash "$work/skill/install.sh" >/dev/null
check "scripts copied and executable" '[ -x "$CLAUDE_NUDGER_HOME/claude-nudge" ] && [ -x "$hook" ]'
check "hook added to all three events" '[ "$(ours StopFailure)$(ours UserPromptSubmit)$(ours Stop)" = 111 ]'
check "existing Stop hook kept"        'jq -e ".hooks.Stop[] | select(.hooks[0].command == \"say done\")" "$CLAUDE_SETTINGS" >/dev/null'
check "other settings kept"            'jq -e ".model == \"opus\" and .permissions.allow[0] == \"Bash(git status)\" and .hooks.PreToolUse[0].matcher == \"Bash\"" "$CLAUDE_SETTINGS" >/dev/null'
check "backup written"                 'ls "$CLAUDE_SETTINGS".bak.* >/dev/null 2>&1'

sleep 1; bash "$work/skill/install.sh" >/dev/null
check "re-install adds no duplicates"  '[ "$(ours StopFailure)$(ours UserPromptSubmit)$(ours Stop)" = 111 ]'
check "status reports registered"      'bash "$work/skill/install.sh" --status | grep -c "registered$" | grep -q 3'

sleep 1; bash "$work/skill/install.sh" --uninstall >/dev/null
check "uninstall restores the original" '[ "$(jq -S . "$CLAUDE_SETTINGS")" = "$(jq -S . "$work/original.json")" ]'
check "uninstall removes scripts"       '[ ! -e "$CLAUDE_NUDGER_HOME" ]'

rm -f "$CLAUDE_SETTINGS" "$CLAUDE_SETTINGS".bak.*
bash "$work/skill/install.sh" >/dev/null
check "works with no settings file"    '[ "$(ours Stop)" = 1 ]'
bash "$work/skill/install.sh" --uninstall >/dev/null
check "uninstall leaves empty settings" '[ "$(jq -c . "$CLAUDE_SETTINGS")" = "{}" ]'

echo '{ not json' >"$CLAUDE_SETTINGS"
check "refuses invalid settings JSON"  '! bash "$work/skill/install.sh" >/dev/null 2>&1 && [ "$(cat "$CLAUDE_SETTINGS")" = "{ not json" ]'

rm -rf "$work"
exit $fail
