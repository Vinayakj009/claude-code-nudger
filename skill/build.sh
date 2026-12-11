#!/usr/bin/env bash
# Build dist/claude-code-nudger-skill.zip with SKILL.md at the zip root.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
stage=$(mktemp -d)
mkdir -p "$stage/scripts" "$stage/test" "$root/dist"
cp "$root/skill/SKILL.md" "$root/LICENSE" "$stage/"
cp "$root/claude-nudge" "$root/hooks/claude-nudge-hook.sh" "$root/skill/install.sh" "$stage/scripts/"
cp "$root/test/fake-claude" "$stage/test/"
# Point the test at the skill layout (scripts/ instead of repo root and hooks/).
sed -e 's#\$root/claude-nudge#$root/scripts/claude-nudge#g' \
    -e 's#\$root/hooks/claude-nudge-hook.sh#$root/scripts/claude-nudge-hook.sh#g' \
    "$root/test/run.sh" >"$stage/test/run.sh"
chmod +x "$stage/scripts/"* "$stage/test/"*
out="$root/dist/claude-code-nudger-skill.zip"
rm -f "$out"
(cd "$stage" && zip -qrX "$out" .)
rm -rf "$stage"
echo "$out"
