# aarch64 说明（Raspberry Pi 4B / CTyunOS 4 25.07）

本文记录把本部署包用到 **aarch64** 上的差异与注意事项。已在真机
Raspberry Pi 4B（8GB 内存，64GB SD 卡）上的 **CTyunOS 4 25.07 aarch64**
验证：`RESULT: PASS=44 FAIL=0`，Hyprland 0.57.2 + quickshell 0.3.2 +
fcitx5 拼音可正常进入桌面。

## 真机录屏与截帧（2026-12-28）

一段 4 分 33 秒的 1080p 录屏（未入库）截取如下——Pi 4B 上真实跑出来的画面：

![桌面（jade-horse 主题）](img/rpi-desktop-green.jpg)
![应用菜单（lupine 主题）](img/rpi-launcher-sakura.jpg)
![锁屏 → 输入密码 → 解锁](img/rpi-lock-unlock.gif)

录屏里的链路：OMARCHY 启动画面 → 桌面（jade-horse 主题）→ 应用菜单（列表 / 网格）
→ Chromium 打开 bilibili → 切换到 lupine（樱花）主题 → 锁屏、输密码解锁 → 系统菜单
（关于 / 屏保 / 锁定 / 挂起 / 注销 / 重启 / 关机）。终端里 `uname -a` 显示内核
`6.6.0-98.0.0.15.oe2403sp2.raspi.aarch64-v8`，`lscpu` 显示 Cortex-A72 ×4 @ 1.8 GHz。

14 秒高光（已嵌在 README 首页）：[`img/rpi-demo.gif`](img/rpi-demo.gif)（1.7 MB），
清晰版 [`img/rpi-demo.mp4`](img/rpi-demo.mp4)（0.56 MB，960×540）。

录屏里曾能看到的两处小瑕疵已在 issue #14 中复现并修复（见 `verification.md` 记录55）：
- 切换主题不再弹「主题未在各处应用」：`omarchy-theme-set-browser` / `-splash` 在
  `/usr/bin` 的 helper 与 sudoers 授权、`omarchy-theme-set-icons` 所需的
  `~/.local/share` 属主、以及 `omarchy-theme-set-gnome` 在没有 GSettings schema 时
  安静跳过，均已写进 stage 40 / overlay；
- 应用菜单里 Google Contacts / Maps / Messages / Photos、Herdr 的占位图标：根因是
  `~/.local/share` 被 root 拥有，导致主题 SVG 图标链接没有建立；修复后
  `~/.local/share/icons/hicolor/scalable/apps/` 下能看到对应的 SVG 链接。

## 代码改动（相对 x86 版本）

只需要放开 stage 00 的架构检查：

```sh
# stages/00-prereq.sh
ARCH_OS="$(uname -m)"
case "$ARCH_OS" in
  x86_64)  log "arch: x86_64 OK" ;;
  aarch64) log "arch: aarch64 OK" ;;
  *) die "this deployment targets x86_64 or aarch64 (got $ARCH_OS)" ;;
esac
```

其余脚本原本就与架构无关，无需改动：

- `10-nix.sh` 按 `$(uname -m)` 匹配 `assets/nix/*/*-<arch>-linux.tar.xz` 找离线
  Nix tarball（x86_64 与 aarch64 的 tarball 可以混放，不会选错），放一个
  aarch64 的 tarball 即可；
- `40-config.sh` 的 `nixarchy-pam-wrappers.sh` 同时查找 `sbin/unix_chkpwd` 和
  `bin/unix_chkpwd`（aarch64 的 linux-pam closure 把它放在 `bin/`）；
- `nixarchy-session.sh` 在非 NixOS 且没有 `nixGL` 时会自动加 `--no-nixgl`，
  aarch64 的 DRM/KMS 桌面按这条路径工作。

## aarch64 的 assets

除 Nix tarball 外，其余资产与架构无关。目录结构见 `docs/OFFLINE-ASSETS.md`：

| 文件 | aarch64 取值 |
|---|---|
| `assets/nix/nix-2.36.1/nix-2.36.1-aarch64-linux.tar.xz` | 来自 `https://releases.nixos.org/nix/nix-2.36.1/nix-2.36.1-aarch64-linux.tar.xz`（SHA256 `ca50328973f037ebb2be99c06929b460c225360d400a41c7d31ea005138333ec`） |
| `assets/nixpkgs/nixpkgs-unstable-nixexprs.tar.xz` + `GIT-REVISION` | 与架构无关（TUNA `nix-channels/nixpkgs-unstable/`）；随包快照 revision `1e69be93f90631933f1b6cb823bc985c152d2575`（20261228 zip）；首验时用过的 TUNA 当日快照为 `dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0`，见下文“随包快照复跑” |
| `assets/omarchy-v4.6.0.tar.gz` | 同一份 |
| `assets/omarchy-backgrounds.tar.gz` | 同一份（缺少它时 `60-verify` 的 `wallpaper pointer resolves` 会 FAIL） |

