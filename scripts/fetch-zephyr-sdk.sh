#!/usr/bin/env bash
# Assemble the Zephyr SDK 0.17.4 inside the mysbx-embedded sandbox.
# Needed by every board target in this project (FRDM-MCXN947:
# arm-zephyr-eabi).
#
# The full SDK bundle is ~1.9 GiB with every toolchain; we need only
# ARM (MCX-N947, Cortex-M33) plus host tools. The release ships split artifacts:
#   - zephyr-sdk-<ver>_linux-x86_64_minimal.tar.xz  (cmake glue, ~70 MiB)
#   - toolchain_linux-x86_64_arm-zephyr-eabi.tar.xz (~210 MiB)
#   - hosttools_linux-x86_64.tar.xz (~71 MiB, installs via self-extracting
#     script; needs `xz` and `file`)
#
# The prebuilt binaries are glibc-linked and request
# /lib64/ld-linux-x86-64.so.2, which does not exist in the sandbox
# (bwrap private /dev, no FHS). We patchelf every ELF binary's
# interpreter and rpath onto the nix glibc instead.
#
# The assembly is atomic: everything is built in a temp dir and only
# moved into $SDK_DIR (guarded by a completion marker) when complete,
# so an interrupted run can never leave a half-assembled SDK that
# later runs treat as "already assembled".
#
# Idempotent: skips what is already assembled (marker file present).
set -euo pipefail

SDK_VER=0.17.4
SDK_DIR="$HOME/.local/share/zephyr-sdk/$SDK_VER"
MARKER="$SDK_DIR/.complete"
BASE_URL="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v$SDK_VER"

