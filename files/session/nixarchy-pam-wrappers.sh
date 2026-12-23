#!/bin/sh
# Replicate the NixOS security.wrappers unix_chkpwd wrapper on CTyunOS.
# The nix closure's pam_unix.so has a hardcoded chkpwd path:
#   /run/wrappers/bin/unix_chkpwd
# NixOS generates it at boot via security.wrappers; CTyunOS has no
# activation step, so this oneshot unit does the same thing.
set -eu
mkdir -p /run/wrappers/bin
# x86_64 linux-pam ships the helper under sbin/; aarch64 closures have been
# seen with it under bin/. Accept both.
SRC=""
for d in /nix/store/*-linux-pam-*/sbin/unix_chkpwd /nix/store/*-linux-pam-*/bin/unix_chkpwd; do
  if [ -x "$d" ]; then SRC="$d"; break; fi
done
if [ -z "$SRC" ]; then echo "nixarchy-pam-wrappers: no unix_chkpwd in nix store" >&2; exit 1; fi
install -m 4111 -o root -g root "$SRC" /run/wrappers/bin/unix_chkpwd
echo "nixarchy-pam-wrappers: installed $SRC -> /run/wrappers/bin/unix_chkpwd"