### 随包快照（1e69be93）在 Pi 4B 的复跑（issue #11）

首验用的是 TUNA 当日快照 `dc6ea027…`；随包 zip 里的快照是 `1e69be93…`。2026-12-28
在 Raspberry Pi 4B 上用随包快照复跑（`deploy.sh --only 20`，再 `--only 60`）：

- **缓存命中差异**（40 个顶层属性，aarch64）：**TUNA 命中 20/40**；其余 20 个
  （hyprland、quickshell、xwayland、chromium、mesa、fcitx5、noto-fonts 等）在 TUNA
  返回 404，但在 `cache.nixos.org` 全部 200，由 substituters 第二项兜底拉取。
  对比：`dc6ea027…` 快照是 TUNA 40/40 命中。纯 TUNA-only 的环境用随包快照会缺这
  20 个顶层路径（只能本地编译或失败）——要么确保能访问 `cache.nixos.org`，要么把
  nixpkgs 快照换成更新的 TUNA 快照（更新方式见 `docs/OFFLINE-ASSETS.md`）。
- **实测结果**：`--only 20` 40/40 完成（`failures: 0`；`kdePackages.fcitx5-with-addons`
  出现一次 priority conflict，脚本自动以 priority 6 重加），耗时约 **69 分钟**
  （16:32:50→17:41:42，其中 chromium 约 23.5 分钟，其余包多为 10–60s；大头是
  `cache.nixos.org` 的下载）；随后 `--only 60`：**`RESULT: PASS=44 FAIL=0`**。
- 完成后 `/opt/nixpkgs-src/.source-revision` 与 `assets/nixpkgs/GIT-REVISION` 均为
  `1e69be93…`，`s20-done` 签名 `path:1e69be93…+list:f68100c4b223`。

### 换包后同步更新 `assets/SHA256SUMS.txt`

20261228 起的发布 zip 已同时包含 x86_64 与 aarch64 两个 Nix tarball，`SHA256SUMS.txt`
对应两行，无需替换即可在两种架构上校验通过。如果你的资产集仍是旧的单架构（只有 x86_64
的 Nix 行），在 aarch64 上把 tarball 换成
`nix-2.36.1-aarch64-linux.tar.xz` 后若不改校验和，`deploy.sh` 启动的资产审计会因
`sha256sum -c` 找不到 x86_64 文件而 FATAL 停掉（`ASSET_STRICT=1` 默认）。把
`assets/SHA256SUMS.txt` 里的 Nix 行替换成：

```
ca50328973f037ebb2be99c06929b460c225360d400a41c7d31ea005138333ec  assets/nix/nix-2.36.1/nix-2.36.1-aarch64-linux.tar.xz
```

也可以两行并列（x86_64 + aarch64），此时两个 tarball 都要在 `assets/nix/nix-2.36.1/`
里（`sha256sum -c` 对每行都要求文件存在）；stage 10 会按 `uname -m` 选自己的包。

## 磁盘与用户准备

1. **根分区要够大**：SD 卡上的 CTyunOS 镜像初始根分区可能只有约 7 GiB；
   40 个包装完后 `/nix/store` 约 7.0 GiB，根分区共需 ~10 GiB。验证时把
   p3 扩到了 57 GiB：

   ```sh
   sudo sfdisk -d /dev/mmcblk0 > /root/mmcblk0.sfdisk.bak
   echo ", +" | sudo sfdisk -N 3 --force /dev/mmcblk0
   sudo partx -u /dev/mmcblk0 || sudo partprobe
   sudo resize2fs /dev/mmcblk0p3
   ```

2. **桌面用户**：需要一个非 root 的 `DEPLOY_USER`（如 `test`），拥有 sudo，
   并加入 `input`、`render`、`video` 组（stage 00 会补建缺失的组并补成员；
   stage 40 会把用户加入 `shadow` 组并设置 `/etc/shadow` 640 root:shadow）。
   Nix 安装后 stage 10 会 `loginctl enable-linger`。

## 依赖与缓存（aarch64）

`files/package-list.txt` 的 40 个包在 aarch64 上全部可通过 nixpkgs 求值，且
验证时 **40/40 在 TUNA 的 aarch64 binary cache 中命中**，不需要本地编译。
提前核对的办法（在有 nix 的 x86 主机上即可）：

