#!/usr/bin/env bash
# Attach to the FRDM-MCXN947 serial console for a bounded time, then
# detach automatically — the hands-free variant of tio: no need to
# remember the quit key (ctrl-t q). Intended for the HOST (the mysbx
# sandbox has no serial devices by design).
#
# Console: J17 USB cable → /dev/ttyACM0-ish, 115200 8N1.
#
#   scripts/attach.sh                  # 60 s on /dev/ttyACM0
#   scripts/attach.sh 10               # 10 s
#   scripts/attach.sh 10 /dev/ttyACM1  # 10 s on another device
#
# Detaching early is still ctrl-t q. The timer sends the wrapper a
# SIGTERM, which is forwarded to tio — it restores the terminal state
# cleanly.
#
# tio refuses to print device output when its stdin is not a real TTY
# ("Non-interactive mode enabled" — and at EOF it exits instantly,
# which is exactly what a just recipe's stdin looks like). So tio runs
# with a fresh, held-open pty on stdin: interactive behavior, no
# terminal required from the caller. stdout passes through unchanged.
#
# Exit codes: 0 ok (timer or operator detach), 2 usage, 3 tio missing,
# 4 device missing, otherwise tio's own exit status.
set -euo pipefail

# --help only prints the doc block, so it is answered before the
# argument checks below
case "${1:-}" in
	-h|--help)
		awk '/^#!/ { buf = "" } { buf = buf $0 "\n" } END { printf "%s", buf }' "$0" |
			sed '/^#!/d; s/^# \{0,1\}//' | sed '/^set /,$d'
		exit 0
		;;
esac

DUR="${1:-60}"
DEV="${2:-/dev/ttyACM0}"
[[ -z "$DUR" ]] && DUR=60
[[ -z "$DEV" ]] && DEV=/dev/ttyACM0

usage() {
	echo "usage: scripts/attach.sh [seconds (60)] [device (/dev/ttyACM0)]" >&2
	exit 2
}

[[ "$DUR" =~ ^[1-9][0-9]*$ ]] || usage
case "$DEV" in
	/dev/*) ;;
	*) usage ;;
esac

if ! command -v tio >/dev/null 2>&1; then
	echo "attach: tio not found on the host" >&2
	echo "  nixpkgs has it (nix run .#flash ships tio too)" >&2
	exit 3
fi

if [[ ! -e "$DEV" ]]; then
	echo "attach: $DEV not found — connect the J17 USB cable" >&2
	echo "  (enumerated devices: $(ls /dev/ttyACM* 2>/dev/null | tr '\n' ' ' || echo none))" >&2
	exit 4
fi

echo "==> tio $DEV (115200 8N1) for ${DUR}s (quit early: ctrl-t q)"
# not under -e: the timer expiry (rc 124) is the success path here, and
# tio's own exit status must be inspected rather than abort on it.
# The heredoc feeds python3 the program; tio's stdin is the pty the
# program allocates (see header).
set +e
timeout --signal=TERM "$DUR" python3 - tio -b 115200 "$DEV" <<'PYEOF'
import os, pty, signal, sys

# run sys.argv[1:] with a fresh, held-open pty on stdin: for tools
# (tio) that drop device output when stdin is not a TTY
master, slave = pty.openpty()
pid = os.fork()
if pid == 0:
    os.setsid()
    os.dup2(slave, 0)
    os.close(master)
    os.close(slave)
    os.execvp(sys.argv[1], sys.argv[1:])
os.close(slave)

def fwd(sig, _):
    try:
        os.kill(pid, sig)
    except ProcessLookupError:
        pass
signal.signal(signal.SIGTERM, fwd)
signal.signal(signal.SIGINT, fwd)

_, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status))
PYEOF
rc=$?
set -e

case "$rc" in
	0)   echo "==> detached (operator quit)" ;;
	124) echo "==> detached after ${DUR}s" ;;
	*)   echo "attach: tio exited with $rc" >&2; exit "$rc" ;;
esac
