# ThorSplit: the game on both of the Thor's screens

ThorSplit is optional and for the AYN Thor under ArmadaOS only. The 3D view is on the top screen and the game's interface (unit frames, action bars, bags, map, menus) is on the bottom touch screen. Taps on the bottom screen act as mouse clicks in the game, and an on-screen keyboard is one tap away.

On any other device, skip this page: the [one-entry launcher](BUILD.md#6-steam) works without ThorSplit.

## How it works

- **The game** runs in a gamescope with no window of its own, drawing one wide picture: a 960×540 box for the 3D view and, beside it, a 620×540 box for the interface.
- **The ThorSplit addon** (a normal WoW interface addon) moves WoW's 3D view into the first box and the whole interface into the second, then fits WoW's windows to the bottom screen. It also draws a tiny marker so the viewer knows the split is on.
- **The viewer** (`viewer.py`) takes the picture once and shows the first box on the top screen and the second on the bottom screen. It passes your keys, clicks and taps back to the game, one for one. Before the marker shows, for example on the login and character screens, it shows the whole picture. While Battle.net is open, its window fills the top screen, and the bottom screen stays dark apart from the keyboard button.

## Install

1. Install this project first (`./install.sh`), add the Battle.net entry to Steam as in [BUILD.md, step 6](BUILD.md#6-steam), and install the game in Battle.net.
2. Run:

   ```sh
   scripts/install-thorsplit.sh
   ```

   It checks that this is a Thor with ArmadaOS and puts ThorSplit in `~/thorsplit`. If ArmadaOS does not have PipeWire's GStreamer plugin and `pw-dump`, it fetches them from Fedora's packages in a container named `thorsplit-helpers`. It also copies the addon into every WoW game folder it finds and installs the launcher. Run it again after installing another WoW game. To update ThorSplit, first run `git pull` in the project folder, then run the script again.
3. Start the Battle.net entry and press Play. At character select, open AddOns and make sure ThorSplit is enabled.
4. Turn on WoW's controller interface in the game's options. ThorSplit's layout and its menu bar are made for it. Then type `/thorsplit layout import` and then `/reload`. This adds ThorSplit's Edit Mode layout, named "ThorSplit", and switches to it. Your own layouts are not changed. You can switch between layouts in Edit Mode at any time. Quit the game with its **Exit Game** menu option afterwards: WoW keeps layouts on Blizzard's servers and sends them as it exits, so a game stopped another way can come back without the new layout.

Recommended:

- **Armada Control:** set the game's profile to **Balanced**. Performance mode pins the CPU and GPU at full speed and runs the Thor hot for little gain.
- **WoW:** cap the frame rate at 40 (Options > System > Graphics > Advanced > Max Foreground FPS). The game holds about 40 fps in split mode anyway; the cap keeps it steady and cooler.

## Using it

| To | Do this |
|---|---|
| Right-click | Hold still on the spot for half a second, until the controller buzzes. |
| Move a window | Drag an empty part of it, such as its title. |
| Resize a window | Drag its corner grabber at the top left. |
| Make a window fill the bottom screen | Double-tap an empty part of it. |
| Open the map full-screen | The map icon on the menu bar (the "!" icon opens it with the quest list). |
| Type | The keyboard button at the bottom right of the bottom screen. |
| Move or resize the chat (top screen) | WoW's own chat tab and its corner grabber. ThorSplit keeps the new place and size. |
| Move the backpack button or other bars | Edit Mode. |

Settings: on ThorSplit's options page (the gear at the bottom of the menu bar or on the minimap's edge, or Options > AddOns > ThorSplit), or typed in chat:

| Command | What it changes |
|---|---|
| `/thorsplit scale 1.3` | Size of the whole interface on the bottom screen. |
| `/thorsplit text 1.2` | Text size everywhere. |
| `/thorsplit menutext 1.4` | Text size in the settings window and the map's quest list. |
| `/thorsplit chat top` or `bottom` | Which screen the chat window is on. |
| `/thorsplit target top` or `bottom` | Which screen the target frame is on (top at first). On the top screen, move it there in Edit Mode. |
| `/thorsplit player top` or `bottom` | Which screen the player frame is on. On the top screen, move it there in Edit Mode. |
| `/thorsplit tooltip top` or `bottom` | Which screen WoW's tooltips at their usual place are on: the character or NPC you look at, the controller's soft target, action buttons. On the top screen (the default) they show at its right side. |
| `/thorsplit aim soft` or `wow` | Controller aiming. `soft` (the default): the controller's soft targeting picks what is in front of the camera, with its tooltips. `wow`: WoW's own aim point too, which on the Thor is right of the top screen's middle (it is the middle of the whole game picture). `soft` changes four WoW settings and puts your own values back with `wow` or `/thorsplit off`. |
| `/thorsplit gamemenu top` or `bottom` | Which screen the game menu (Escape) and the windows it opens (Options, Edit Mode, AddOns, Macros, Support) are on, with the questions they ask (such as the exit and logout countdowns). On the top screen (the default) they are made as big as fits; Edit Mode's window sits at the right, so frames on the top screen can still be moved. |
| `/thorsplit bagsize 1.5`, `bags one` or `all`, `bags reset` | The backpack button. |
| `/thorsplit radial 1.2` | Size of the controller's radial menu (1 = as big as fits the bottom screen). |
| `/thorsplit radialtext 1.3` | Text size in the radial menu. |
| `/thorsplit menubar on` or `off` | ThorSplit's menu bar with the controller interface on. |
| `/thorsplit xpbar above` or `game` | Experience bar above the menu bar, or where Edit Mode puts it. |
| `/thorsplit grips on` or `off` | Moving and resizing windows by touch. |
| `/thorsplit windows reset` | Every window fills the bottom screen again (forgetting sizes set by hand), and the chat and the top-screen unit frames go back to their first places. |
| `/thorsplit layout import` | Add and use ThorSplit's Edit Mode layout. |
| `/thorsplit options` | Open ThorSplit's options page. |
| `/thorsplit minimap on` or `off` | ThorSplit's button on the minimap's edge (drag it to slide it along the edge). |
| `/thorsplit off` or `on` | The split itself. |

**One screen again:** `echo normal > ~/thorsplit/mode`, then start the game. Use `echo split > ~/thorsplit/mode` to switch back.

## Safety and rules

- **Game rules:** ThorSplit uses only WoW's addon interface. It does not read the game's memory or analyse the picture beyond the addon's own marker. Each tap, click or key you make is passed to the game once and nothing is sent on its own.
- **Blocked actions:** the menu bar and backpack button are secure buttons that press WoW's own buttons, so WoW's windows open through WoW's own code. If WoW ever shows "ThorSplit has been blocked from an action", `/reload` clears it. Please report what you were doing.
- **Privacy:** the viewer never logs keys or taps.
- **Haptics:** the on-screen keyboard buzzes through the controller's motor (the virtual X-Box pad) with an explicit stop after each buzz. ThorSplit never uses the Thor's separate `qcom-hv-haptics` motor, which stays powered and gets hot once it has been used.

## Files and logs

- `~/thorsplit/`: `run` (called by the launcher), `split`, `viewer.py`, `mode`, and the logs `launch.log`, `split.log`, `gamescope.log` and `viewer.log`.
- `~/wow-arm64-work/logs/wow-launch.log`: what the launcher started.
- The addon's settings: `WTF/Account/<account>/SavedVariables/ThorSplit.lua` in the game folder.

## Uninstall

First, in the game, type `/thorsplit off` (or set **Controller aim** to **WoW** on ThorSplit's options page). That gives WoW's controller aiming and soft-target tooltip settings back their earlier values. Then:

```sh
scripts/uninstall-thorsplit.sh
```

It removes `~/thorsplit`, the addon and the `thorsplit-helpers` container, after asking first. The launcher stays and starts the game on one screen.