```sh
nix eval --impure --json --expr '
  let pkgs = import <nixpkgs-src> { system = "aarch64-linux"; config.allowUnfree = true; };
  in { hyprland = pkgs.hyprland.outPath; quickshell = pkgs.quickshell.outPath; }'
# 对每个 outPath 取 <hash>，GET https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store/<hash>.narinfo 应返回 200
```

（检查缓存用 GET，不要用 HEAD；cache 对 HEAD 请求返回 404。）

## 真机耗时参考（Raspberry Pi 4B 4 核 / 8GB / SD 卡）

| 阶段 | 耗时 |
|---|---|
| 00-prereq、10-nix（aarch64 tarball 离线安装） | 各数秒 |
| 20-packages（40 个包，首次） | 约 37 分钟（hyprland 98s、quickshell ~80s、其余多为 10–60s） |
| 30-tree、50-chinese | 各数秒 |
| 40-config（首次，含 85 张 webp→png，dwebp 约 4s/张） | 约 5 分钟；之后重跑只需数秒 |
| 60-verify | 数秒 |

幂等重跑（全部缓存命中、壁纸已转换后）整轮到完成约 4 分钟（含各 stage 30s
心跳间隔）。

## 验证结果（aarch64）

- `60-verify`: `RESULT: PASS=44 FAIL=0`
- `hyprctl monitors`: `HDMI-A-1` 1920x1080@60，`dpmsStatus: 1`；dmesg 中
  `vc4-drm` 与 `v3d` 初始化正常
- 进程：`start-hyprland --no-nixgl -- --config /opt/omarchy/config/hypr/hyprland.lua`、
  `Hyprland`、`quickshell -n -p /opt/omarchy/shell`、`Xwayland`
- 资源：内存 7.8 GiB 总量、空闲时使用约 0.9 GiB；`/nix/store` 约 7.0 GiB
- 录屏（12-28）：Chromium 打开 bilibili 正常；从 jade-horse 切到 lupine 主题；
  锁屏 → 输密码 → 解锁成功（PAM 链路）；系统菜单可操作（见上方截帧）

> 注：上面几处 `PASS=44` 是当时（检查数 44 项）的记录。x86 侧后续修复（#15–#20）把
> `60-verify` 加到 57 项（新增 13 项里只有 `vainfo present` 是 x86_64 条件，其余如
> audio 组、用户图标、idle screensaver、store 等在 aarch64 同样适用），尚未在 Pi 上用
> 57 项重跑；当前期望值见 `stages/60-verify.sh` 的 `chk` 条数。

## 注意事项

- 默认空闲 150 秒进屏保、300 秒锁屏并关闭 DPMS 输出；锁屏时 `grim` 之类
  截图工具可能挂起。移动实体键鼠即可唤醒；解锁密码就是 `DEPLOY_USER` 的
  Linux 密码（PAM 走 `/run/wrappers/bin/unix_chkpwd` 的链路在 aarch64 上可用）。
- 如果 `60-verify` 停在 `FAIL wallpaper pointer resolves`，通常是因为没有
  `assets/omarchy-backgrounds.tar.gz`；补上该资产后重跑 stage 40 再跑 60。
- 首次登录的「学习快捷键 / 试试其他主题」欢迎通知现在只发一次并作为 15 秒自动消失的
  transient 卡片，不再写入 `notifications/live.json`、不跨重启恢复；`first-run` 成功后
  不会再重跑。升级旧部署时若右侧仍有积压卡片，执行
  `omarchy-notification-dismiss "学习快捷键"` 与 `omarchy-notification-dismiss "试试其他主题"`
  （或删除 `~/.local/state/omarchy/notifications/live.json`）即可清掉（见
  `verification.md` 记录56）。
- **Ctrl+Space 切换中文输入法**：本部署保留了 `Control+space` 作为 Fcitx 触发键
  （omarchy 上游默认把 Ctrl+Space 让给 tmux/Herdr 前缀、改用 Super+I；此处 overlay
  `config/fcitx5/config` + `default/input-methods/configure.py` 已把它补回，并移除了
  Hyprland 的终端 `CTRL+SPACE` 绑定以免互相抵消）。`Super+I` / `Super+Shift+I` 仍可
  循环输入语言。升级旧部署后请重跑 stage 50（会执行 `omarchy-input-method configure
  --defaults`），并重新登录/重启 fcitx5 使其读取新配置（见 `verification.md` 记录57）。
- 本说明针对 `ctyunos4_to_omarchy` 部署脚本；在 CTyunOS-on-Raspberry-Pi
  SD 镜像上部署本桌面，前一步（材料与镜像制作）见 `ctyunos-raspi` 仓库。

> AI生成
