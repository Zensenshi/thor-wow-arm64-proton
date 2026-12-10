# WoW ARM64 on AYN Thor (ArmadaOS)

Run the official World of Warcraft ARM64 client on an AYN Thor through Steam, with one Steam entry for Battle.net. On the Thor, the game can also use both screens.

**Unofficial.** Not affiliated with or endorsed by Blizzard Entertainment, Valve or AYN. Source only: no binaries, no Blizzard files. You need your own copy of the game, installed and updated through Battle.net.

## Status

- **Works** on the AYN Thor (ArmadaOS). At 720p on low detail: about 60 fps in quiet areas and 42–52 fps in busy ones; about 40 fps with the game on both screens.
- **Reported working** on the Retroid Pocket Flip and the AYN Odin 3, by users of this build (not tested here). ThorSplit is for the Thor's two screens only.
- **Needs Steam's Proton 11.0 (ARM64), build `proton-11.0-2e-arm64`.** The newer 11.0-3 doesn't work yet, and `install.sh` stops if it finds it. An existing install keeps working when Steam updates Proton. [Details](docs/TECHNICAL.md#proton-110-3).
- **New in December 2026:** the one-entry Battle.net launcher and ThorSplit, tested on one Thor on 2026-12-08. Please [open an issue](https://github.com/Zensenshi/thor-wow-arm64-proton/issues) if something doesn't work for you.

## Install

You need Steam with Proton 11.0 (ARM64), `distrobox`, a Blizzard account, several GB of free space and about 40 minutes.

**1. Build** (about 40 minutes):

```sh
git clone https://github.com/Zensenshi/thor-wow-arm64-proton.git
cd thor-wow-arm64-proton
./install.sh
```

This builds three fixes the game needs (a small Wine patch, DXVK for ARM64 and a patched Turnip graphics driver) and installs them as a separate Proton called `Proton-11-ARM64-WoW`. Your normal Proton is not changed.

**2. Add Battle.net to Steam** (one entry for everything):

1. Restart Steam.
2. Add `Battle.net-Setup.exe` as a non-Steam game, set its compatibility tool to `Proton-11-ARM64-WoW`, and run it to install Battle.net.
3. Point the same entry at the installed `Battle.net.exe` and set its launch options to:

   ```
   $HOME/wow-arm64-work/wow-launch %command%
   ```

4. Start it and sign in. In Battle.net's Settings > App, set **When I launch a game** to **Exit Battle.net completely** and turn off **Use browser hardware acceleration when available**. Restart the entry.
5. Install WoW in Battle.net and press Play.

**Tips**
- If Battle.net hangs on its loading screen, quit and start it again.
- Quit the game with **Exit Game** in its menu, so your settings and layouts are saved.
- Already set up with a Steam entry for the game's `.exe`? Run `scripts/install-launcher.sh` and use the launch options above.

Step-by-step details and logs: [docs/BUILD.md](docs/BUILD.md). Problems: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Both screens on the AYN Thor (optional)

[ThorSplit](docs/THORSPLIT.md) puts the game on the top screen and its interface on the bottom touch screen, with tap-to-click, an on-screen keyboard and windows you can move, resize or double-tap to fill the screen.

```sh
scripts/install-thorsplit.sh
```

Then, in the game, turn on the controller interface in the options, type `/thorsplit layout import`, then `/reload`.

## Other devices

Only the AYN Thor has been tested. Other Snapdragon 8 Gen 2 handhelds may work if they run Linux with Steam for ARM64 and the same Proton build. ThorSplit is for the Thor only. Reports are welcome.

## Uninstall

`scripts/uninstall.sh` removes the Proton tool, and `scripts/uninstall-thorsplit.sh` removes ThorSplit. To also remove the build files, see [docs/BUILD.md](docs/BUILD.md#uninstall).

## License and credits

Scripts and docs are under the [MIT license](LICENSE). Each patch keeps the license of the project it changes; see [licenses/](licenses/) and [docs/LEGAL.md](docs/LEGAL.md).

Maintained by [@Zensenshi](https://github.com/Zensenshi), with AI assistance from ChatGPT and Claude. Built on Valve's Proton and Wine, DXVK, Mesa Turnip, LLVM-MinGW and ArmadaOS.

Blizzard does not support running the game this way. Use at your own risk.
