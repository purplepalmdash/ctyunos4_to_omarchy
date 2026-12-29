#!/bin/bash

# Windows are closed, moved and tiled with keybindings and Omarchy's titlebar,
# so GTK apps and Firefox leave their own close button out of the header bar.
# CTyunOS has no org.gnome.desktop.wm.preferences schema; skip quietly instead
# of failing first-run.
if ! command -v gsettings >/dev/null 2>&1 ||
   ! command -v dconf >/dev/null 2>&1 ||
   ! gsettings list-schemas 2>/dev/null | grep -qx 'org.gnome.desktop.wm.preferences'; then
  exit 0
fi

gsettings set org.gnome.desktop.wm.preferences button-layout ":"
