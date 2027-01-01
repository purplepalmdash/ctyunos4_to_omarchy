# openeuler-omarchy-online

English | [简体中文](README.zh-CN.md)

One-click **online** deployment of the [omarchy](https://github.com/omacom/omarchy)
Hyprland desktop (as shipped by [nixarchy](https://github.com/olafkfreund/nixarchy))
on a bare **openEuler 24.03 (LTS-SP4)** machine (x86_64 — verified on a real VM,
`RESULT: PASS=57 FAIL=0`), with **Simplified Chinese** input method (fcitx5 +
Pinyin) out of the box. It also runs unchanged on **CTyunOS 4**, openEuler's
OpenEuler-lineage sibling (same rpm/dnf systemd userland), and on aarch64
(verified on a Raspberry Pi 4B, see [`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md)).

> **⚠️ `git clone` is NOT enough for an offline deploy.** The `assets/`
> directory (~199 MB of offline media: Nix installer tarballs, nixpkgs source
> tree, omarchy tree, wallpapers) is **intentionally excluded from git** (see
> [`.gitignore`](.gitignore)). A bare `git clone` will deploy, but it silently
> falls back to the network for every missing asset. To deploy **zero-overseas**,
> either unpack the maintainer's release zip (`assets/` inside it), or rebuild
> the bundle yourself with [`tools/bundle-assets.sh`](tools/bundle-assets.sh)
> (then run the deploy). Details: [`docs/OFFLINE-ASSETS.md`](docs/OFFLINE-ASSETS.md).

The desktop tree (omarchy v4.6.0, arch-independent), the Nix installer, the
nixpkgs package definitions and the wallpapers are **bundled under `assets/`**
(see [`assets/README.md`](assets/README.md)), so a deployment reads only local
files and produces **zero overseas network traffic**. Runtime binaries
(hyprland, chromium, …) are still resolved at install time from the nixpkgs
definitions via the configured substituters (TUNA first). `assets/` holds only
definitions, scripts and wallpapers — no runtime binary blobs.

![omarchy desktop on a Raspberry Pi 4B running CTyunOS 4 (aarch64)](docs/img/rpi-demo.gif)

*Real hardware — Raspberry Pi 4B (8 GB, aarch64), CTyunOS 4 25.07: OMARCHY boot
splash → desktop (jade-horse theme) → app launcher → Chromium → theme switch
(lupine) → lock screen → unlock. 14 s highlights of a 4½ min recording; the
[sharper MP4](docs/img/rpi-demo.mp4) and stills are in
[`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md).*

**China-mainland note:** with `assets/` in place the deployment makes zero
overseas downloads — the Nix installer tarball, nixpkgs definitions, omarchy
tree and wallpapers are local; runtime closure substitutes go through TUNA
first (written into `/etc/nix/nix.conf` by stage 10). No domestic mirror
carries the Nix installer tarball itself (measured 2026-12-21: TUNA/USTC/NJU/
BFSU/Aliyun/ZJU/SJTUG 404, Huawei Cloud returns a fake 200 HTML page), which
is why it is bundled — and why the git snapshot (assets excluded by design)
falls back to `releases.nixos.org` unless you put `assets/` back from the
release zip. For LAN installs pre-download it once and serve it via
`NIX_TARBALL_PREFIX=http://lan-host:port/`, or resume it with `curl -C -` and
point the prefix at a `file:///` URL. Details: `docs/TIMINGS.md` §四.

## Quick start

```sh
git clone <this repo> && cd ctyunos-omarchy-online
sudo bash install.sh      # unattended + quiet, one shot; transcript -> install-<ts>.log
```

`install.sh` is the silent entry point: no prompts, console shows only stage
markers / warnings / a heartbeat, and it ends with `==> DONE in N min RESULT:
PASS=57 FAIL=0`. Use `sudo bash install.sh --verbose` (or `sudo ./deploy.sh`)
to stream every step. `deploy.sh` is the underlying engine and accepts
`--yes` / `--quiet` / `--log <file>` on its own.

Requirements: root on the target, outbound HTTPS, ~6 GB free disk.
Re-running is safe (idempotent repair).

Options (environment variables):

| variable | default | meaning |
|---|---|---|
| `DEPLOY_USER` | `vagrant` | desktop user to provision |
| `NIXPKGS_REF` | `github:NixOS/nixpkgs/nixos-unstable` | pin the package closure |
| `OMARCHY_URL` | upstream v4.6.0 tarball | alternate desktop tree source |
| `OMARCHY_SHA256` | – | verify the downloaded tree |
| `NIX_INSTALL_URL` | official Nix installer | alternate installer |

Stages can be run individually: `sudo ./deploy.sh --only 20`, `--skip 50`.

## OpenEuler landing

This branch targets **openEuler 24.03 (LTS-SP4)** as the primary audience
(CTyunOS 4 is its OpenEuler-lineage sibling and works unchanged). Verified on a
real openEuler 24.03 SP4 VM: `sudo bash install.sh` → **`RESULT: PASS=57 FAIL=0`**.

openEuler differs from CTyunOS 4 in exactly one substantive way — **SELinux is
Enforcing** (CTyunOS ships it Disabled). The deployment handles it:

- **stage 10** disables SELinux before the Nix install (the Nix installer refuses
  to run under SELinux, NixOS/nix#2374) — `setenforce 0` + `/etc/selinux/config`;
- **stage 40** runs `restorecon -R` on every path it writes (setuid wrapper,
  `/usr/bin` links, polkit/sudoers rules, PAM service, omarchy tree);
- plus two robustness fixes exercised on openEuler: the `secure_path` grep no
  longer aborts under `set -e` when the sudoers format differs, and the stage-20
  re-entrancy signature now tracks the nixpkgs asset hash (a repackaged tarball
  re-unpacks).

Full record: [`docs/OPENEULER.md`](docs/OPENEULER.md) · comparison:
[`docs/OPENEULER-comparison.md`](docs/OPENEULER-comparison.md).

## Stages

| stage | what it does |
|---|---|
| `00-prereq` | arch/OS/tools/network checks; `input`/`render`/`video`/`audio` groups |
| `10-nix` | install Nix daemon if missing; substituters + flakes; nixbld users; linger |
| `20-packages` | `nix profile install` of the runtime closure (hyprland, quickshell, chromium, fcitx5, CJK fonts, …) |
| `30-tree` | download omarchy v4.6.0 to `/opt/omarchy`, apply `files/overlay/` |
| `40-config` | session script, systemd units, PAM lock screen, fonts, user session graph |
| `50-chinese` | fcitx5 Pinyin profile + IM environment variables |
| `60-verify` | hard checks of every precondition (non-zero exit on FAIL) |

## Assets

> The `assets/` directory (~199M of offline media with both Nix arches: nix
> tarballs, nixpkgs source tree, omarchy tree, wallpapers) is **not** kept in
> this git repo; obtain it from the maintainer's release zip
> (`ctyunos-omarchy-online-20261228.zip`, dual-arch) and place it under
> `assets/` with the structure described in this section — **or rebuild it
> yourself** with [`tools/bundle-assets.sh`](tools/bundle-assets.sh).

Everything the install needs from overseas sources is vendored locally under
`assets/` (~199 MB total in the 20261228 zip), making deployment fully offline
/ zero-overseas:

| file | size | what it is | used by |
|---|---|---|---|
| `nix/nix-2.36.1/nix-2.36.1-<arch>-linux.tar.xz` | 26–27M | official Nix 2.36.1 installer — x86_64-linux or aarch64-linux, matching the target host (stage 10 picks the tarball found under `assets/nix/*/*.tar.xz`) | stage 10 |
| `nixpkgs/nixpkgs-unstable-nixexprs.tar.xz` | 38M | nixpkgs unstable nixexprs snapshot (package definitions) | stage 20 |
| `nixpkgs/GIT-REVISION` | – | commit of the nixpkgs snapshot (reproducibility) | stage 20 |
| `omarchy-v4.6.0.tar.gz` | 24M | upstream omarchy v4.6.0 tree (menu/session/i18n/icons) | stage 30 |
| `omarchy-backgrounds.tar.gz` | 84M | 24 theme wallpaper sets | stage 40 |
| `SHA256SUMS.txt` | – | sha256 of the five bundles (x86_64 + aarch64 Nix tarballs, nixpkgs, omarchy tree, wallpapers) | integrity check |

Largest single file is 84M (< GitHub's 100M limit). Details: [`assets/README.md`](assets/README.md).
**How to use them** (pre-deploy checks, per-stage consumption, missing-asset
behaviour, version swaps, fully-offline recipes): [`docs/OFFLINE-ASSETS.md`](docs/OFFLINE-ASSETS.md).

## Desktop audio & vim

The session brings up the same three **user-level** audio services upstream
omarchy manages (`pipewire`, `pipewire-pulse`, `wireplumber`; see
`/opt/omarchy/bin/omarchy-restart-audio`), with the nixpkgs socket units
ported verbatim (pipewire.service `Requires=` them) and upstream's bluetooth
wireplumber tweak installed into `~/.config/wireplumber`. Volume UI is the
shell's audio panel (wpctl). `vim` ships in the package list. On x86_64 the
profile also carries `intel-media-driver` + `libva-utils` (via
`files/package-list.x86_64.txt`), and both the session and
`/etc/profile.d/nixarchy-vaapi.sh` export `LIBVA_DRIVERS_PATH` /
`LIBVA_DRIVER_NAME=iHD` for Intel VA-API hardware decode.

## Nix App Store

A graphical Nix package store ships as a subproject under [`nix-app-store/`](nix-app-store/):
Chinese UI with illustrated cards, 8 categories, 8 software bundles (39 curated packages),
search, install/uninstall with live job progress, all backed by the local nixpkgs snapshot
(`nix profile`, user-level, no root). Open **Nix 应用商店** from the omarchy app grid.

## Reverting to a bare machine

`revert_to_ctyunos.sh` is the exact inverse of `deploy.sh`: it removes the
desktop tree, every activated service (system + user units), the user nix
profile, and by default Nix itself (`--keep-nix` retains it), then restores
the getty command-line login. Idempotent; `--yes` for non-interactive runs.

```sh
sudo ./revert_to_ctyunos.sh --yes
```

Deliberately kept: GRUB/kernel/OS identity, the user password, the persistent
journal, and group *definitions* (only the user's membership is removed).

## Why this shape

* The omarchy tree is pure scripts/config (`stdenvNoCC`, arch-independent);
  binaries are resolved at run time from the user's nix profile, so no
  per-arch blob is needed in git.
* `files/overlay/` holds only the config/script deltas between upstream
  v4.6.0 and the nixarchy-flavored tree that was validated on CTyunOS 4
  (749 differing files upstream-of-tree, of which 685 are `bin/` shebang
  rewrites produced by `nix build` — those are handled by environment
  variables instead, not by vendoring).
* Lock screen uses the upstream Quickshell PAM service
  (`/etc/pam.d/omarchy-lock-password`) with Nix-provided `linux-pam`
  modules and a setuid `unix_chkpwd` wrapper (`files/session/`).

## Verified on

* CTyunOS 4 25.07 x86_64 (QEMU/KVM), Nix 2.36.1 — full desktop + lock/unlock
  proven on the reference machine (`<reference-domain>`, <reference-ip>).
* CTyunOS 4 25.07 aarch64 on **Raspberry Pi 4B** (8GB, real hardware), Nix
  2.36.1 — Hyprland 0.57.2 + quickshell 0.3.2 + fcitx5, `RESULT: PASS=44 FAIL=0`;
  details in [`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md).

## License

The overlay and scripts here are MIT (see `LICENSE`). Upstream omarchy and
nixarchy retain their own licenses.

> AI生成
