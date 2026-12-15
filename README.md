# kawari-chameleon64

A C64 core for the **Turbo Chameleon 64 V1** (Cyclone III EP3C25) that runs **plugged into a real C64's
cartridge port** and replaces its video chip with the [VIC-II Kawari](https://github.com/randyrossi/vicii-kawari)
by Randy Rossi, including the Kawari 1.20 extensions (64 KB video RAM, 80 columns, hires modes, palette,
hardware math, block copy/fill, DMA, the blitter, enhanced multicolor, enhanced sprites and the 6502
co-processor).

It is built on [c64-chameleon64](https://github.com/omnicron-c64/c64-chameleon64) (the MiST C64 core on the
Chameleon with DeMiSTify); that core's description and build steps follow further down. For a standalone
Chameleon C64 core, use c64-chameleon64.

## How it works

- **The real C64 is required - there is no standalone mode.** Unlike c64-chameleon64, this core does not
  run on its own or in the docking station: it uses the C64's own **SID** and **CIA 1/2** over the cartridge
  bus, and its keyboard and joysticks. The **REU** and the **1541** stay in the FPGA.
- The FPGA C64 runs **one cycle per real phi2**: a PLL on the C64 dot clock (x4) locks the core to the
  machine, 32 ticks per cycle. SID and CIA accesses go out on the real bus in the same cycle; the real
  VIC-II is blanked so BA stays high, and the picture comes from the Chameleon's VGA output.
- **VIC-II Kawari** (`rtl/kawari`, from the vicii-kawari project) replaces the VIC-II. The CPU's RDY is the
  Kawari BA, sampled once per cycle; real /IRQ and /NMI from the cartridge port are combined with the
  Kawari IRQ.
- **64 KB Kawari video RAM in SDRAM** (bank 3), served by a per-slot "B access" in `rtl/mist/sdram.v`
  next to the C64's own accesses: display fetches, the CPU ports, copy/fill/DMA and the blitter. The port
  side keeps a write queue (adjacent bytes are written as pairs), read-ahead copies for the CPU ports and
  the blitter, and borrows refresh slots while the refresh budget allows.
- **6502 co-processor** (Kawari 1.20, overlay registers `$20-$2B`): a second 6502 (Arlet Ottens'
  `cpu6502`, as in vicii-kawari) runs from the video RAM. Since that RAM is in SDRAM, the co-processor
  works through a 4 KB write-through cache with 8-byte lines (`rtl/kawari/coproc_sdram.v`). Misses fill a
  line with several reads in flight on the video RAM port, and writes from the C64 side (CPU ports,
  copy/fill/DMA, blitter) invalidate the lines they touch. Speed settings 0-3 measure about
  15.8 / 10.5 / 6.3 / 3.5 MHz on a loop that stays in the cache.
- **Enhanced multicolor** (Kawari 1.20): with `$D037 = $E0` and hires off, multicolor characters take
  their colours from eight 4-entry palettes in overlay registers `$D0-$DF`.
- **Enhanced sprites** (Kawari 1.20 as re-released on 10 Dec 2026, `CAP_HI` bit 1, so `CAP_HI` reads
  `$03`): hires sprites with three bitplanes (7 colours plus transparent) from the same extended
  palettes. Overlay registers `$E0` (enable per sprite), `$E1` and `$E8-$EF` (9-bit plane base per
  sprite). Plane 0 is the normal sprite data; planes 1 and 2 are read from the video RAM in SDRAM during
  the sprite fetch cycles, in B slots the display does not use there (`rtl/kawari/hires_fetch_sdram.v`).
- Built with `WITH_EXTENSIONS`, `WITH_RAM`, `HIRES_MODES`, `WITH_BLITTER` and `WITH_CPU_COPROC` (registers
  report version 1.20). There is no FPGA SID; the C64's SID plays.

## Status

- The **Kawari Inside** demo runs from start to finish: 80 columns, 320x200x16, 640x200x16/x4, custom
  palette, the DMA falcon animation, the hardware-math Mandelbrot and the blitter segment (no flicker,
  then the credits).
- Plain C64 software runs as on a VIC-II: Edge of Disgrace (including the disk swap), Super Snapshot V5
  with its fast loader, and the VICE test programs `bascan`, `spritesteal`, `phi1timing`,
  `cia-int`/`irqnmi` (new CIAs) and `irqdma`.
- A CPU write to `$00`/`$01` goes to the 6510's port, and RAM at `$0000`/`$0001` gets the VIC-II's
  phi1 byte, as on a real C64 (the 6510 leaves the data bus floating for these writes). The C64's RAM
  is in SDRAM here, so the core stores the Kawari's last fetch (since v0.33, issue #1).
- **USB disk and G64** (since v0.35): a PC can mount a D64 or G64 image in the internal 1541 over USB
  and save it back ([ChamGUI](https://github.com/omnicron-c64/open-source-chameleon-tools), or `chaco.py disk`). G64 tracks play at their own length and density with
  the 1541's flux-driven read clock, so V-MAX protected Defender of the Crown loads both sides and runs
  here too. To make room, the unused TAP player and YPbPr converter are left out (this core never had
  a tape entry, and the Chameleon has no component output).
- Blitter speed on hardware (PAL, display on, measured with CIA 2 timers): 32 KB fill 3.4 ms,
  120x120 copy blit 3.3 ms, 100x59 transparent blit 2.3 ms.
- Co-processor software runs on hardware: the Kawari patched **Super Mario Bros.**
  ([vicii-kawari-smb](https://github.com/randyrossi/vicii-kawari-smb), with its enhanced multicolor title
  screen) at full speed with music, and the Kawari version of **Elite**.
- The **Kawari test bench** (version 2026-12-11B, 124 cases) passes on a V1 (again on v0.35) with one skip (`75`, the
  composite registers this core does not have), including the enhanced sprite cases `76`-`7C`, and
  Randy's `enhspr` test shows correct 3-plane sprites over text and both bitmap pages.

### PAL and NTSC

One core runs on both. At power-on it measures the C64's dot clock and sets itself up to match: the
Kawari runs as a **6569 (PAL)** or a **6567R8 (NTSC)**, and the TOD clock and audio rate follow. There is
no video-standard option to set. The USB debug window shows the result at `0x4000002F` (bit 0 = NTSC).

### Tested hardware

Tested on a **PAL C64G** (8521 CIAs) and an **NTSC C64 (board 250407)**. On both: the Kawari test and
validation programs, the Christmas demo, the internal 1541, a real 1571 on the C64's serial port (V-MAX
Arkanoid, Summer Games II) and settings files. The clock lock and the bus timing were tuned on the C64G.
Older C64s and other board revisions, including shortboards, may need timing changes. Reports are
welcome.

The **V2 build** (Turbo Chameleon 64 V2, `chameleon64v2/`) has not been tested on hardware yet.

## Setup and on-screen menu

Put these in the root of the SD card:

- **C64.ROM** (32 KB): C64 BASIC (8 KB), KERNAL (8 KB) and the 1541 DOS ROM (16 KB). Not included;
  see *Creating C64.ROM* below.
- **KAWARI.CFG**: a blank 512-byte file from the release. The core loads it at start-up, and
  **Save Settings** writes to it. The firmware cannot create files, so it has to be there first; copy it
  under other names (e.g. `GAMES.CFG`) for more setups. A settings file keeps the menu settings, the
  scandoubler, a ROM loaded with F3 and the mounted disk image.

### Creating C64.ROM

Use the [Chameleon ROM Tool](https://github.com/omnicron-c64/chameleon-romtool) (Windows `.exe`; on Linux `sh build_linux.sh`) to make it:

1. Pick **C64.ROM**, then **Commodore** or **JiffyDOS**.
2. **Download stock ROMs** fetches the Commodore ROMs from zimmers.net. For JiffyDOS, buy the ROM
   images from go4retro (**Buy JiffyDOS...** lists which ones), then **Import ROM files...**.
   Every image is checked against known-good checksums.
3. **Build set...** and save it to the root of the SD card as `C64.ROM`.

You can keep more sets next to it, such as `C64JD.ROM` for JiffyDOS (up to 8 letters,
then `.ROM`). Load one with **F3** ("Load C64/1541 ROM"); the core restarts with it. To keep it, use
**Save Settings** (one page right of the main menu) to `KAWARI.CFG`: the settings file remembers
the ROM set. Or rename the set you want to `C64.ROM`.

The menu has two pages, **Video** (scandoubler effect, palette) and **System** (internal 1541 on/off,
**drive ID 8-11**, disk write, turbo, REU size, Ultimate UCI, **PS/2 mouse**). Changing the drive ID
restarts the internal drive; the C64 keeps running. Load/Save Settings is one page to the right of the
main menu.

**PS/2 mouse (1351)** (Off / Port 1 / Port 2, default Off): a PS/2 mouse in the Chameleon's mouse
port acts as a Commodore 1351 in proportional mode on the chosen control port. The C64's CPU runs in
the FPGA, so the core gives it the mouse position when it reads POTX/POTY (`$D419`/`$D41A`, the port
picked with `$DC00` bits 6/7 as on a real C64) and the buttons on that port (left = fire,
right = up). A joystick or paddles in the other port still work. Only the C64 program sees the
mouse: nothing is driven onto the real control port. Most 1351 software (GEOS, paint programs)
expects the mouse in port 1.

There are no SID, CIA, joystick, user port or tape options: the C64's own chips and ports are used.

**Real drives** go on the **C64's own serial port**, not on the Chameleon's IEC socket (which this core
does not use). They work alongside the internal 1541; give them a different ID, or switch the internal
drive off.

## Building

Follow the c64-chameleon64 steps under *Building* below (DeMiSTify checkout and patches, submodules and
the `mist-modules` patch). This core also needs the `c64_reset_out` input in DeMiSTify's
`chameleon_io.vhd` (it resets the C64's own SID and CIAs from the reset button), so apply one more patch
before `make`:

```
git -C ../DeMiSTify/Board/chameleon-modules apply ../../../kawari-chameleon64/patches/chameleon-modules-reset-out.patch
make BOARDS=chameleon64 firmware init compile
```

(`chameleon64/build.sh` does the same on the author's build machine. The V2 project is in
`chameleon64v2/` and needs Quartus Prime 18.1 Lite.) Flash
`chameleon64/output_files/c64_chameleon64.rbf` with `chacocmd --flashrbf <slot>` after `chacocmd --start 0`,
with the SD card removed.

## USB tools

`tools/c64cart_basload.ps1` writes tokenised BASIC into the running core over USB and types into the
keyboard buffer; `tools/c64cart_bus.ps1` reads and writes the real C64 bus through the core's debug window.
Both call `chacocmd.exe`: set `CHACOCMD` to its full path or put it on the PATH. Don't poll USB while a
timing-sensitive program runs - the debug reads disturb its bus accesses.

[ChamGUI](https://github.com/omnicron-c64/open-source-chameleon-tools) (Python, Windows/Linux) runs
programs, inserts cartridges over USB and has a monitor with breakpoints and read/write watches
for this core; a stopped CPU also stops its accesses to the real C64 bus. Its disk row mounts D64 and
G64 images in drive 8 over USB (debug window `$B0-$BF`).

---

# Base core: c64-chameleon64

This part describes the parent core, kept for its build steps and background. In kawari-chameleon64:

- there is **no standalone or docking-station mode** - the core needs the C64;
- the **CIAs are the C64's own** (the FPGA CIAs were removed), so the `mos6526.v` / dd0dtest work below
  does not apply here;
- there is **no FPGA SID** (the C64's SID plays), so the SID notes below don't apply either;
- **Turbo, UCI and the freezer cartridges** are inherited but have not been tested on the cartridge bus.

The MiST C64 core (mist-devel/c64, itself derived from the MiSTer C64 core and Peter Wendrich's FPGA-64)
ported to the **Turbo Chameleon 64 V1** (Cyclone III EP3C25) with [DeMiSTify](https://github.com/robinsonb5/DeMiSTify),
plus Ultimate 64-style extras.

## Features added for the Chameleon

- **Chameleon V1 board support** via DeMiSTify (832 controller CPU, OSD, SD card), standalone with the
  joystick adapter/docking station, or on a real C64's cartridge port using its keyboard and joysticks
  (c64-chameleon64 only; kawari-chameleon64 always runs on the C64).
- **1541 DOS ROM in SDRAM** (frees 16 M9K blocks), with dedicated SDRAM slots and a sector splitter for the
  DeMiSTify SD protocol.
- **Turbo 2x** (System menu): `Off` / `Software ($D030/31)` / `On`.
  - extra CPU cycle in the free CPU4-7 SDRAM slot (whole screen, not just the border)
  - I/O accesses (VIC-II, SID, CIAs, colour RAM, cartridge I/O) always get a full 1 MHz cycle
  - 1 MHz while the drive motor runs and on serial-bus activity (fastloaders stay exact)
  - C128 `$D030` bit and U64-style `$D031` register in Software mode
- **Ultimate UCI** (`$DF1C-$DF1F`, System menu) with ID `$C9`; local palette commands (target `$F0`).
- **UCI DOS** (target `$01`) served by the 832 firmware from the SD card: IDENTIFY, OPEN/CLOSE (read only),
  READ_DATA, FILE_INFO, CHANGE_DIR, GET_PATH, OPEN_DIR/READ_DIR and LOAD_REU. The virtual root holds
  `/SD`, `/Usb0` (both the SD card) and `/Flash` (the SD folder `Flash`), so software written for the
  Ultimate finds its usual paths. LOAD_REU streams through a 512-byte FIFO that the firmware paces, so
  loads stay intact while a program keeps the REU busy (Dragon's Lair FMV plays all scenes).
- **SID wave tables compressed** (deduplicated 16-byte blocks + index ROM, bit-exact) to free block RAM
  for the larger firmware.
- **Palette RAM** with a custom slot and **.vpl** (VICE palette) loading from the menu.
- **Freezer cartridges**: Action Replay, Super Snapshot V5, Final Cartridge III, Retro Replay, Epyx FastLoad
  (fixes: cartridge SDRAM requests limited to C64 slots, Ultimax write protection from upstream MiSTer,
  SID bus-latch decay so `$D600` reads `$00` on a C64).
- **Empty drive** behaves like a real 1541 (no SYNC) - `74, DRIVE NOT READY`.
- **USB disk** (since v0.35): a PC can put a D64 or G64 image into the internal 1541 over USB, with no
  SD card involved, and save the changed image back. [ChamGUI](https://github.com/omnicron-c64/open-source-chameleon-tools) has a disk row for it (Mount, Eject,
  Save, `LOAD"$"`, read-only); `chaco.py disk mount|eject|status|save` does the same from the command line.
  The image stays mounted across resets and cartridge changes; a mount from the OSD takes the drive back.
- **G64 images behave like a real disk** (since v0.35): each track turns at its own length and bit
  density, and the drive's read clock restarts on every flux transition, as the 1541's own read
  electronics do; long runs of zero bits read back as random weak bits. Tested with copy-protected
  originals: Defender of the Crown (V-MAX, both sides) and a half-track protected KryoFlux dump load and
  run, and Edge of Disgrace notices its disk swap over USB. Written G64 data goes back into the track at
  the drive's own rate.
- **Disk writes** no longer depend on how many sync bytes the drive ROM writes before a block (since v0.35).
  Formatting (`HEADER`/`N:`) still does not work: the drive model cannot write whole tracks.
- **CIA interrupt timing** passes VICE `dd0dtest` in both CIA modes - see below.
- **Buttons**: left = menu, middle = cartridge freeze, right = C64 reset (keeps settings and mounted disk),
  middle + right held = back to the Chameleon menu (slot 0).
- **USB debugging** with `chacocmd` while the core runs (pwsoft `chameleon_usb.vhd`):
  - `--addr 0x0000 --len N --dumpmem|--readmem|--writemem` - C64 RAM
  - `--addr 0x40000000 --len 0x100 --dumpmem` - debug window: byte 2 = CPU `$01`, 3 = cart/EXROM/GAME,
    4-5 = turbo cycles per frame, 6 = IEC hold/turbo state, other even/odd pairs = live CPU address samples
  - write `0x40000010`: turbo override (0 menu, 1 off, 2 on, 3 software)
  - `$80-$9F` (ChamGUI uses `$880`): USB monitor - breakpoints, read/write watches, break/run/step,
    registers; `$A0-$AF` (`$8A0`): USB download port - cartridges, PRG and REU images through the
    core's own loader, detach, and the cartridge bank in use; file bytes at `$1000-$1FFF`.
    `$B0-$BF`: USB disk - mount, eject, state and the last block served; the image itself is in SDRAM
    at `0x800000` (1 MB). Don't read C64 memory over USB while a fast loader runs: the reads can upset
    its timing.
    [ChamGUI](https://github.com/omnicron-c64/open-source-chameleon-tools) uses both; the registers
    are in its README.
  - **flash only after `chacocmd --start 0`**, with the SD card removed

## CIA accuracy: dd0dtest passes

The CIA model this core inherits from MiST/MiSTer (`rtl/mos6526.v`) has long carried the note
"passes all CIA tests from VICE, except dd0dtest". Wilfred Bos's
[dd0dtest](https://github.com/libsidplayfp/VICE-testprogs/tree/master/CIA/dd0dtest) checks, cycle by
cycle, what `$DD0D` (the interrupt control register) returns and when the NMI fires while instructions
read and write it - including read-modify-write instructions such as `INC $DD0D,X`.

As of v0.2.1 it **passes completely in both CIA modes** on a Chameleon V1 (verified on hardware):

| Mode | Fixed cases | Change |
|------|-------------|--------|
| New (8521) | `$17`, `$18`, `$19` | A `$DD0D` read keeps its clear active through the next cycle: an interrupt arriving then sets ICR bit 7 but asserts /IRQ one cycle later (never, if a further read acknowledges it). ICR bit 7 is its own latch, and flags cleared by a read stay visible on the next read. |
| Old (6526) | `$11` | When `$DD0D` is written in two consecutive cycles (read-modify-write), the second write changes the interrupt mask immediately, before the CPU samples the interrupt line. |

Each change is gated to its own CIA mode. The behaviour follows Dag Lem's
[reDIP-CIA](https://github.com/daglem/reDIP-CIA) (`cia_interrupt.sv`); every case was compared with
reDIP in bus-level simulation (Icarus Verilog against reDIP's Verilator model) and then run on hardware,
where a CPU cycle trace captured over USB showed the failing cycles. The fixes are plain RTL in
`rtl/mos6526.v`, so they should carry over to other cores that use this CIA model.

## Building

Requires Quartus II 13.1 (Cyclone III) and the DeMiSTify toolchain (vbcc / EightThirtyTwo).

```
git clone https://github.com/robinsonb5/DeMiSTify.git ../DeMiSTify
cd ../DeMiSTify && git checkout 4a073448b16446d642b887b9276852259f5efddf && git submodule update --init --recursive
git apply ../c64-chameleon64/patches/demistify-chameleon-c64.patch
cd ../c64-chameleon64 && ln -s ../DeMiSTify DeMiSTify
git submodule update --init --recursive
git -C rtl/mist/mist-modules apply ../../../patches/mist-modules-uci.patch
make BOARDS=chameleon64 firmware init compile
```

Output: `chameleon64/output_files/c64_chameleon64.rbf` - flash with
`chacocmd --flashrbf <slot> c64_chameleon64.rbf`. The SD card needs `C64.ROM` (32 KB: BASIC + KERNAL + 1541 DOS).

## License

GPL, as the original C64 core and DeMiSTify. `chameleon64/chameleon_usb.vhd` is LGPL (Peter Wendrich, fpga_examples).
