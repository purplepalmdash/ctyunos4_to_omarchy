#!/usr/bin/env bash
# Online one-click deploy: omarchy (Hyprland) desktop + Simplified Chinese
# input method on a bare CTyunOS 4 x86_64 CLI machine.
#
#   sudo ./deploy.sh                 # full run
#   sudo ./deploy.sh --only 20       # single stage (00,10,20,30,40,50,60)
#   sudo ./deploy.sh --skip 50       # skip a stage
#   sudo ./deploy.sh --require-assets  # abort unless all offline assets are present
#   sudo ./deploy.sh --yes --quiet     # unattended + terse console (full log to file)
#   LOG_FILE=./deploy.log sudo ./deploy.sh --yes --quiet
#   ASSET_STRICT=0 sudo ./deploy.sh  # proceed even if asset checksums mismatch
#   DEPLOY_USER=bob sudo ./deploy.sh # target a different desktop user
#
# Everything is idempotent: re-running repairs/updates in place.
set -euo pipefail
cd "$(dirname "$0")"
source lib/common.sh

STAGES=(00-prereq 10-nix 20-packages 30-tree 40-config 50-chinese 60-verify)
ONLY="" ; SKIP="" ; QUIET=0 ; ASSUME_YES=0
[ -t 0 ] || ASSUME_YES=1   # no stdin (agent/pipe/boot) => unattended by default
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY="${2:?}"; shift 2 ;;
    --skip) SKIP="${2:?}"; shift 2 ;;
    --require-assets) REQUIRE_ASSETS=1; shift ;;
    --yes|-y) ASSUME_YES=1; shift ;;
    --quiet|-q) QUIET=1; shift ;;
    --log) LOG_FILE="${2:?}"; shift 2 ;;
    -h|--help) sed -n "2,10p" "$0"; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

# Reject unknown stage keys up front: an unmatched --only/--skip would
# otherwise silently run nothing and print "finished all requested stages".
for k in "$ONLY" "$SKIP"; do
  case "$k" in
    ""|00|10|20|30|40|50|60) ;;
    *) die "unknown stage '$k' (valid: 00 10 20 30 40 50 60)" ;;
  esac
done

need_root
export ASSUME_YES
export LOG_FILE
if [ "$QUIET" == "1" ] && [ -z "${LOG_FILE:-}" ]; then
  LOG_FILE="$REPO_ROOT/deploy-$(date +%Y%m%d-%H%M%S).log"
fi
log "repo: $REPO_ROOT  target user: $DEPLOY_USER"
[ "$ASSUME_YES" == "1" ] && log "unattended: yes (no interactive prompts will be waited for)"
if [ "$QUIET" == "1" ]; then
  log "quiet mode: full output -> $LOG_FILE (console shows markers + progress only)"
fi
# Asset audit is cheap and decisive; skipped only for the pure-verification stage.
if [ "$ONLY" != "60" ]; then audit_assets; fi

RAN60=0
run_stage() { # run_stage <stage-name>  (quiet mode: child output -> log, heartbeat on console)
  local s="$1" pid rc=0 t0
  if [ "$QUIET" != "1" ]; then bash "stages/$s.sh"; return $?; fi
  bash "stages/$s.sh" >>"$LOG_FILE" 2>&1 &
  pid=$!; t0=$(date +%s)
  while kill -0 "$pid" 2>/dev/null; do
    sleep 30
    kill -0 "$pid" 2>/dev/null || break
    printf '[%s]   ... %s running, %d min so far (watch: tail -f %s)\n' "$(date +%H:%M:%S)" "$s" "$(( ($(date +%s)-t0)/60 ))" "$LOG_FILE"
  done
  wait "$pid"; rc=$?
  if [ "$rc" != "0" ]; then
    log "stage $s FAILED (rc $rc) - last lines:"
    tail -20 "$LOG_FILE" | sed 's/^/    /'
  fi
  return "$rc"
}
for s in "${STAGES[@]}"; do
  key="${s%%-*}"
  if [ -n "$ONLY" ] && [ "$ONLY" != "$key" ]; then continue; fi
  if [ -n "$SKIP" ] && [ "$SKIP" == "$key" ]; then log "== stage $s: SKIPPED"; continue; fi
  log "== stage $s =="
  run_stage "$s"
  if [ "$key" == "60" ]; then RAN60=1; fi
done

