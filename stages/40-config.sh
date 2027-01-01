#!/usr/bin/env bash
# 40-config: session script, systemd units, PAM lock, fonts, user session graph.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

HOME_U="/home/$DEPLOY_USER"
UID_N="$(deploy_uid)"

# Fresh `useradd -m` homes have no ~/.local hierarchy. This stage runs as root
# and creates parts of it (fonts symlinks below); if the top directories end up
# root-owned, the user's own omarchy tools cannot mkdir under them
# (omarchy-theme-set-icons -> ~/.local/share/icons EACCES -> the SVG icon links
# for Google Contacts/Maps/Messages/Photos and Herdr never appear, issue #14).
# Normalise ownership of the XDG top directories up front.
for d in "$HOME_U/.local" "$HOME_U/.local/share" "$HOME_U/.local/state" \
         "$HOME_U/.config" "$HOME_U/.cache"; do
  install -d -m 0755 "$d"
  chown "$DEPLOY_USER:$DEPLOY_USER" "$d"
done
# Earlier stages / older runs also used `install -d -o USER ... nested/path`,
# which leaves intermediate directories (e.g. ~/.config/systemd) root-owned.
# One recursive pass fixes whatever is already there.
chown -R "$DEPLOY_USER:$DEPLOY_USER" "$HOME_U/.local" "$HOME_U/.config" 2>/dev/null || true

# --- session entry points -------------------------------------------------
install -m 0755 "$REPO_ROOT/files/session/nixarchy-session.sh" /usr/local/bin/nixarchy-session.sh
install -m 0755 "$REPO_ROOT/files/session/nixarchy-pam-wrappers.sh" /usr/local/bin/nixarchy-pam-wrappers.sh

# --- Nix 应用商店 subproject (nix-app-store/, issue #20) ---------------------
# Local web app (Python stdlib server + vanilla SPA) installed into the omarchy
# tree; the desktop entry + icon are installed by the application loop below.
if [ -f "$REPO_ROOT/nix-app-store/app/server.py" ]; then
  install -d /opt/omarchy/nix-app-store
  cp -a "$REPO_ROOT/nix-app-store/app/." /opt/omarchy/nix-app-store/
  rm -rf /opt/omarchy/nix-app-store/__pycache__
  chmod -R a+rX /opt/omarchy/nix-app-store
  install -m 0755 "$REPO_ROOT/nix-app-store/launcher/nix-app-store" /opt/omarchy/bin/nix-app-store
  log "nix-app-store: installed /opt/omarchy/nix-app-store + bin/nix-app-store"
else
  warn "nix-app-store subproject not found in repo; skipped"
fi
# Intel VA-API driver path for login shells (the desktop session exports the
# same two vars from nixarchy-session.sh; SSH/console shells get them here).
install -m 0644 "$REPO_ROOT/files/profile.d/nixarchy-vaapi.sh" /etc/profile.d/nixarchy-vaapi.sh

# --- system units ----------------------------------------------------------
for u in nixarchy-desktop.service nixarchy-runtime.service nixarchy-pam-wrappers.service polkit-agent-helper.socket; do
  render_tmpl "$REPO_ROOT/files/systemd/system/$u" "/etc/systemd/system/$u"
done
install -d "/etc/systemd/system/user@${UID_N}.service.d"
render_tmpl "$REPO_ROOT/files/user-dropin/user@UID.service.d/xdg-runtime.conf" \
  "/etc/systemd/system/user@${UID_N}.service.d/xdg-runtime.conf"
systemctl daemon-reload

# The nix closure's pam_unix delegates shadow verification to the helper at
# /run/wrappers/bin/unix_chkpwd (a NixOS-only path). Install it now so the
# lock screen works without a reboot; the enabled oneshot unit refreshes it
# at every boot.
/usr/local/bin/nixarchy-pam-wrappers.sh || log "WARNING: pam wrappers install failed"

# --- user units ------------------------------------------------------------
# The user manager bus only exists once linger is on; enable it first so the
# --user commands below can talk to /run/user/$UID on a fresh machine.
loginctl enable-linger "$DEPLOY_USER" >/dev/null 2>&1 || true
# enable-linger starts user@$UID.service asynchronously; wait for its bus
# socket so the --user calls below do not race it on a fresh machine.
for _ in $(seq 1 30); do
  [ -S "/run/user/$UID_N/bus" ] && break
  sleep 1
