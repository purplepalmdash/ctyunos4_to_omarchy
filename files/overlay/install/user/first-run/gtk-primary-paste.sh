#!/bin/bash

# CTyunOS has no org.gnome.desktop.interface schema (see gnome-theme.sh);
# skip the optional GTK default instead of failing first-run.
if ! command -v gsettings >/dev/null 2>&1 ||
   ! command -v dconf >/dev/null 2>&1 ||
   ! gsettings list-schemas 2>/dev/null | grep -qx 'org.gnome.desktop.interface'; then
  exit 0
fi

gsettings set org.gnome.desktop.interface gtk-enable-primary-paste true
