# zephyr-gps-tracker

## Goal

Build a Zephyr-based car tracker that records position, UTC time, speed, and fix quality once per second while the car is moving above a configurable speed threshold. Store the trip locally so the full track can be recovered even if the car never connects to home Wi-Fi or reaches a Meshtastic node. Optionally record acceleration minima and maxima for each second.

## First prototype

Use the NXP FRDM-MCXN947 (CPU0, running from internal flash) as the main board with a MikroE GNSS 7 Click receiver and a GY-BMI160 accelerometer. It reads the GNSS receiver, decides when to record, and writes timestamped samples to the separate 8 MiB NOR flash journal. The first milestone is to take a drive with the radios off, survive restarts and power loss, and export the trip over USB.

A 7 MiB journal holds about 64 driving hours at 1 Hz, roughly a month of two-hour daily drives. Plan to export well before a month has passed. If months can pass between downloads, use the NXP FRDM-RW612 or STM32U585 instead.

Later, a XIAO nRF52840 with Wio-SX1262 can act as a Meshtastic coprocessor once local recording survives resets and power loss. The local recording rate stays independent of how often the radio can send.

See the [first](docs/BRAINSTORMING.md) and [second](docs/BRAINSTORMING.2.md) brainstorming notes for hardware options, wiring plans, the proposed record format, open questions, and the test drive plan.

## Development environment

Zephyr **v4.3.0** (pinned in `app/west.yml`) on the FRDM-MCXN947, built
in the mysbx sandbox. The board is attached to the host; the sandbox has
no USB devices by design, so builds run sandbox-side and flashing runs
host-side.

```bash
# one-time in the sandbox: assemble the Zephyr SDK (~350 MB); the
# MCXN947 CMSIS pack for the pyocd flash runner is fetched by
# `just flash` automatically (also available standalone: `just pack`)
just sdk

# one-time: fetch the Zephyr workspace (west init -l app && west update)

# build (default app target: frdm_mcxn947/mcxn947/cpu0)
just build                 # or: scripts/build.sh

# flash from the host — ensures the CMSIS pack is fetched and the
# app is built first (both steps skip when already done)
just flash                 # or: scripts/flash.sh

# bounded console capture (60 s, then detaches; extra args override —
# duration first, then device)
just attach-60s             # or: scripts/attach.sh 10 /dev/ttyACM1

# the full hands-free bench loop: flash, then capture the console
# bounded and detach automatically
just flash-console-60s      # or: just flash-console-10s
```

Every `just build` / `just flash` / `flash-console-*` / `attach-*` run
mirrors its full stdout/stderr into `__logs/<timestamp>-<recipe>.log`
(git-ignored) — the terminal output stays live, the log is the durable
record of what the toolchain, pyocd and the board printed. Each log ends
with `-- END --`: a log without that line was cut short (crash, kill,
power loss), a log with it is complete; the `-- rc=N` line above it
carries the command's exit status.

The same scripts are available as `nix run .#build` / `.#flash` /
`.#fetch-zephyr-sdk` / `.#fetch-mcxn-pack` / `.#attach`; `.#flash -- --tio`
connects the console afterwards (J17 USB cable → `/dev/ttyACM0`, 115200 8N1).

The flash runner is **pyocd** (already in the embedded dev-env toolset):
Zephyr's board default linkserver is NXP-proprietary, not in nixpkgs and
only distributed through NXP's installer. pyocd drives the onboard
MCU-Link CMSIS-DAP probe with the factory firmware and resolves the
`mcxn947` target from the CMSIS pack that `just pack` fetches.
`FLASH_RUNNER=jlink` (external J-Link on the J23 SWD header) and
`FLASH_RUNNER=linkserver` (when installed manually) remain available.

The app is currently empty — `app/src/main.c` boots, logs a line, and
sleeps. The first POC (boot CPU0, capture raw NMEA, then log to the NOR
journal and export over USB) builds on this skeleton; see
[docs/BRAINSTORMING.2.md](docs/BRAINSTORMING.2.md) for the steps.