done
UD="$HOME_U/.config/systemd/user"
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$UD"
install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
  "$REPO_ROOT/files/systemd/user/nixarchy-user-session.service" "$UD/"
render_tmpl "$REPO_ROOT/files/systemd/user/omarchy-fcitx5.service.tmpl" "$UD/omarchy-fcitx5.service"
for u in pipewire.service pipewire-pulse.service wireplumber.service \
         pipewire.socket pipewire-pulse.socket wayland-wm-app-daemon.service; do
  install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
    "$REPO_ROOT/files/systemd/user/$u" "$UD/$u"
done

# --- shadow conventions (repair 22 ported from the aarch64 delivery) --------
# The reference machine keeps /etc/shadow 640 root:shadow with the desktop user
# in the shadow group; the bare CTyunOS image ships 000 root:root and no shadow
# group. NEVER touch the password hash itself (hard constraint).
getent group shadow >/dev/null 2>&1 || groupadd -f shadow
chgrp shadow /etc/shadow
chmod 640 /etc/shadow
if ! id -nG "$DEPLOY_USER" 2>/dev/null | tr ' ' '\n' | grep -qx shadow; then
  usermod -aG shadow "$DEPLOY_USER"
  log "shadow: group created, /etc/shadow 640 root:shadow, $DEPLOY_USER added (password untouched)"
else
  log "shadow: conventions already in place"
fi

# --- PAM lock screen -------------------------------------------------------
LINUX_PAM="$(store1 '*-linux-pam-*/lib/security')"
[ -n "$LINUX_PAM" ] || die "linux-pam not found in /nix/store (run stage 20 first)"
if [ ! -f /etc/pam/environment ]; then
  install -d /etc/pam
  : > /etc/pam/environment
fi
sed -e "s|@LINUX_PAM@|${LINUX_PAM}|g" \
    -e "s|@LIMITS_CONF@|/etc/security/limits.conf|g" \
    -e '/gnome_keyring/d' \
    "$REPO_ROOT/files/pam/omarchy-lock-password" > /etc/pam.d/omarchy-lock-password
if grep -q '@' /etc/pam.d/omarchy-lock-password; then
  die "unresolved placeholder in /etc/pam.d/omarchy-lock-password"
fi
log "PAM lock service written (linux-pam: $LINUX_PAM)"

# --- sudo finds nix-profile binaries (issue #19) ------------------------------
# sudo resets PATH to secure_path (no ~/.nix-profile/bin), so `sudo yt-dlp` /
# `sudo intel_gpu_top` fail with "command not found" even though `which` finds
# them. Extend secure_path in a validated drop-in (keep an existing value if
# one is already configured on this machine).
if command -v visudo >/dev/null 2>&1; then
  _sp="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  _cur="$(grep -rhoE 'secure_path="[^"]+"' /etc/sudoers /etc/sudoers.d 2>/dev/null | head -1 | sed -E 's/^secure_path="(.*)"$/\1/' || true)"
  if [ -n "$_cur" ]; then _sp="$_cur"; fi
  case ":$_sp:" in *":$HOME_U/.nix-profile/bin:"*) ;; *) _sp="$_sp:$HOME_U/.nix-profile/bin" ;; esac
  if ! grep -q "$HOME_U/.nix-profile/bin" /etc/sudoers.d/90-nix-profile-path 2>/dev/null; then
    printf 'Defaults secure_path="%s"\n' "$_sp" > /etc/sudoers.d/90-nix-profile-path
    chmod 0440 /etc/sudoers.d/90-nix-profile-path
    if ! visudo -cf /etc/sudoers.d/90-nix-profile-path >/dev/null 2>&1; then
      rm -f /etc/sudoers.d/90-nix-profile-path
      warn "sudoers drop-in invalid; skipped secure_path change"
    else
      log "sudo: secure_path includes $HOME_U/.nix-profile/bin"
    fi
  fi
  if command -v visudo >/dev/null 2>&1 && ! visudo -c >/dev/null 2>&1; then
    die "sudoers validation failed after writing 90-nix-profile-path"
  fi
