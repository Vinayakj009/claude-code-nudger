#!/usr/bin/env bash
# Install, check or remove claude-code-nudger.
#
#   install.sh             copy the scripts to ~/.claude-nudger and register the
#                          hook in ~/.claude/settings.json (backup made first)
#   install.sh --status    show what is installed
#   install.sh --uninstall remove the hook entries and ~/.claude-nudger
#
# Only touches the three hook entries that point at its own hook script; every
# other setting and hook in settings.json is kept as it is.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
dest="${CLAUDE_NUDGER_HOME:-$HOME/.claude-nudger}"
settings="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
hook="$dest/claude-nudge-hook.sh"

need() { command -v "$1" >/dev/null || { echo "missing dependency: $1 (brew install $1 / apt install $1)" >&2; exit 1; }; }

backup() {
  [ -f "$settings" ] || return 0
  local b="$settings.bak.$(date +%Y%m%d-%H%M%S)"
  cp "$settings" "$b"
  echo "backed up settings to $b"
}

# Write jq output back in place (keeps symlinks and permissions).
apply_jq() {
  local tmp
  tmp=$(mktemp)
  jq --arg cmd "$hook" "$1" "$settings" >"$tmp"
  cat "$tmp" >"$settings"
  rm -f "$tmp"
}

install() {
  need jq
  need tmux
  mkdir -p "$dest"
  cp "$here/claude-nudge" "$here/claude-nudge-hook.sh" "$dest/"
  chmod +x "$dest/claude-nudge" "$dest/claude-nudge-hook.sh"
  echo "installed scripts in $dest"

  mkdir -p "$(dirname "$settings")"
  [ -s "$settings" ] || echo '{}' >"$settings"
  jq -e . "$settings" >/dev/null || { echo "$settings is not valid JSON; fix it first" >&2; exit 1; }
  backup
  apply_jq '
    reduce ("StopFailure", "UserPromptSubmit", "Stop") as $e (.;
      .hooks[$e] = ((.hooks[$e] // [])
        | map(select(any(.hooks[]?; .command == $cmd) | not))
        + [{"hooks": [{"type": "command", "command": $cmd}]}]))'
  echo "registered hook for StopFailure, UserPromptSubmit, Stop in $settings"
  echo
  echo "Start Claude Code with:  $dest/claude-nudge"
  echo "Optional alias:          alias claude-nudge='$dest/claude-nudge'"
}

uninstall() {
  need jq
  if [ -f "$settings" ]; then
    backup
    apply_jq '
      if .hooks then
        .hooks |= (with_entries(.value |= (map(.hooks |= map(select(.command != $cmd)))
                                           | map(select((.hooks | length) > 0))))
                   | with_entries(select(.value | length > 0)))
        | if .hooks == {} then del(.hooks) else . end
      else . end'
    echo "removed hook entries from $settings"
  fi
  rm -rf "$dest"
  echo "removed $dest"
}

status() {
  echo "scripts:  $( [ -x "$dest/claude-nudge" ] && echo "installed in $dest" || echo "not installed")"
  for dep in tmux jq claude; do
    echo "$dep: $(command -v "$dep" || echo MISSING)"
  done
  if [ -f "$settings" ] && command -v jq >/dev/null; then
    for e in StopFailure UserPromptSubmit Stop; do
      n=$(jq --arg cmd "$hook" --arg e "$e" '[.hooks[$e][]?.hooks[]? | select(.command == $cmd)] | length' "$settings")
      echo "hook $e: $( [ "$n" -gt 0 ] && echo registered || echo "not registered")"
    done
  fi
}

case "${1:-}" in
  "") install ;;
  --status) status ;;
  --uninstall) uninstall ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
