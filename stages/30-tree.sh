#!/usr/bin/env bash
# 30-tree: fetch upstream omarchy v4.6.0 (public GitHub) and apply the
# small site overlay (configs/scripts only; binaries come from nix).
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

TREE=/opt/omarchy
URL="${OMARCHY_URL:-https://github.com/omacom/omarchy/archive/refs/tags/v4.6.0.tar.gz}"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1
ASSET="$REPO_ROOT/assets/omarchy-v4.6.0.tar.gz"

# Re-entrancy: skip only when the installed tree matches BOTH the source
# tarball signature and the current site-overlay signature; any change
# (new tarball, edited overlay) triggers a clean reinstall.
OVERLAY_SIG=$(find "$REPO_ROOT/files/overlay" -type f -print0 | sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | cut -d" " -f1)
if [ -f "$ASSET" ]; then
  ASSET_SIG=$(sha256sum "$ASSET" | cut -d" " -f1)
else
  ASSET_SIG="url:$URL"
fi
DESIRED_SIG="${ASSET_SIG}:${OVERLAY_SIG}"
if [ -f "$TREE/.omarchy-version" ] && [ "$FORCE" -eq 0 ] && [ "$(cat "$TREE/.ctyunos-sig" 2>/dev/null)" = "$DESIRED_SIG" ]; then
  log "tree up-to-date: $(cat "$TREE/.omarchy-version") (source+overlay signature match; use --force to redo)"
  log "stage 30 OK"
  exit 0
fi

TMP="$(mktemp -d /tmp/omarchy-tree.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
if [ -f "$ASSET" ]; then
  log "using bundled omarchy tarball: $ASSET"
  cp "$ASSET" "$TMP/tree.tar.gz"
else
  log "downloading $URL"
  warn "bundled omarchy tree absent ($ASSET) - downloading the desktop tree from the network"
  curl -fSL "$URL" -o "$TMP/tree.tar.gz" || wget -O "$TMP/tree.tar.gz" "$URL"
fi

if [ -n "${OMARCHY_SHA256:-}" ]; then
  echo "$OMARCHY_SHA256  $TMP/tree.tar.gz" | sha256sum -c - || die "checksum mismatch"
  log "sha256 verified"
else
  warn "OMARCHY_SHA256 not set; skipping checksum verification"
fi

mkdir -p "$TREE"
tar -xzf "$TMP/tree.tar.gz" -C "$TREE" --strip-components=1
# Site overlay: config/script deltas vs. the nixarchy-flavored tree.
cp -a "$REPO_ROOT/files/overlay/." "$TREE/"
echo "4.6.0+ctyunos-overlay" > "$TREE/.omarchy-version"
echo "$DESIRED_SIG" > "$TREE/.ctyunos-sig"
chmod -R a+rX "$TREE"
log "tree installed at $TREE ($(du -sh "$TREE" | cut -f1))"
log "stage 30 OK"