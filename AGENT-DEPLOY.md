# AGENT-DEPLOY — 给 AI Agent 的一键部署指南

本目录是一个**自包含的在线一键部署包**：在裸机 Linux 上安装 omarchy（Hyprland +
Quickshell）桌面 + 简体中文 fcitx5 输入法。目标机器：CTyunOS 4 x86_64（已验证）、CTyunOS 4 aarch64
（Raspberry Pi 4B 真机已验证，见 `docs/ARM64-RPI4.md`）；
其他带 systemd + sudo 的发行版理论上可用但未验证。**不要修改 GRUB / 内核 / 系统身份。**

## 一键部署（就这一条命令）

```sh
sudo bash install.sh
```

- 默认就是**无人值守静默模式**：不提问、不等待输入；控制台只出资源审计、阶段标记、
  警告和心跳，完整过程写入 `install-<时间戳>.log`（agent 读这个文件取详情）。
- 全程约 11–15 分钟（视网络与 CPU）。结束标志：控制台最后一行
  `==> DONE in N min  RESULT: PASS=57 FAIL=0`（成功）或 `==> FAILED (exit N)` + 失败行。
- 想看全部输出：`sudo bash install.sh --verbose`；指定日志：`--log /tmp/d.log`；
  其余参数原样透给 deploy.sh（如 `--require-assets`、`--only 60`）。
- 无 TTY（ssh 远程/agent 执行）时自动进入无人值守；底层引擎也可单独用：
  `sudo ./deploy.sh --yes --quiet --log /tmp/d.log`。
- 全部阶段幂等：中断后重跑同一命令会跳过已完成阶段、修复缺失部分。
- 部署结束自动拉起桌面（kick），不需要重启机器。
- 换用户：`DEPLOY_USER=bob sudo bash install.sh`。单阶段：`--only 60` / `--skip 50`。

## 阶段表（了解即可，无需手工干预）

| 阶段 | 作用 | 幂等跳过条件 |
|---|---|---|
| 00 | 前置：包、持久 journal、用户组 | 天然幂等 |
| 10 | 离线安装 Nix（assets 内 tarball） | /nix + nix-daemon.service 存在 |
| 20 | 按 package-list.txt 装 40 个 nix 包（x86_64 另加 `package-list.x86_64.txt` 的 intel-media-driver/libva-utils，共 42） | sig 文件匹配 nixpkgs rev + 包列表 |
| 30 | 解 omarchy 树到 /opt/omarchy | /opt/omarchy/.ctyunos-sig 匹配 |
| 40 | 主题/壁纸/图标/PAM/输入法/systemd 单元；**当场安装 PAM chkpwd wrapper** | 签名匹配 |
| 50 | 中文：zh-CN 种子 + fcitx5 拼音 + 字体 | 天然幂等 |
| 60 | 57 项硬检查 | 天然幂等（验证专用：`sudo ./deploy.sh --only 60`） |

## 部署后验收（agent 应主动做）

1. 桌面活着：
   ```sh
   systemctl is-active nixarchy-desktop.service && pgrep -c -f "[H]yprland"
   ```
2. 锁屏/解锁（PAM 全链路）：
   ```sh
   # 触发锁屏（注意 OMARCHY_PATH 必须设）
   sudo -u <user> -H env HOME=/home/<user> OMARCHY_PATH=/opt/omarchy \
     XDG_RUNTIME_DIR=/run/user/<uid> \
     PATH=/opt/omarchy/bin:/home/<user>/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin \
     /opt/omarchy/bin/omarchy-shell lock lock
   # 在机器上输入密码解锁；然后看事件链：
   journalctl | grep -a "omarchy lock" | tail   # 期望看到 lock-requested → session-locked=true → unlocked
   ```
   若解锁失败：先 `ls -l /run/wrappers/bin/unix_chkpwd`（必须存在，4111 root:root）；
   缺失则跑 `sudo /usr/local/bin/nixarchy-pam-wrappers.sh` 再试。
3. 中文输入：Chrome 地址栏与菜单搜索框应能打出中文（fcitx5 拼音，Ctrl+Space 切换）。
4. 音频：`wpctl status` 应连上 pipewire；**有声卡的机器**应出现 Sink 并可出声
   （VM 无声卡时没有 sink 属正常，只验证守护活着）：
   ```sh
   sudo -u <user> -H env XDG_RUNTIME_DIR=/run/user/<uid> systemctl --user is-active \
     pipewire.service pipewire-pulse.service wireplumber.service   # 期望三行 active
   ```

## Agent 必知事实（血泪换来的，别重复踩）

- **PAM 锁屏验证依赖 setuid wrapper** `/run/wrappers/bin/unix_chkpwd`：nix 版
  pam_unix 硬编码该路径（NixOS 开机产物），裸机没有它则**任何密码都失败**（rc 9）。
  本包 stage 40 会当场安装，`nixarchy-pam-wrappers.service` 每次开机刷新（/run 是易失的）。
