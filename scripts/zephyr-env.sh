# Build environment for Zephyr inside the mysbx-embedded sandbox.
#
# Sources this file: . ./scripts/zephyr-env.sh
#
# The sandbox profile ships `west` as a standalone app, while Zephyr's
# cmake runs *the python that west runs under* (WEST_PYTHON=sys.executable)
# and requires that python to import west, elftools, jsonschema and co.
# We satisfy that by putting the flake's pythonEnv on PATH
# (nix build .#python-env), which is the same python the flake's build
# app uses. The path is memoized under the SDK dir.
#
# Resolution is skipped entirely when the current python3 already imports
# west (the nix run / devShell path, which builds its own pythonEnv).
#
# The Zephyr SDK is fetched into ~/.local/share/zephyr-sdk (assemble
# with scripts/fetch-zephyr-sdk.sh). Its prebuilt binaries are glibc-
# linked against /lib64/ld-linux-x86-64.so.2, which does not exist in
# the sandbox; fetch-zephyr-sdk.sh patchelfs the interpreter and rpath
# onto every ELF binary to the nix glibc. The glibc store path used at
# assembly time is recorded in .glibc-pin and checked below: the pin is
# an unrooted nix build path, so a nixpkgs bump plus garbage collection
# can delete it and break the already-patched binaries.
#
# ninja is not in the profile either; add its store path to PATH here
# (skipped when ninja is already on PATH).

SDK_DIR="$HOME/.local/share/zephyr-sdk/0.17.4"
MEMO="$SDK_DIR/.python-env"

if [[ -f "$SDK_DIR/.glibc-pin" ]] \
	&& [[ ! -e "$(cat "$SDK_DIR/.glibc-pin")/lib/ld-linux-x86-64.so.2" ]]; then
	echo "zephyr-env: the SDK's pinned glibc ($(cat "$SDK_DIR/.glibc-pin")) is gone" >&2
	echo "  (collected by nix GC?); re-run scripts/fetch-zephyr-sdk.sh" >&2
	return 1 2>/dev/null || exit 1
fi

if [[ -z "${PY_ENV_ON_PATH:-}" ]] && ! python3 -c 'import west' >/dev/null 2>&1; then
	if [[ -f "$MEMO" ]] && [[ -x "$(cat "$MEMO")/bin/python3" ]]; then
		PY_ENV="$(cat "$MEMO")"
	else
		PY_ENV="$(nix build --no-link --print-out-paths .#python-env 2>/dev/null)"
		if [[ -n "$PY_ENV" && -x "$PY_ENV/bin/python3" ]]; then
			mkdir -p "$SDK_DIR"
			echo "$PY_ENV" >"$MEMO"
		else
			echo "zephyr-env: could not resolve .#python-env (nix build failed?)" >&2
			PY_ENV=""
		fi
	fi
	if [[ -n "$PY_ENV" ]]; then
		export PATH="$PY_ENV/bin:$PATH"
		PY_ENV_ON_PATH=1
		echo "zephyr-env: pythonEnv=$PY_ENV"
	fi
fi

# the Zephyr SDK (assembled by fetch-zephyr-sdk.sh)
export ZEPHYR_SDK_INSTALL_DIR="$SDK_DIR"
export ZEPHYR_TOOLCHAIN_VARIANT=zephyr

# host tools: SDK sysroots + ninja (skip the nix lookup when ninja is
# already on PATH, e.g. inside the flake's build env)
export PATH="$ZEPHYR_SDK_INSTALL_DIR/sysroots/x86_64-pokysdk-linux/usr/bin:$PATH"
if ! command -v ninja >/dev/null 2>&1; then
	NINJA_PATH="$(nix build --no-link --print-out-paths nixpkgs#ninja 2>/dev/null | head -1)"
	[[ -n "$NINJA_PATH" ]] && export PATH="$NINJA_PATH/bin:$PATH"
fi

echo "zephyr-env: SDK=$ZEPHYR_SDK_INSTALL_DIR  (west build -b frdm_mcxn947/mcxn947/cpu0 -s app)"
