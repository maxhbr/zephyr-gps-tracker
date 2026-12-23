# Repository Guidelines

Zephyr-based car tracker for the NXP FRDM-MCXN947. The app records GNSS
position, UTC, speed and fix quality at 1 Hz, writes timestamped samples
to a 7 MiB external NOR journal (8 MiB part), and exports the trip over
USB. Later: a XIAO nRF52840 Meshtastic coprocessor. Read `README.md` for
the goal and `docs/BRAINSTORMING.2.md` for hardware pins, wiring plans,
the record format and the firmware/validation plan.

## Layout

- `app/` — the Zephyr application (`CMakeLists.txt`, `prj.conf`, `src/`,
  `west.yml`). Currently an empty skeleton.
- `app/west.yml` — pins Zephyr (currently **v4.3.0**).
- `flake.nix` — build/flash/fetch-zephyr-sdk nix apps.
- `scripts/` — `build.sh` (sandbox build), `flash.sh` (host),
  `fetch-zephyr-sdk.sh` (one-time SDK assembly), `zephyr-env.sh`
  (shell env for bare shells).
- `docs/` — brainstorming notes (hardware options, wiring, test drive
  plan).
- `_v1/` — submodule pinning the pre-rewrite state. Do not modify.

## Build, flash, debug

Builds run inside the mysbx sandbox; the board is attached to the host,
which the sandbox cannot reach (no USB devices by design).

- `nix run .#build` (or `scripts/build.sh`) — sandbox: west build for
  `frdm_mcxn947/mcxn947/cpu0` into `build/zephyr/zephyr.elf`.
- `nix run .#flash` (or `scripts/flash.sh`) — host: `west flash`, runner
  **pyocd** (over the onboard MCU-Link CMSIS-DAP, factory firmware).
  LinkServer (Zephyr's board default) is NXP-proprietary, not in nixpkgs
  and only distributed through NXP's installer — pyocd replaces it. It
  needs the MCXN947 CMSIS Device Family Pack (`nix run
  .#fetch-mcxn-pack` / `just pack`, one-time) for the `mcxn947` target.
  `FLASH_RUNNER=jlink` (J23 SWD header, J19 short) and
  `FLASH_RUNNER=linkserver` (manual install) are alternatives;
  `scripts/flash.sh --tio` then connects the console
  (J17 USB → `/dev/ttyACM0`, 115200 8N1).
- `nix run .#fetch-zephyr-sdk` — one-time, assembles the Zephyr SDK
  into `~/.local/share/zephyr-sdk/0.17.4` (persisted via state-dirs).
- `nix develop` — dev shell with west, cmake, ninja, clang toolchain.

Environment notes:
- The workspace lives at the repo root (`.west/`, `zephyr/`, `modules/`;
  all git-ignored). `west init -l app && west update` from the repo root
  is the one-time bootstrap.
- A build dir configured somewhere else poisons later builds here (the
  SDK path mismatch). `scripts/build.sh` detects it and does a pristine
  rebuild; `--pristine` forces one.
- CPU1 is not standalone — do not build `frdm_mcxn947/mcxn947/cpu1` for
  this app (see the board docs).
- Internal flash layout (default CPU0 defconfig): an mcuboot boot region
  (80 KiB) plus two image slots (984 KiB each); CPU0 runs from internal
  flash. The onboard NOR is a separate FlexSPI device, disabled by
  default, and is for the journal (via overlay, later) — not booted
  from (no QSPI variant).

## Coding conventions

- C (not C++) for the POC; keep board-specific nodes in overlays, and
  resolve them through aliases.
- Keep the GNSS, motion, tracker state machine, journal, power and
  export modules separate (see docs/BRAINSTORMING.2.md); keep test
  doubles behind a mock transport.
- Bump the Zephyr pin by editing `app/west.yml`, then `west update`.

## First POC (the current milestone)

1. Boot MCXN947 CPU0 and capture raw NMEA — confirm 1 Hz position,
   speed, fix quality and timestamps (Zephyr GNSS sample).
2. Verify flash geometry and partition boundaries; log continuously
   across a sector rotation; interrupt power at different points and
   check sequence continuity on reboot.
3. Add the BMI160, validate orientation, implement thresholds and trip
   boundaries.
4. USB export; check interrupted exports, duplicate handling, journal
   wrap and full storage.

See docs/BRAINSTORMING.2.md "Firmware and validation plan" for details.