- 返回码语义：6 = `sufficient` 栈掩盖后的假象；**9 = helper exec 失败**（真信号）；
  7 = 密码不匹配。排查 PAM 用 headless 探针（见 verification.md 记录49 补充4）。
- 音频守护 = pipewire / pipewire-pulse / wireplumber 三个**用户级**服务；
  `pipewire.service` `Requires=` `pipewire.socket`，缺 socket 单元必启动失败。
  无 rtkit 时 wireplumber 打 RTKit 告警属无害回退。用户必须在 `audio` 组（`/dev/snd` 是
  0660 root:audio，否则只有 dummy sink，issue #15）；**图标不能写进 ~/.nix-profile**（profile
  每次 `nix profile add/remove` 会重建清空，写 `~/.local/share/icons`，issue #16）。
- x86_64 专属：stage 20 会并读 `files/package-list.$(uname -m).txt`（intel-media-driver、
  libva-utils）；VA-API 环境变量 `LIBVA_DRIVERS_PATH`/`LIBVA_DRIVER_NAME=iHD` 由会话脚本与
  `/etc/profile.d/nixarchy-vaapi.sh` 导出。`sudo` 的 secure_path 由 stage 40 追加
  `$HOME_U/.nix-profile/bin`（`/etc/sudoers.d/90-nix-profile-path`），故 `sudo yt-dlp` 可用。
  `Nix 应用商店` 是本地 127.0.0.1:7788 服务（`nix-app-store/`），仅装目录白名单 attr。
- 踢桌面只用 `sudo systemctl restart nixarchy-desktop.service`；**不要** restart
  `nixarchy-user-session.service`（会杀 chromium）；oneshot 单元 `start` 是 no-op，要 `restart`。
- `/proc/<pid>/comm` 截断 15 字符，匹配进程用 `pgrep -f "^quickshell "` 之类全命令行。
- 远程后台跑部署：`sudo -n setsid nohup ./deploy.sh > log 2>&1 < /dev/null &`（顺序反了会静默失败）。
- 网络：stage 20 需要目标机能访问 TUNA / cache.nixos.org 取 nix 包二进制；
  nix 本体、nixpkgs 源码树、omarchy 树、壁纸全部来自本包 assets/，**离线可用**。
- **assets 缺失会默默走网络**（git 快照故意不含 assets）。`deploy.sh` 开头会打
  `asset audit:` 审计块：四行 OK + `checksums: all match` 才是真离线；出现
  `MISSING`/`MISMATCH` 先从发布 zip 补资产再跑（`--require-assets` 可硬要求；
  sha256 不匹配会直接 FATAL 停止）。

## 一键卸载（deploy 的精确逆操作）

```sh
sudo ./revert_to_ctyunos.sh --yes        # 全量卸载（含 nix）
sudo ./revert_to_ctyunos.sh --keep-nix --yes   # 保留 /nix 与 nix-daemon
```

删除：/opt/omarchy、/opt/nixpkgs-src、全部 system/user 单元（桌面自启、音频、
fcitx5、polkit drop-in、PAM 锁屏服务、chkpwd wrapper）、部署写入的用户配置
（fcitx5/wireplumber/uwsm/environment.d/mimeapps/菜单条目）、字体别名、用户
nix profile；默认再删 /nix + nix-daemon + nixbld。执行后下次启动回 getty 命令行登录。
幂等，可重复跑。**不动**：GRUB/内核/OS 身份、用户密码、持久 journal、组定义
（只退成员关系）。**残留无害**：组定义（空成员）、/etc/shadow 属主与权限、
持久 journal 都按设计保留，不影响后续部署或裸机登录；`/var/lib/nixarchy-deploy`
状态目录已在卸载时删除。

## 包内容

```
deploy.sh  stages/  lib/  files/        # 部署脚本与素材
nix-app-store/                          # Nix 应用商店子项目（GUI，stage 40 装进 /opt/omarchy）
assets/                                 # 离线资产（nix 2.36.1、nixpkgs 源码、omarchy 4.6.0 树、壁纸）
README.md QUICKSTART.md                 # 人读文档
AGENT-DEPLOY.md                         # 本文件（agent 读）
verification.md                         # 历史验收记录（含 PAM 根因分析，排查时先读）
docs/TIMINGS.md                         # 各阶段耗时参考
tools/                                  # 辅助脚本
```

## 出问题先看哪里

`verification.md` 末尾"记录49 补充4/5"是锁屏 PAM 问题的完整根因与修复；
`deploy-fresh*.log` 风格的全量日志在目标机 `/home/<user>/` 下生成时保留副本可对照。
资产（assets/）的检查/消费/换版/全离线办法：**`docs/OFFLINE-ASSETS.md`**
（部署前 `sha256sum -c assets/SHA256SUMS.txt` 是纪律；缺件会静默走网络回退）。

> AI生成
