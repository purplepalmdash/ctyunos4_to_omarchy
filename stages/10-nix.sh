#!/usr/bin/env bash
# 10-nix: install Nix (daemon) if absent, configure substituters + flakes,
# ensure nixbld build users and linger for the target user.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

if [ -n "${NIX_BIN:-}" ]; then
  log "nix present: $NIX_BIN ($($NIX_BIN --version 2>/dev/null || true))"
elif [ -x /nix/var/nix/profiles/default/bin/nix ] && [ -f /etc/systemd/system/nix-daemon.service ]; then
  log "nix already installed: $(/nix/var/nix/profiles/default/bin/nix --version) - skipping installer"
  NIX_BIN=/nix/var/nix/profiles/default/bin/nix
  systemctl enable --now nix-daemon.socket nix-daemon.service 2>/dev/null || true
else
  log "installing Nix (daemon mode) ..."
  ok=0
  # Bundled-asset first: the official installer tarball is self-contained
  # (its store/ ships inside), so unpack it and run the in-tarball install
  # script directly - zero network. Falls through to the network path on
  # any failure or when no asset is bundled.
  # The official installer aborts when its pre-install backup already exists
  # (leftover from an earlier install). Clean stale backups following the
  # installer's own cleanup guidance: drop them when they carry nothing
  # Nix-related, move them aside when they do.
  # The official installer aborts when ITS OWN backup file already exists
  # ("/etc/profile.d/nix.sh.backup-before-nix ... already exists"), which
  # silently pushes the deploy onto the network path even when the bundled
  # tarball is fine. That happens on any machine that had Nix before (e.g.
  # right after revert_to_ctyunos.sh, which leaves the shell hooks behind).
  # Sweep every backup the installer may have written, wherever it is:
  # keep nix-related ones aside for inspection, drop the rest.
  for bak in $(find /etc -maxdepth 3 -name '*backup-before-nix*' -type f 2>/dev/null); do
    if grep -qi nix "$bak" 2>/dev/null; then
      mv "$bak" "${bak}.old.$(date +%s)"
      log "moved stale nix-related backup aside: $bak"
    else
      rm -f "$bak"
      log "removed stale backup: $bak"
    fi
  done
  # And the shell hooks of a half-removed Nix (no /nix but hooks present):
  # the installer treats them as an existing install and refuses.
  if [ ! -e /nix ] && ls /etc/profile.d/nix.sh /etc/profile.d/nix.fish >/dev/null 2>&1; then
    rm -f /etc/profile.d/nix.sh /etc/profile.d/nix.fish
    log "removed orphan Nix shell hooks (/etc/profile.d/nix.sh,nix.fish) without /nix"
  fi
  # Pick the Nix tarball matching the host arch. Both arch tarballs may sit
  # side by side under assets/nix/ (one delivery zip serving x86_64 + aarch64)
  # and a blind `head -1` would pick aarch64 on x86_64 (lexicographic order),
  # the installer would fail and the run would silently fall back to network.
  local_tb=$(ls "$REPO_ROOT"/assets/nix/*/*-"$(uname -m)"-linux.tar.xz 2>/dev/null | head -1 || true)
  if [ -z "$local_tb" ]; then
    local_tb=$(ls "$REPO_ROOT"/assets/nix/*/*.tar.xz 2>/dev/null | head -1 || true)
    [ -z "$local_tb" ] || warn "no bundled Nix tarball for $(uname -m); found $(basename "$local_tb") (wrong arch?) - installer will likely fail and fall back to the network"
  fi
  [ -n "$local_tb" ] || warn "no bundled Nix tarball under assets/nix/ - installing Nix over the network"

  # SELinux: the Nix installer refuses to run when SELinux is enabled
  # ("Nix does not work with selinux enabled yet!", NixOS/nix#2374). OpenEuler
  # ships SELinux Enforcing; CTyunOS ships it Disabled. Disable it for the
  # install on enforcing hosts (setenforce 0 now + persist in the config) so the
  # installer can proceed. This is required, not optional, on such hosts.
  if command -v getenforce >/dev/null 2>&1; then
    se="$(getenforce 2>/dev/null || echo Disabled)"
    if [ "$se" != "Disabled" ] && [ "$se" != "" ]; then
      warn "SELinux $se: Nix installer requires SELinux disabled (NixOS/nix#2374); disabling for install"
      setenforce 0 2>/dev/null || true
      for cfg in /etc/selinux/config /etc/selinux/$([ -d /etc/selinux ] && ls /etc/selinux | grep -m1 -E '^targeted$|^minimum$' || echo targeted)/config; do
        [ -f "$cfg" ] && sed -i 's/^SELINUX=enforcing/SELINUX=disabled/' "$cfg" 2>/dev/null || true
      done
      log "SELinux disabled for Nix install (re-enable manually after if desired)"
    fi
  fi

  if [ "$ok" -eq 0 ] && [ -z "${NIX_TARBALL_PREFIX:-}" ] && [ -n "$local_tb" ]; then
    log "bundled Nix tarball found: $local_tb (self-contained install, no network)"
    tmpd=$(mktemp -d)
    # --no-channel-add: this delivery never uses nix-channel (stage 20 is
    # flake-based); without the flag the installer's final "nix-channel
    # --update nixpkgs" hangs forever behind a slow overseas link.
    # stdin from /dev/null: the installer otherwise asks "Ready to continue?"
    # and HANGS when it is started from a terminal (it auto-answers with no TTY).
    if tar xJf "$local_tb" -C "$tmpd" && sh "$tmpd"/nix-*/install --daemon --no-modify-profile --no-channel-add < /dev/null; then
      ok=1
      log "Nix installed from bundled asset"
    else
      warn "bundled asset install failed; falling back to network"
    fi
    rm -rf "$tmpd"
  fi
  if [ "$ok" -eq 0 ]; then
    # NIX_INSTALL_URL lets you point at a mirror; default is the official script.
    URL="${NIX_INSTALL_URL:-https://nixos.org/nix/install}"
    curl -sSfL "$URL" -o /tmp/nix-install.sh || wget -qO /tmp/nix-install.sh "$URL"
    EXTRA=()
    [ -n "${NIX_TARBALL_PREFIX:-}" ] && EXTRA=(--tarball-url-prefix "$NIX_TARBALL_PREFIX")
    # releases.nixos.org can stall mid-transfer; a human just retries.
    for attempt in 1 2 3; do
      [ "$ok" -eq 1 ] && break
      if sh /tmp/nix-install.sh --daemon --no-modify-profile --no-channel-add "${EXTRA[@]}" < /dev/null; then ok=1; break; fi
      warn "nix installer attempt $attempt failed; retrying"
      sleep 5
    done
  fi
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh 2>/dev/null || true
  [ -x /nix/var/nix/profiles/default/bin/nix ] || die "nix installation failed"
  NIX_BIN=/nix/var/nix/profiles/default/bin/nix
