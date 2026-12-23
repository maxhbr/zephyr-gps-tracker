#!/usr/bin/env bash
# Run a command with its full stdout/stderr captured to
# __logs/<timestamp>-<name>.log, AND mirrored live to the terminal.
# The log is terminated with a final "-- END --" line: its presence
# proves the run finished and the log is complete; its absence means
# the log was cut short (crash, kill -9, power loss).
#
#   scripts/log-run.sh <name> <command> [args...]
#
# The name names the log file (e.g. just-build, just-flash-console-10s);
# one log per run, the leading timestamp keeps them ordered and unique.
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

if [[ $# -lt 2 ]]; then
	echo "usage: scripts/log-run.sh <name> <command> [args...]" >&2
	exit 2
fi

NAME="$1"
shift

# repo root: find the checkout by shape (like build.sh), so the log
# lands next to the scripts regardless of the caller's cwd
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
	echo "log-run: cannot find the checkout (looked at \$REPO_ROOT, $(dirname "${BASH_SOURCE[0]}")/.., \$PWD)" >&2
	exit 2
fi

LOG_DIR="$REPO_ROOT/__logs"
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/$(date +%Y%m%d-%H%M%S)-$NAME.log"

echo "==> logging to $LOG"
# tee as a pipe member: the command's stdout/stderr both reach the
# terminal live AND land in the log; tee's own status is transparent
# (pipefail is inherited from the caller's set -e semantics — the
# interesting status is the command's)
set +e
"$@" > >(tee -a "$LOG") 2> >(tee -a "$LOG" >&2)
rc=$?
set -e

# the terminator is appended AFTER the command's exit status is known,
# and even a failed command still gets its END line — an END-terminated
# log means "this run finished", not "this run succeeded" (the rc line
# above carries success)
{
	echo "-- rc=$rc"
	echo "-- END --"
} >>"$LOG"

exit "$rc"
