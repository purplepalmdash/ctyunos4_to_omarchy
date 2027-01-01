#!/usr/bin/env bash
# revert_to_ctyunos.sh - the exact inverse of deploy.sh.
#
# Removes everything the online deployment created and brings the machine
# back to a bare CTyunOS 4 command-line login:
#   1. the installed desktop tree (/opt/omarchy, /opt/nixpkgs-src)
#   2. every activated service (system + user units: desktop, audio, fcitx5,
#      polkit drop-ins, PAM lock service, chkpwd wrapper)
#   3. the installed software (the target user's nix profile)
#   4. Nix itself (/nix, nix-daemon, nixbld users) unless --keep-nix
#   5. the graphical autostart, so the next boot lands on the getty login
#
# Usage:
#   sudo ./revert_to_ctyunos.sh            # interactive confirmation
#   sudo ./revert_to_ctyunos.sh --yes      # non-interactive
#   sudo ./revert_to_ctyunos.sh --keep-nix # keep /nix + nix-daemon, remove rest
#   DEPLOY_USER=bob sudo ./revert_to_ctyunos.sh --yes
#
# Idempotent: every step tolerates missing artifacts, so it is safe to run
# twice or on a partially reverted machine.
#
# Deliberately NOT touched (system identity / logging):
#   - GRUB, kernel, OS identity, user password
#   - persistent journal (/var/log/journal): plain system logging, harmless
#   - group definitions (input/render/video/shadow): only the user's
#     membership is removed; /etc/shadow ownership+mode are left alone to
#     avoid breaking native PAM on a guess
set -uo pipefail
source "$(dirname "$0")/lib/common.sh"
REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"

YES=0; KEEP_NIX=0
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) YES=1; shift ;;
    --keep-nix) KEEP_NIX=1; shift ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done
need_root

HOME_U="/home/$DEPLOY_USER"
UID_N="$(deploy_uid)"
UD="$HOME_U/.config/systemd/user"

if [ "$YES" -eq 0 ]; then
  printf 'About to revert this machine to a bare CTyunOS command-line box.\n'
  printf 'Will remove: /opt/omarchy /opt/nixpkgs-src, nixarchy+audio+fcitx5 units,\n'
  printf 'PAM lock service, polkit rules, user nix profile'
  [ "$KEEP_NIX" -eq 0 ] && printf ', /nix + nix-daemon + nixbld users'
  printf '.\nKeeping: GRUB/kernel/OS, user password, journal, group definitions.\n'
  printf 'Continue? [y/N] '
  read -r ans
  case "$ans" in y|Y|yes|YES) ;; *) echo "aborted."; exit 1 ;; esac
fi

