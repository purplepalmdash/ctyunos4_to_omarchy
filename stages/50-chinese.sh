#!/usr/bin/env bash
# 50-chinese: fcitx5 with Pinyin as the default input method + IM env vars.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

HOME_U="/home/$DEPLOY_USER"
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config/fcitx5/conf"
# `install -d` sets ownership only on the final operand; the intermediate
# ~/.config/fcitx5 is created root-owned. omarchy-input-method (first-run)
# writes a temp file there, so make the top dir the user's (issue: first-run
# retry loop / repeated welcome toasts).
chown "$DEPLOY_USER:$DEPLOY_USER" "$HOME_U/.config/fcitx5"
install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
  "$REPO_ROOT/files/fcitx5/profile" "$HOME_U/.config/fcitx5/profile"
install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
  "$REPO_ROOT/files/fcitx5/conf/pinyin.conf" "$HOME_U/.config/fcitx5/conf/pinyin.conf"

# Run omarchy's input-method defaults now (idempotent): it writes the fcitx5
# config/hotkeys. The overlay configure.py keeps Ctrl+Space as a trigger key
# (default upstream config would omit it until first-run), so a plain redeploy
# or an existing install gets Ctrl+Space working without waiting for first-run.
if [ -x /opt/omarchy/bin/omarchy-input-method ] && command -v python3 >/dev/null 2>&1; then
  as_user env HOME="$HOME_U" OMARCHY_PATH=/opt/omarchy \
    PATH="/opt/omarchy/bin:$HOME_U/.nix-profile/bin:/usr/bin:/bin" \
    omarchy-input-method configure --defaults || warn "omarchy-input-method configure --defaults failed; run it after login"
fi

# IM environment for every graphical session (systemd user manager).
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config/environment.d"
cat > "$HOME_U/.config/environment.d/90-im.conf" <<'EOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
EOF
chown "$DEPLOY_USER:$DEPLOY_USER" "$HOME_U/.config/environment.d/90-im.conf"
log "fcitx5 pinyin profile + IM environment installed"
log "stage 50 OK"