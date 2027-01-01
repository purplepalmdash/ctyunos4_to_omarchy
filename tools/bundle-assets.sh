#!/usr/bin/env bash
# bundle-assets.sh - build the offline `assets/` bundle for ctyunos-omarchy-online.
#
# The git snapshot deliberately ships WITHOUT assets/ (~199 MB of offline media).
# This script reconstructs that bundle from its public sources and produces:
#   assets/
#     ├── SHA256SUMS.txt
#     ├── nix/nix-<ver>/nix-<ver>-x86_64-linux.tar.xz
#     ├── nix/nix-<ver>/nix-<ver>-aarch64-linux.tar.xz
#     ├── nixpkgs/nixpkgs-unstable-nixexprs.tar.xz
#     ├── nixpkgs/GIT-REVISION
#     ├── omarchy-v<ver>.tar.gz
#     └── omarchy-backgrounds.tar.gz
# matching docs/OFFLINE-ASSETS.md §0 exactly, so a machine with this assets/
# dir + the repo reaches the SAME "zero-overseas" deploy as the release zip.
#
# Usage:
#   ./tools/bundle-assets.sh                     # full download + assemble
#   ./tools/bundle-assets.sh --backgrounds <file|url>   # override wallpapers
#                                                    (file=final bundle, url=repo archive)
#   ./tools/bundle-assets.sh --skip-download    # reuse existing files, only rebuild sums
#   ./tools/bundle-assets.sh --dry-run          # mock/small self-test, no real downloads
#   ./tools/bundle-assets.sh --zip              # also pack ctyunos-omarchy-online-<date>.zip
#   ./tools/bundle-assets.sh --out /tmp/assy    # write assets/ elsewhere
#
# Env overrides: NIX_VERSION OMARCHY_VERSION NIXPKGS_REVISION NIXPKGS_URL
#                OMARCHY_URL BACKGROUNDS_REPO BACKGROUNDS_TAG BACKGROUNDS_URL
#                BACKGROUNDS_FILE
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(pwd)"

NIX_VERSION="${NIX_VERSION:-2.36.1}"
OMARCHY_VERSION="${OMARCHY_VERSION:-4.6.0}"
NIXPKGS_REVISION="${NIXPKGS_REVISION:-1e69be93f90631933f1b6cb823bc985c152d2575}"
# Reproducibility first: fetch the EXACT pinned nixpkgs revision from GitHub so
# the rebuilt bundle matches the release zip byte-for-byte in content. TUNA only
# serves the *latest* nixexprs (its current rev differs from the pinned one), so
# it cannot reproduce this snapshot. Override with NIXPKGS_URL if you really want
# a different source (e.g. TUNA current: .../nix-channels/nixos-unstable/nixexprs.tar.xz).
NIXPKGS_URL="${NIXPKGS_URL:-https://github.com/NixOS/nixpkgs/archive/${NIXPKGS_REVISION}.tar.gz}"
OMARCHY_URL="${OMARCHY_URL:-https://github.com/omacom/omarchy/archive/refs/tags/v${OMARCHY_VERSION}.tar.gz}"
# Wallpapers ship from the public omacom/omarchy-themes-backgrounds repo (the
# stills the nix package omarchy-themes-backgrounds installs). Default to the
# tag matching the 20261228 release; override with --backgrounds or env.
BACKGROUNDS_REPO="${BACKGROUNDS_REPO:-omacom/omarchy-themes-backgrounds}"
BACKGROUNDS_TAG="${BACKGROUNDS_TAG:-v2026.12.28}"
BACKGROUNDS_URL="${BACKGROUNDS_URL:-https://github.com/${BACKGROUNDS_REPO}/archive/refs/tags/${BACKGROUNDS_TAG}.tar.gz}"
BACKGROUNDS_FILE="${BACKGROUNDS_FILE:-}"

OUT_DIR="${OUT_DIR:-$REPO_ROOT/assets}"
DRY_RUN=0; SKIP_DOWNLOAD=0; MAKE_ZIP=0
BACKGROUND_SRC=""

