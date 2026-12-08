#!/usr/bin/env bash
# Compares this device and the upstream projects with VERSION-PINS and lists what has changed since.
# Read-only: it fetches version information only and changes no files.
set -uo pipefail
SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" && pwd)"
PINS="${WOW_PINS_FILE:-}"
if [[ -z "$PINS" ]]; then
  for d in "$SELF_DIR/.." "$SELF_DIR" "$PWD" "$PWD/.." "$HOME/ArmadaOS-Thor-WoW" "$HOME/thor-wow-arm64-proton"; do
    if [[ -f "$d/VERSION-PINS" ]]; then PINS="$(cd -- "$d" && pwd)/VERSION-PINS"; break; fi
  done
fi
[[ -n "$PINS" && -f "$PINS" ]] || {
  echo "Cannot find VERSION-PINS. Looked next to the script, in the current folder, ~/ArmadaOS-Thor-WoW and ~/thor-wow-arm64-proton." >&2
  echo "Set WOW_PINS_FILE=/path/to/VERSION-PINS, or run the script from the repository." >&2
  exit 2
}
echo "Pins: $PINS"
for c in curl git python3 sort; do command -v "$c" >/dev/null || { echo "$c is required" >&2; exit 2; }; done

TOOL="${WOW_TOOL_NAME:-Proton-11-ARM64-WoW}"
STEAM="$HOME/.local/share/Steam"
STOCK="${STOCK_PROTON_DIR:-$STEAM/steamapps/common/Proton 11.0 (ARM64)}"

pin(){ sed -n "s/^$1=//p" "$PINS" | head -n 1; }
PROTON_VERSION_PIN="$(pin PROTON_VERSION)"
PROTON_BUILD_PIN="$(pin PROTON_BUILD_ID)"
ARMADAOS_PIN="$(pin ARMADAOS)"
KERNEL_PIN="$(pin KERNEL)"
MESA_PIN="$(pin MESA_VERSION)"
FIX_COMMIT="$(pin MESA_BACKPORT_COMMIT)"
FIX_TITLE="schedule kill after bary.f"
DXVK_PIN="$(pin DXVK_COMMIT)"

NOTES=0
same(){    printf '  [same]     %s\n' "$1"; }
changed(){ printf '  [CHANGED]  %s\n' "$1"; NOTES=$((NOTES + 1)); }
new(){     printf '  [NEW]      %s\n' "$1"; NOTES=$((NOTES + 1)); }
unknown(){ printf '  [?]        %s\n' "$1"; }
info(){    printf '             %s\n' "$1"; }
fetch(){ curl -fsSL --max-time 20 --retry 3 --retry-delay 2 --retry-all-errors "$@"; }
ver_gt(){ [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]; }
ver_ge(){ [[ "$1" == "$2" ]] || ver_gt "$1" "$2"; }
proton_version(){ [[ -f "$1/version" ]] && tr -s ' \t\n' ' ' < "$1/version" | sed 's/ *$//'; }
proton_matches(){ [[ "$1" == *"$PROTON_VERSION_PIN"* && "$1" == *"$PROTON_BUILD_PIN"* ]]; }

echo "This device (pins recorded 2026-10-14)"

if [[ -d "$STOCK" ]]; then
  v="$(proton_version "$STOCK")"
  if [[ -z "$v" ]]; then unknown "Stock Proton: no version file in $STOCK"
  elif proton_matches "$v"; then same "Stock Proton 11.0 (ARM64): $v"
  else
    changed "Stock Proton 11.0 (ARM64): $v (pinned: $PROTON_BUILD_PIN $PROTON_VERSION_PIN)"
    info "Steam updated it. The Wine patch is tied to the pinned build, so new pins are needed before a reinstall."
  fi
else
  unknown "Stock Proton not found at $STOCK (set STOCK_PROTON_DIR)"
fi

