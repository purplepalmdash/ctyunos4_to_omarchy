#!/usr/bin/env bash
# 00-prereq: sanity checks on OS, arch, tools, network, target user.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

ARCH_OS="$(uname -m)"
case "$ARCH_OS" in
  x86_64)  log "arch: x86_64 OK" ;;
  aarch64) log "arch: aarch64 OK" ;;
  *) die "this deployment targets x86_64 or aarch64 (got $ARCH_OS)" ;;
esac

if [ -r /etc/os-release ]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  log "os: ${PRETTY_NAME:-unknown}"
fi

command -v curl >/dev/null || command -v wget >/dev/null || die "need curl or wget for downloads"
command -v tar  >/dev/null || die "need tar"
command -v sudo >/dev/null || die "need sudo"

id "$DEPLOY_USER" >/dev/null 2>&1 || die "target user '$DEPLOY_USER' does not exist (DEPLOY_USER=... to override)"
log "target user: $DEPLOY_USER (uid $(deploy_uid))"

# Groups Hyprland/libinput need on CTyunOS (created when absent).
# audio: /dev/snd/* is root:audio 0660 — without membership wireplumber can
# only create a dummy sink (no sound), even when pipewire is running.
for g in input render video audio; do
  if getent group "$g" >/dev/null; then
    log "group $g: present"
  else
    groupadd "$g" && log "group $g: created"
  fi
  id -nG "$DEPLOY_USER" | grep -qw "$g" || usermod -aG "$g" "$DEPLOY_USER"
done

# Persistent journal: the default volatile storage loses first-deploy logs on
# the first reboot, which made first-boot failures (lock screen, session
# bring-up) undiagnosable after the fact. journald only switches to persistent
# storage if /var/log/journal exists AT ITS START, so create it and restart
# journald once (idempotent: skipped when the dir already exists).
if [ ! -d /var/log/journal ]; then
  mkdir -p /var/log/journal
  systemctl restart systemd-journald
  # journald may keep writing to the volatile side until something forces a
  # flush; without this the persistent dir stays empty until the next flush.
  journalctl --flush >/dev/null 2>&1 || true
  log "journal: persistent storage enabled (/var/log/journal)"
else
  log "journal: persistent storage already enabled"
fi

# Network reachability (warnings only; downloads happen in stage 10/20/30).
for u in https://cache.nixos.org/ https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store/ https://github.com/; do
  if http_ok "$u" 6; then log "net: $u reachable"; else warn "net: $u NOT reachable (downloads may need a proxy)"; fi
done
log "stage 00 OK"