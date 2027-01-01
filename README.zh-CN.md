# openeuler-omarchy-online

[English](README.md) | 简体中文

一条命令，在裸的 **openEuler 24.03（LTS-SP4）** 机器上**在线**部署 [omarchy](https://github.com/omacom/omarchy)
Hyprland 桌面（[nixarchy](https://github.com/olafkfreund/nixarchy) 发行版）——x86_64 真机实测
`RESULT: PASS=57 FAIL=0`，开箱自带**简体中文**输入法（fcitx5 + 拼音）。同一套脚本也原样跑通
**CTyunOS 4**（openEuler 的同源系兄弟，同样 rpm/dnf + systemd 用户态），并支持 aarch64
（已在 Raspberry Pi 4B 真机验证，见 [`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md)）。

> **⚠️ 只 `git clone` 是无法离线部署的。** `assets/` 目录（约 199M 离线素材：Nix 安装包、
> nixpkgs 源码树、omarchy 树、壁纸）**按设计故意不进 git**（见 [`.gitignore`](.gitignore)）。
> 裸 `git clone` 也能部署，但每个缺失资产都会**静默回退到网络**。要做到**零境外**部署，
> 要么解压维护者发布的 zip（内含 `assets/`），要么用 [`tools/bundle-assets.sh`](tools/bundle-assets.sh)
> 自行重建资产再部署。细节见 [`docs/OFFLINE-ASSETS.md`](docs/OFFLINE-ASSETS.md)。

桌面树（omarchy v4.6.0，与架构无关）、Nix 安装包、nixpkgs 包定义和壁纸都**内置在 `assets/`**
（见 [`assets/README.md`](assets/README.md)），因此部署只读本地文件，**零境外网络流量**。运行时
二进制（hyprland、chromium 等）仍由 nixpkgs 定义通过已配置的 substituters（TUNA 优先）解析安装。
`assets/` 里只有定义、脚本和壁纸——没有运行时二进制。

![在 Raspberry Pi 4B 的 CTyunOS 4（aarch64）上运行的 omarchy 桌面](docs/img/rpi-demo.gif)

*真机实拍——Raspberry Pi 4B（8 GB，aarch64），CTyunOS 4 25.07：OMARCHY 启动画面 → 桌面
（jade-horse 主题）→ 应用菜单 → Chromium → 切换主题（lupine）→ 锁屏 → 解锁。4 分半的录屏
截出的 14 秒高光；更清晰的 [MP4](docs/img/rpi-demo.mp4) 与静帧在
[`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md)。*

**中国大陆网络说明：** 只要 `assets/` 齐备，部署就零境外下载——Nix 安装包、nixpkgs 定义、
omarchy 树和壁纸都在本地；运行时闭包的 substitutes 走 TUNA 优先（stage 10 写进
`/etc/nix/nix.conf`）。国内没有镜像托管 Nix 安装包本体（2026-12-21 实测：TUNA/USTC/NJU/
BFSU/阿里/ZJU/SJTUG 全 404，华为云返回假 200 的 HTML 页），所以它被内置——也正因为这样，
不含 assets 的 git 快照（按设计排除）会回退到 `releases.nixos.org`，除非你从发布 zip 补回
`assets/`。局域网安装可用 `NIX_TARBALL_PREFIX=http://lan-host:port/` 提供预下载的文件，或用
`curl -C -` 断点续传并把前缀指向 `file:///` URL。细节见 `docs/TIMINGS.md` §四。

## 快速开始

```sh
git clone <this repo> && cd ctyunos-omarchy-online
sudo bash install.sh      # 无人值守 + 静默、一次跑完；完整日志 -> install-<ts>.log
```

`install.sh` 是静默入口：不提问，控制台只输出阶段标记、警告和心跳，最后打印
`==> DONE in N min RESULT: PASS=57 FAIL=0`。要看全过程用 `sudo bash install.sh --verbose`
（或 `sudo ./deploy.sh`）。`deploy.sh` 是底层引擎，自身也接受 `--yes` / `--quiet` /
`--log <file>`。

要求：目标机有 root、可出网 HTTPS、约 6 GB 空闲磁盘。可重复运行（幂等修复）。

环境变量选项：

| 变量 | 默认值 | 含义 |
|---|---|---|
| `DEPLOY_USER` | `vagrant` | 要配置的桌面用户 |
| `NIXPKGS_REF` | `github:NixOS/nixpkgs/nixos-unstable` | 固定包闭包的引用 |
| `OMARCHY_URL` | 上游 v4.6.0 tarball | 备选桌面树来源 |
| `OMARCHY_SHA256` | – | 校验下载的桌面树 |
| `NIX_INSTALL_URL` | 官方 Nix 安装脚本 | 备选安装器 |

阶段可单独运行：`sudo ./deploy.sh --only 20`、`--skip 50`。

## openEuler 落地

本分支主推 **openEuler 24.03（LTS-SP4）**（CTyunOS 4 是其同源系兄弟，同样原样跑通）。
真机实测：`sudo bash install.sh` → **`RESULT: PASS=57 FAIL=0`**。

openEuler 与 CTyunOS 4 唯一实质差异是 **SELinux 为 Enforcing**（CTyunOS 为 Disabled），部署已处理：

- **stage 10**：装 Nix 前关闭 SELinux（Nix 安装器在 SELinux 下拒绝运行，NixOS/nix#2374）——
  `setenforce 0` + 改 `/etc/selinux/config`；
- **stage 40**：对写入路径 `restorecon -R`（setuid wrapper、`/usr/bin` 链接、polkit/sudoers、PAM、omarchy 树）；
- 另两处 openEuler 实测触发的加固：`secure_path` grep 不再因 sudoers 格式不同而 `set -e` 退出；
  stage 20 重入签名纳入 nixpkgs 资产 sha（重压资产后重新解包）。

完整记录：[`docs/OPENEULER.md`](docs/OPENEULER.md) · 对比：[`docs/OPENEULER-comparison.md`](docs/OPENEULER-comparison.md)。

## 阶段

| 阶段 | 做什么 |
|---|---|
| `00-prereq` | 架构/OS/工具/网络检查；`input`/`render`/`video`/`audio` 组 |
| `10-nix` | 缺则装 Nix 守护进程；substituters + flakes；nixbld 用户；linger |
| `20-packages` | `nix profile install` 运行时闭包（hyprland、quickshell、chromium、fcitx5、CJK 字体等） |
| `30-tree` | 下载 omarchy v4.6.0 到 `/opt/omarchy`，应用 `files/overlay/` |
| `40-config` | 会话脚本、systemd 单元、PAM 锁屏、字体、用户会话图 |
| `50-chinese` | fcitx5 拼音 profile + 输入法环境变量 |
| `60-verify` | 对每项前置条件做硬检查（FAIL 时非零退出） |

## 资产（assets）

> `assets/` 目录（约 199M 离线素材，含双架构 Nix：nix 安装包、nixpkgs 源码树、omarchy 树、壁纸）**不**保存在
> 本 git 仓库里；请从维护者的发布 zip（`ctyunos-omarchy-online-20261228.zip`，双架构）获取，
> 并按本节描述的结构放到 `assets/` 下——**或**用 [`tools/bundle-assets.sh`](tools/bundle-assets.sh) 自行重建。

安装所需的一切境外来源都内置在本地 `assets/` 下（20261228 zip 共约 199 MB），使部署全离线 / 零境外：

| 文件 | 大小 | 是什么 | 谁用 |
|---|---|---|---|
| `nix/nix-2.36.1/nix-2.36.1-<arch>-linux.tar.xz` | 26–27M | 官方 Nix 2.36.1 安装包——x86_64-linux 或 aarch64-linux，按目标机架构（stage 10 从 `assets/nix/*/*.tar.xz` 里找放着的 tarball） | stage 10 |
| `nixpkgs/nixpkgs-unstable-nixexprs.tar.xz` | 38M | nixpkgs unstable nixexprs 快照（包定义） | stage 20 |
| `nixpkgs/GIT-REVISION` | – | nixpkgs 快照的 commit（可复现） | stage 20 |
| `omarchy-v4.6.0.tar.gz` | 24M | 上游 omarchy v4.6.0 树（菜单/会话/i18n/图标） | stage 30 |
| `omarchy-backgrounds.tar.gz` | 84M | 24 套主题壁纸 | stage 40 |
| `SHA256SUMS.txt` | – | 五个包的 sha256（x86_64 + aarch64 Nix 各一行、nixpkgs、omarchy 树、壁纸） | 完整性校验 |

最大单文件 84M（< GitHub 的 100M 限制）。细节见 [`assets/README.md`](assets/README.md)。
**怎么用**（部署前检查、逐阶段消费、缺件行为、换版、全离线做法）见
[`docs/OFFLINE-ASSETS.md`](docs/OFFLINE-ASSETS.md)。

## 桌面音频与 vim

会话会拉起与上游 omarchy 相同的三个**用户级**音频服务（`pipewire`、`pipewire-pulse`、
`wireplumber`；见 `/opt/omarchy/bin/omarchy-restart-audio`），并原样移植了 nixpkgs 的 socket
单元（`pipewire.service` 对它们 `Requires=`），还把上游的蓝牙 wireplumber 调优装进
`~/.config/wireplumber`。音量面板就是 shell 的音频面板（wpctl）。`vim` 已在包列表里。
x86_64 上 profile 还会带 `intel-media-driver` + `libva-utils`（来自
`files/package-list.x86_64.txt`），会话脚本与 `/etc/profile.d/nixarchy-vaapi.sh` 导出
`LIBVA_DRIVERS_PATH` / `LIBVA_DRIVER_NAME=iHD`，用于 Intel VA-API 硬解。

## Nix 应用商店

随包发布的图形化 Nix 软件商店（子项目目录 [`nix-app-store/`](nix-app-store/)）：中文界面、图文卡片、
8 个分类、8 个软件套装（39 个精选包）、搜索、安装/卸载与作业进度日志，全部走本地 nixpkgs 快照
（用户级 `nix profile`，无需 root）。在 omarchy 应用网格里点「Nix 应用商店」即可打开。

## 卸载回裸机

`revert_to_ctyunos.sh` 是 `deploy.sh` 的精确逆操作：删除桌面树、所有已启用的服务（系统级 +
用户级单元）、用户 nix profile，默认连 Nix 本体也删（`--keep-nix` 保留），并把登录恢复成
getty 命令行。幂等；`--yes` 用于非交互运行。

```sh
sudo ./revert_to_ctyunos.sh --yes
```

有意保留：GRUB/内核/OS 身份、用户密码、持久 journal，以及组的**定义**（只移除用户的成员关系）。

## 为什么是这个形态

* omarchy 树是纯脚本/配置（`stdenvNoCC`，与架构无关）；二进制在运行时从用户 nix profile 解析，
  所以 git 里不需要按架构放二进制。
* `files/overlay/` 只放上游 v4.6.0 与在 CTyunOS 4 上验证过的 nixarchy 风味树之间的配置/脚本
  差异（上游树共有 749 个不同文件，其中 685 个是 `nix build` 产生的 `bin/` shebang 重写——这些
  用环境变量处理，不靠 vendoring）。
* 锁屏用上游的 Quickshell PAM 服务（`/etc/pam.d/omarchy-lock-password`），配 Nix 提供的
  `linux-pam` 模块和一个 setuid 的 `unix_chkpwd` wrapper（`files/session/`）。

## 已验证环境

* CTyunOS 4 25.07 x86_64（QEMU/KVM），Nix 2.36.1——完整桌面 + 锁屏/解锁在参考机
  （`<reference-domain>`、`<reference-ip>`）上验证通过。
* CTyunOS 4 25.07 aarch64 的 **Raspberry Pi 4B**（8GB，真机），Nix 2.36.1——Hyprland 0.57.2 +
  quickshell 0.3.2 + fcitx5，`RESULT: PASS=44 FAIL=0`；细节见
  [`docs/ARM64-RPI4.md`](docs/ARM64-RPI4.md)。

## 许可证

本仓库的 overlay 与脚本为 MIT（见 `LICENSE`）。上游 omarchy 与 nixarchy 保留各自的许可证。

> AI生成
