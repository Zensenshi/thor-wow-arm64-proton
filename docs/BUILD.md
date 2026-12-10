# Build and install

Run everything on the AYN Thor. Builds stay under `~/wow-arm64-work`; nothing is installed to `/usr` and the host needs no `sudo`.

## Quick install

From the repository folder:

```sh
./install.sh
```

It runs steps 1 to 5 below in order: it checks the device, creates the two build containers if they don't exist and installs their packages, downloads the toolchain, runs the three builds, verifies the result and installs the private Proton tool. At the end it installs the launcher and prints the Steam settings from step 6. It was tested from a clean start on the device on 2026-10-14.

- **Output:** each step prints one line and the builds are quiet, about 40 minutes in total. Full logs go to `~/wow-arm64-work/logs`.
- **On failure:** it stops at the failing step and shows the end of that step's log. Fix the cause and run it again; finished work is reused.
- **Already installed:** it refuses to overwrite the tool. To reinstall, run `scripts/uninstall.sh` and then `./install.sh` again.
- **Proton updates:** the patches are pinned to `proton-11.0-2e-arm64`. `install.sh` and `scripts/install-proton.sh` check the `version` file of the stock Proton and stop if it is a different build, because the patched `ntdll` must come from that Proton's own Wine. `proton-11.0-3-arm64` is known not to work yet; see [TECHNICAL.md](TECHNICAL.md#proton-110-3). A private copy that is already installed is not affected by Steam updates.
- **Checking for updates:** `scripts/check-updates.sh` compares the installed Proton, ArmadaOS and kernel with `VERSION-PINS`, and lists newer Mesa and DXVK releases, including whether a newer Mesa already contains the shader fix. It only reads; it changes nothing.

Environment overrides, all optional: `WOW_WORK_DIR` (work directory), `WOW_TOOL_NAME` (name of the private Proton copy, default `Proton-11-ARM64-WoW`), `STOCK_PROTON_DIR`, `LLVM_MINGW_BIN`, `JOBS`, `WOW_MESA_TAG` (build another Mesa release with `scripts/build-turnip.sh` for testing, such as `mesa-26.3.1`; only the default is checked against a pinned commit), `WOW_MESA_PATCHES=0` (skip `patches/mesa`), and the container names `WOW_WINE_CONTAINER` and `WOW_MESA_CONTAINER` (defaults `wow-wine-build` and `wow-mesa-build`).

## Manual steps

The same process by hand, with what each step does. Run the commands from the repository folder.

### 1. Host check

`./setup.sh` checks aarch64, 4096-byte pages and the few host tools the scripts need. Install stock Proton `proton-11.0-2e-arm64` (build ID `1791559733`) through Steam; it normally lands in `~/.local/share/Steam/steamapps/common/Proton 11.0 (ARM64)`.

### 2. Build containers

The ArmadaOS host has no compiler, linker or `make`, so the builds run in two distrobox containers that share your home directory. These exact commands were tested from scratch on the device on 2026-10-14, followed by a full build:

```sh
distrobox create --yes --name wow-wine-build --image docker.io/library/ubuntu:24.04
distrobox enter wow-wine-build -- sh -c 'sudo apt-get update && sudo apt-get install -y build-essential clang lld autoconf flex bison gettext pkg-config perl python3 git patch curl xz-utils meson ninja-build glslang-tools'

distrobox create --yes --name wow-mesa-build --image registry.fedoraproject.org/fedora:44
distrobox enter wow-mesa-build -- sh -c 'sudo dnf install -y git && sudo dnf builddep -y mesa'
```

### 3. Toolchain

`scripts/fetch-llvm-mingw.sh` downloads LLVM-MinGW 20260922 from its GitHub release, checks SHA256 `07d21263c56bfe9a713db6fdb3f7434bf4c121a005e40397d3b4c0170fb06769` and unpacks it into the work directory, where the build scripts look for it.

### 4. Builds

```sh
distrobox enter wow-wine-build -- "$PWD/scripts/build-wine.sh"
distrobox enter wow-wine-build -- "$PWD/scripts/build-dxvk.sh"
distrobox enter wow-mesa-build -- "$PWD/scripts/build-turnip.sh"
```