# Bring the desktop up immediately after a verified run so the operator is not
# left staring at a text TTY wondering what happens next. nixarchy-desktop.service
# is Type=oneshot with RemainAfterExit: `start` is a no-op when the session is
# already alive, so this never restarts (and never kills) a running session.
if [ "$RAN60" == "1" ]; then
  # In quiet mode the verify stage wrote its PASS/FAIL list to the log only:
  # surface the verdict (and any failures) on the console.
  if [ "$QUIET" == "1" ] && [ -n "${LOG_FILE:-}" ] && [ -f "$LOG_FILE" ]; then
    res="$(grep -a '^RESULT:' "$LOG_FILE" | tail -1)"
    log "verify: ${res:-see $LOG_FILE}"
    if [ -n "$res" ] && ! printf '%s' "$res" | grep -q 'FAIL=0'; then
      grep -a '^FAIL' "$LOG_FILE" | sed 's/^/    /'
    fi
  fi
  # The lock screen authenticates in-process (Quickshell.Services.Pam) as
  # $DEPLOY_USER, and pam_unix reads /etc/shadow through the shadow group
  # (640 root:shadow). Supplementary groups are frozen at exec time, and the
  # user manager is exec'd once per boot - or once per deploy, when stage 10's
  # enable-linger starts it - which happens BEFORE stage 40 adds the shadow
  # group. So a session born during the first deploy lacks shadow, pam_unix
  # cannot read /etc/shadow, and every unlock fails until the next reboot.
  # Compare the live manager's groups against the database and restart
  # manager+session once when stale.
  uid=$(id -u "$DEPLOY_USER")
  spid=$(pgrep -u "$DEPLOY_USER" -x systemd | head -1 || true)
  if [ -n "$spid" ]; then
    live_groups=$(awk -F'\t' '/^Groups:/{print $2}' "/proc/$spid/status" | tr -s ' ' '\n' | sort -n | tr '\n' ' ')
    db_groups=$(id -G "$DEPLOY_USER" | tr -s ' ' '\n' | sort -n | tr '\n' ' ')
    if [ "$live_groups" != "$db_groups" ]; then
      log "kick: user manager groups stale (live=[$live_groups] db=[$db_groups]); restarting user@$uid.service once"
      systemctl restart "user@$uid.service"
      # The old manager may linger in its shutdown grace period (up to 90s)
      # while Hyprland/quickshell ignore SIGTERM; triggering the session in
      # that window would start it inside the dying manager, and it would die
      # with it (leaving a bare TTY). Wait until the manager pid actually
      # changed and the unit is active again before going on.
      for i in $(seq 1 50); do
        npid=$(pgrep -u "$DEPLOY_USER" -x systemd | head -1 || true)
        if [ -n "$npid" ] && [ "$npid" != "$spid" ] && systemctl is-active --quiet "user@$uid.service"; then
          break
        fi
        sleep 2
      done
      log "kick: user manager restarted (pid $spid -> $(pgrep -u "$DEPLOY_USER" -x systemd | head -1 || echo none))"
    else
      log "kick: user manager groups fresh"
    fi
  fi
  # nixarchy-desktop.service is Type=oneshot with RemainAfterExit: once its
  # ExecStart loop has exited 0 (e.g. at boot, or during an earlier deploy
  # stage), `systemctl start` is a no-op and NO session comes up. Re-trigger
  # with `restart` - but only while no Hyprland is running, so a live desktop
  # (and any chromium the operator has open) is never touched.
  log "== kick: bringing the desktop session up (no reboot needed) =="
  if ! pgrep -u "$DEPLOY_USER" -f "[H]yprland" >/dev/null 2>&1; then
    systemctl restart nixarchy-desktop.service || true
    sleep 6
  fi
  if systemctl is-active --quiet nixarchy-desktop.service && pgrep -u "$DEPLOY_USER" -f "[H]yprland" >/dev/null 2>&1; then
    log "kick: nixarchy-desktop.service active; Hyprland session up"
  else
    log "kick: WARNING desktop unit or Hyprland not confirmed; inspect: systemctl status nixarchy-desktop.service; journalctl -t nixarchy-session.sh -n 50"
  fi
  echo
  echo "部署完成，桌面已直接拉起：打开图形控制台（virt-manager 窗口或远程查看器），"
  echo "稍候几秒即见 omarchy 桌面，无需重启、无需登录。"
  echo "Deploy finished: the desktop is starting now - open the graphical console"
  echo "(virt-manager window / remote viewer) and you should see the omarchy"
  echo "desktop in a few seconds. No reboot and no login required."
fi
log "deploy.sh finished all requested stages"