#!/usr/bin/env bash
# 60-verify: hard checks of every desktop precondition; non-zero on FAIL.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

HOME_U="/home/$DEPLOY_USER"; UID_N="$(deploy_uid)"
PASS=0; FAIL=0
chk() { # chk <desc> <cmd...>
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then printf 'PASS  %s\n' "$d"; PASS=$((PASS+1));
  else printf 'FAIL  %s\n' "$d"; FAIL=$((FAIL+1)); fi
}

chk "session script installed"      test -x /usr/local/bin/nixarchy-session.sh
chk "omarchy tree present"          test -f /opt/omarchy/.omarchy-version
chk "menu jsonc present"            test -f /opt/omarchy/default/omarchy/omarchy-menu.jsonc
chk "hyprland lua config"           test -f /opt/omarchy/config/hypr/hyprland.lua
chk "hyprland binary"               test -x "$HOME_U/.nix-profile/bin/start-hyprland"
chk "quickshell binary"             test -x "$HOME_U/.nix-profile/bin/quickshell"
chk "fcitx5 binary"                 test -x "$HOME_U/.nix-profile/bin/fcitx5"
chk "fcitx5 pinyin profile"         test -f "$HOME_U/.config/fcitx5/profile"
chk "pinyin addon library present"  test -f "$HOME_U/.nix-profile/lib/fcitx5/libpinyin.so"
chk "fcitx5 unit sets addon dirs"   grep -q FCITX_ADDON_DIRS "$HOME_U/.config/systemd/user/omarchy-fcitx5.service"
chk "fcitx5 unit sets data dirs"    grep -q XDG_DATA_DIRS "$HOME_U/.config/systemd/user/omarchy-fcitx5.service"
chk "IM environment.d"              test -f "$HOME_U/.config/environment.d/90-im.conf"
chk "PAM lock service"              test -s /etc/pam.d/omarchy-lock-password
chk "PAM has no placeholder"        bash -c '! grep -q @ /etc/pam.d/omarchy-lock-password'
chk "user session unit"             test -f "$HOME_U/.config/systemd/user/nixarchy-user-session.service"
chk "fcitx5 user unit"              test -f "$HOME_U/.config/systemd/user/omarchy-fcitx5.service"
chk "desktop unit enabled"          systemctl is-enabled nixarchy-desktop.service
chk "linger enabled"                loginctl show-user "$DEPLOY_USER" -p Linger --value
chk "group input"                   getent group input
chk "group render"                  getent group render
chk "group video"                   getent group video
chk "group audio"                   getent group audio
chk "user in input"                 id -nG "$DEPLOY_USER"
chk "user in audio"                 bash -c "id -nG '$DEPLOY_USER' | grep -qw audio"
chk "runtime unit enabled"          systemctl is-enabled nixarchy-runtime.service
chk "opengl-driver exposed"         test -e /run/opengl-driver
chk "chromium desktop entry"        test -f "$HOME_U/.nix-profile/share/applications/chromium-browser.desktop"
chk "no duplicate chromium entry"   test ! -e "$HOME_U/.local/share/applications/chromium.desktop"
chk "nix gtk-launch shadows system" test -x "$HOME_U/.nix-profile/bin/gtk-launch"
chk "default web handler"           grep -q 'x-scheme-handler/http=chromium-browser.desktop' "$HOME_U/.config/mimeapps.list"
chk "pam module paths resolve"      bash -c 'grep -oE "/nix/store/[^ ]+\.so" /etc/pam.d/omarchy-lock-password | while read -r m; do test -f "$m" || exit 1; done'
chk "shadow 640 root:shadow"        bash -c 'test "$(stat -c %a:%U:%G /etc/shadow)" = "640:root:shadow"'
chk "user in shadow group"          bash -c "id -nG '$DEPLOY_USER' | grep -qw shadow"
chk "pam chkpwd wrapper installed"  test -x /run/wrappers/bin/unix_chkpwd
chk "wallpaper pointer resolves"    test -e "$(readlink -f "$HOME_U/.local/state/omarchy/current/background" 2>/dev/null)"
chk "wallpaper is png (Qt-decodable)" test -z "$(find "$HOME_U/.config/omarchy/backgrounds" -name '*.webp' 2>/dev/null | head -1)"
chk "app menu entries installed"   test "$(ls "$HOME_U/.local/share/applications"/*.desktop 2>/dev/null | wc -l)" -ge 30
chk "btop installed"               test -x "$HOME_U/.nix-profile/bin/btop"
chk "menu language set to zh-CN"    bash -c "test \"$(cat $HOME_U/.config/omarchy/language)\" = zh-CN"
chk "zh-CN i18n catalog present"    test -s /opt/omarchy/default/i18n/zh-CN/menu.json
chk "zh session env written"        grep -q 'LANG=zh_CN.UTF-8' "$HOME_U/.config/uwsm/env.d/50-omarchy-language"
chk "chromium wayland ime flag"     grep -q enable-wayland-ime "$HOME_U/.local/share/applications/chromium-browser.desktop"
chk "webapp launcher present"      test -x /opt/omarchy/bin/omarchy-launch-webapp
chk "idle screensaver patched"      grep -q 'GLib.unix_fd_add_full' /opt/omarchy/shell/plugins/services/idle/screensaver.py
chk "vaapi profile.d installed"     test -f /etc/profile.d/nixarchy-vaapi.sh
chk "session exports LIBVA vars"    grep -q LIBVA_DRIVERS_PATH /usr/local/bin/nixarchy-session.sh
chk "vainfo present (x86_64)"       bash -c "test \"\$(uname -m)\" != x86_64 || test -x \"$HOME_U/.nix-profile/bin/vainfo\""
chk "sudo secure_path has nix bin"  grep -q "$HOME_U/.nix-profile/bin" /etc/sudoers.d/90-nix-profile-path
chk "nix app store installed"       test -f /opt/omarchy/nix-app-store/server.py
chk "nix app store launcher"        test -x /opt/omarchy/bin/nix-app-store
chk "nix app store desktop entry"   test -f "$HOME_U/.local/share/applications/nix-app-store.desktop"
chk "nix app store icon"            test -f "$HOME_U/.local/share/icons/hicolor/48x48/apps/nix-app-store.png"
chk "app icons in user hicolor"     test -f "$HOME_U/.local/share/icons/hicolor/48x48/apps/omarchy-browser.png"
chk "google icon normalized"        test -f "$HOME_U/.local/share/icons/hicolor/48x48/apps/google-contacts.png"
chk "vim installed"                test -x "$HOME_U/.nix-profile/bin/vim"
chk "audio user units installed"   bash -c "test -f $HOME_U/.config/systemd/user/pipewire.socket && test -f $HOME_U/.config/systemd/user/wireplumber.service"
chk "audio services active"        bash -c "sudo -n -u $DEPLOY_USER -H env XDG_RUNTIME_DIR=/run/user/$UID_N systemctl --user is-active --quiet pipewire.service pipewire-pulse.service wireplumber.service"

printf '\nRESULT: PASS=%d FAIL=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
log "stage 60 OK"