- **Wine:** fetches the pinned Valve Wine commit, applies `patches/wine`, generates the sources the tree ships without (`make_vulkan`, `make_specfiles`, `make_requests`, `autoreconf`, as Proton's own build does), configures an ARM64X hybrid build (`--enable-archs=aarch64,arm64ec`) and builds only the `ntdll` targets. Outputs: `wine-build-wow/dlls/ntdll/ntdll.so` and `wine-build-wow/dlls/ntdll/aarch64-windows/ntdll.dll`.
- **DXVK:** fetches the pinned DXVK commit and its submodules, applies the include patches and cross-builds native ARM64 DLLs. Outputs: `dxvk-arm64/build.arm64/src/dxgi/dxgi.dll` and `.../src/d3d11/d3d11.dll`.
- **Turnip:** fetches Mesa tag `mesa-26.2.4`, applies the upstream scheduler fix, and installs a release build into the private `turnip-root` prefix.

### 5. Verify and install

```sh
W=~/wow-arm64-work
scripts/verify.sh $W/wine-build-wow/dlls/ntdll/ntdll.so $W/wine-build-wow/dlls/ntdll/aarch64-windows/ntdll.dll \
  $W/dxvk-arm64/build.arm64/src/dxgi/dxgi.dll $W/dxvk-arm64/build.arm64/src/d3d11/d3d11.dll
STOCK_PROTON_DIR="$HOME/.local/share/Steam/steamapps/common/Proton 11.0 (ARM64)" scripts/install-proton.sh
```

`verify.sh` requires 258 patched syscall stubs, an ARM64X hybrid `ntdll.dll`, and PE machine `0xaa64` for both DXVK DLLs. `install-proton.sh` runs it again, copies stock Proton into `~/.local/share/Steam/compatibilitytools.d/Proton-11-ARM64-WoW`, and replaces only these files in the copy:

- `files/lib/wine/aarch64-unix/ntdll.so`
- `files/lib/wine/aarch64-windows/ntdll.dll`
- `files/lib/wine/dxvk/aarch64-windows/dxgi.dll`
- `files/lib/wine/dxvk/aarch64-windows/d3d11.dll`

It also writes the copy's `compatibilitytool.vdf` so Steam lists it. An existing destination is never overwritten; `scripts/uninstall.sh` removes the private copy.

### 6. Steam

One Steam entry, for Battle.net, both installs and updates the game and starts it. `scripts/install-launcher.sh` (run by `install.sh`) copies the launcher to `~/wow-arm64-work/wow-launch`.

1. Restart Steam, so it lists the new compatibility tool.
2. Add Blizzard's Battle.net installer (`Battle.net-Setup.exe`) as a non-Steam game. In its Properties > Compatibility, choose `Proton-11-ARM64-WoW`. Start it and install Battle.net.
3. In the same entry's Properties, change the target to the installed `Battle.net.exe`. It is inside that entry's own prefix, under `~/.local/share/Steam/steamapps/compatdata/<entry ID>/pfx/drive_c/Program Files (x86)/Battle.net/`. Set the launch options to:

   ```
   $HOME/wow-arm64-work/wow-launch %command%
   ```

4. Start the entry and sign in. In Battle.net's Settings > App:
   - **When I launch a game:** choose **Exit Battle.net completely**. The game then has the device to itself, and Battle.net's window does not stay on screen with it.
   - **Use browser hardware acceleration when available:** turn it off. Battle.net's built-in browser drawing on the GPU under Proton can leave Battle.net blank or stuck on its loading screen. With it off, Battle.net may reload itself now and then; that is harmless.

   Restart the entry so the settings take effect.
5. Install the game in Battle.net and press Play.

If Battle.net hangs on its loading screen, quit the entry and start it again; a second start usually loads. Quit the game with its own **Exit Game** menu option: WoW saves settings and Edit Mode layouts to Blizzard's servers as it exits, and stopping it from Steam can lose recent changes.

The launcher selects the private Turnip for this launch only; never replace the system Mesa or its ICD files. The game that Battle.net starts inherits it. The launcher also gives the game `-d3d11`: when Battle.net starts, it adds `-d3d11` to the "Additional command line arguments" of every installed WoW game in Battle.net's settings, after keeping a backup as `Battle.net.config.wow-launch-backup`. On ArmadaOS it starts through `armada-game-launch`, and on another OS it starts directly. On an AYN Thor with [ThorSplit](THORSPLIT.md) installed, it starts through ThorSplit.

The same launch options also work on an entry that starts the game's `.exe` directly, as older versions of these instructions used; the launcher then adds `-d3d11` to its command line. Use the normal Blizzard launcher and official files for installing and updating; this project has no updater or account handling.

For a log, use `PROTON_LOG=1 WINEDEBUG=+timestamp,+pid,+tid,+loaddll $HOME/wow-arm64-work/wow-launch %command%`. `PROTON_LOG=1` on its own enables exception tracing that produces very large logs with this client. The launcher writes one line per start to `~/wow-arm64-work/logs/wow-launch.log`.

## Uninstall

1. In Steam, set the Battle.net entry back to another compatibility tool and clear its launch options. On a Thor with ThorSplit, also run `scripts/uninstall-thorsplit.sh`.
2. Remove the private Proton tool:

   ```sh
   scripts/uninstall.sh
   ```

3. Optionally, remove the build files and the two containers:

   ```sh
   rm -rf ~/wow-arm64-work
   distrobox rm -f wow-wine-build wow-mesa-build
   ```

Stock Proton, the game and its prefix are not touched by any of these.
