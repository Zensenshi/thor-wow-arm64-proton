#!/usr/bin/env bash
# Removes ThorSplit: ~/thorsplit, the ThorSplit addon from WoW's game folders, and the helper
# container. The launcher (~/wow-arm64-work/wow-launch) stays and starts the game on one screen.
set -euo pipefail
[[ -n "${HOME:-}" && "${HOME#/}" != "$HOME" ]] || { echo "HOME must be an absolute user-home path" >&2; exit 2; }
BOX="${THORSPLIT_CONTAINER:-thorsplit-helpers}"
shopt -s nullglob
targets=()
[[ -d "$HOME/thorsplit" ]] && targets+=("$HOME/thorsplit")
for a in "$HOME"/.local/share/Steam/steamapps/compatdata/*/pfx/drive_c/"Program Files (x86)"/"World of Warcraft"/_*_/Interface/AddOns/ThorSplit; do
  targets+=("$a")
done
(( ${#targets[@]} )) || { echo "Nothing to remove"; exit 0; }
printf 'Will remove:\n'; printf '  %s\n' "${targets[@]}"
read -r -p "Type REMOVE to continue: " answer
[[ "$answer" == REMOVE ]] || { echo 'Cancelled'; exit 1; }
rm -rf -- "${targets[@]}"
if command -v distrobox >/dev/null && distrobox list 2>/dev/null | grep -qw "$BOX"; then
  distrobox rm -f "$BOX" >/dev/null 2>&1 && echo "Removed the container $BOX"
fi
echo "Done. ThorSplit's settings stay in WoW's WTF folder (SavedVariables/ThorSplit.lua)."
