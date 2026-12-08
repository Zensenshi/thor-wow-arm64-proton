#!/usr/bin/env bash
# Installs the one-entry launcher (scripts/wow-launch) as ~/wow-arm64-work/wow-launch and prints the
# Steam settings for the Battle.net entry. install.sh runs it; it can also be run on its own on a
# device where the Proton tool is already installed.
set -euo pipefail
[[ -n "${HOME:-}" && "${HOME#/}" != "$HOME" ]] || { echo "HOME must be an absolute user-home path" >&2; exit 2; }
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
WORK="${WOW_WORK_DIR:-$HOME/wow-arm64-work}"
TOOL="${WOW_TOOL_NAME:-Proton-11-ARM64-WoW}"
mkdir -p "$WORK"
install -m 755 "$ROOT/scripts/wow-launch" "$WORK/wow-launch"
[[ -f "$WORK/turnip-root/share/vulkan/icd.d/freedreno_icd.aarch64.json" ]] ||
  printf 'Note: Turnip is not built yet in %s; run ./install.sh first.\n' "$WORK"

# Launch options as typed in Steam: $HOME is left for Steam to expand when the default is used.
if [[ "$WORK" == "$HOME/wow-arm64-work" ]]; then OPT='$HOME/wow-arm64-work/wow-launch %command%'
else OPT="$WORK/wow-launch %command%"; fi
cat <<EOF
Installed the launcher: $WORK/wow-launch

In Steam, one entry for Battle.net (see docs/BUILD.md, step 6):
  1. Restart Steam.
  2. Add Battle.net as a non-Steam game, set its compatibility tool to: $TOOL
  3. Set its launch options to:

$OPT

  4. Start it and sign in. In Battle.net's Settings > App, set "When I launch a game" to
     "Exit Battle.net completely" and turn off "Use browser hardware acceleration", then
     restart the entry.
  5. Install the game in Battle.net and press Play there.
  Quit the game with its own Exit Game option, so its settings and layouts are saved.
EOF
