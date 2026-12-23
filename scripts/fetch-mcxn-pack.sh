#!/usr/bin/env bash
# Fetch the NXP MCXN947 CMSIS Device Family Pack (pyocd flash support).
#
# pyocd has no builtin MCXN947 target: the board's board.cmake wires
# `--target=mcxn947`, which only resolves against the CMSIS pack
# (NXP.MCXN947_DFP). The pack is placed next to the Zephyr SDK under
# ~/.local/share/zephyr-sdk/ (a mysbx state dir — persists across
# runs; the host uses the same path through its own home).
#
# LinkServer (Zephyr's default runner for this board) is nonfree,
# not in nixpkgs and only distributed through NXP's installer — pyocd
# with this pack is the FOSS flash path.
#
# Idempotent: skips when the pack is present and its checksum matches.
set -euo pipefail

PACK_URL="https://mcuxpresso.nxp.com/cmsis_pack/repo/NXP.MCXN947_DFP.17.0.0.pack"
# sha256 of NXP.MCXN947_DFP.17.0.0.pack (3959778 bytes)
PACK_SHA256="a597c77a556fb0b71c58197da6655e925939e9b5fff10174bb655523283095de"
PACK_DIR="$HOME/.local/share/zephyr-sdk/mcxn947-dfp"
PACK_FILE="$PACK_DIR/NXP.MCXN947_DFP.17.0.0.pack"

# --help only prints the doc block, so it is answered before the repo
# guard below (this script runs from a store path as a nix app)
case "${1:-}" in
	-h|--help)
		awk '/^#!/ { buf = "" } { buf = buf $0 "\n" } END { printf "%s", buf }' "$0" |
			sed '/^#!/d; s/^# \{0,1\}//' | sed '/^set /,$d'
		exit 0
		;;
esac

if [[ -f "$PACK_FILE" ]] \
		&& [[ "$(sha256sum "$PACK_FILE" | awk '{print $1}')" == "$PACK_SHA256" ]]; then
	echo "mcxn947 pack already fetched: $PACK_FILE"
	exit 0
fi

mkdir -p "$PACK_DIR"
TMP=$(mktemp -d "$PACK_DIR/.stage.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "==> fetching NXP.MCXN947_DFP.17.0.0.pack"
curl -sfL -o "$TMP/pack" "$PACK_URL"

actual=$(sha256sum "$TMP/pack" | awk '{print $1}')
if [[ "$actual" != "$PACK_SHA256" ]]; then
	echo "fetch-mcxn-pack: checksum mismatch for $PACK_URL" >&2
	echo "  expected $PACK_SHA256" >&2
	echo "  got      $actual" >&2
	exit 1
fi

mv "$TMP/pack" "$PACK_FILE"
echo "==> done: $PACK_FILE"