fi

# --- theme retint helpers in /usr/bin (issue #14) ----------------------------
# omarchy-theme-set-browser / -splash re-exec their privileged writers through
# /usr/bin/omarchy-theme-set-{browser-policy,splash-colors} (PACKAGED_PATH)
# under the upstream sudoers grants, and the root-side splash writer calls
# omarchy-theme-set-splash-icon by bare name (root PATH is /usr/bin...). On a
# bare CTyunOS the tree lives in /opt/omarchy/bin, so publish the three helpers
# into /usr/bin and install the grants; otherwise every theme switch reports
# "theme not applied everywhere" for -browser / -splash.
TREE_D="${OMARCHY_TREE:-/opt/omarchy}"
for h in omarchy-theme-set-splash-colors omarchy-theme-set-browser-policy omarchy-theme-set-splash-icon; do
  install -d /usr/bin
  ln -sfn "$TREE_D/bin/$h" "/usr/bin/$h"
done
for rule in omarchy-theme-splash omarchy-theme-browser; do
  install -m 0440 -o root -g root "$TREE_D/etc/sudoers.d/$rule" "/etc/sudoers.d/$rule"
done
if command -v visudo >/dev/null 2>&1 && ! visudo -c >/dev/null 2>&1; then
  die "sudoers validation failed after installing omarchy-theme-{splash,browser} rules"
fi
log "theme helpers: /usr/bin symlinks + sudoers grants installed (browser/splash retint)"

# --- fonts + user session graph -------------------------------------------
# Non-NixOS: fontconfig does not scan ~/.nix-profile/share/fonts, so expose
# the profile's font dirs under ~/.local/share/fonts before refreshing the
# cache (otherwise nix-provided fonts - incl. Nerd Fonts for bar/menu icons -
# are invisible and glyphs render as tofu).
if [ -d "$HOME_U/.nix-profile/share/fonts" ]; then
  mkdir -p "$HOME_U/.local/share/fonts/nix-profile"
  for d in "$HOME_U/.nix-profile/share/fonts/"*; do
    [ -e "$d" ] || continue
    ln -sfn "$d" "$HOME_U/.local/share/fonts/nix-profile/$(basename "$d")"
  done
  chown -R "$UID_N:$UID_N" "$HOME_U/.local/share/fonts" 2>/dev/null || true
fi
# Align the monospace alias with the reference desktop: the omarchy shell
# resolves its font family via "fc-match monospace"; bare CTyunOS answers
# with a CJK font that lacks the Nerd PUA icon glyphs (tofu in bar/menu).
if [ -d /etc/fonts ]; then
  install -D -m 0644 "$REPO_ROOT/files/fontconfig/monospace-nerd.conf" /etc/fonts/conf.d/99-monospace-nerd.conf
  log "fontconfig: monospace -> JetBrainsMono Nerd Font alias installed"
fi
if [ -x "$HOME_U/.nix-profile/bin/fc-cache" ]; then
  as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" \
    "$HOME_U/.nix-profile/bin/fc-cache" -f >/dev/null 2>&1 || true
else
  warn "fc-cache not in profile; font cache not refreshed (add fontconfig)"
fi
as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" \
  systemctl --user daemon-reload
as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" \
  systemctl --user enable omarchy-fcitx5.service >/dev/null 2>&1 || true
# Audio: enable the pipewire/wireplumber graph (Also= pulls the socket units)
# and bring it up immediately; the session script re-starts it on every login.
as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" \
  systemctl --user enable pipewire.service pipewire-pulse.service wireplumber.service >/dev/null 2>&1 || true
as_user env HOME="$HOME_U" XDG_RUNTIME_DIR="/run/user/$UID_N" \
  systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service || true
# Upstream ships per-hardware wireplumber tweaks under <tree>/config;
# wireplumber reads them from ~/.config/wireplumber. Port the bluetooth
# auto-connect tweak (the one upstream's own upgrade script installs).
if [ -f /opt/omarchy/config/wireplumber/wireplumber.conf.d/bluetooth-a2dp-autoconnect.conf ]; then
  install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config/wireplumber/wireplumber.conf.d"
  install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" \
    /opt/omarchy/config/wireplumber/wireplumber.conf.d/bluetooth-a2dp-autoconnect.conf \
    "$HOME_U/.config/wireplumber/wireplumber.conf.d/"