as_u() { as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" "$@"; }

# --- 1. stop the running session first (kills the Hyprland chain) -----------
log "stopping user session"
as_u systemctl --user stop nixarchy-user-session.service >/dev/null 2>&1 || true

# --- 2. user units (audio, fcitx5, session, sockets) -------------------------
log "removing user units"
USER_UNITS="nixarchy-user-session.service omarchy-fcitx5.service \
pipewire.service pipewire-pulse.service wireplumber.service \
pipewire.socket pipewire-pulse.socket wayland-wm-app-daemon.service"
for u in $USER_UNITS; do
  as_u systemctl --user disable --now "$u" >/dev/null 2>&1 || true
  rm -f "$UD/$u"
  rm -f "$UD"/*.wants/"$u" "$UD"/*.requires/"$u" 2>/dev/null || true
done
as_u systemctl --user daemon-reload >/dev/null 2>&1 || true

# --- 3. system units ----------------------------------------------------------
log "removing system units"
for u in nixarchy-desktop.service nixarchy-runtime.service \
         nixarchy-pam-wrappers.service polkit-agent-helper.socket; do
  systemctl disable --now "$u" >/dev/null 2>&1 || true
  rm -f "/etc/systemd/system/$u"
done
rm -rf "/etc/systemd/system/user@${UID_N}.service.d"
systemctl daemon-reload

# --- 4. PAM lock service + chkpwd wrapper ------------------------------------
log "removing PAM lock service + chkpwd wrapper"
rm -f /etc/pam.d/omarchy-lock-password
if [ -f /etc/pam/environment ] && [ ! -s /etc/pam/environment ]; then
  rm -f /etc/pam/environment
  rmdir /etc/pam 2>/dev/null || true
fi
rm -f /run/wrappers/bin/unix_chkpwd
rmdir /run/wrappers/bin /run/wrappers 2>/dev/null || true

# --- 5. helper scripts + polkit rules ----------------------------------------
log "removing helper scripts + polkit rules"
rm -f /usr/local/bin/nixarchy-session.sh /usr/local/bin/nixarchy-pam-wrappers.sh
rm -f /etc/polkit-1/rules.d/00-nixarchy-desktop-root-tools.rules \
      /etc/polkit-1/rules.d/49-nixarchy-desktop-power.rules
systemctl restart polkit 2>/dev/null || true

# --- 6. user config written by the deploy ------------------------------------
log "removing deploy-created user config"
rm -rf "$HOME_U/.config/fcitx5" "$HOME_U/.config/wireplumber" \
       "$HOME_U/.config/omarchy" "$HOME_U/.config/uwsm"
rm -f "$HOME_U/.config/environment.d/90-im.conf"
rm -f "$HOME_U/.config/mimeapps.list"
for f in "$REPO_ROOT"/files/applications/*.desktop; do
  [ -e "$f" ] || continue
  rm -f "$HOME_U/.local/share/applications/$(basename "$f")"
done
rm -f "$HOME_U/.local/share/applications/chromium-browser.desktop"

# --- 7. fonts -----------------------------------------------------------------
log "removing font aliases + profile font links"
rm -f /etc/fonts/conf.d/99-monospace-nerd.conf
rm -rf "$HOME_U/.local/share/fonts/nix-profile"
if command -v fc-cache >/dev/null 2>&1; then fc-cache -f >/dev/null 2>&1 || true
elif [ -x "$HOME_U/.nix-profile/bin/fc-cache" ]; then
  as_u "$HOME_U/.nix-profile/bin/fc-cache" -f >/dev/null 2>&1 || true
fi

# --- 8. desktop tree + deploy state ------------------------------------------
log "removing /opt/omarchy + /opt/nixpkgs-src + deploy state"
rm -rf /opt/omarchy /opt/nixpkgs-src /var/lib/nixarchy-deploy

# --- 9. group memberships + linger -------------------------------------------
log "removing group memberships + linger"
for g in input render video shadow; do
  id -nG "$DEPLOY_USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$g" &&
    gpasswd -d "$DEPLOY_USER" "$g" >/dev/null 2>&1 || true
done
loginctl disable-linger "$DEPLOY_USER" >/dev/null 2>&1 || true

# --- 10. user nix profile (packages) -----------------------------------------
log "removing user nix profile"
rm -rf "$HOME_U/.nix-profile" "$HOME_U/.local/state/nix" "$HOME_U/.cache/nix"

# --- 11. Nix itself (unless --keep-nix) --------------------------------------
if [ "$KEEP_NIX" -eq 1 ]; then
  log "keeping Nix (--keep-nix)"
else
  log "removing Nix (daemon + store + build users)"
  systemctl disable --now nix-daemon.socket nix-daemon.service >/dev/null 2>&1 || true
  n=0
  while [ "$n" -lt 32 ]; do
    userdel "nixbld$n" >/dev/null 2>&1 || true
    n=$((n + 1))
  done
  groupdel nixbld >/dev/null 2>&1 || true
  rm -rf /nix /etc/nix
  # Nix's shell hooks and its installer backups. Leftovers make a LATER install
  # abort ("/etc/profile.d/nix.sh.backup-before-nix already exists"), which
  # silently pushes that deploy onto the network instead of the bundled asset
  # (this was the real cause of "assets are invalid, it used the network").
  for f in /etc/profile /etc/bashrc /etc/bash.bashrc /etc/zshrc /etc/zprofile \
           /etc/zsh/zshrc /etc/zsh/zprofile /etc/profile.d/nix.sh /etc/profile.d/nix.fish; do
    bak="${f}.backup-before-nix"
    [ -e "$bak" ] || continue
    if [ ! -e "$f" ] && ! grep -qi nix "$bak" 2>/dev/null; then
      mv "$bak" "$f"   # target gone: the backup IS the pre-nix original
      log "nix: restored $f from its installer backup"
    else
      rm -f "$bak"
    fi
  done
  find /etc -maxdepth 3 -name '*backup-before-nix*' -delete 2>/dev/null || true
  rm -f /etc/profile.d/nix.sh /etc/profile.d/nix.fish
  rm -rf /root/.nix-profile /root/.nix-defexpr /root/.config/nix /root/.local/state/nix
fi

# --- 12. back to the command-line login --------------------------------------
log "restoring command-line login"
cur="$(systemctl get-default 2>/dev/null || echo unknown)"
if [ "$cur" != "multi-user.target" ]; then
  systemctl set-default multi-user.target >/dev/null 2>&1 || true
  log "default target: $cur -> multi-user.target"
else
  log "default target already multi-user.target"
fi
systemctl enable getty@tty1 >/dev/null 2>&1 || true

# --- 13. harmless residue (kept on purpose; safe to ignore) ------------------
# What is deliberately left behind after a full revert, and why it is harmless:
#   * group DEFINITIONS (input/render/video/shadow): only the deploy user's
#     membership is removed (step 9); the groups themselves stay so a later
#     deploy can reuse them. They are empty of members and inert.
#   * /etc/shadow ownership+mode: left as-is (step 4 removes only the omarchy
#     PAM service) to avoid guessing at native PAM and breaking the box's own
#     login; the deploy user's password is never touched.
#   * persistent journal (/var/log/journal): plain system logging, harmless.
#   * /var/lib/nixarchy-deploy: already wiped in step 8 (state files only).
log "NOTE: harmless residue kept on purpose - group definitions (empty),"
log "      /etc/shadow mode/owner, persistent journal; see header comment"
log "revert done - reboot (or just log in on tty1) for a clean bare machine"