fi

mkdir -p /etc/nix
conf=/etc/nix/nix.conf
touch "$conf"
grep -q '^substituters' "$conf" || cat >> "$conf" <<'EOF'
substituters = https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store https://cache.nixos.org/
EOF
grep -q '^experimental-features' "$conf" || echo 'experimental-features = nix-command flakes' >> "$conf"
grep -q '^build-users-group' "$conf" || echo 'build-users-group = nixbld' >> "$conf"
log "nix.conf: substituters + flakes + build-users-group ensured"

# nixbld group + build users (idempotent).
if ! getent group nixbld >/dev/null; then
  groupadd -g 30000 nixbld 2>/dev/null || groupadd nixbld
  log "group nixbld created"
fi
n=0
while [ "$n" -lt 32 ]; do
  u="nixbld$n"
  if ! id "$u" >/dev/null 2>&1; then
    useradd -g nixbld -G nixbld -d /var/empty -s /sbin/nologin -c "Nix build user $n" "$u" 2>/dev/null \
      || useradd -g "$(getent group nixbld | cut -d: -f1)" -d /var/empty -s /sbin/nologin "$u"
  fi
  n=$((n + 1))
done
log "nixbld users: $(id -nG nixbld0 2>/dev/null >/dev/null && echo ok || echo present)"

loginctl enable-linger "$DEPLOY_USER" && log "linger enabled for $DEPLOY_USER"
log "stage 10 OK"