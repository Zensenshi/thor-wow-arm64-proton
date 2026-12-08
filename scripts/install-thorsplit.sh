#!/usr/bin/env bash
# Installs ThorSplit (AYN Thor under ArmadaOS only): the 3D view on the top screen and the game's
# UI on the bottom screen. See docs/THORSPLIT.md. Safe to run again (to update, or after installing
# the game, so the addon is copied in).
#   ~/thorsplit             viewer, split and run scripts, mode file
#   ~/thorsplit/gst, bin    PipeWire's GStreamer plugin and pw-dump, from Fedora's packages (only
#                           when ArmadaOS has none of its own)
#   ThorSplit addon         into every WoW game folder found in Steam's Proton prefixes
#   ~/wow-arm64-work/wow-launch   the one-entry launcher (scripts/install-launcher.sh)
set -uo pipefail
[[ -n "${HOME:-}" && "${HOME#/}" != "$HOME" ]] || { echo "HOME must be an absolute user-home path" >&2; exit 2; }
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
DEST="$HOME/thorsplit"
BOX="${THORSPLIT_CONTAINER:-thorsplit-helpers}"
RUN="${XDG_RUNTIME_DIR:-/run/user/$UID}"
fail(){ printf '\nFAILED: %s\n' "$1" >&2; exit 1; }
step(){ printf '\n[%s] %s\n' "$1" "$2"; }

step 1/5 "Checks"
[[ "$(uname -m)" == aarch64 ]] || fail "this is not an ARM64 device"
[[ -x /usr/libexec/armada/armada-game-launch ]] || fail "ThorSplit needs ArmadaOS (its game launcher was not found)"
[[ -S "$RUN/armada-plasma-bottom" || -x /usr/libexec/armada/bottom-gamescope ]] ||
  fail "ThorSplit needs the AYN Thor's second screen (ArmadaOS's bottom-screen desktop was not found).
On other devices, use the launcher alone: scripts/install-launcher.sh"
for c in gamescope python3 gst-launch-1.0; do command -v "$c" >/dev/null || fail "missing on this system: $c"; done
python3 - <<'EOF' || fail "Python's GTK 4 / GStreamer bindings are missing"
import gi
for name, version in (("Gtk", "4.0"), ("Gst", "1.0"), ("GstVideo", "1.0")):
    gi.require_version(name, version)
EOF
echo "AYN Thor with ArmadaOS: ok"

step 2/5 "ThorSplit files"
mkdir -p "$DEST"
install -m 755 "$ROOT/thorsplit/split" "$ROOT/thorsplit/run" "$DEST/"
install -m 644 "$ROOT/thorsplit/viewer.py" "$DEST/"
[[ -f "$DEST/mode" ]] || echo split > "$DEST/mode"
echo "Installed in $DEST (mode: $(cat "$DEST/mode"))"

step 3/5 "PipeWire helpers"
has_plugin(){ GST_PLUGIN_PATH="$DEST/gst" gst-inspect-1.0 pipewiresrc >/dev/null 2>&1; }
has_dump(){ [[ -x "$DEST/bin/pw-dump" ]] || command -v pw-dump >/dev/null; }
if has_plugin && has_dump; then
  echo "Already there"
else
  command -v distrobox >/dev/null || fail "distrobox is needed to fetch PipeWire's GStreamer plugin"
  REL="$(rpm -E %fedora 2>/dev/null)"; [[ "$REL" =~ ^[0-9]+$ ]] || REL=44
  if ! distrobox list 2>/dev/null | grep -qw "$BOX"; then
    echo "Creating the container $BOX (Fedora $REL, the release ArmadaOS is built on)"
    distrobox create --yes --name "$BOX" --image "registry.fedoraproject.org/fedora:$REL" > /dev/null 2>&1 ||
      fail "could not create the container $BOX"
  fi
  echo "Fetching pipewire-gstreamer and pipewire-utils from Fedora"
  mkdir -p "$DEST/gst" "$DEST/bin"
  distrobox enter "$BOX" -- sh -c "sudo dnf install -y pipewire-gstreamer pipewire-utils > /dev/null 2>&1 &&
    cp /usr/lib64/gstreamer-1.0/libgstpipewire.so $(printf '%q' "$DEST/gst/") &&
    cp /usr/bin/pw-dump $(printf '%q' "$DEST/bin/")" < /dev/null || fail "could not fetch the PipeWire helpers in $BOX"
  has_plugin || fail "GStreamer does not accept the fetched PipeWire plugin"
  echo "Done (the container $BOX is no longer needed: distrobox rm -f $BOX)"
fi

step 4/5 "WoW addon"
found=0
shopt -s nullglob
for game in "$HOME"/.local/share/Steam/steamapps/compatdata/*/pfx/drive_c/"Program Files (x86)"/"World of Warcraft"/_*_; do
  [[ -d "$game/Interface" || -d "$game/WTF" || -n "$(compgen -G "$game/Wow*.exe")" ]] || continue
  mkdir -p "$game/Interface/AddOns"
  rm -rf -- "$game/Interface/AddOns/ThorSplit"
  cp -R "$ROOT/thorsplit/addon/ThorSplit" "$game/Interface/AddOns/"
  echo "Installed in $game"
  found=1
done
(( found )) || echo "No WoW game folder found yet: run this script again after installing the game in Battle.net."

step 5/5 "Launcher"
"$ROOT/scripts/install-launcher.sh"
cat <<EOF

ThorSplit is ready. The first time in the game:
  * Character select > AddOns: make sure ThorSplit is enabled.
  * Type /thorsplit layout import, then /reload, for ThorSplit's screen layout.
Recommended: Armada Control > the game's profile > Balanced, and a 40 fps cap in WoW
(Options > System > Graphics > Advanced > Max Foreground FPS). See docs/THORSPLIT.md.
To play on one screen again: echo normal > ~/thorsplit/mode
EOF
