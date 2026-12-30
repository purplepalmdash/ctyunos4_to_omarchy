#!/usr/bin/env bash
# install.sh - one-shot, SILENT installer: bare CTyunOS 4 -> omarchy desktop.
#
#   sudo bash install.sh                    # unattended + quiet: the console shows
#                                           # only stage markers, warnings and a
#                                           # heartbeat; the full transcript goes to
#                                           # install-<timestamp>.log next to this file
#   sudo bash install.sh --verbose           # stream everything to the console too
#   sudo bash install.sh --log /tmp/d.log    # choose the transcript path
#   sudo bash install.sh --require-assets    # also pass through any deploy.sh flag
#
# It is the same engine as ./deploy.sh (stages 00..60 + desktop kick); this
# wrapper only fixes the defaults a machine or an AI agent wants: no prompts,
# quiet console, a transcript file, and a final verdict block.
# Re-runnable: it repairs / updates in place (idempotent stages).
#
# Undo everything with:  sudo ./revert_to_ctyunos.sh --yes
set -uo pipefail
cd "$(dirname "$0")"

VERBOSE=0; LOG=""; ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --verbose|-v) VERBOSE=1; shift ;;
    --log) LOG="${2:?}"; shift 2 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

[ "$(id -u)" -eq 0 ] || { echo "must run as root:  sudo bash install.sh" >&2; exit 1; }

if [ "$VERBOSE" != 1 ]; then
  LOG="${LOG:-install-$(date +%Y%m%d-%H%M%S).log}"
  case "$LOG" in /*) ;; *) LOG="$PWD/$LOG" ;; esac
  echo "==> omarchy desktop install: unattended, quiet. transcript -> $LOG"
  echo "==> watch progress with:  tail -f $LOG"
  t0=$(date +%s)
  LOG_FILE="$LOG" bash deploy.sh --yes --quiet "${ARGS[@]}"
  rc=$?
  mins=$(( ($(date +%s) - t0) / 60 ))
  echo
  verdict="$(grep -a '^RESULT:' "$LOG" 2>/dev/null | tail -1)"
  if [ "$rc" -eq 0 ] && { [ -z "$verdict" ] || printf '%s' "$verdict" | grep -q 'FAIL=0'; }; then
    echo "==> DONE in ${mins} min  ${verdict:-RESULT not found in log}"
    echo "    desktop : already starting - look at the machine's console (tty1)"
    nchk=$(grep -c '^chk ' stages/60-verify.sh 2>/dev/null || true)
    echo "    verify  : sudo ./deploy.sh --only 60     (expect PASS=${nchk:-?} FAIL=0)"
    echo "    audio   : wpctl status / systemctl --user is-active pipewire.service"
    echo "    revert  : sudo ./revert_to_ctyunos.sh --yes"
    echo "    log     : $LOG"
  else
    echo "==> FAILED (exit $rc) after ${mins} min  ${verdict:-}"
    echo "    failing checks / last 25 lines of $LOG:"
    { grep -a '^FAIL' "$LOG" 2>/dev/null | head -20; tail -25 "$LOG"; } | sed 's/^/      /'
  fi
  exit "$rc"
else
  echo "==> omarchy desktop install: unattended, verbose (everything on the console)"
  t0=$(date +%s)
  bash deploy.sh --yes "${ARGS[@]}"
  rc=$?
  echo "==> finished in $(( ($(date +%s) - t0) / 60 )) min (exit $rc)"
  exit "$rc"
fi