usage() { sed -n '2,22p' "$0"; exit "${1:-0}"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --backgrounds) BACKGROUND_SRC="$2"; shift 2 ;;
    --backgrounds-url) BACKGROUND_SRC="$2"; shift 2 ;;
    --backgrounds-file) BACKGROUND_SRC="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --skip-download) SKIP_DOWNLOAD=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --zip) MAKE_ZIP=1; shift ;;
    -h|--help) usage 0 ;;
    *) echo "unknown argument: $1 (see --help)" >&2; usage 1 ;;
  esac
done

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '[%s] WARN: %s\n'  "$(date +%H:%M:%S)" "$*" >&2; }
die()  { printf '[%s] FATAL: %s\n' "$(date +%H:%M:%S)" "$*" >&2; exit 1; }

# Pick the wallpaper source: explicit file > explicit URL > repo tag auto > error.
# Only required when the bundle is absent (a re-run with --skip-download reuses it).
if [ -n "$BACKGROUND_SRC" ]; then
  if [ -f "$BACKGROUND_SRC" ]; then BACKGROUNDS_FILE="$BACKGROUND_SRC"; else BACKGROUNDS_URL="$BACKGROUND_SRC"; fi
fi
BG_EXISTS=0; [ -s "${OUT_DIR}/omarchy-backgrounds.tar.gz" ] && BG_EXISTS=1
if [ "$BG_EXISTS" = 0 ]; then
  [ -n "$BACKGROUNDS_FILE" ] || [ -n "$BACKGROUNDS_URL" ] || \
    die "backgrounds source required (bundle absent): --backgrounds <file|url> or BACKGROUNDS_URL/BACKGROUNDS_FILE"
fi

download() { # download <url> <dest>  (resume-capable, retried)
  local url="$1" dest="$2" attempt
  mkdir -p "$(dirname "$dest")"
  if [ -f "$dest" ]; then log "exists: $dest ($(du -h "$dest" | cut -f1))"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then
    warn "dry-run: would download $url -> $dest"
    : > "$dest"; printf 'dry-run-mock\n' > "$dest"; return 0
  fi
  for attempt in 1 2 3; do
    if curl -fSL --retry 2 -C - "$url" -o "$dest" 2>/dev/null; then return 0; fi
    if command -v wget >/dev/null 2>&1 && wget -c -q "$url" -O "$dest" 2>/dev/null; then return 0; fi
    warn "download attempt $attempt failed: $url"
    sleep 3
  done
  die "could not download $url"
}

# Ensure a downloaded tarball is really XZ (stage 20 reads it with `tar xJf`).
# GitHub archive endpoints serve gzip; TUNA's nixexprs is already xz. Recompress
# gzip/zstd inputs to xz in place so the saved .tar.xz is genuine.
as_xz() { # as_xz <file>
  local f="$1"
  [ -s "$f" ] || return 0
  if file "$f" 2>/dev/null | grep -qi 'xz compressed'; then return 0; fi
  local dir tmp
  dir="$(mktemp -d)"
  if tar xf "$f" -C "$dir" 2>/dev/null; then
    tmp="${f}.recomp"
    ( cd "$dir" && tar cJf "$tmp" . ) && mv "$tmp" "$f"
    log "recompressed $f to genuine xz"
  else
    warn "could not recompress $f to xz (stage 20 may fail to extract it)"
  fi
  rm -rf "$dir"
}

# Resolve the final destination path INSIDE OUT_DIR for a given logical name.
dest_for() { # dest_for <relpath-under-assets>
  printf '%s/%s' "$OUT_DIR" "$1"
}

NIX_TB_X86="$(dest_for "nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-x86_64-linux.tar.xz")"
NIX_TB_ARM="$(dest_for "nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-aarch64-linux.tar.xz")"
NIXPKGS_TB="$(dest_for "nixpkgs/nixpkgs-unstable-nixexprs.tar.xz")"
NIXPKGS_REV="$(dest_for "nixpkgs/GIT-REVISION")"
OMARCHY_TB="$(dest_for "omarchy-v${OMARCHY_VERSION}.tar.gz")"
BG_TB="$(dest_for "omarchy-backgrounds.tar.gz")"
SUMS="$(dest_for "SHA256SUMS.txt")"