fi

# --- polkit: menu power actions + root tools --------------------------------
# The desktop runs under user@1000 with linger: there is no active logind
# seat session, so polkit's active-session checks would demand an
# interactive admin agent that does not exist here. The wheel desktop user
# already has NOPASSWD sudo on these VMs, so granting the login1 power
# actions and pkexec to wheel adds no privilege beyond what is already
# delegated. Carried over from the arm64-portable/delivery rules, which the
# first rebuild of this online deliverable missed.
install -d /etc/polkit-1/rules.d
for r in "$REPO_ROOT/files/polkit/"*.rules; do
  install -m 0644 "$r" "/etc/polkit-1/rules.d/$(basename "$r")"
done
# polkitd on CTyunOS does not hot-reload rules.d: rules dropped while the
# daemon is running stay inactive until the next boot (observed: menu
# "Reboot failed" until a reboot picked the rule up). Restart after install
# so the power/pkexec actions work immediately.
if systemctl restart polkit.service 2>/dev/null; then
  log "polkit: daemon restarted to load rules immediately"
else
  warn "polkit restart failed; rules take effect at next boot"
fi
log "polkit: desktop power + root-tools rules installed"

# --- application menu entries (parity with the reference desktop) ------------
# The reference machine's menu carries the full app set (17 web apps, terminal
# helpers, webapp handlers, system tools). Almost all of it is just .desktop
# entries pointing at tree scripts / profile binaries that exist here too, so
# port the proven aarch64-delivery entry set verbatim. Two entries are skipped:
#  - teleagent: dead on the reference machine as well (no x86 binary there)
#    and the vendor .deb only exists for aarch64 offline;
#  - li.oever.aether.url-handler: pinned to a reference store path, package
#    absent from the bundled nixpkgs snapshot.
# gtk-lshw stays NoDisplay-masked: its icon does not resolve on CTyunOS.
n_app=0
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.local/share/applications"
for f in "$REPO_ROOT"/files/applications/*.desktop; do
  [ -f "$f" ] || continue
  install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$f" "$HOME_U/.local/share/applications/"
  n_app=$((n_app + 1))
done
log "desktop entries: $n_app app menu entries installed (reference parity set)"
# The reference desktop files carry a hard-coded /home/vagrant path (Hyprland
# settings plugin icon); rewrite it to the actual desktop user's home.
sed -i "s|/home/vagrant|${HOME_U}|g" "$HOME_U/.local/share/applications/"*.desktop 2>/dev/null || true

# --- register omarchy app icons into the USER hicolor theme (issue #16) ------
# The app icons ship as loose PNGs under /opt/omarchy/applications/icons/, which
# is NOT on the freedesktop icon-theme search path (only <XDG_DATA_DIRS>/icons/
# <theme>/… is). Without registration, Icon=<name> fails to resolve and the menu
# falls back to the grey-blue diamond placeholder.
# Install them under ~/.local/share/icons/hicolor — NOT ~/.nix-profile/share/
# icons: the nix profile is a read-only store environment rebuilt by every
# `nix profile add/remove`, which silently wipes anything written into it
# (observed: 39 icon files at deploy -> 0 after the next nix profile add).
# Map each entry's Icon= to its PNG (case-insensitively + spaces -> hyphens;
# .desktop uses google-contacts while the file is "Google Contacts.png").
declare -A OMARCHY_ICON_MAP
for ic in /opt/omarchy/applications/icons/*.png; do
  [ -f "$ic" ] || continue
  key=$(basename "$ic" .png); key=${key,,}; key=${key// /-}
  OMARCHY_ICON_MAP["$key"]="$ic"
done
n_icon=0
for f in "$HOME_U/.local/share/applications"/*.desktop; do
  [ -f "$f" ] || continue
  icon=$(grep -m1 '^Icon=' "$f" | cut -d= -f2-)
  [ -n "$icon" ] || continue
  case "$icon" in /*) continue ;; esac
  key=${icon,,}
  src=${OMARCHY_ICON_MAP["$key"]:-}
  [ -n "$src" ] || continue
  for sz in 48x48 256x256 512x512; do
    d="$HOME_U/.local/share/icons/hicolor/$sz/apps"
    install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$d"
    install -m 0644 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$src" "$d/$key.png"
  done
  n_icon=$((n_icon + 1))
done
as_user env HOME="$HOME_U" XDG_DATA_DIRS="$HOME_U/.local/share:$HOME_U/.nix-profile/share" \
  "$HOME_U/.nix-profile/bin/gtk-update-icon-cache" -f -t -q "$HOME_U/.local/share/icons/hicolor" 2>/dev/null || true
log "icons: registered $n_icon app icons into ~/.local/share/icons/hicolor"

# --- Chinese interface via the official i18n mechanism -----------------------
# Upstream omarchy ships per-language menu catalogs (default/i18n/<code>/
# menu.json; zh-CN and zh-TW included) plus a language file at
# ~/.config/omarchy/language owned by the omarchy-language tool. `seed` is
# the install-finalisation subcommand: it writes the language file and the
# uwsm session env (LANG=zh_CN.UTF-8), never overrides an existing user
# choice, and tolerates a missing companion font. Idempotent by design; the
# menu shell watches the language file and the catalog at runtime.
# A fresh POC image can leave $HOME (or $HOME/.config) root-owned, which makes
# the seed's own `mkdir -p ~/.config/{uwsm,omarchy}` fail with EACCES even though
# it runs as the deploy user. Normalise ownership/existence first (idempotent).
chown "$DEPLOY_USER:$DEPLOY_USER" "$HOME_U" 2>/dev/null || true
install -d -m 0755 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config" 2>/dev/null || true

if as_user env HOME="$HOME_U" OMARCHY_PATH=/opt/omarchy \
     XDG_RUNTIME_DIR="/run/user/$UID_N" \
     PATH="/opt/omarchy/bin:$HOME_U/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin" \
     omarchy-language seed zh-CN; then
  log "menu language: zh-CN seeded via omarchy-language (official i18n mechanism)"
else
  warn "omarchy-language seed zh-CN failed; menu stays English"
fi

# --- offline theme assets (wallpapers for every theme) ----------------------
# The omarchy theme switcher reads wallpapers from
# ~/.config/omarchy/backgrounds/<theme>/. On a fresh CTyunOS install that
# tree is absent, so every theme renders without a wallpaper (black
# desktop) and "built-in themes" appear broken offline. Seed once from the
# bundled reference asset set (24 themes); re-seed when the bundle changes.
BG_TARBALL="$REPO_ROOT/assets/omarchy-backgrounds.tar.gz"
install -d /var/lib/nixarchy-deploy
if [ -f "$BG_TARBALL" ]; then
  NEW_SIG="$(sha256sum "$BG_TARBALL" | cut -d' ' -f1)"
  OLD_SIG="$(cat /var/lib/nixarchy-deploy/s-backgrounds 2>/dev/null || true)"
  if [ "$NEW_SIG" != "$OLD_SIG" ] || [ ! -d "$HOME_U/.config/omarchy/backgrounds" ]; then
    install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config/omarchy"
    tar xzf "$BG_TARBALL" -C "$HOME_U/.config/omarchy"
    chown -R "$UID_N:$UID_N" "$HOME_U/.config/omarchy/backgrounds"
    echo "$NEW_SIG" > /var/lib/nixarchy-deploy/s-backgrounds
    log "themes: seeded $(ls "$HOME_U/.config/omarchy/backgrounds" | wc -l) theme background dirs from bundle"
  else
    log "themes: bundle unchanged, skipping seed"
  fi
else
  warn "theme background bundle missing: $BG_TARBALL"
fi

# --- webp -> png for the wallpapers ----------------------------------------
# The shell's Qt (quickshell 0.3.2 against this nixpkgs snapshot) ships no
# imageformats plugin, so Qt cannot decode WebP: the journal shows
# "QML Image ... Error decoding: ...webp: Unsupported image format" and the
# desktop stays black even with a correct pointer. PNG is built into Qt,
# so convert every bundled wallpaper once (dwebp from the libwebp package)
# and drop the WebP originals so theme selection can only pick PNG.
if [ -x "$HOME_U/.nix-profile/bin/dwebp" ]; then
  n_webp=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if "$HOME_U/.nix-profile/bin/dwebp" "$f" -o "${f%.webp}.png" -quiet 2>/dev/null; then
      rm -f "$f"
      n_webp=$((n_webp + 1))
    fi
  done < <(find "$HOME_U/.config/omarchy/backgrounds" -name '*.webp' 2>/dev/null)
  chown -R "$UID_N:$UID_N" "$HOME_U/.config/omarchy/backgrounds" 2>/dev/null || true
  if [ "$n_webp" -gt 0 ]; then
    log "themes: converted $n_webp webp wallpapers to png (Qt has no webp plugin)"
  else
    log "themes: wallpapers already png-only"
  fi
  # Repair a stale pointer: it may still name a removed .webp file.
  BG_PTR="$HOME_U/.local/state/omarchy/current/background"
  if [ -L "$BG_PTR" ] && [ ! -e "$BG_PTR" ]; then
    tgt="$(readlink -f "$BG_PTR")"
    alt="${tgt%.webp}.png"
    if [ ! -e "$alt" ]; then
      alt="$(find "$(dirname "$tgt")" -maxdepth 1 -name '*.png' 2>/dev/null | head -1 || true)"
    fi
    if [ -n "$alt" ] && [ -e "$alt" ]; then
      ln -sfn "$alt" "$BG_PTR"
      log "themes: background pointer repaired to $(basename "$alt")"
    fi
  fi
else
  warn "themes: dwebp missing (libwebp not in profile); webp wallpapers stay undecodable"
fi

# --- tree fonts: the menu icon family "omarchy" -----------------------------
# Every menu row requests iconFont "omarchy" (omarchy-menu.jsonc). The family
# ships inside the tree at default/fonts/omarchy/omarchy.ttf, but on non-NixOS
# nothing installs it into a fontconfig-scanned dir, so all menu icons render
# as tofu. Expose the tree font dirs under ~/.local/share/fonts and refresh.
TREE_D="${OMARCHY_TREE:-/opt/omarchy}"
if [ -d "$TREE_D/default/fonts" ]; then
  mkdir -p "$HOME_U/.local/share/fonts/omarchy-tree"
  for d in "$TREE_D/default/fonts/"*; do
    [ -d "$d" ] || continue
    ln -sfn "$d" "$HOME_U/.local/share/fonts/omarchy-tree/$(basename "$d")"
  done
  chown -R "$UID_N:$UID_N" "$HOME_U/.local/share/fonts" 2>/dev/null || true
  if [ -x "$HOME_U/.nix-profile/bin/fc-cache" ]; then
    as_user env HOME="$HOME_U" "$HOME_U/.nix-profile/bin/fc-cache" -f >/dev/null 2>&1 || true
  fi
  log "fonts: tree font families linked (menu iconFont 'omarchy' resolves)"
fi

# --- browser extension copies (menu browser-launch gate) --------------------
# omarchy-default-browser exits 1 silently when the bundled extension /
# native-messaging copies are missing (check fails -> install -> exit).
# Seed them once as the user so the menu Chrome entry works out of the box.
if [ -x "$TREE_D/bin/omarchy-install-browser-extensions" ]; then
  if as_user env HOME="$HOME_U" OMARCHY_PATH="$TREE_D" \
      PATH="$TREE_D/bin:$HOME_U/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin" \
      "$TREE_D/bin/omarchy-install-browser-extensions" chromium >/dev/null 2>&1; then
    log "browser: chromium extension copies seeded"
  else
    warn "browser: chromium extension seeding failed (menu Chrome may exit silently)"
  fi
fi

# --- browser desktop entry + http handler (menu/dock browser launch) --------
# Reference parity (198): exactly ONE Chromium entry, id chromium-browser.desktop,
# coming from the nix profile (XDG_DATA_DIRS includes ~/.nix-profile/share in the
# session env). Two earlier mistakes are corrected here:
#  1) a second user-level chromium.desktop was written -> duplicate menu rows;
#  2) the CT system gtk-launch is broken (its glib2 never ships gio-launch-desktop,
#     which the system gtk3 spawns) -> menu clicks died silently. The nix gtk3
#     profile entry shadows the system one via PATH order, fixing the launch chain.
# mimeapps.list must therefore name chromium-browser.desktop; xdg-settings fails
# silently on CTyunOS, so register it explicitly (and migrate an old
# chromium.desktop handler if a previous deploy wrote one).
if [ -x "$HOME_U/.nix-profile/bin/chromium" ]; then
  # dedup: remove the stray second entry if a previous deploy created it
  rm -f "$HOME_U/.local/share/applications/chromium.desktop"
  MIME="$HOME_U/.config/mimeapps.list"
  install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.config"
  touch "$MIME" && chown "$UID_N:$UID_N" "$MIME"
  if grep -q 'x-scheme-handler/http=' "$MIME" 2>/dev/null; then
    sed -i -E 's|x-scheme-handler/(http\|https)=.*|x-scheme-handler/\1=chromium-browser.desktop|' "$MIME"
    log "browser: http(s) handler migrated to chromium-browser.desktop"
  else
    printf '[Default Applications]\nx-scheme-handler/http=chromium-browser.desktop\nx-scheme-handler/https=chromium-browser.desktop\n' >> "$MIME"
    chown "$UID_N:$UID_N" "$MIME"
    log "browser: http(s) handler registered (chromium-browser.desktop)"
  fi
  # Wayland IME for the browser: chromium runs natively on Wayland here (it
  # holds no X11 connection), so the XIM path is unavailable and typed text
  # never reaches fcitx5. The native bridge needs --enable-wayland-ime. Ship
  # a user-level override with the SAME desktop id: desktop-entries.sh
  # collects ~/.local/share/applications first and skips claimed ids, so the
  # menu keeps exactly one Chromium row and the override's Exec wins.
  # Idempotent: only written when the flag is not there yet.
  SRC_DESK="$HOME_U/.nix-profile/share/applications/chromium-browser.desktop"
  OVR_DESK="$HOME_U/.local/share/applications/chromium-browser.desktop"
  if [ -f "$SRC_DESK" ] && ! grep -q 'enable-wayland-ime' "$OVR_DESK" 2>/dev/null; then
    install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" "$HOME_U/.local/share/applications"
    sed 's|^Exec=chromium |Exec=chromium --enable-wayland-ime |' "$SRC_DESK" > "$OVR_DESK"
    chown "$UID_N:$UID_N" "$OVR_DESK"; chmod 0644 "$OVR_DESK"
    log "browser: chromium override with --enable-wayland-ime (Wayland IME)"
  fi
fi

# --- default theme pointer (parity with the reference desktop) --------------
# The wallpaper plugin reads ~/.local/state/omarchy/current/{background,theme.name};
# a fresh install has no pointer, so the desktop shows no wallpaper. Set the
# reference machine's theme only when no pointer exists yet.
if [ ! -e "$HOME_U/.local/state/omarchy/current/theme.name" ]; then
  if as_user env HOME="$HOME_U" OMARCHY_PATH="$TREE_D" \
      PATH="$TREE_D/bin:$HOME_U/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin" \
      "$TREE_D/bin/omarchy-theme-set" jade-horse >/dev/null 2>&1; then
    log "theme: default pointer set to jade-horse (reference parity)"
  else
    warn "theme: default pointer not set (pick one from the menu)"
  fi
fi

systemctl enable nixarchy-desktop.service nixarchy-runtime.service nixarchy-pam-wrappers.service polkit-agent-helper.socket >/dev/null 2>&1
# Expose /run/opengl-driver right away (the runtime oneshot is idempotent);
# enable alone leaves it missing until the next boot, which failed stage 60.
systemctl enable --now nixarchy-runtime.service >/dev/null 2>&1 || true
log "units enabled (desktop will start on boot)"

# SELinux: relabel everything this stage wrote so an enforcing host (OpenEuler)
# accepts the setuid wrapper, /usr/bin symlinks, polkit/sudoers rules and PAM
# service. No-op on hosts without SELinux (CTyunOS default).
selinux_relabel /run/wrappers \
  /usr/bin/omarchy-theme-set-browser-policy /usr/bin/omarchy-theme-set-splash-colors \
  /etc/polkit-1/rules.d /etc/sudoers.d/90-nix-profile-path \
  /etc/pam.d/omarchy-lock-password /opt/omarchy

log "stage 40 OK"