PRIVATE="$STEAM/compatibilitytools.d/$TOOL"
if [[ -d "$PRIVATE" ]]; then
  v="$(proton_version "$PRIVATE")"
  if [[ -n "$v" ]] && proton_matches "$v"; then same "$TOOL (the copy the game uses): $v"
  else unknown "$TOOL (the copy the game uses): ${v:-no version file}, pinned $PROTON_BUILD_PIN $PROTON_VERSION_PIN"
  fi
else
  unknown "$TOOL is not installed at $PRIVATE"
fi

for d in "$STEAM"/steamapps/common/Proton*/; do
  [[ -d "$d" ]] || continue
  d="${d%/}"
  [[ "$d" == "${STOCK%/}" ]] && continue
  info "Also installed: ${d##*/}: $(proton_version "$d" || echo 'no version file')"
done

if grep -rqsF "$ARMADAOS_PIN" /etc/os-release /usr/lib/os-release; then
  same "ArmadaOS: $ARMADAOS_PIN"
elif [[ -r /etc/os-release ]]; then
  changed "ArmadaOS: pinned build $ARMADAOS_PIN is not named in /etc/os-release, which says:"
  info "$(. /etc/os-release; printf '%s VERSION_ID=%s BUILD_ID=%s' "${PRETTY_NAME:-?}" "${VERSION_ID:-}" "${BUILD_ID:-}")"
else
  unknown "ArmadaOS: cannot read /etc/os-release"
fi

k="$(uname -r)"
if [[ "$k" == "$KERNEL_PIN" || "$k" == "$KERNEL_PIN"[!0-9]* ]]; then same "Kernel: $k"
else changed "Kernel: $k (pinned: $KERNEL_PIN)"
fi

