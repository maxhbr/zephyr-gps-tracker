#!/usr/bin/env bash
# Flash the built image (build/zephyr/zephyr.elf) to the FRDM-MCXN947
# from the HOST. west reads board and runner configuration from the
# build directory's runners.yaml — no -b here.
#
# The mysbx sandbox cannot reach the board (no USB devices in the
# sandbox by design) — run this from the host, where the board is
# attached.
#
# The default runner is pyocd over the onboard MCU-Link CMSIS-DAP
# probe (factory firmware — nothing to install). Zephyr's board
# default linkserver is deliberately NOT used: it is NXP-proprietary,
# not in nixpkgs and only distributed through NXP's installer.
# pyocd needs the MCXN947 CMSIS Device Family Pack for the
# `--target=mcxn947` the board wires up; fetch it once with
# scripts/fetch-mcxn-pack.sh (the flash path below points pyocd at it
# via -O, west's pyocd runner passes tool_opt after --target).
#
#   scripts/flash.sh            # program + verify + reset (pyocd)
#   scripts/flash.sh --tio      # ... then connect the console
#   FLASH_RUNNER=jlink scripts/flash.sh   # external J-Link (J23 SWD
#                                # header, J19 short) — linkserver also
#                                # still works when installed manually
#   nix run .#flash             # same, via the nix app
#
# Console: J17 USB cable → /dev/ttyACM0-ish (minicom / tio), 115200 8N1.
set -euo pipefail

# --help only prints the doc block, so it is answered before the repo
# guard below (this script runs from a store path as a nix app)
case "${1:-}" in
	-h|--help)
		awk '/^#!/ { buf = "" } { buf = buf $0 "\n" } END { printf "%s", buf }' "$0" |
			sed '/^#!/d; s/^# \{0,1\}//' | sed '/^set /,$d'
		exit 0
		;;
esac

TIO=0
for arg in "$@"; do
	case "$arg" in
		--tio) TIO=1 ;;
		*) echo "flash: unknown argument: $arg (expected: [--tio])" >&2; exit 2 ;;
	esac
done

# Repo root, the same way build.sh does it — find the checkout by
# shape, then require the built image separately (a checkout without a
# build is a different problem than no checkout at all).
repo_root() {
	local cand
	for cand in "${REPO_ROOT:-}" "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)" "$PWD"; do
		if [[ -n "$cand" && -d "$cand/app" && -d "$cand/scripts" ]]; then
			printf '%s\n' "$cand"
			return 0
		fi
	done
	return 1
}
if ! REPO_ROOT=$(repo_root); then
	echo "flash: cannot find the checkout (looked at \$REPO_ROOT, $(dirname "${BASH_SOURCE[0]}")/.., \$PWD)" >&2
	echo "  run this from the repository root, or set REPO_ROOT" >&2
	exit 2
fi
cd "$REPO_ROOT" || exit 1

# runners.yaml is what west genuinely needs (it names the image file);
# the elf check is the sanity proxy for a completed build.
if [[ ! -f build/zephyr/runners.yaml || ! -f build/zephyr/zephyr.elf ]]; then
	echo "flash: no built image (build/zephyr/runners.yaml or zephyr.elf missing) in $REPO_ROOT" >&2
	echo "  build first: scripts/build.sh (or nix run .#build)" >&2
	exit 2
fi

if ! command -v west >/dev/null 2>&1; then
	echo "flash: west not found on the host" >&2
	echo "  install west/Zephyr (or run via nix run .#flash)" >&2
	exit 3
fi

# `west flash` takes no -b: the board and runner args are recorded by the
# build in build/CMakeCache.txt and build/zephyr/runners.yaml.
#
# Default runner: pyocd (see header). FLASH_RUNNER overrides it; with
# the default, the MCXN947 CMSIS pack is injected via west's pyocd
# runner tool_opt (-O): the runner appends it after --target, where
# pyocd accepts --pack.
PACK_FILE="$HOME/.local/share/zephyr-sdk/mcxn947-dfp/NXP.MCXN947_DFP.17.0.0.pack"
RUNNER="${FLASH_RUNNER:-}"

if [[ -n "$RUNNER" ]]; then
	echo "==> west flash -d build -r $RUNNER"
	west flash -d build -r "$RUNNER"
elif command -v pyocd >/dev/null 2>&1; then
	if [[ ! -f "$PACK_FILE" ]]; then
		echo "flash: MCXN947 CMSIS pack missing ($PACK_FILE)" >&2
		echo "  fetch it once with: scripts/fetch-mcxn-pack.sh" >&2
		exit 3
	fi
	echo "==> west flash -d build -r pyocd (CMSIS pack: $PACK_FILE)"
	west flash -d build -r pyocd "-O--pack=$PACK_FILE"
else
	echo "flash: pyocd not found on the host" >&2
	echo "  install pyocd (nixpkgs has it), or set FLASH_RUNNER to another runner" >&2
	exit 3
fi

echo "==> done."

if [[ "$TIO" == 1 ]]; then
	if ! command -v tio >/dev/null 2>&1; then
		echo "flash: tio not found (nix run .#flash provides it)" >&2
		exit 4
	fi
	# the console enumerates as the first free ttyACM device, which is
	# usually ttyACM0 but not guaranteed
	TTY=""
	for d in /dev/ttyACM*; do
		[[ -e "$d" ]] && { TTY="$d"; break; }
	done
	if [[ -z "$TTY" ]]; then
		echo "flash: no /dev/ttyACM* device found — connect the J17 USB cable" >&2
		exit 5
	fi
	echo "==> tio $TTY (115200 8N1; quit: ctrl-t q)"
	exec tio "$TTY"
fi

echo "    console: J17 USB cable → tio /dev/ttyACM0 (115200 8N1)"
