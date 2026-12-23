# ctyunos-omarchy-online

One-click **online** deployment of the [omarchy](https://github.com/omacom/omarchy)
Hyprland desktop (as shipped by [nixarchy](https://github.com/olafkfreund/nixarchy))
on a bare **CTyunOS 4 x86_64** machine, with **Simplified Chinese** input
method (fcitx5 + Pinyin) out of the box.

The desktop tree (omarchy v4.6.0, arch-independent), the Nix installer, the
nixpkgs package definitions and the wallpapers are **bundled under `assets/`**
(see [`assets/README.md`](assets/README.md)), so a deployment reads only local
files and produces **zero overseas network traffic**. Runtime binaries
(hyprland, chromium, …) are still resolved at install time from the nixpkgs
definitions via the configured substituters (TUNA first). `assets/` holds only
definitions, scripts and wallpapers — no runtime binary blobs.

**China-mainland note:** the runtime closure substitutes already go through
TUNA first (written into `/etc/nix/nix.conf` by stage 10). The one remaining
overseas fetch is the Nix *installer* tarball on `releases.nixos.org`; as of
2026-12-21 no domestic mirror carries it (measured: TUNA/USTC/NJU/BFSU/
Aliyun/ZJU/SJTUG 404, Huawei Cloud returns a fake 200 HTML page, GitHub has
no release asset). For LAN/offline installs pre-download it once and serve it
via `NIX_TARBALL_PREFIX=http://lan-host:port/`, or resume it with
`curl -C -` and point the prefix at a `file:///` URL. Details: `docs/TIMINGS.md` §四.

## Quick start

```sh
git clone <this repo> && cd ctyunos-omarchy-online
sudo bash install.sh      # unattended + quiet, one shot; transcript -> install-<ts>.log
```

`install.sh` is the silent entry point: no prompts, console shows only stage
markers / warnings / a heartbeat, and it ends with `==> DONE in N min RESULT:
PASS=44 FAIL=0`. Use `sudo bash install.sh --verbose` (or `sudo ./deploy.sh`)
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

## Stages

| stage | what it does |
|---|---|
| `00-prereq` | arch/OS/tools/network checks; `input`/`render`/`video` groups |
| `10-nix` | install Nix daemon if missing; substituters + flakes; nixbld users; linger |
| `20-packages` | `nix profile install` of the runtime closure (hyprland, quickshell, chromium, fcitx5, CJK fonts, …) |
| `30-tree` | download omarchy v4.6.0 to `/opt/omarchy`, apply `files/overlay/` |
| `40-config` | session script, systemd units, PAM lock screen, fonts, user session graph |
| `50-chinese` | fcitx5 Pinyin profile + IM environment variables |
| `60-verify` | hard checks of every precondition (non-zero exit on FAIL) |

## Assets

> The `assets/` directory (~176M of offline media: nix tarball, nixpkgs
> source tree, omarchy tree, wallpapers) is **not** kept in this git repo;
> obtain it from the maintainer's release zip and place it under `assets/`
> with the structure described in this section.

Everything the install needs from overseas sources is vendored locally under
`assets/` (~174 MB total), making deployment fully offline / zero-overseas:

| file | size | what it is | used by |
|---|---|---|---|
| `nix/nix-2.36.1/nix-2.36.1-x86_64-linux.tar.xz` | 27M | official Nix 2.36.1 installer (x86_64-linux) | stage 10 |
| `nixpkgs/nixpkgs-unstable-nixexprs.tar.xz` | 38M | nixpkgs unstable nixexprs snapshot (package definitions) | stage 20 |
| `nixpkgs/GIT-REVISION` | – | commit of the nixpkgs snapshot (reproducibility) | stage 20 |
| `omarchy-v4.6.0.tar.gz` | 24M | upstream omarchy v4.6.0 tree (menu/session/i18n/icons) | stage 30 |
| `omarchy-backgrounds.tar.gz` | 84M | 24 theme wallpaper sets | stage 40 |
| `SHA256SUMS.txt` | – | sha256 of the four bundles | integrity check |

Largest single file is 84M (< GitHub's 100M limit). Details: [`assets/README.md`](assets/README.md).
**How to use them** (pre-deploy checks, per-stage consumption, missing-asset
behaviour, version swaps, fully-offline recipes): [`docs/OFFLINE-ASSETS.md`](docs/OFFLINE-ASSETS.md).

## Desktop audio & vim

The session brings up the same three **user-level** audio services upstream
omarchy manages (`pipewire`, `pipewire-pulse`, `wireplumber`; see
`/opt/omarchy/bin/omarchy-restart-audio`), with the nixpkgs socket units
ported verbatim (pipewire.service `Requires=` them) and upstream's bluetooth
wireplumber tweak installed into `~/.config/wireplumber`. Volume UI is the
shell's audio panel (wpctl). `vim` ships in the package list.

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

* CTyunOS 4 25.07 x86_64 (QEMU/KVM), Nix 2.36.0 — full desktop + lock/unlock
  proven on the reference machine (`<reference-domain>`, <reference-ip>).

## License

The overlay and scripts here are MIT (see `LICENSE`). Upstream omarchy and
nixarchy retain their own licenses.