SYSTEM_MESA=""
for j in /usr/share/vulkan/icd.d/freedreno_icd*.json; do
  [[ -f "$j" ]] || continue
  lib="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ICD"]["library_path"])' "$j" 2>/dev/null)"
  [[ -n "$lib" && "$lib" != /* ]] && lib="$(dirname -- "$j")/$lib"
  if [[ -f "$lib" ]]; then
    SYSTEM_MESA="$(grep -aoE 'Mesa [0-9]+\.[0-9]+\.[0-9]+' "$lib" | head -n 1 | sed 's/^Mesa //')"
  else
    for dir in /usr/lib64 /usr/lib/aarch64-linux-gnu /usr/lib; do
      if [[ -f "$dir/$lib" ]]; then SYSTEM_MESA="$(grep -aoE 'Mesa [0-9]+\.[0-9]+\.[0-9]+' "$dir/$lib" | head -n 1 | sed 's/^Mesa //')"; break; fi
    done
  fi
  break
done
if [[ -n "$SYSTEM_MESA" ]]; then info "ArmadaOS's own Mesa: $SYSTEM_MESA (the game uses the private build, $MESA_PIN plus the patch)"
else info "ArmadaOS's own Mesa: version not found"
fi

echo
echo "Mesa (Turnip), pinned $MESA_PIN"
TAGS="$(git ls-remote --tags --refs https://gitlab.freedesktop.org/mesa/mesa.git 'refs/tags/mesa-*' 2>/dev/null \
  | sed -n 's#.*refs/tags/mesa-\([0-9]*\.[0-9]*\.[0-9]*\)$#\1#p' | sort -V)"
if [[ -z "$TAGS" ]]; then
  unknown "Could not list Mesa releases from gitlab.freedesktop.org"
else
  NEWER=""
  for v in $TAGS; do ver_gt "$v" "$MESA_PIN" && NEWER="$NEWER $v"; done
  LATEST="$(printf '%s\n' "$TAGS" | tail -n 1)"
  if [[ -n "$NEWER" ]]; then
    new "$(echo $NEWER | wc -w | tr -d ' ') newer releases:$NEWER"
    info "Release notes for the newest: https://docs.mesa3d.org/relnotes/$LATEST.html (search for \"turnip\" or \"tu\")"
  else
    same "$MESA_PIN is still the newest release"
  fi

  # Releases branched from main after the fix contain the commit itself.
  FIXED_IN=""
  REFS="$(fetch "https://gitlab.freedesktop.org/api/v4/projects/mesa%2Fmesa/repository/commits/$FIX_COMMIT/refs?type=tag&per_page=100" \
    | python3 -c 'import json,sys; [print(r["name"]) for r in json.load(sys.stdin)]' 2>/dev/null)"
  REFS_OK=$?
  FIXED_IN="$(printf '%s\n' "$REFS" | sed -n 's/^mesa-\([0-9]*\.[0-9]*\.[0-9]*\)$/\1/p' | sort -V | head -n 1)"
  # Point releases in the pinned series would carry a cherry-pick under a different hash; their release notes name it.
  SERIES="${MESA_PIN%.*}"
  for v in $NEWER; do
    [[ "${v%.*}" == "$SERIES" ]] || continue
    if fetch "https://gitlab.freedesktop.org/mesa/mesa/-/raw/mesa-$v/docs/relnotes/$v.rst" 2>/dev/null | grep -qF "$FIX_TITLE"; then
      FIXED_IN="$v"; break
    fi
  done
  if [[ -n "$FIXED_IN" ]]; then
    new "The shader fix the Mesa patch backports is included from Mesa $FIXED_IN on; the patch is not needed there."
    if [[ -n "$SYSTEM_MESA" ]] && ver_ge "$SYSTEM_MESA" "$FIXED_IN"; then
      new "ArmadaOS's own Mesa ($SYSTEM_MESA) includes the fix. The game may run on the system Turnip; worth testing."
    fi
  elif [[ $REFS_OK -ne 0 ]]; then
    unknown "Could not check which releases include the shader fix ($FIX_COMMIT)"
  else
    same "No release includes the shader fix yet; the Mesa patch is still needed."
  fi
fi

echo
echo "DXVK, pinned ${DXVK_PIN:0:12}"
REL="$(fetch https://api.github.com/repos/doitsujin/dxvk/releases/latest \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["tag_name"], d["published_at"][:10])' 2>/dev/null)"
if [[ -z "$REL" ]]; then
  unknown "Could not read the latest DXVK release from GitHub"
else
  TAG="${REL%% *}"; DATE="${REL#* }"
  CMP="$(fetch "https://api.github.com/repos/doitsujin/dxvk/compare/$DXVK_PIN...$TAG?per_page=1" \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["status"], d["ahead_by"], d["behind_by"], d["merge_base_commit"]["commit"]["committer"]["date"][:10])' 2>/dev/null)"
  read -r STATUS AHEAD BEHIND BASE_DATE <<< "$CMP"
  case "$STATUS" in
    ahead) new "Release $TAG ($DATE) has $AHEAD commits the pinned build lacks: https://github.com/doitsujin/dxvk/releases/tag/$TAG" ;;
    diverged)
      new "Release $TAG ($DATE) has $AHEAD upstream commits the pinned build lacks: https://github.com/doitsujin/dxvk/releases/tag/$TAG"
      info "The pinned commit is from Proton's DXVK branch: upstream as of $BASE_DATE plus $BEHIND Proton-only commits."
      info "A newer Proton is the usual way to pick these up; plain upstream DXVK would drop Proton's commits." ;;
    behind|identical) same "The pinned commit is at or past the latest release, $TAG ($DATE)" ;;
    *) unknown "Latest release is $TAG ($DATE); could not compare it with the pinned commit" ;;
  esac
  MAIN="$(fetch "https://api.github.com/repos/doitsujin/dxvk/compare/$DXVK_PIN...master?per_page=1" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["ahead_by"])' 2>/dev/null)"
  [[ -n "$MAIN" ]] && info "$MAIN upstream commits on master since the point the pinned build branched from"
fi

echo
if (( NOTES == 0 )); then
  echo "Nothing has changed since the pins."
else
  echo "$NOTES item(s) worth a look. Moving to a new version means updating VERSION-PINS and the build scripts, then rebuilding and re-testing."
fi
