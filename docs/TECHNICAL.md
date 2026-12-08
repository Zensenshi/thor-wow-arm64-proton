# Technical notes

Target path: unmodified Windows ARM64 client → private copy of Proton 11 ARM64 → Wine ARM64 Unix/Windows ntdll and ARM64 DXVK → Vulkan through private Mesa Turnip. Host pins: ArmadaOS `20261010.c3d178c`, kernel `7.2.6`, aarch64, 4096-byte pages. Other pins are in `VERSION-PINS`.

The Wine patch stores the syscall dispatcher in reserved ARM64 TEB CPU-specific data and loads it through x18 from generated syscall stubs, avoiding an embedded PC-relative pointer literal. Its compile-time offset assertion is derived from the named `cpu_data` slot. It has been built and launched on the AYN Thor (2026-10-14).

`ntdll.dll` must be an ARM64X hybrid (`--enable-archs=aarch64,arm64ec`), like the stock one. Proton's `steam.exe` and other helpers are x86_64 images that run as ARM64EC and need the ARM64EC half of `ntdll.dll`; an aarch64-only build loads for native ARM64 processes and then stops the launch with `failed to load .../ntdll.dll error c00000bb`. The copied-syscall patch only touches the native aarch64 stubs.

DXVK: Proton 11.0 builds its ARM64 DXVK as ARM64EC only (Proton Experimental adds `-marm64x`), so a native ARM64 process cannot load the stock DLLs in `wine/dxvk/aarch64-windows`. The scripts build the same DXVK commit for native ARM64. Proton's launcher copies `d3d11.dll` and `dxgi.dll` from that directory into the prefix on every launch, so that is where the replacements go, not the Wine builtin directory.

Installer copies stock Proton and replaces only `wine/aarch64-unix/ntdll.so`, `wine/aarch64-windows/ntdll.dll`, `wine/dxvk/aarch64-windows/dxgi.dll`, and `wine/dxvk/aarch64-windows/d3d11.dll` under the private clone's `files/lib` (`files/lib64` on layouts that use it), and writes the clone's `compatibilitytool.vdf`. Private Turnip uses per-process `VK_DRIVER_FILES` and `LD_LIBRARY_PATH`; never overwrite system Mesa/ICDs.

`scripts/verify.sh` checks the new `0x368` syscall tail count, that `ntdll.dll` has the ARM64X hybrid sections, and that both DXVK DLLs have PE machine `0xaa64`. Hashes from the device's start-to-finish script run are in `VERSION-PINS`; they depend on build paths and toolchain.

Turnip: unpatched Mesa 26.2.4 cannot compile one of the game's fragment shaders (release builds log `compile failed` and crash in `vkCreateGraphicsPipelines`; debug builds assert in `ir3_sched.c` `sched_block`), because the scheduler waits for `bary.f` instructions in other blocks before scheduling a `kill`. `patches/mesa` backports the upstream fix, commit `2f8dc9eaba06`.

## Other devices

Only the AYN Thor has been tested. Nothing in the patches is specific to it, so other Snapdragon 8 Gen 2 handhelds are expected to work if they match the same conditions:

- They run Linux with Steam for ARM64, not Android. The scripts were written for ArmadaOS.
- They use the same Proton build, `proton-11.0-2e-arm64`. The Wine patch is pinned to the matching Wine commit, and a different Proton means a different Wine.
- The kernel uses 4096-byte pages, which `setup.sh` checks, and the graphics driver interface that Mesa's default Turnip build expects. A Linux port built on a vendor Android kernel may need a different Mesa build option.

On another OS, the launcher (`wow-launch`) starts the game directly instead of through `/usr/libexec/armada/armada-game-launch`.

## Proton 11.0-3

Tested on the AYN Thor on 2026-11-26 with `proton-11.0-3-arm64` (build `1795447101`; Wine `957ac7cfa4f5`, DXVK `4ea31ab2500c`). Not working; the repository stays pinned to 2e.

- DXVK: 11.0-3 builds its ARM64 DXVK with `-marm64x`, so the stock `dxgi.dll` and `d3d11.dll` have PE machine `0xaa64` and load in the native ARM64 game. The DXVK rebuild would no longer be needed. Its DXVK is 6 commits past the 2e one.
- Wine: the patch applies to `957ac7cf` with one hunk offset by 86 lines, the build passes `verify.sh` (258 stubs), and `asm.h`, which generates the stubs, is unchanged, so the copied-stub bug is still present. `arm64_thread_data` still uses only slot 0 of `cpu_data`, so the dispatcher slot is not overwritten.
- Failure: within the first second, `Wow-ARM64.exe` raises two `EXCEPTION_ILLEGAL_INSTRUCTION` and one `EXCEPTION_ACCESS_VIOLATION` (read of `0x8285ACA7` at image offset `0x4F98`) in its own code, with `x18` holding a valid TEB, then shows "Game initialization failed". Its registers at that point hold FNV-1a constants and the `kernel32` and `ntdll` base addresses. Proton Experimental `20261112` fails the same way without the patch.
- Ruled out: the exports of `ntdll.dll`, `kernel32.dll` and `kernelbase.dll` are identical in name and in the kind of code at each entry (syscall stub, import thunk, forwarder) between 2e and 3.
- Suspects: 11.0-3 changes how ARM64 exceptions are delivered and resumed, for example `873d9d5dde` (exception contexts now carry `CONTEXT_ARM64_X18`), `b9c9715963`, `2dd99077f9` and `a29f1672ba`. The deliberate-looking exceptions suggest the client checks exception behaviour at startup.
- Next steps: capture the same `WINEDEBUG=+seh` log on the working 2e build to see whether these exceptions also occur and are handled there, then revert the suspect commits one at a time on top of `957ac7cf`.
