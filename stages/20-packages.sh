#!/usr/bin/env bash
# 20-packages: install the runtime closure into the user's nix profile,
# straight from public caches (cache.nixos.org + TUNA mirror).
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

# Local-first nixpkgs: if the delivery bundles a TUNA nix-channels snapshot
# (assets/nixpkgs/nixpkgs-unstable-nixexprs.tar.xz + GIT-REVISION), unpack it
# to /opt/nixpkgs-src and use it as a path: flake - zero github traffic.
# An explicit NIXPKGS_REF override always wins; otherwise github: flake.
SRC=/opt/nixpkgs-src
ASSET="$REPO_ROOT/assets/nixpkgs/nixpkgs-unstable-nixexprs.tar.xz"
REVFILE="$REPO_ROOT/assets/nixpkgs/GIT-REVISION"
if [ -z "${NIXPKGS_REF:-}" ] && [ -f "$ASSET" ]; then
  want_rev=$(cat "$REVFILE" 2>/dev/null || echo unknown)
  have_rev=$(cat "$SRC/.source-revision" 2>/dev/null || echo none)
  if [ "$have_rev" = "$want_rev" ]; then
    log "nixpkgs source: $SRC (revision $have_rev, already unpacked)"
  else
    log "unpacking bundled nixpkgs source ($want_rev) to $SRC ..."
    rm -rf "$SRC.new" && mkdir -p "$SRC.new"
    tar xJf "$ASSET" -C "$SRC.new" --strip-components=1
    rm -rf "$SRC" && mv "$SRC.new" "$SRC"
    echo "$want_rev" > "$SRC/.source-revision"
    log "nixpkgs source unpacked: $want_rev"
  fi
  REF="path:$SRC"
else
  [ -n "${NIXPKGS_REF:-}" ] || warn "bundled nixpkgs source absent ($ASSET) - evaluating definitions from $REF over the network (NOT reproducible)"
  REF="${NIXPKGS_REF:-github:NixOS/nixpkgs/nixos-unstable}"
fi
log "nixpkgs ref: $REF"

# Re-entrancy: remember successfully added refs in /var/lib/nixarchy-deploy so
# an unchanged re-run skips the (still per-package flake-eval) installs.
# The state file is invalidated whenever the nixpkgs source changes.
STATE_DIR=/var/lib/nixarchy-deploy
mkdir -p "$STATE_DIR"
S20="$STATE_DIR/s20-done"
SRC_SIG="$REF"
if [[ "$REF" == path:* ]]; then
  SRC_SIG="path:$(cat /opt/nixpkgs-src/.source-revision 2>/dev/null || echo unknown)"
  # The revision alone does NOT capture the tarball content: recompressing the
  # same rev (or a repackaged asset) changes the bytes but not the rev, which
  # would leave a stale /opt/nixpkgs-src in place. Include the bundled asset's
  # sha so any content change invalidates the unpacked source.
  NIXPKGS_ASSET="$REPO_ROOT/assets/nixpkgs/nixpkgs-unstable-nixexprs.tar.xz"
  if [ -f "$NIXPKGS_ASSET" ]; then
    SRC_SIG="$SRC_SIG+asset:$(sha256sum "$NIXPKGS_ASSET" | cut -c1-12)"
  fi
fi
# The package list is part of the signature too: adding an attr (e.g. jq for
# omarchy-theme-set) must invalidate the per-attr cache, otherwise the new
# package is silently skipped on re-runs.
ARCH_EXTRA_LIST="$REPO_ROOT/files/package-list.$(uname -m).txt"
SRC_SIG="$SRC_SIG+list:$(sha256sum "$REPO_ROOT/files/package-list.txt" | cut -c1-12)"
if [ -f "$ARCH_EXTRA_LIST" ]; then
  SRC_SIG="$SRC_SIG+extra:$(sha256sum "$ARCH_EXTRA_LIST" | cut -c1-12)"
fi
if [ ! -f "$S20" ] || [ "$(head -1 "$S20" 2>/dev/null)" != "sig=$SRC_SIG" ]; then
  : > "$S20"
  echo "sig=$SRC_SIG" >> "$S20"
  log "nixpkgs source signature changed or first run; package state reset"
fi

mapfile -t PKGS < <(grep -vE '^\s*(#|$)' "$REPO_ROOT/files/package-list.txt")
# Optional per-architecture extras (e.g. intel-media-driver on x86_64 only).
if [ -f "$ARCH_EXTRA_LIST" ]; then
  mapfile -t ARCH_EXTRA_PKGS < <(grep -vE '^\s*(#|$)' "$ARCH_EXTRA_LIST")
  PKGS+=("${ARCH_EXTRA_PKGS[@]}")
  log "arch extra packages ($(uname -m)): ${ARCH_EXTRA_PKGS[*]}"
fi
[ "${#PKGS[@]}" -gt 0 ] || die "package list empty"

REFS=()
for p in "${PKGS[@]}"; do REFS+=("${REF}#${p}"); done

HOME_U="/home/$DEPLOY_USER"
[ -n "$NIX_BIN" ] || die "nix binary not found (run stage 10)"
# Per-package add: machines that already carry nix-env generations can hit
# profile priority conflicts on a bulk add; retry with a raised priority.
NIXENV=(env HOME="$HOME_U" PATH="/nix/var/nix/profiles/default/bin:/usr/bin:/bin")
# Per-package progress lines: a silent loop over 30 packages looks like a
# hang; print "[i/N] attr ..." / "ok (Ns)" as we go.
miss=0
i=0
for r in "${REFS[@]}"; do
  i=$((i + 1))
  attr="${r##*#}"
  if grep -Fxq "$r" "$S20"; then
    log "[$i/${#PKGS[@]}] $attr cached (skipped)"
    continue
  fi
  log "[$i/${#PKGS[@]}] installing $attr ..."
  t0=$SECONDS
  if as_user "${NIXENV[@]}" "$NIX_BIN" profile add --accept-flake-config "$r" >/dev/null 2>&1; then
    echo "$r" >> "$S20"
    log "[$i/${#PKGS[@]}] $attr ok ($((SECONDS - t0))s)"
    continue
  fi
  if as_user "${NIXENV[@]}" "$NIX_BIN" profile add --accept-flake-config --priority 6 "$r" >/dev/null 2>&1; then
    echo "$r" >> "$S20"
    warn "[$i/${#PKGS[@]}] $attr priority conflict; re-added at priority 6 ($((SECONDS - t0))s)"
    continue
  fi
  warn "[$i/${#PKGS[@]}] $attr FAILED (details: deploy-s20-detail.log)"
  { echo "== $r == $(date +%T)"; as_user "${NIXENV[@]}" "$NIX_BIN" profile add --accept-flake-config "$r" 2>&1 | tail -4; } >> "$HOME_U/deploy-s20-detail.log" 2>/dev/null || true
  miss=$((miss + 1))
done
log "packages processed: ${#PKGS[@]} (failures: $miss)"

# Verify the key binaries landed in the profile.
miss=0
for b in start-hyprland quickshell fcitx5 chromium foot; do
  if [ -e "$HOME_U/.nix-profile/bin/$b" ]; then
    log "bin: $b ok"
  else
    warn "bin: $b MISSING from profile"
    miss=1
  fi
done
[ "$miss" -eq 0 ] || warn "some binaries missing; re-run stage 20 or check cache reachability"
log "stage 20 OK"