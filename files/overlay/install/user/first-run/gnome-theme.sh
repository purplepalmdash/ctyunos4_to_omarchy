#!/bin/bash

# CTyunOS carries no GNOME / GSettings schemas (and the nixpkgs
# gsettings-desktop-schemas package keeps its schemas under
# share/gsettings-schemas/, outside gsettings' default search path). These
# optional GTK defaults used to fail first-run on every login, which kept
# first-run from marking itself done and re-showed the welcome toasts each
# start. Skip quietly when the schema/dconf is absent.
if ! command -v gsettings >/dev/null 2>&1 ||
   ! command -v dconf >/dev/null 2>&1 ||
   ! gsettings list-schemas 2>/dev/null | grep -qx 'org.gnome.desktop.interface'; then
  exit 0
fi

gsettings set org.gnome.desktop.interface gtk-theme "Adwaita-dark"
gsettings set org.gnome.desktop.interface color-scheme "prefer-dark"
gsettings set org.gnome.desktop.interface icon-theme "Adwaita"
