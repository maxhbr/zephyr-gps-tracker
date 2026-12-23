# Entry points for the zephyr-gps-tracker bench. The scripts under
# scripts/ own the logic; these recipes only dispatch to them (and to
# the nix apps, which wrap the same scripts). Builds run sandbox-side,
# flashing runs host-side — see README.md "Development environment".
#
# Interesting recipes (build, flash, the flash-console-* and attach-*
# loops) log their full stdout/stderr to __logs/<timestamp>-<recipe>.log
# via scripts/log-run.sh, so a bench run leaves a durable record of what
# happened — including what pyocd and the board printed. Every log ends
# with a final "-- END --" line: a log without it was cut short (crash,
# kill -9, power loss), one with it is complete.

default:
    @just --list

# Bootstrap the Zephyr SDK (one-time, ~350 MB download)
sdk:
    ./scripts/fetch-zephyr-sdk.sh

# Fetch the MCXN947 CMSIS Device Family Pack (pyocd needs it for the
# flash target). The pack lives in ~/.local/share/zephyr-sdk/mcxn947-dfp/,
# next to the SDK: a mysbx-persisted state dir inside the sandbox, a
# plain XDG data dir on the host — the same $HOME-relative path in
# both, so sandbox and host share nothing but agree on the location.
# Idempotent (checksum-verified skip), so flash depends on it cheaply.
pack:
    ./scripts/fetch-mcxn-pack.sh

# Build the app (frdm_mcxn947/mcxn947/cpu0) into build/zephyr/zephyr.elf
build *args:
    ./scripts/log-run.sh just-build ./scripts/build.sh {{ args }}

# Force a clean configure
pristine:
    ./scripts/log-run.sh just-pristine ./scripts/build.sh --pristine

# Flash the FRDM-MCXN947 from the host (pyocd over the onboard MCU-Link
# CMSIS-DAP probe). Ensures the CMSIS pack is fetched and the app is
# built first — both dependencies are idempotent/incremental, so they
# cost ~nothing when already done and only do work when necessary.
flash *args: pack build
    ./scripts/log-run.sh just-flash ./scripts/flash.sh {{ args }}

# Host-side: flash (with the same pack/build prerequisites), then
# connect the serial console (tio, interactive — quit: ctrl-t q)
flash-console: pack build
    ./scripts/flash.sh --tio

# Host-side: flash, then capture the console for a bounded time and
# detach automatically — the full hands-free bench loop. Extra args
# (device) forward to attach.sh.
flash-console-60s *args: pack build
    ./scripts/flash.sh
    ./scripts/log-run.sh just-flash-console-60s ./scripts/attach.sh 60 {{ args }}

flash-console-10s *args: pack build
    ./scripts/flash.sh
    ./scripts/log-run.sh just-flash-console-10s ./scripts/attach.sh 10 {{ args }}

# Host-side: attach to the serial console for a bounded time, then
# detach automatically. `attach-60s` is the default look (extra arg:
# device), `attach-10s` the quick check — both forward any further
# args (duration first, then device) to the script.
attach-60s *args:
    ./scripts/log-run.sh just-attach-60s ./scripts/attach.sh 60 {{ args }}

attach-10s *args:
    ./scripts/log-run.sh just-attach-10s ./scripts/attach.sh 10 {{ args }}

# Fetch the Zephyr workspace (one-time; idempotent when already initialized)
west-update:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -d .west ]; then
        west init -l app
    fi
    west update

# Print the shell environment west/cmake need (source: eval "$(just env)")
env:
    @echo 'source scripts/zephyr-env.sh'

# Alias for `just build` used most often
run *args: build
    @echo "built; flash from the host with: just flash"