mkdir -p "$OUT_DIR/nix/nix-${NIX_VERSION}" "$OUT_DIR/nixpkgs"

log "assembling assets/ in $OUT_DIR (nix=${NIX_VERSION}, omarchy=v${OMARCHY_VERSION}, nixpkgs rev=${NIXPKGS_REVISION:0:12}…)"

if [ "$SKIP_DOWNLOAD" != 1 ]; then
  log "source: nix tarball x86_64 = https://releases.nixos.org/nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-x86_64-linux.tar.xz"
  download "https://releases.nixos.org/nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-x86_64-linux.tar.xz" "$NIX_TB_X86"
  log "source: nix tarball aarch64 = https://releases.nixos.org/nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-aarch64-linux.tar.xz"
  download "https://releases.nixos.org/nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-aarch64-linux.tar.xz" "$NIX_TB_ARM"
  log "source: nixpkgs nixexprs = $NIXPKGS_URL"
  download "$NIXPKGS_URL" "$NIXPKGS_TB"
  [ "$DRY_RUN" = 1 ] || as_xz "$NIXPKGS_TB"
  printf '%s\n' "$NIXPKGS_REVISION" > "$NIXPKGS_REV"
  log "source: omarchy tree = $OMARCHY_URL"
  download "$OMARCHY_URL" "$OMARCHY_TB"
else
  log "skip-download: reusing any existing files"
fi

# Wallpapers: local file wins; otherwise fetch the omarchy-themes-backgrounds
# repo and repackage its theme dirs under a top-level backgrounds/ folder, so the
# bundle extracts into ~/.config/omarchy/backgrounds/<theme> as stage 40 expects.
# Skip when the bundle already exists and no explicit source was given.
if [ -s "$BG_TB" ] && [ -z "$BACKGROUND_SRC" ] && [ -z "$BACKGROUNDS_URL" ] && [ -z "$BACKGROUNDS_FILE" ]; then
  log "backgrounds: already present, skipping"
elif [ -n "$BACKGROUNDS_FILE" ]; then
  if [ ! -f "$BACKGROUNDS_FILE" ]; then die "backgrounds file not found: $BACKGROUNDS_FILE"; fi
  log "backgrounds: copying $BACKGROUNDS_FILE -> $BG_TB"
  cp -f "$BACKGROUNDS_FILE" "$BG_TB"
