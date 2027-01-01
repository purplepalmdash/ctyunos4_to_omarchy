#!/usr/bin/env bash
# Shared helpers for ctyunos-omarchy-online.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '[%s] WARN: %s\n'  "$(date +%H:%M:%S)" "$*" >&2; }
die()  { printf '[%s] FATAL: %s\n' "$(date +%H:%M:%S)" "$*" >&2; exit 1; }

need_root() { [ "$(id -u)" -eq 0 ] || die "this stage must run as root (use: sudo ./deploy.sh)"; }

# Target desktop user (overridable: DEPLOY_USER=name ./deploy.sh)
DEPLOY_USER="${DEPLOY_USER:-vagrant}"
export DEPLOY_USER
deploy_uid() { id -u "$DEPLOY_USER"; }
as_user() { sudo -u "$DEPLOY_USER" -H "$@"; }

# Substitute @USER@ / @UID@ / @HOME@ placeholders in a file.
render_tmpl() { # render_tmpl <src> <dst>
  local src="$1" dst="$2" uid
  uid="$(deploy_uid)"
  sed -e "s|@USER@|${DEPLOY_USER}|g" \
      -e "s|@UID@|${uid}|g" \
      -e "s|@HOME@|/home/${DEPLOY_USER}|g" \
      "$src" > "$dst"
}

# First existing glob match in /nix/store ("" when none).
store1() { ls -d /nix/store/$1 2>/dev/null | head -1 || true; }

# Nix binary: sudo/root PATHs on CTyunOS do not include the nix profile.
export PATH="/nix/var/nix/profiles/default/bin:$PATH"
if command -v nix >/dev/null 2>&1; then
  NIX_BIN="$(command -v nix)"
elif [ -x /nix/var/nix/profiles/default/bin/nix ]; then
  NIX_BIN=/nix/var/nix/profiles/default/bin/nix
else
  NIX_BIN=""
fi
export NIX_BIN

http_ok() { # http_ok <url> [timeout-s]
  local url="$1" t="${2:-8}"
  curl -sS -o /dev/null --connect-timeout "$t" --max-time $((t + 4)) -I "$url" 2>/dev/null
}

# Offline-asset audit. The git snapshot deliberately ships WITHOUT assets/,
# so "why did the deploy use the network?" must be answered BEFORE the run,
# not after 15 minutes of downloads. Prints one line per asset with the stage
# that consumes it, verifies SHA256SUMS.txt, and hard-stops on a mismatch
# (corrupt/altered asset) unless ASSET_STRICT=0.
audit_assets() {
  local missing=0 line path stage
  log "asset audit: $REPO_ROOT/assets"
  for line in \
    "assets/nix/*/nix-*.tar.xz|10 offline Nix install" \
    "assets/nixpkgs/nixpkgs-unstable-nixexprs.tar.xz|20 nixpkgs package definitions" \
    "assets/omarchy-v4.6.0.tar.gz|30 omarchy desktop tree" \
    "assets/omarchy-backgrounds.tar.gz|40 theme wallpapers"; do
    path="${line%%|*}"; stage="${line##*|}"
    if ls -d "$REPO_ROOT"/$path >/dev/null 2>&1; then
      log "  OK      $path  -> stage $stage"
    else
      missing=$((missing + 1))
      warn "  MISSING $path -> stage $stage WILL fall back to the network"
    fi
  done
  if [ -f "$REPO_ROOT/assets/SHA256SUMS.txt" ]; then
    if (cd "$REPO_ROOT" && sha256sum -c assets/SHA256SUMS.txt >/dev/null 2>&1); then
      log "  checksums: all match assets/SHA256SUMS.txt"
    elif [ "${ASSET_STRICT:-1}" = "1" ]; then
      warn "  checksums: MISMATCH - assets are corrupt or were altered/truncated in transit"
      bad=$(cd "$REPO_ROOT" && sha256sum -c assets/SHA256SUMS.txt 2>&1 | grep -v ': OK$' | head -6 || true)
      if [ -n "$bad" ]; then printf '%s\n' "$bad" | while IFS= read -r l; do warn "  $l"; done; fi
      warn "  hint: if you swapped the Nix tarball for another arch (docs/ARM64-RPI4.md),"
      warn "        update the matching line in assets/SHA256SUMS.txt (docs/OFFLINE-ASSETS.md §3)"
      die "refusing to deploy with invalid assets (ASSET_STRICT=0 to override)"
    else
      warn "  checksums: MISMATCH (continuing because ASSET_STRICT=0)"
    fi
  else
    warn "  no assets/SHA256SUMS.txt - cannot verify asset integrity"
  fi
  if [ "$missing" -gt 0 ]; then
    warn "$missing offline asset(s) missing: this run WILL pull them over the network."
    warn "The git snapshot excludes assets/ by design (~176M). Get them from the"
    warn "maintainer's release zip and unpack them so that $REPO_ROOT/assets/ matches"
    warn "docs/OFFLINE-ASSETS.md, then re-run for a zero-overseas-traffic deploy."
    [ "${REQUIRE_ASSETS:-0}" = "1" ] && die "REQUIRE_ASSETS=1 but assets are missing"
  fi
  return 0
}

# SELinux-aware relabel: when SELinux is present and active (Enforcing/Permissive),
# run restorecon on the deployment-written paths so they carry a valid context
# (setuid wrapper, /usr/bin symlinks, polkit/sudoers rules, PAM service, tree).
# No-op when SELinux is unavailable (CTyunOS default) or restorecon is missing.
selinux_relabel() {
  command -v getenforce >/dev/null 2>&1 || return 0
  local mode; mode="$(getenforce 2>/dev/null || echo Disabled)"
  case "$mode" in Disabled|"") log "SELinux: disabled (no relabel needed)"; return 0 ;; esac
  command -v restorecon >/dev/null 2>&1 || { warn "SELinux $mode but no restorecon; skipping relabel"; return 0; }
  log "SELinux $mode: restorecon on deployment paths"
  local p
  for p in "$@"; do
    [ -e "$p" ] || continue
    restorecon -R "$p" >/dev/null 2>&1 || warn "restorecon failed on $p"
  done
}