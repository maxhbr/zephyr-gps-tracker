#!/usr/bin/env bash
# Flash build/zephyr/zephyr.hex to the FRDM-MCXN947 from the HOST.
#
# The mysbx sandbox cannot reach the board (no USB devices in the
# sandbox by design) — run this from the host, where the board is
# attached.
#
# The default runner is Zephyr's linkserver (onboard MCU-Link CMSIS-DAP,
# factory firmware — nothing to install). Alternatives (board.cmake):
# pyocd, jlink (external J-Link on the J23 SWD header, J19 short).
#
#   scripts/flash.sh            # program + verify + reset
#   scripts/flash.sh --tio      # ... then connect the console
#   FLASH_RUNNER=pyocd scripts/flash.sh   # pick another runner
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

# Repo root, the same way build.sh does it — the script may be invoked
# from a store path or the checkout.
repo_root() {
	local cand
	for cand in "${REPO_ROOT:-}" "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)" "$PWD"; do
		if [[ -n "$cand" && -f "$cand/build/zephyr/zephyr.hex" ]]; then
			printf '%s\n' "$cand"
			return 0
		fi
	done
	return 1
}
if ! REPO_ROOT=$(repo_root); then
	echo "flash: missing build/zephyr/zephyr.hex (or checkout) under \$REPO_ROOT, script dir or \$PWD" >&2
	echo "  build first: scripts/build.sh (or nix run .#build)" >&2
	exit 2
fi
cd "$REPO_ROOT" || exit 1

if ! command -v west >/dev/null 2>&1; then
	echo "flash: west not found on the host" >&2
	echo "  install west/Zephyr (or run via nix run .#flash)" >&2
	exit 3
fi

RUNNER="${FLASH_RUNNER:-}"

echo "==> west flash -b frdm_mcxn947/mcxn947/cpu0 [-r $RUNNER]"
if [[ -n "$RUNNER" ]]; then
	west flash -b frdm_mcxn947/mcxn947/cpu0 -d build -r "$RUNNER"
else
	west flash -b frdm_mcxn947/mcxn947/cpu0 -d build
fi

echo "==> done."

if [[ "$TIO" == 1 ]]; then
	if ! command -v tio >/dev/null 2>&1; then
		echo "flash: tio not found (nix run .#flash provides it)" >&2
		exit 4
	fi
	echo "==> tio /dev/ttyACM0 (115200 8N1; quit: ctrl-t q)"
	exec tio /dev/ttyACM0
fi

echo "    console: J17 USB cable → tio /dev/ttyACM0 (115200 8N1)"