if [[ -f "$MARKER" && -x "$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ]]; then
  echo "zephyr-sdk $SDK_VER already assembled at $SDK_DIR"
  exit 0
fi

# tools not in the profile; select the wanted output explicitly via the
# ^bin / ^out installable syntax instead of guessing from multi-output
# prints (nix build prints every output, one per line)
XZBIN="$(nix build --no-link --print-out-paths 'nixpkgs#xz^bin' | head -1)/bin"
FILEBIN="$(nix build --no-link --print-out-paths 'nixpkgs#file^out' | head -1)/bin"
PATCHELF="$(nix eval --raw nixpkgs#patchelf.out)/bin/patchelf"
GLIBC="$(nix eval --raw nixpkgs#glibc.out)"
mkdir -p "$HOME/.local/share/zephyr-sdk"
# stage next to the destination so the final move is a same-filesystem
# rename (an mv across filesystems silently degrades to a copy)
TMP=$(mktemp -d "$HOME/.local/share/zephyr-sdk/.stage.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "==> fetching SDK components (minimal + arm + hosttools)"
# -f: fail on HTTP errors instead of saving the error page as a tarball;
# statuses are collected per-job (`wait $pid`), a plain `wait` would only
# report the last job's status.
pids=()
curl -sfL -o "$TMP/minimal.tar.xz"   "$BASE_URL/zephyr-sdk-$SDK_VER"_linux-x86_64_minimal.tar.xz & pids+=($!)
curl -sfL -o "$TMP/arm.tar.xz"       "$BASE_URL/toolchain_linux-x86_64_arm-zephyr-eabi.tar.xz" & pids+=($!)
curl -sfL -o "$TMP/hosttools.tar.xz" "$BASE_URL/hosttools_linux-x86_64.tar.xz" & pids+=($!)
# the release publishes a combined sha256.sum; fetch it too and verify
# each tarball against it before extraction (supply-chain check for a
# fetch-and-execute installer)
curl -sfL -o "$TMP/sha256.sum"       "$BASE_URL/sha256.sum" & pids+=($!)
for pid in "${pids[@]}"; do
  wait "$pid" || { echo "fetch-zephyr-sdk: download failed (pid $pid)" >&2; exit 1; }
done

echo "==> verifying checksums"
# downloads are saved under short local names; check_one maps them to
# their upstream tarball names for the sha256.sum lookup
check_one() {
  local local_name=$1 upstream_name=$2 expected actual
  expected=$(grep -F "  $upstream_name" "$TMP/sha256.sum" | head -1 | awk '{print $1}')
  if [[ -z "$expected" ]]; then
    echo "fetch-zephyr-sdk: no checksum for $upstream_name in sha256.sum" >&2
    return 1
  fi
  actual=$(sha256sum "$TMP/$local_name" | awk '{print $1}')
  if [[ "$actual" != "$expected" ]]; then
    echo "fetch-zephyr-sdk: checksum mismatch for $upstream_name" >&2
    return 1
  fi
}
check_one minimal.tar.xz "zephyr-sdk-${SDK_VER}_linux-x86_64_minimal.tar.xz"
check_one arm.tar.xz "toolchain_linux-x86_64_arm-zephyr-eabi.tar.xz"
check_one hosttools.tar.xz "hosttools_linux-x86_64.tar.xz"

echo "==> extracting"
PATH="$XZBIN:$PATH" tar -xf "$TMP/minimal.tar.xz" -C "$TMP"
PATH="$XZBIN:$PATH" tar -xf "$TMP/arm.tar.xz" -C "$TMP"
PATH="$XZBIN:$PATH" tar -xf "$TMP/hosttools.tar.xz" -C "$TMP"

# assemble everything inside the temp dir first; only a complete SDK is
# moved into place below
STAGE="$TMP/stage"
mkdir -p "$STAGE"
mv "$TMP/zephyr-sdk-$SDK_VER"/* "$STAGE"/
mv "$TMP/arm-zephyr-eabi" "$STAGE"/

# hosttools: self-extracting installer; the .sh extracted from
# hosttools.tar.xz is run directly (same content). stdin is /dev/null
# because the installer prompts despite -y when stdin is a pipe.
PATH="$FILEBIN:$XZBIN:$PATH" sh "$TMP/zephyr-sdk-x86_64-hosttools-standalone-0.10.sh" -y -d "$STAGE" </dev/null

echo "==> patchelfing ELF binaries (sandbox has no /lib64)"
# Set the interpreter only where the ELF has one (detected via
# --print-interpreter); the rpath is set on everything. Static ELFs
# with nothing dynamic to patch are skipped, hard failures are counted.
patch_one() {
  local f=$1 interp=""
  if "$PATCHELF" --print-interpreter "$f" >/dev/null 2>&1; then
    interp="--set-interpreter $GLIBC/lib/ld-linux-x86-64.so.2"
  elif [[ $("$PATCHELF" --print-needed "$f" 2>/dev/null | wc -l) -eq 0 ]]; then
    return 0
  fi
  # word-splitting of $interp is deliberate: it must expand to two
  # words, or zero when empty
  "$PATCHELF" $interp --set-rpath "$GLIBC/lib" "$f" >/dev/null 2>&1
}
failures=0
find "$STAGE" \( -type f -perm -u+x -o -type f -name '*.so*' \) -print0 >"$TMP/files0"
while IFS= read -r -d '' f; do
  if head -c4 "$f" 2>/dev/null | od -An -tx1 | grep -q '7f 45 4c 46'; then
    if ! patch_one "$f"; then
      echo "fetch-zephyr-sdk: patchelf failed on $f" >&2
      failures=$((failures + 1))
    fi
  fi
done <"$TMP/files0"
if [[ $failures -gt 0 ]]; then
  echo "fetch-zephyr-sdk: $failures ELF binaries failed to patchelf" >&2
  exit 1
fi

# record the glibc the SDK is pinned to (a nixpkgs bump + GC of the old
# glibc breaks the already-patched binaries; zephyr-env.sh checks this)
echo "$GLIBC" >"$STAGE/.glibc-pin"

echo "==> moving into place: $SDK_DIR"
# swap instead of rm-then-mv to keep the window without an SDK minimal
rm -rf "$SDK_DIR.old"
if [[ -d "$SDK_DIR" ]]; then
  mv "$SDK_DIR" "$SDK_DIR.old"
fi
mv "$STAGE" "$SDK_DIR"
rm -rf "$SDK_DIR.old"

# only mark complete after the smoke test passes
"$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" --version >/dev/null
touch "$MARKER"

echo "==> done: $SDK_DIR"
"$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" --version | head -1
