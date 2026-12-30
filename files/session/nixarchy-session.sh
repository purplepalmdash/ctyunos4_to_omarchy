#!/usr/bin/env bash
# nixarchy desktop session for CTyunOS (x86_64 / aarch64) (online install).
# The omarchy tree lives at /opt/omarchy (upstream v4.6.0 + site overlay),
# runtime packages come from the user's nix profile. No hardcoded store
# hashes: everything is resolved by glob or by profile symlink at run time.
set -uo pipefail
export XDG_RUNTIME_DIR="/run/user/$(id -u)"

TREE="${OMARCHY_TREE:-/opt/omarchy}"
if [ ! -d "$TREE" ]; then
  echo "nixarchy-session: $TREE missing (run deploy.sh first)" >&2
  exit 1
fi
export OMARCHY_PATH="$TREE"

# Hyprland's Lua bootstrap only puts the XDG config dirs on package.path;
# omarchy keeps its modules under <tree>/config and <tree>/default, so make
# those visible (';;' keeps Lua's compiled-in defaults).
export LUA_PATH="$TREE/config/?.lua;$TREE/default/?.lua;;"
export LUA_CPATH=";;"

P="$TREE/bin"
[ -d "$HOME/.nix-profile/bin" ] && P="$P:$HOME/.nix-profile/bin"
[ -d "$HOME/.local/share/mise/shims" ] && P="$P:$HOME/.local/share/mise/shims"
export PATH="$P:$PATH"

export LIBSEAT_BACKEND=noop
export XDG_CURRENT_DESKTOP=Hyprland
export XDG_SESSION_DESKTOP=Hyprland
export XDG_SESSION_TYPE=wayland
export XDG_DATA_DIRS="$HOME/.nix-profile/share:/usr/local/share:/usr/share"
# Simplified Chinese input method (fcitx5); harmless when absent.
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx

# Intel VA-API hardware video decode/encode (UHD 630 / Gen9.5). The iHD
# driver ships in ~/.nix-profile/lib/dri (intel-media-driver), a path libva
# does not search by default; expose it to every desktop-spawned app.
if [ -d "$HOME/.nix-profile/lib/dri" ]; then
  export LIBVA_DRIVERS_PATH="$HOME/.nix-profile/lib/dri${LIBVA_DRIVERS_PATH:+:$LIBVA_DRIVERS_PATH}"
  export LIBVA_DRIVER_NAME="${LIBVA_DRIVER_NAME:-iHD}"
fi

HYPR="$(ls -d "$HOME"/.nix-profile/bin/start-hyprland 2>/dev/null | head -1)"
[ -n "$HYPR" ] || HYPR="$(ls -d /nix/store/*-hyprland-*/bin/start-hyprland 2>/dev/null | head -1)"
OMCFG="$TREE/config/hypr/hyprland.lua"
if [ -z "$HYPR" ] || [ ! -f "$OMCFG" ]; then
  echo "nixarchy-session: hyprland or $OMCFG not found" >&2
  exit 1
fi

# Upstream start-hyprland (>=0.57) refuses to run Nix-built binaries on
# non-NixOS unless nixGL is present. On VMs the closure's mesa libGL is
# enough, so fall back to --no-nixgl when nixGL is not installed.
HYPR_ARGS=()
if ! grep -q '^ID=nixos' /etc/os-release 2>/dev/null &&
   ! command -v nixGL >/dev/null 2>&1; then
  HYPR_ARGS+=(--no-nixgl)
fi

"$HYPR" "${HYPR_ARGS[@]}" -- --config "$OMCFG" &
HYPR_PID=$!
cleanup() { kill "$HYPR_PID" 2>/dev/null || true; }
trap cleanup EXIT TERM INT

WL=""
for _ in $(seq 1 60); do
  WL=$(ls -t "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null | head -1)
  [ -n "$WL" ] && break
  sleep 0.5
done
if [ -n "$WL" ]; then
  export WAYLAND_DISPLAY=$(basename "$WL")
  HIS=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)
  [ -n "$HIS" ] && export HYPRLAND_INSTANCE_SIGNATURE="$HIS"
  systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE \
    XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_TYPE OMARCHY_PATH PATH \
    XDG_DATA_DIRS GTK_IM_MODULE QT_IM_MODULE XMODIFIERS \
    LIBVA_DRIVERS_PATH LIBVA_DRIVER_NAME || true
fi

systemctl --user start graphical-session.target || true

# Desktop audio: upstream omarchy manages exactly these three user services
# (see /opt/omarchy/bin/omarchy-restart-audio). On NixOS they come from the
# sound module; on a bare distro we start them with the session. Starting an
# already-running service is a no-op, so this is safe on every login.
systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service || true

wait "$HYPR_PID"