else
  log "backgrounds: fetching $BACKGROUNDS_URL"
  bgdir="$(mktemp -d)"
  if ! download "$BACKGROUNDS_URL" "$bgdir/bg.tar.gz"; then rm -rf "$bgdir"; die "backgrounds fetch failed"; fi
  if ! tar xzf "$bgdir/bg.tar.gz" -C "$bgdir" 2>/dev/null; then rm -rf "$bgdir"; die "backgrounds archive not a gzip tarball"; fi
  # the archive extracts to <repo>-<tag>/<theme>/...; repackage theme dirs under
  # a top-level backgrounds/ folder so stage 40's `tar xzf ... -C ~/.config/omarchy`
  # lands them at ~/.config/omarchy/backgrounds/<theme>.
  srcdir="$(find "$bgdir" -maxdepth 1 -mindepth 1 -type d | head -1)"
  [ -n "$srcdir" ] || { rm -rf "$bgdir"; die "no theme dir found in backgrounds archive"; }
  wrap="$bgdir/backgrounds"; mkdir -p "$wrap"
  shopt -s nullglob; for d in "$srcdir"/*/; do mv "$d" "$wrap/"; done; shopt -u nullglob
  # tar from bgdir so the bundle's top level is backgrounds/<theme> (stage 40
  # extracts into ~/.config/omarchy, landing at ~/.config/omarchy/backgrounds/<theme>).
  ( cd "$bgdir" && tar czf "$BG_TB" backgrounds ) || { rm -rf "$bgdir"; die "backgrounds repackage failed"; }
  n_themes=$(ls "$wrap" 2>/dev/null | wc -l)
  rm -rf "$bgdir"
  log "backgrounds: packaged $n_themes theme dirs under backgrounds/"
fi

# Every asset must be present before we trust the bundle.
for f in "$NIX_TB_X86" "$NIX_TB_ARM" "$NIXPKGS_TB" "$NIXPKGS_REV" "$OMARCHY_TB" "$BG_TB"; do
  [ -s "$f" ] || die "missing/empty asset: $f"
done

# Write SHA256SUMS.txt with paths relative to the repo root (assets/...), so
# `sha256sum -c assets/SHA256SUMS.txt` works from the repo root and matches the
# release zip layout (the bundle is meant to live at <repo>/assets/).
log "writing $SUMS"
relpath() { printf 'assets/%s' "${1#"$OUT_DIR"/}"; }
{
  for f in "$NIX_TB_X86" "$NIX_TB_ARM" "$NIXPKGS_TB" "$OMARCHY_TB" "$BG_TB"; do
    ( cd "$REPO_ROOT" && sha256sum "$(relpath "$f")" )
  done
} > "$SUMS"

# Self-check: the bundle must verify against its own sums.
if (cd "$REPO_ROOT" && sha256sum -c "$SUMS" >/dev/null 2>&1); then
  log "checksums: all match ($SUMS)"
else
  die "generated SHA256SUMS.txt does not verify; bundle is inconsistent"
fi

# Mirror the release layout: assets/README.md describing the bundle (the release
# zip ships it; the git repo does not, since assets/ is gitignored).
if [ ! -f "$OUT_DIR/README.md" ]; then
  cat > "$OUT_DIR/README.md" <<EOF
# assets/ (offline bundle)

Built by tools/bundle-assets.sh for ctyunos-omarchy-online.

- nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-x86_64-linux.tar.xz   (Nix installer, x86_64)
- nix/nix-${NIX_VERSION}/nix-${NIX_VERSION}-aarch64-linux.tar.xz  (Nix installer, aarch64)
- nixpkgs/nixpkgs-unstable-nixexprs.tar.xz + GIT-REVISION          (nixpkgs source, rev ${NIXPKGS_REVISION})
- omarchy-v${OMARCHY_VERSION}.tar.gz                                (omarchy desktop tree)
- omarchy-backgrounds.tar.gz                                       (24 theme wallpaper sets)
- SHA256SUMS.txt                                                    (integrity)

Verify with:  sha256sum -c assets/SHA256SUMS.txt   (from the repo root)
EOF
  log "wrote assets/README.md (release-layout mirror)"
fi

log "assets/ assembled:"
du -sh "$OUT_DIR" | sed 's/^/  total: /'
find "$OUT_DIR" -type f -printf '  %p  (%s bytes)\n' | sort

if [ "$MAKE_ZIP" = 1 ]; then
  stamp="$(date +%Y%m%d)"
  zipname="${REPO_ROOT}/ctyunos-omarchy-online-${stamp}.zip"
  log "packing release zip: $zipname"
  if [ "$DRY_RUN" = 1 ]; then
    warn "dry-run: would zip repo + assets/ -> $zipname"
  else
    # Stage the bundle under repo/assets so the zip mirrors the release layout
    # (repo files + assets/). OUT_DIR may live elsewhere, so copy it in.
    staged=0
    if [ "$OUT_DIR" != "$REPO_ROOT/assets" ]; then
      rm -rf "$REPO_ROOT/assets"
      cp -a "$OUT_DIR" "$REPO_ROOT/assets"
      staged=1
    fi
    ( cd "$REPO_ROOT" && zip -qr "$zipname" . -x '.git/*' '*.log' 'result' '.direnv/*' 'node_modules/*' '*.qcow2' '*.tmp' '.DS_Store' 'ctyunos-omarchy-online-*.zip' ) || die "zip failed"
    [ "$staged" = 1 ] && rm -rf "$REPO_ROOT/assets"
    sha256sum "$zipname" > "${zipname}.sha256"
    log "zip ready: $zipname ($(du -h "$zipname" | cut -f1)) + ${zipname}.sha256"
  fi
fi

log "DONE: $OUT_DIR is a complete offline assets bundle (structure matches docs/OFFLINE-ASSETS.md §0)"
