# Entry points for the zephyr-gps-tracker bench. The scripts under
# scripts/ own the logic; these recipes only dispatch to them (and to
# the nix apps, which wrap the same scripts). Builds run sandbox-side,
# flashing runs host-side — see README.md "Development environment".

default:
    @just --list

# Bootstrap the Zephyr SDK (one-time, ~350 MB download)
sdk:
    ./scripts/fetch-zephyr-sdk.sh

# Fetch the MCXN947 CMSIS Device Family Pack (one-time, ~4 MB; pyocd
# needs it for the flash target)
pack:
    ./scripts/fetch-mcxn-pack.sh

# Build the app (frdm_mcxn947/mcxn947/cpu0) into build/zephyr/zephyr.elf
build *args:
    ./scripts/build.sh {{ args }}

# Force a clean configure
pristine:
    ./scripts/build.sh --pristine

# Flash the FRDM-MCXN947 from the host (pyocd over the onboard MCU-Link
# CMSIS-DAP probe; needs the CMSIS pack from `just pack`)
flash *args:
    ./scripts/flash.sh {{ args }}

# Host-side: flash, then connect the serial console (tio)
flash-console:
    ./scripts/flash.sh --tio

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
