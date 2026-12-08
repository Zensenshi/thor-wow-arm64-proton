# WoW ARM64 on AYN Thor (ArmadaOS)

Build scripts and patches for running the unmodified World of Warcraft ARM64 client on an AYN Thor under ArmadaOS, through Steam's Proton.

**Unofficial.** Not affiliated with or endorsed by Blizzard Entertainment, Valve or AYN. This repository is source only: it contains no binaries and no Blizzard software or assets. You need your own copy of the game, installed and updated through Blizzard's launcher.

## Status

Tested on an AYN Thor (ArmadaOS `20261010.c3d178c`, Proton `proton-11.0-2e-arm64`) on 2026-10-14, and still working on ArmadaOS `20261109.dfed5d6` in November 2026. At 720p on low detail the client holds 60 fps in quiet areas and runs at 42–52 fps in busy ones, where the CPU rather than the GPU is the limit. A Proton or game update may break it. Exact versions are in [VERSION-PINS](VERSION-PINS).

**New in December 2026:** the one-entry Battle.net launcher and [ThorSplit](docs/THORSPLIT.md) (both screens on the Thor). On 2026-12-08 both were tested on one AYN Thor under ArmadaOS. The game ran through Battle.net at about 40 fps in split mode, and `scripts/install-thorsplit.sh` installed cleanly. Not yet tested: the launcher on other devices, and ThorSplit's download of the PipeWire helpers on a Thor that doesn't have them. Please open an issue if something doesn't work for you.

**Proton 11.0-3 is not supported.** Steam updated Proton 11.0 (ARM64) to `proton-11.0-3-arm64` in late November 2026. With it, the patch still builds, but the game stops at startup with "Game initialization failed". An existing install keeps working, because the private Proton copy does not change when Steam updates. A new install needs the 2e build; on 11.0-3, `install.sh` stops with a version error. Details are in [docs/TECHNICAL.md](docs/TECHNICAL.md#proton-110-3).

## What it does

Stock Proton is left untouched. The scripts build three components on your device and install them into a private copy of Proton.

| Component | Why stock fails | Fix |
|---|---|---|
| Wine `ntdll` | The client copies Wine's syscall stubs, and the copies crash. | A small Wine patch so copied stubs keep working. |
| DXVK | Proton 11.0 ships it in a form a native ARM64 game cannot load. | The same DXVK version, built for native ARM64. |
| Mesa Turnip | Mesa 26.2.4 cannot compile one of the game's shaders. | The upstream fix, backported. |

More detail is in [docs/TECHNICAL.md](docs/TECHNICAL.md), and known failure messages are in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Install

You need Steam with **Proton 11.0 (ARM64)** installed, `distrobox`, a Blizzard account, several GB of free space and about 40 minutes.

```sh
git clone https://github.com/Zensenshi/thor-wow-arm64-proton.git
cd thor-wow-arm64-proton
./install.sh
```

The script checks the device, creates two build containers (`wow-wine-build` and `wow-mesa-build`), builds the three components under `~/wow-arm64-work`, installs the private Proton tool and installs a small launcher, `~/wow-arm64-work/wow-launch`. If a step fails, it stops and shows the end of that step's log.

Then, in Steam, use **one entry for Battle.net**, which installs, updates and starts the game. You don't need a second entry for the game's `.exe`.

1. Restart Steam.
2. Add Blizzard's `Battle.net-Setup.exe` as a non-Steam game, set its compatibility tool to `Proton-11-ARM64-WoW` and run it to install Battle.net.
3. Point the same entry at the installed `Battle.net.exe` and set its launch options to:

   ```
   $HOME/wow-arm64-work/wow-launch %command%
   ```

4. Start it and sign in. In Battle.net's Settings > App, set **When I launch a game** to **Exit Battle.net completely**, and turn off **Use browser hardware acceleration when available**. Then restart the entry.
5. Install the game in Battle.net and press Play.

If Battle.net hangs on its loading screen, quit the entry and start it again. Quit the game with its own **Exit Game** menu option: WoW saves your settings and Edit Mode layouts to Blizzard's servers as it exits, and closing it another way can lose recent changes.

The launcher selects the private Turnip driver and makes sure the game gets `-d3d11`; details are in [docs/BUILD.md](docs/BUILD.md#6-steam). If you already set this up with an entry for the game's `.exe`, run `scripts/install-launcher.sh`; those same launch options then work on that entry too.

### Both screens on the AYN Thor (optional)

On an AYN Thor, [ThorSplit](docs/THORSPLIT.md) puts the 3D view on the top screen and the game's interface on the bottom touch screen, with tap-to-click, an on-screen keyboard and windows sized for the small screen. After the steps above:

```sh
scripts/install-thorsplit.sh
```

Then, in the game, turn on WoW's controller interface in the options, and type `/thorsplit layout import` and `/reload`. Without ThorSplit, or on any other device, the game runs on one screen as usual.

`scripts/uninstall.sh` removes the Proton tool and `scripts/uninstall-thorsplit.sh` removes ThorSplit; [docs/BUILD.md](docs/BUILD.md#uninstall) also covers removing the build files and containers. To run the steps one at a time, or to see what each does, read [docs/BUILD.md](docs/BUILD.md).

## Other devices

Only the AYN Thor has been tested. Other Snapdragon 8 Gen 2 handhelds should work if they run Linux with Steam for ARM64 and the same Proton build. The launcher works on any of them; on an OS other than ArmadaOS it starts the game directly. ThorSplit is for the Thor's two screens only. Reports are welcome.

## License and credits

The scripts and documentation are under the [MIT license](LICENSE). Each patch carries the license of the upstream project it modifies; see [licenses/](licenses/) and [docs/LEGAL.md](docs/LEGAL.md).

Maintained by [@Zensenshi](https://github.com/Zensenshi), with AI assistance from ChatGPT and Claude. Built on Valve's Proton and Wine, DXVK, Mesa Turnip, LLVM-MinGW and ArmadaOS.

Blizzard does not support running the client this way. Use is at your own risk.
