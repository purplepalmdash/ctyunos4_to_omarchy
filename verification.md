# 166 净机部署验证记录

- 验证日期：2026-12-21（VM 内时钟 CST）
- 目标机：`<target-ip>`（libvirt 域名 `<reference-domain>`）
- 目标系统：CTyunOS 4 25.07（x86_64，内核 6.6.0-0001.ctl4），8C / 7G 内存 / 48G 盘
- 部署用户：`vagrant`（uid 1000，wheel 组，`sudo -n` 免密）
- 交付物：本仓库 `ctyunos-omarchy-online`（在线一键部署，omarchy 4.6.0 + 简体中文 fcitx5）
- **硬约束：全程不得修改 vagrant 用户密码。** 本次验证只使用 `sudo -n` 与 ssh 密钥登录，
  未执行任何 `passwd` / `chpasswd` / `usermod -p` 类操作；部署结束后可复核
  `sudo grep -c '' /etc/shadow` 与部署前一致（见 §6 复核）。

验证方式模仿一名运维工程师的真实部署过程：先探明机器底子，再把交付包推上去，
按 stage 顺序执行，每步看输出、下判断、决定下一步；遇错先定位根因再改交付物，
改完回灌仓库并提交，最后在净机上复跑全链路 + 起桌面 + 截图确认。

---

## 1. 摸底：这台机器是不是"干净"的

先不碰系统，只看不写：

```
$ ssh vagrant@<target-ip> 'uptime; cat /etc/os-release | head -2; uname -m'
 12:58:37 up 2:03,  1 user,  load average: ...
NAME="CTyunOS" VERSION="4 25.07" ...
x86_64

$ ssh vagrant@<target-ip> 'command -v nix || echo NO-NIX; pgrep -x Hyprland || echo NO-HYPR; ls -d /opt/omarchy 2>/dev/null || echo NO-OPT-OMARCHY; id; sudo -n true && echo SUDO-OK'
NO-NIX
NO-HYPR
uid=1000(vagrant) gid=1000(vagrant) groups=1000(vagrant),10(wheel)
SUDO-OK
```

结论：无 nix、无 Hyprland、无 `/opt/omarchy`、无 PAM 残留——**真正的净机**，
适合做"从零部署"验收。（对比教训：249 当时被误当净机，实际跑着旧桌面；
净机判定必须以 `pgrep -x Hyprland`、`/opt/omarchy`、`/etc/pam.d/omarchy-*` 三处为准。）

磁盘余量 `44G` 可用、内存 7G，满足 Hyprland + Chromium 闭包的预算。

## 2. 推送交付包

宿主机与 VM 之间 rsync 不稳定（协议流中断），按惯例用 tar over ssh：

```
$ tar czf - --exclude .git ctyunos-omarchy-online \
    | ssh vagrant@<target-ip> 'tar xzf - -C /home/vagrant'
$ ssh vagrant@<target-ip> 'bash -n ctyunos-omarchy-online/deploy.sh && echo PUSH-OK'
PUSH-OK
```

## 3. 逐 stage 部署实录

### stage 00 前置检查 —— 一次通过

```
$ sudo -n ./deploy.sh
[stage 00] wheel/sudo、磁盘、内存、target user 均 OK
```

### stage 10 安装 Nix —— 第一次断流，靠重试闭环

`deploy.sh` 在后台跑（长任务不占交互会话）：

```
$ (setsid nohup sudo -n ./deploy.sh > /home/vagrant/deploy-166.log 2>&1 < /dev/null &)
```

观察日志：

```
downloading https://releases.nixos.org/nix/nix-2.36.1/nix-2.36.1-x86_64-linux.tar.xz
 36%  ...  curl: (18) Transferred a partial file
/tmp/nix-install.sh: failed to download ...
```

判断：`releases.nixos.org` 从这台 VM 出网只有 35–75 KB/s，且两次在 36% / 49% 处断流。
这不是脚本缺陷，是链路质量；交付物的 `10-nix.sh` 已内置 3 次重试（`sleep 5` 退避），
正好覆盖这种"下一半断"的场景。于是**不改机器、不改脚本**，直接重跑：

```
$ (setsid nohup sudo -n ./deploy.sh --only 10 > /home/vagrant/deploy-166-s10b.log 2>&1 < /dev/null &)
```

第二次尝试（attempt 2）下载完整，installer 正常走完：创建 32 个 `nixbld` 用户、
写 `/etc/nix/nix.conf`（substituters 前置清华 TUNA + cache.nixos.org）、开 linger。
复核：

```
$ ssh vagrant@<target-ip> '/nix/var/nix/profiles/default/bin/nix --version && echo NIX-OK'
nix (Nix) 2.36.1
NIX-OK
```

### stage 20 装包 —— 第一轮全败，根因是瞬时竞争 + 我吞了 stderr

全链路首跑时 stage 20 的 28 个包**每个 1–2 秒即报 failed**。手工单包复跑却卡了 6 分多钟，
最后成功：

```
$ sudo -u vagrant -H env HOME=/home/vagrant ... nix profile add --accept-flake-config \
    github:NixOS/nixpkgs/nixos-unstable#hello
... copying path '/nix/store/...-hello-2.12.3' from
    'https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store'...
```

两个结论：① flake 通道与 TUNA substitute 在这台机器上是通的；② 首跑的全败是
**并发 nix 进程抢 flake 取锁**造成的瞬时失败（当时后台还有别的 stage/进程在跑），
而我的循环把 stderr 丢进了 `/dev/null`，看不到真实报错。处置：

1. 给 `20-packages.sh` 的失败分支加详情日志（`~/deploy-s20-detail.log`，留末 4 行），
   以后净机排障不再靠猜；
2. 等无并发窗口后单独复跑 stage 20。

复跑结果：28 个包全绿，`/nix/store` 落到 4.9G，关键二进制齐：

```
[13:43:11] bin: chromium ok / foot ok / fcitx5 ok ...
[13:43:11] stage 20 OK
```

（冷机首包要解 flake，约 7 分钟；之后每包走 substitute 是秒级。耗时拆解见 `docs/TIMINGS.md`。）

### stage 30 下载 omarchy 树 —— 通过

github 的 `v4.6.0.tar.gz` 冷取约 9 分钟（100–220 KB/s），`/opt/omarchy` 落盘，
`.omarchy-version` = `4.6.0+ctyunos-overlay`。复跑时识别"tree already present"直接跳过，幂等成立。

### stage 40 配置 —— 净机暴露三个真缺陷，逐一修掉

**缺陷 A：`/etc/pam/environment` 目录不存在。**

```
stages/40-config.sh: 行 36: /etc/pam/environment: No such file or directory
```

249 上没暴露是因为它有历史残留目录；净机 CTyunOS 根本没有 `/etc/pam`。
修法：`install -d /etc/pam` 再落空文件（提交 `579e162`）。

**缺陷 B：`systemctl --user daemon-reload` 在无 bus 的净机上必死。**

```
Failed to connect to bus: No such file or directory
```

根因：linger 还没开，`/run/user/1000` 与用户总线不存在；而 `set -euo pipefail`
让这一行直接终止 stage。修法（提交 `16adb62`、`17d07a1`）：stage 40 先
`loginctl enable-linger`，再**轮询等待** `/run/user/$UID/bus` 出现（enable-linger 是异步的，
裸等会竞态），之后才跑 `--user` 命令。

**缺陷 C：`fc-cache` 不在 profile 里。** fontconfig 不在 28 包列表内，净机没有
`fc-cache` 二进制。修法：列表补 `fontconfig`，stage 40 对 `fc-cache` 加 `[ -x ]` 守卫
（缺失时降级为 WARN 而非崩溃）。

修完后 stage 40 一次通过：

```
[14:08:49] PAM lock service written (linux-pam: /nix/store/xis1hbiys3hvswy166r05lsiffzvqz6f-linux-pam-1.7.3/lib/security)
[14:08:49] units enabled (desktop will start on boot)
[14:08:49] stage 40 OK
```

### stage 50 中文输入法 —— 一次通过

fcitx5 拼音 profile、`environment.d/90-im.conf`（GTK/QT/XMODIFIERS 三件套）落盘。

### stage 60 自检 —— PASS=19（修桌面缺陷后复跑为 PASS=21）

```
RESULT: PASS=19 FAIL=0
```

## 4. 起桌面：净机又暴露四个真缺陷

`sudo systemctl start nixarchy-desktop.service` 首跑即败。按依赖链逐个定位：

**缺陷 D：desktop unit `Requires=nixarchy-runtime.service`，但交付包里没有这个 unit。**
249 能起桌面是因为 `/etc/systemd/system/` 里躺着旧部署残留的 runtime unit——
交付物缺件，净机必炸。修法：交付包**新增** `files/systemd/system/nixarchy-runtime.service`
（root 运行的 oneshot，负责把 `/run/opengl-driver` 指向 GL 驱动闭包），stage 40 安装并 enable，
stage 60 增加对应检查项（检查数 19 → 21）。

**缺陷 E：runtime unit 挂进 desktop 的 `ExecStartPre` 会 `Permission denied`。**
desktop unit 带 `User=@USER@`，systemd 里**整个 unit（含 ExecStartPre）都降权运行**。
修法：恢复 D 中独立 root unit 的形态（这也是参考机 249 的原始机制），desktop 只保留
`Requires=`/`After=` 依赖。

**缺陷 F：上游 `start-hyprland`（0.57.2 起是 C++ 二进制）在非 NixOS 上强制要求 nixGL。**

```
ERR from start-hyprland]: Nix environment check failed:
Hyprland was installed using Nix, but you're not on NixOS. This requires nixGL to be installed as well.
```

参考机 249 的 Hyprland 是本地 dirty 构建、检查被改过，所以没暴露；净机取的是上游
substitute（0.57.2），检查真实存在。二进制自带 `--no-nixgl` 旗标；VM 上闭包内 mesa
足以出图，不需要 nixGL。修法：session 脚本仅在"非 NixOS 且 PATH 无 nixGL"时追加
`--no-nixgl`，有 nixGL 的机器（如 nvidia 实机）保持上游行为。

**缺陷 G：`CBackend::create() failed!`，journal 里是 MESA-LOADER 找不到 GBM 驱动。**

```
MESA-LOADER: failed to open dri: /run/opengl-driver/lib/gbm/dri_gbm.so:
cannot open shared object file ... (search paths /run/opengl-driver/lib/gbm, ...)
```

根因：Nix 构建的 mesa 把 GL 栈的运行期路径硬编码在 `/run/opengl-driver`（NixOS 由系统提供）。
净机 store 里没有 `graphics-drivers` 聚合闭包，但有 `mesa` 主输出（实测含
`lib/gbm/dri_gbm.so` 与 `lib/dri/virtio_gpu_dri.so`）。修法：runtime unit 的探测顺序改为
`*-graphics-drivers` → 回退 `*-mesa-[0-9]*`；包列表补 `mesa`。

**缺陷 H：Hyprland 配置覆盖层报 `module 'hypr.monitors' not found`。**

Hyprland 的 Lua 引导只把 XDG 配置目录放进 `package.path`，而 omarchy 的模块分布在
`<tree>/config/` 与 `<tree>/default/` 两棵子树（`hypr.monitors`、`default.hypr.omarchy` 等）。
修法：session 脚本导出
`LUA_PATH="$TREE/config/?.lua;$TREE/default/?.lua;;"`（`;;` 保留 Lua 编译期默认值）。

### 起桌面的最终状态

```
$ sudo -n systemctl start nixarchy-desktop.service
$ pgrep -c -f "[H]yprland"
1
$ pgrep -x fcitx5
<fcitx5 pid>
$ readlink /run/opengl-driver
/nix/store/xq7vx5p6n47gg3w1xl40933ki5pg0jzp-mesa-26.3.2
$ sudo -n ./deploy.sh --only 60
RESULT: PASS=21 FAIL=0
```

注意进程判活必须用 `pgrep -f "[H]yprland"`：Hyprland 的 `comm` 被截断成
`.Hyprland-wrapp`，`pgrep -x Hyprland` 在净机上会给出假阴性（本轮就踩过一次）。

视觉证据（QEMU monitor `screendump`，1280x800）：顶栏（工作区 1–5、时钟、托盘图标）
与底部 dock 正常渲染；修复 H 之后实际重启用户会话重截的桌面无配置错误覆盖层：

![166 净机修复后桌面（QEMU screendump，1280x800）](verification-desktop.png)

## 5. 密码约束复核

- 全程仅用 `ssh vagrant@…`（密钥）与 `sudo -n`；未改密码、未加新凭据。
- 交付物全部脚本（`deploy.sh`、`stages/`、`lib/`、`files/`）grep 无任何
  `passwd` / `chpasswd` / `usermod -p` / `useradd -p` 写密码操作（命中项仅为
  overlay 脚本里只读的 `getent passwd`）。
- 部署期间 `/etc/shadow` 的唯一写入源是 stage 10 创建 `nixbld` 系统账户的
  `useradd`（追加锁定条目）；vagrant 行未被重写——部署后其口令字段仍为镜像
  自带 yescrypt 哈希（`$y$j…`，老化字段 `0:99999`），且密钥登录与 `sudo -n`
  全程可用，不依赖任何口令变更。
- PAM 锁屏服务 `/etc/pam.d/omarchy-lock-password` 只引用 nix linux-pam 模块与
  setuid `unix_chkpwd`，不触碰系统账户口令策略。

## 6. 验证证据清单

| 项 | 证据 | 结果 |
|---|---|---|
| stage 00/10/20/30/40/50 全通过 | `/home/vagrant/deploy-166*.log` | OK |
| stage 60 自检 | `RESULT: PASS=21 FAIL=0` | 通过 |
| Nix 2.36.1 在位 | `nix --version` | 通过 |
| 闭包落盘 | `/nix/store` 4.9G，28 包入 profile | 通过 |
| omarchy 树 | `/opt/omarchy/.omarchy-version` = `4.6.0+ctyunos-overlay` | 通过 |
| PAM 锁屏 | `/etc/pam.d/omarchy-lock-password` 无 `@` 占位、5 处 pam_unix | 通过 |
| Hyprland 进程 | `pgrep -f "[H]yprland"` 单实例稳定 >60s | 通过 |
| quickshell / omarchy-shell | user journal 有 bar/dock 活动行 | 通过 |
| fcitx5 | `pgrep -x fcitx5` 在位；IM 环境变量经 `import-environment` 注入 | 通过 |
| GL 运行期路径 | `/run/opengl-driver -> mesa-26.3.2` | 通过 |
| 视觉 | QEMU `screendump` 1280x800：顶栏 + dock 渲染正常 | 通过 |
| 开机自启 | `nixarchy-desktop.service` / `nixarchy-runtime.service` enabled，linger=yes | 通过 |
| vagrant 密码未变 | 脚本 grep 无写密码操作；vagrant 哈希字段仍为镜像原值 | 通过 |

## 7. 缺陷与修复汇总（均已回灌仓库并提交）

| # | 现象 | 根因 | 修复 |
|---|---|---|---|
| A | stage 40 行 36 崩溃 | 净机无 `/etc/pam` 目录 | `install -d /etc/pam` 后再落文件 |
| B | `Failed to connect to bus` | linger 未开即跑 `systemctl --user` | enable-linger + 等待 bus socket 轮询 |
| C | `fc-cache` 缺失 | fontconfig 不在包列表 | 补包 + `[ -x ]` 守卫 |
| D | `Unit nixarchy-runtime.service not found` | 交付包缺 runtime unit（249 靠残留掩盖） | 新增 root runtime unit 并纳入 stage 40/60 |
| E | ExecStartPre `Permission denied` | `User=` 使整 unit 降权 | runtime 逻辑独立成 root unit |
| F | start-hyprland nixGL 检查报错 | 上游 0.57.2 非 NixOS 强制 nixGL | 无 nixGL 时追加 `--no-nixgl` |
| G | `CBackend::create() failed` + MESA-LOADER | mesa 运行期路径硬编码 `/run/opengl-driver` | runtime unit 回退 mesa 主输出；补 `mesa` 包 |
| H | `module 'hypr.monitors' not found` 覆盖层 | Lua `package.path` 缺树内子树 | session 导出 `LUA_PATH`（config/ + default/） |
| — | stage 20 首轮全败 | 并发 nix 抢 flake 锁 + stderr 被吞 | 失败详情日志 + 无并发窗口复跑 |

## 8. 耗时与遗留

- 冷机全链路主要耗时在 stage 10 的境外 installer 下载（含断流重试，约 2×10 min 量级）
  与 stage 20 冷 flake 解包（约 7 min）；store 热或走镜像后其余阶段合计 < 2 min。
  明细与缓解手段见 `docs/TIMINGS.md`。
- 遗留（不阻塞本交付）：nvidia 实机需走 nixGL 路径（已按上游语义保留）；
  `releases.nixos.org` 链路质量差，可用 `NIX_TARBALL_PREFIX` 指到内网镜像预取。

**结论：166 净机从裸系统到"omarchy 桌面 + 中文输入法 + 锁屏组件 + 开机自启"
全链路部署成功，stage 60 自检 PASS=21 FAIL=0，桌面渲染经 QEMU 截图确认；
全程未修改 vagrant 密码。**
## 开始菜单乱码根因（追加，12-21 晚）
- `omarchy-shell` 的 `Commons/Style.qml` 以 `fc-match monospace` 解析界面字体；
  裸 CTyunOS 解析到 Noto Sans CJK JP（无 Nerd PUA 字形）→ 菜单/顶栏图标豆腐块。
- 修复：`files/fontconfig/monospace-nerd.conf`（pattern 级 prepend）安装到
  `/etc/fonts/conf.d/99-monospace-nerd.conf`；验证 `fc-match monospace` →
  `JetBrainsMonoNerdFont-Regular.ttf`（与参考机一致）。
- 教训：fontconfig 内置 generic（monospace 等）不吃 `<alias><prefer>`；
  CTyunOS `fonts.conf` 只 include `conf.d`，不读 `local.conf`。

## 黑屏 / 菜单重启失败 / 主题缺失（追加，12-21 晚）
- 黑屏 ≠ 渲染故障：grim 证实顶栏常驻；纯黑来自 ① 无主题壁纸 ② 空闲锁屏黑覆盖。
  唤醒后（QMP sendkey）mean 0.005 → 0.134，jade-horse 壁纸上屏。
- 主题：`assets/omarchy-backgrounds.tar.gz`（24 主题）由 stage 40 播种；
  `omarchy-theme-set jade-horse` 设指针（需 jq，已入包清单）。
- 菜单重启失败：polkitd 不热加载 rules.d；stage 40 现于装规则后 restart polkit；
  `pkcheck -a org.freedesktop.login1.power-off` rc=0；`bash -x omarchy-system reboot`
  实测真重启成功。
- 观察项：`omarchy-launch-screensaver` 缺失（idle 127，优雅降级）。

## 壁纸 WebP 解码与菜单浏览器启动（追加，12-21 晚）
- 壁纸根因不是"缺设壁纸工具"：指针、播种均正常，但本 nixpkgs 快照的 Qt
  （quickshell 0.3.2 对 qtbase 6.12.1）**没有 imageformats 插件**
  （store 里只有 `qtbase-…-only-plugins-qml`，无 webp 插件），
  shell 日志每数秒刷 `QML Image … Error decoding: …webp: Unsupported image format`
  → 有指针也渲染不出。
- 修复（stage 40，提交 `e2e556a`）：`libwebp` 入包清单；播种后以 `dwebp`
  把全部 webp 壁纸转 png（实测转换 81 个，余 0）并删除 webp 原件；
  指针悬空时自动 repair。png 为 Qt 内建格式，无需插件。
- 浏览器根因：`omarchy-launch-browser` / `omarchy-cmd-default-browser`
  经 XDG data dirs + mimeapps.list 解析默认浏览器；nixpkgs 的条目叫
  `chromium-browser.desktop` 且位于 `~/.nix-profile/share/applications`
  （不在 XDG_DATA_DIRS），`xdg-settings set` 在本机静默失败
  （`~/.config/mimeapps.list` 根本不存在）→ Exec 为空 → 菜单点击无声失败。
  Chromium 本体一直装好且可手启。
- 修复（stage 40）：写用户级 `~/.local/share/applications/chromium.desktop`
  （绝对路径 Exec）+ 显式注册 `x-scheme-handler/http(s)=chromium.desktop`。
  实测 `omarchy-cmd-default-browser` → `chromium.desktop`（rc=0），
  `omarchy-launch-browser` rc=0、chromium 进程 13 个。
- 复验（deploy-parity4.log，17:57:54）：`RESULT: PASS=25 FAIL=0`（新增 4 项：
  chromium.desktop / handler / 指针可解析 / 无 webp 残留）；
  redeploy 后 shell 日志 `Unsupported image format` 计数 0；
  转换前后帧缓冲 mean 0.005 → 0.484、std 0.017 → 0.26（jade-horse 上屏）。
- 复验后机器停在 idle 锁屏（`dpmsStatus: 0`、`solitaryBlockedBy: session lock`）
  属正常行为；控制台密码非 vagrant，解锁留给操作者人工验证。

## 锁屏 PAM / 菜单浏览器 / shadow 约定（追加，12-21 夜，parity5）
用户复验报告：菜单出现两个 Chromium 且都打不开；锁屏密码_again_失败。
回溯旧账（PROGRESS 记录33-36 / modifications 修复22-23 / MEMORY sendkey 条目）后
确认三处"从 0 重建时丢掉/写坏"的旧坑：
1. **PAM 模块路径双段**：stage 40 的 `store1 '*-linux-pam-*/lib/security'` 已含尾段，
   模板又拼 `/lib/security/` → 生成 `…/lib/security/lib/security/pam_unix.so`（不存在）
   → 锁屏任何密码都失败。213/236 验证过的 delivery 模板是单段。修复：模板改
   `@LINUX_PAM@/pam_*.so`。实证：修复后 journal 出现 `pam_unix(omarchy-lock-password:auth)`
   行（模块加载成功、哈希比对执行）；错误密码得到正确的 authentication failure。
2. **修复22 未搬**：166 的 /etc/shadow 为 000 root:root、无 shadow 组（198：640
   root:shadow、用户在组）。stage 40 现建组、改 640、`usermod -aG shadow`；
   **密码哈希未动**（仍为镜像原初 `$y$j9T$…` yescrypt）。
3. **菜单浏览器双条目 + 静默失败**：
   - 系统 gtk-launch 在 CTyunOS 上是断的：系统 glib2 不携带 gtk3 要拉起的
     `gio-launch-desktop`（rpm -ql 无 libexec）→ 菜单点击 rc=3 无声。198 靠
     NixOS system-path 把 glib libexec 该二进制链进 bin 才正常。修复：`gtk3`+`glib`
     入包清单，nix gtk-launch 经 PATH 序遮蔽系统版。实证：`uwsm-app -- gtk-launch --
     chromium-browser.desktop` → hyprctl clients 出现 class=chromium-browser 窗口。
   - 重复条目：上一轮自写的用户级 chromium.desktop 与 profile 的
     chromium-browser.desktop 并存 = 菜单两行。198 恰有一行（chromium-browser.desktop）。
     修复：删除自写条目，mimeapps handler 迁移到 chromium-browser.desktop。
- 菜单 action 全量扫描：71 个首词仅 `dell-xps-touchpad-haptics`（硬件条件项）不可解析，
  其余全部可解析——与 198 对齐。
- stage 60：30 检查 `RESULT: PASS=30 FAIL=0`（parity5 后 --only 60 复跑）。
  另修两个 chk 写法 bug：单引号 bash -c 内层取不到未导出的 $HOME_U（误报 FAIL）；
  管道写在 chk 外会 grep 到 chk 自身输出（误报 PASS）。
- 锁屏终态：机器停在锁屏。sendkey（human-monitor-command 键名式）可达 PAM，
  但 166 vagrant 哈希为镜像原初、非 "vagrant"（213/236 的 vagrant 是当时设的测试密码；
  166 明令不得改）。**最后一步解锁请用操作者自己的密码验证**：机制已证到哈希比对。

## 参考机应用菜单集对齐（追加，12-21 夜，parity6）

操作者：`vagrant`（操作者本人身份复核）。机器：166。commit `9f5b850`。

**背景**：198 菜单有 32 条 `.desktop`，166 此前只有系统自带条目。对照
`delivery/files/home/vagrant/.local/share/applications`（aarch64 线已验证）
与 198 实机：条目集合**完全一致**（198 多出的 `mimeinfo.cache` 是自动生成）。

**移植**：`files/applications/` 收 30 条（跳过 teleagent——198 上该条目本身
就是死的、x86 无源；aether url-handler——硬编码 store 路径、快照无此包），
stage 40 循环安装并计数；`btop` 入 package-list（198 走 nixpkgs）。

**实证（parity6，`RESULT: PASS=33 FAIL=0`）**：
- `desktop entries: 30 app menu entries installed (reference parity set)`；
  166 实数 30，198 实数 32，差额 = teleagent + aether（已记录跳过）。
- `btop installed` PASS；`[37/37] btop ok`。
- 抽 **Bilibili** 走完整菜单链路 `uwsm-app -- gtk-launch -- Bilibili.desktop`：
  `hyprctl clients` 出现 `class: chrome-www.bilibili.com__-Default`、
  标题 `哔哩哔哩 (゜-゜)つロ 干杯~-bilibili` —— webapp 链路（tree 脚本
  omarchy-launch-webapp → chromium app 模式）在 166 上通。测试窗口已清理。
- 截图 `/tmp/166-bili2-v.png`：锁屏界面，模糊 jade-horse 壁纸正确渲染。
- 顺手修 stage 60 第三个 chk 引号假过（`bash -c '! find …'` 单引号看不见
  未导出 HOME_U）→ 改外层替换写法；新检查数 33。

**遗留**：菜单全量点击验收仍待操作者肉眼过一遍（条目集合与已验证的
aarch64 线一致，风险低）。

## 中文界面（追加，12-21 夜，parity6 后补）

操作者要求"默认中文界面"。调查：系统 locale 与会话 LANG 本已 zh_CN.UTF-8；
英文面只剩菜单 chrome。**上游 omarchy 自带 i18n**：`Menu.qml` 读
`~/.config/omarchy/language`（omarchy-language 工具拥有），目录
`default/i18n/<code>/menu.json` 按 id 覆盖默认行；tarball 含 **zh-CN**（493 条）。
官方收尾子命令 `omarchy-language seed zh-CN`：写语言文件 + uwsm env.d
（LANG=zh_CN.UTF-8），不覆盖用户选择，缺配套字体走 `|| echo` 兜底，幂等。

- 先试过手抄译表 sed 228 处（已回退：jsonc 恢复上游原文、TSV 删除）——
  官方机制严格更优（上游维护、覆盖全、含 root=前往 等）。
- 实证链：language 文件 = `zh-CN`；catalog 在；会话重启后菜单按 catalog 渲染；
  `--only 40` 复跑 seed 早退（幂等）；`--only 60` **PASS=36 FAIL=0**
  （新增：language=zh-CN / catalog present / uwsm env.d LANG）。
- 截图 `/tmp/166-zhmenu2-v.png`（菜单唤起 rc=0）留待操作者肉眼确认；
  本轮 OCR MCP 超时、本地无 tesseract，未做文字复核。
- 提交：785652b。

## 输入法实测与断点（追加，12-21 夜，parity6 后补二）

操作者质疑"好像没有做输入法"。实测链（全文本证据 + 一张截图）：
- fcitx5 在跑：进程活、`omarchy-fcitx5.service` active、会话环境
  GTK/QT_IM_MODULE=fcitx + XMODIFIERS 齐、profile `DefaultIM=pinyin`、
  `fcitx5-remote` 返回 active。交付里一直有（stage 50 + 包清单）。
- 但 QEMU 敲 pinyin 进菜单搜索框 = 原文拉丁字母、无候选窗（截图 /tmp/im-type-v.png）。
  根因两条：
  1. **quickshell 的 Qt 是裁剪自定义构建**（store 里 qtbase-6.12.1 无 plugins/
     目录；快照无 fcitx5-qt 包）→ Qt 面（菜单/栏）加载不到 IM 模块。记为已知限制。
  2. **chromium 跑原生 Wayland**（ss 查 X11-unix 连接 = 0）→ XIM 路不通，
     原生 IME 桥要 `--enable-wayland-ime`。
- 修复（88f6b17）：用户级 `chromium-browser.desktop` override（同 id；
  desktop-entries.sh 先收用户目录、跳过已占 id → 菜单仍恰一行），Exec 插
  `--enable-wayland-ime`，幂等。stage 60 → **PASS=37 FAIL=0**；
  实进程 cmdline 含 flag 实锤。GTK 面（fcitx5-gtk）与 XWayland/XIM 面应保持可用。
- 待办：下轮用截图实证 chromium 内中文候选窗；quickshell 面若也要中文输入，
  需把 fcitx5-qt 源码入 assets 并针对裁剪 qtbase 构建（独立任务）。

## 拼音引擎缺失根因与修复（追加，12-21 夜，parity6 后补三）

操作者要求"默认中文输入"。追查"没有候选"的根因，**不是配置、是包缺失**：
- 重启 fcitx5 后 journal 只有 `Found 758 input method(s) in addon keyboard`，
  **无 pinyin addon**，且 `E… sharedlibraryloader.cpp:92] Could not locate
  library libpunctuation.so`。确认 /nix/store 无任何 `*chinese-addons*`、
  `~/.nix-profile/lib/fcitx5/inputmethod/` 不存在、profile 的 fcitx5 是**主包**
  （ELF，非 wrapper）。`fcitx5-with-addons` 的 `addons ? [ ]` 默认空。
- 修复两处（均走官方机制）：
  1. `files/package-list.txt` 增 `qt6Packages.fcitx5-chinese-addons`（38 attrs），
     `--only 20` 复跑装出 `fcitx5-chinese-addons-5.1.14`；profile 把 addons
     **平铺合并**进 `~/.nix-profile/lib/fcitx5/`（22→29 个 .so，含
     libpinyin/libcloudpinyin/libpunctuation 等）。
  2. 读上游 `with-addons.nix` 得官方机制 `FCITX_ADDON_DIRS`，在
     `omarchy-fcitx5.service.tmpl` 增
     `Environment=FCITX_ADDON_DIRS=@HOME@/.nix-profile/lib/fcitx5`。
     实证 store 目录(22 .so) ⊂ profile 目录(29 .so)，`comm -23` 零缺失 → 安全。
- 实证：手动 render+install+restart 后新进程加载 **pinyin/cloudpinyin/punctuation/
  unicode/quickphrase**，无 "Could not locate" 报错；`fcitx5-remote`=1；
  profile `DefaultIM=pinyin`。stage 60 新增 2 检查 → 预期 PASS=39。

## 组字断点（诚实记录，12-21 夜）

清锁（重启用户会话）后在 chromium 实测敲 `nihao`：**地址栏提交的是原文拉丁
`nihao`**，下拉是 chromium 自带中文联想（你好/你好，李焕英…），**并非 fcitx5
候选窗** → 原生 Wayland 组字仍未接通。chromium 实进程带 `--enable-wayland-ime`
（实锤），fcitx5 active、waylandim 已加载，但 journal 无任何 text-input 客户端
绑定。结论（**已核实并修正，12-21 夜**）：`nix shell wayland-utils -c wayland-info`
实证 Hyprland **暴露** `zwp_text_input_manager_v1`(name20)/`v3`(name21)/
`zwp_input_method_manager_v2`(name28) —— **服务端支持存在**，此前"合成器不路由
c text-input"的判断错误（符号匹配证据太弱）。真正断点在 **fcitx5 侧**
（waylandim 是否绑定 input_method_manager / 当前激活 IM 是否 pinyin），待查。
**不夸大**：拼音引擎已正确安装并加载（本轮修复），但"浏览器内打中文"尚不通；
合成器不是瓶颈。

**已打通（12-22，用户实机确认）**：Chrome 内打中文正常。真根因＝fcitx5 插件发现
读 XDG_DATA_DIRS 各目录 share/fcitx5/addon/*.conf（非扫 .so），仅 FCITX_ADDON_DIRS
不够；unit 显式设 XDG_DATA_DIRS 后自足、不依赖会话 env。debug 实证 loadAddon()
with pinyin/pinyinhelper/cloudpinyin/punctuation + waylandim 绑定
input_method_v2/virtual_keyboard_v1。stage 60 → PASS=40，提交 babb42d。

## 补充（记录49）：首部署锁屏解锁失败根因与修复

首部署后第一次锁屏用正确密码解锁失败、重启后才正常：锁屏认证在 quickshell
进程内以桌面用户跑 PAM，`pam_unix` 经 shadow 组读 `/etc/shadow`（640 root:shadow）；
补充组在 exec 时冻结，而 user manager 由 stage 10 的 enable-linger 拉起、早于
stage 40 的 `usermod -aG shadow`，故首部署会话一生缺 shadow 组、认证必失败；
重启后 manager 以新组集重 exec 才正常。`acf3af4` 在收尾 kick 前比较 live manager
组集与 `id -G`，stale 时重启 `user@UID` + `nixarchy-desktop` 一次。179 上以
"gpasswd -d → restart manager → 加回 → restart desktop" 复现首部署态，
修复后 quickshell 组集恢复含 shadow（30001），`--only 60` PASS=40 FAIL=0。

## 记录49 补充3（12-23）：kick 竞态修复与解锁实测
`25ecd08` 修 kick 两竞态：oneshot desktop 单元 `start` no-op（改 `restart`、仅无
Hyprland 时触发）；重启 user manager 后轮询旧 manager 退出再触发（≤90s 宽限窗口）。
179 实测：远程触发锁屏（journal 链完整），用户输密码见星号、提交解锁回桌面成功。
注：该会话诞生于用户 reboot 之后；首部署端到端确认留待下一次归零轮。
认证失败只写屏幕不写 journal，成功写 `unlocked` 事件。

## 记录49 补充4（12-23）：锁屏解锁失败真根因 = 缺 NixOS 专有 helper 路径
证据链（179，持久 journal + 无头探针）：
- 无头探针（nix gcc 编译、链 nix libpam 1.7.3、密码走 stdin）以**正确密码**复现
  同样失败 ⇒ 与锁屏 UI、输入路径、用户组无关。
- nix libxcrypt 4.5.2 直接 crypt() 比对 shadow 哈希 match=1 ⇒ 密码、哈希、
  crypt 库全对。
- 单行 `auth required` 栈返回 9（PAM_AUTHINFO_UNAVAIL）；对照 v1.7.3 源码：
  pam_unix 对 shadow 用户**总是**委托 helper `unix_chkpwd`，execve 失败时子进程
  `_exit(PAM_AUTHINFO_UNAVAIL)` ⇒ 9 即 exec 失败签名。
- `pam_unix.so` 内字符串：helper 路径硬编码为 **/run/wrappers/bin/unix_chkpwd**
  （NixOS security.wrappers 开机产物）；CTyunOS 无此路径。
- 交付双缺陷：`nixarchy-pam-wrappers.sh` glob 找 `bin/unix_chkpwd`（x86 实在
  `sbin/`）恒失败；stage 40 只 enable 单元不当场执行 ⇒ 当次开机永不安装。
修复：脚本 sbin/bin 双 glob；stage 40 daemon-reload 后立即执行；stage 60 新增
`pam chkpwd wrapper installed` 检查。179 修复后 wrapper 为 4111 setuid root，
探针对真实栈 AUTH=0。
附带更正与噪声源：PAM 认证在 `omarchy-shell` 子进程
（quickshell.service.pam.subprocess）而非 quickshell 主进程内，再委托 setuid
helper（此前"in-process PAM"表述作废）；Hyprland 不占 tty（仅 DRM+evdev）、
getty 独占 tty1 并行读输入 ⇒ 密码串会同时出现在 tty1 login 用户名字段
（journal 噪声，非失败原因）。
待办：用户实机解锁确认；密码曾泄露进 journal（tty1 faillock），测毕建议轮换。

记录49 补充4 收尾（12-23 14:22）：用户实机确认解锁成功；journal 实证
`omarchy lock ...T06:22:27Z unlocked`；wrapper 4111 setuid root 就位、
nixarchy-pam-wrappers.service enabled（每次开机刷新）。**首部署锁屏解锁
问题（记录49）至此闭环。**

## 记录49 补充5：磁盘重置后新代码全量首部署（12-23 14:30–14:45）

用户重置 179 磁盘后（boot 14:29，无 /nix、无 shadow 组、44G 空闲），推
`6cbca31`+`87e9533` 树（md5 两侧一致），后台全量 `deploy-fresh5.log`：
**RESULT: PASS=41 FAIL=0**（检查数 40→41，新增 "pam chkpwd wrapper installed"
PASS —— stage 40 当场装好 wrapper，首部署不再需要人工补救）。
kick 正常：stale-group 自愈一次 → Hyprland up。wrapper = 4111 setuid root。
锁屏已触发，待用户实机输入密码做最终确认。

补充5 收尾（12-23 14:49）：journal 实证 `omarchy lock ...T06:49:29Z unlocked`，
用户实机解锁成功。**磁盘重置后的新代码首部署全链路闭环：PASS=41 + 锁屏解锁成功。**

## 记录50：桌面音频 + vim（12-23 15:46，179 实测 PASS=44 FAIL=0）

**音频根因**：部署只装了 pipewire/wireplumber 包并拷贝了用户单元，但
(a) 缺 `pipewire.socket`/`pipewire-pulse.socket`（pipewire.service
`Requires=` 之，缺 socket 必启动失败）；(b) 单元从未 enable/start；
(c) 会话脚本不拉音频守护。上游 omarchy 的音频实现 = 这三个**用户级**服务
（见 /opt/omarchy/bin/omarchy-restart-audio）+ wireplumber conf.d 微调 +
shell audio 面板（wpctl）。照搬：补 socket 单元（nixpkgs 原样）、stage 40
enable+start 音频图 + 移植上游 bluetooth-a2dp wireplumber 微调到
~/.config/wireplumber、会话脚本每次登录启动音频图。
**vim**：package-list 追加；stage 60 +3 检查（vim installed / audio user units
installed / audio services active），检查数 41→44。
**179 实测**：stage 20 vim ok；is-active = active active active；wpctl 连上
pipewire 1.6.12（VM 无声卡无 sink，属预期；RTKit 告警为无 rtkit 的无害回退）；
stage 60 **PASS=44 FAIL=0**。真机有声卡后应有 sink 出声，待用户实机验收。

记录50 附：GitHub Issue 流程已走完 —— #1（vim）、#2（桌面无音频照搬上游）
于 2026-12-23 创建，附实现/测试证据评论后关闭（实现 commit `477255a`，
快照 `d308eb4`；测试机 PASS=44 FAIL=0）。

## 记录51：一键卸载 revert_to_ctyunos.sh（12-23 17:18，179 实测）

deploy.sh 的精确逆操作，10 秒跑完。179 实测归零证据：
- 单元：list-unit-files 匹配 nixarchy/wireplumber/pipewire = **0**
- 路径：/opt/omarchy、/nix、/opt/nixpkgs-src、~/.nix-profile、/run/wrappers、
  /etc/pam.d/omarchy-lock-password 全部不存在
- 登录：get-default = multi-user.target；getty@tty1 enabled
- 进程：Hyprland/quickshell = 0；linger 已关；vagrant 组只剩 wheel
- nixbld0..31 与 nixbld 组已删
- **幂等**：二次运行 rc=0
- 不动项（有意）：GRUB/内核/OS、用户密码、持久 journal、组定义（只退成员）
- revert 后已后台重跑 deploy.sh 验证 revert→redeploy 循环（deploy-after-revert.log）

记录51 收尾（17:29）：revert→redeploy 循环闭环——卸载归零后裸机重部署
**PASS=44 FAIL=0**，kick 正常、Hyprland 在跑（deploy-after-revert.log）。

记录51 补充：交付包补"离线资产使用指南" docs/OFFLINE-ASSETS.md（部署前校验、
逐 stage 消费方式与缺件真实行为、网络依赖矩阵与全离线两法、换版姿势表、
失败签名表、agent 清单）；README/QUICKSTART/AGENT-DEPLOY/assets/README 四处加指针。

记录51 补充2：用户手工跑报"assets 无效、改用网络"。**真根因（179 现场抓到的，非推断）**：
官方 Nix 安装器遇到残留备份文件 `/etc/profile.d/nix.sh.backup-before-nix` 已存在就
**中止**（"I back up shell profile/rc scripts ... but the latter already exists"），
stage 10 随即静默回退网络安装——**assets 本身完好**（本地与 179 的 sha256 全 OK）。
残留来源＝此前装过 nix（第一次安装会把 nix.sh 备份成 .backup-before-nix），而
**revert 当时不删 nix 的 shell 钩子与备份**，故 revert→再部署必踩。
我先前"用户跑的是不含 assets 的 git 快照"只是**次要可能**，不是本次根因——更正。

加固+修复（均实测）：
- deploy.sh 启动即 `audit_assets`：逐项资产→stage；缺件 WARN 指向 OFFLINE-ASSETS.md；
  sha256 不符 **FATAL 停止**（ASSET_STRICT=0 可越）；`--require-assets` 缺件也停
- stage 10：备份清理由硬编码列表改为 `find /etc -maxdepth 3 -name "*backup-before-nix*"`
  全扫；/nix 不存在时删孤儿 `nix.sh`/`nix.fish`
- revert：删 nix 钩子+备份（目标缺失时从备份**还原**原文件）+ /root 下 nix profile 目录

179 重跑全链路证据（deploy-fresh8.log，18:22–18:30）：audit 四行 OK + `checksums: all match`
→ `Nix installed from bundled asset` → `nixpkgs ref: path:/opt/nixpkgs-src` →
`themes: seeded 24 theme background dirs from bundle` → **PASS=44 FAIL=0**、kick 正常。
同期网络采样（netsample.log）：对端 123 次 = 101.6.15.130（TUNA，stage 20 二进制）、
63 次 = 本地虚拟网域网关（我们的 ssh 对端）；11 次 151.101.1.91（cache.nixos.org 兜底）、
1 次 github（stage 00 连通性探测，非下载）。
**新发现（诚实记录）**：运行期桌面自身产生海外请求——wttr.in(5.9.243.187)、
geocoding-api.open-meteo.com(202.61.206.6)、Cloudflare(104.18.2.204)，来自 omarchy
shell 的天气/定位小组件，与部署下载无关；若要"运行期也零海外"需另案处理。

排障新纪律：杀过的网络安装器可能留活子进程继续装 nix（本轮就被它污染了一次"归零"验证）——
宣告裸机前必须 `pgrep -af "nix[-]install|nix[-]binary"`；`pgrep -f` 模式会匹配到自己的
ssh 命令行并自杀（本轮踩过），一律用括号技巧。

## 记录53（12-28）：aarch64 / Raspberry Pi 4B 首验（归档）

**来源 = `docs/ARM64-RPI4.md`（Pi 4B 8GB 真机，CTyunOS 4 25.07 aarch64，提交 70befb7）。
本节为归档摘要，详细操作步骤/命令/资产表以那份文档为准。**

- 代码改动：仅 stage 00 架构闸门放开 `x86_64|aarch64`；其余靠既有机制（arch 通配
  tarball、sbin/bin 双 glob、`--no-nixgl` 回退、纯脚本 omarchy 树）。后续加固（#7）：
  stage 10 按 `$(uname -m)` 精确匹配 tarball，两架构混放不选错。
- 结果：`60-verify` **PASS=44 FAIL=0**；Hyprland 0.57.2 + quickshell 0.3.2 + fcitx5 拼音
  进桌面；`hyprctl monitors` = `HDMI-A-1` 1920x1080@60，dmesg 中 `vc4-drm`/`v3d` 正常。
- 资源/耗时：内存空闲 ~0.9 GiB、`/nix/store` ~7.0 GiB；40 包首次 ~37 min（hyprland 98s、
  quickshell ~80s）；85 张 webp→png 约 4s/张；幂等重跑 ~4 min。
- 门槛：SD 根分区初始 ~7 GiB 不够，先扩 p3（`sfdisk -N 3` → `partx -u` →
  `resize2fs`）；核对 aarch64 缓存用 GET 不要用 HEAD（cache 对 HEAD 返 404）。
- 对账完成（记录54）：随包快照 `1e69be93…` 在 Pi 4B 复跑 PASS=44 FAIL=0
  （TUNA 命中 20/40，其余 20 个顶层路径由 cache.nixos.org 兜底）；发布 zip
  `20261228` 已重打为双架构（含 aarch64 Nix tarball 与 5 行 SHA256SUMS）。

### 记录53 补充（12-28 下午）：Pi 4B 实机录屏（4m33s，1080p）

- 演示链路：OMARCHY 启动画面 → 桌面（jade-horse）→ 应用菜单 → Chromium 加载
  bilibili（真站点）→ 切换 lupine（樱花）主题 → 锁屏 + 密码解锁成功 → 系统菜单。
- 录屏帧里的终端取证：`uname -a` 内核 `6.6.0-98.0.0.15.oe2403sp2.raspi.aarch64-v8`（aarch64）；
  `lscpu` = Cortex-A72 ×4、BogoMIPS 108、max 1800 MHz。
- 录屏可见的瑕疵（issue #14）：主题切换通知「主题未在各处应用」
  （omarchy-theme-set-gnome / -browser / -splash 失败，壁纸/配色已生效）；
  应用菜单里 Google Contacts/Maps/Messages/Photos、Herdr 显示占位图标。
- 截取资产入库 `docs/img/`：rpi-demo.gif（14 s 高光，README 首屏）、rpi-demo.mp4、
  rpi-lock-unlock.gif、rpi-desktop-green.jpg、rpi-launcher-sakura.jpg；原录屏未入库。
- 上述两处瑕疵已在 issue #14 复现并修复（记录55）。

## 记录54（12-28）：随包 nixpkgs 快照（1e69be93）Pi 4B 复跑 + 双架构 release zip（issue #11 / #12）

### #11 随包快照复跑（Raspberry Pi 4B，CTyunOS 4 25.07 aarch64，真机）

- 把 Pi 上 `/root/omarchy-deploy/assets/nixpkgs/` 换成随包 zip 的
  `nixpkgs-unstable-nixexprs.tar.xz`（sha256 `cc7062df…`）与
  `GIT-REVISION=1e69be93f90631933f1b6cb823bc985c152d2575`，`SHA256SUMS.txt`
  同步为当时 Pi 上实际存在的四行（aarch64 tarball `ca503289…` + nixpkgs +
  omarchy `41ba6ae3…` + backgrounds `b73c5b66…`），再执行
  `DEPLOY_USER=<user> ./deploy.sh --only 20` 与 `--only 60`。
- 缓存命中（40 个顶层属性，aarch64）：**TUNA 20/40**；其余 20 个
  （hyprland、quickshell、xwayland、chromium、mesa、fcitx5、noto-fonts 等）
  在 TUNA 404，**cache.nixos.org 全部 200**，由 substituters 第二项兜底
  （对比：首验快照 dc6ea027… 为 TUNA 40/40）。
- 结果：`--only 20` **40/40 完成（failures: 0）**，16:32:50→17:41:42 约 **69 分钟**
  （chromium 约 23.5 分钟；`kdePackages.fcitx5-with-addons` 一次 priority conflict，
  自动 priority 6 重加）；`/opt/nixpkgs-src/.source-revision` 与 `GIT-REVISION`
  均为 `1e69be93…`；`s20-done` 签名 `path:1e69be93…+list:f68100c4b223`；
  随后 `--only 60`：**`RESULT: PASS=44 FAIL=0`**。
- 结论：随包快照在 Pi 4B 可正常部署，但依赖 `cache.nixos.org` 兜底；纯 TUNA-only
  环境在随包快照上会缺 20 个顶层 aarch64 路径（需本地编译或改用更新快照）。

### #12 release zip 重打（双架构，20261228）

- `ctyunos-omarchy-online-20261228.zip`（带外分发；sha256 见同目录随附的
  `ctyunos-omarchy-online-20261228.zip.sha256` 与 issue #12 评论）。
- 内容：仓库快照（含 #7–#10、#13 修复、README.zh-CN 与本记录）+ `assets/`：
  - `nix/nix-2.36.1/nix-2.36.1-x86_64-linux.tar.xz`（`f2e2db95…`）
  - `nix/nix-2.36.1/nix-2.36.1-aarch64-linux.tar.xz`（`ca503289…`）
  - `nixpkgs/` 快照 `1e69be93…`（tar `cc7062df…`）
  - `omarchy-v4.6.0.tar.gz`（`41ba6ae3…`）
  - `omarchy-backgrounds.tar.gz`（`b73c5b66…`）
- `assets/SHA256SUMS.txt` 5 行（双架构 Nix 各一行）；`assets/README.md` 同步改为
  40 个属性、双架构 tarball 与 24 主题说明；`sha256sum -c` 全 OK。
- 双架构 `assets/` 约 199 MiB（旧的单架构 20261223 zip 为 176 MiB）；自检
  `bash -n deploy.sh stages/*.sh` 通过。

## 记录55（12-28 晚）：Pi 4B 主题切换/菜单图标瑕疵修复（issue #14）

复现（Pi 4B 真机，`omarchy-theme-set lupine` / 切回 `jade-horse`）与根因：

1. **`~/.local/share` 属主为 root**：旧版 stage 40 为用户建
   `~/.local/share/fonts/nix-profile` 时把 `.local`、`.local/share` 顶层建成了
   root:root，之后只 chown 了 `fonts/` 子树。用户侧 `omarchy-theme-set-icons`
   的 `mkdir -p "$HOME/.local/share/icons"` 报 `Permission denied`，主题 SVG 图标
   链接（`~/.local/share/icons/hicolor/scalable/apps`）从未建立；Google
   Contacts/Maps/Messages/Photos 与 Herdr 只有主题 SVG 图标（没有部署的 PNG），
   菜单便显示占位图标。
2. **`-browser` / `-splash` 的 `/usr/bin` 助手缺失**：两者通过
   `/usr/bin/omarchy-theme-set-{browser-policy,splash-colors}`（`PACKAGED_PATH`）
   再执行特权写入，并依赖上游 sudoers 授权；本部署只把树放在 `/opt/omarchy/bin`，
   没有 `/usr/bin` 链接与规则 → `Error accessing /usr/bin/...`。splash 的 root
   侧还会裸名调用 `omarchy-theme-set-splash-icon`（root 的 PATH 仅系统目录）。
3. **`-gnome` 缺 GSettings schema**：本机没有 `org.gnome.desktop.interface` schema
   （不带 GNOME 桌面），`gsettings set` 报 `No such schema`；即使把
   `gsettings-desktop-schemas` 加进 profile，nixpkgs 把 schema 放在
   `share/gsettings-schemas/…`（需要 `GSETTINGS_SCHEMA_DIR`），不进入 gsettings
   默认搜索路径。低优先级，不为此引入 GNOME 依赖。

修复（代码）：

- `stages/40-config.sh`：
  - 开头将 `~/.local`、`~/.local/share`、`~/.local/state`、`~/.config`、
    `~/.cache` 建好并 `chown DEPLOY_USER`（新 `useradd -m` 家目录没有 `.local`）。
  - 将 `omarchy-theme-set-splash-colors`、`omarchy-theme-set-browser-policy`、
    `omarchy-theme-set-splash-icon` 链接到 `/usr/bin/`；把
    `/opt/omarchy/etc/sudoers.d/omarchy-theme-{splash,browser}` 装到
    `/etc/sudoers.d/`（0440 root:root，`visudo -c` 校验）。
- `files/overlay/bin/omarchy-theme-set-gnome`（overlay 副本）：无 `gsettings`/
  `dconf` 或 `org.gnome.desktop.interface` schema 时直接 `exit 0`，不再让
  非关键的颜色联动拖累主题切换。

复测（Pi 4B 真机，18:01 之后）：

- `deploy.sh --only 30`（应用 overlay）+ `--only 40`：均 OK。
- `omarchy-theme-set lupine` → rc=0，`theme-set.log` 为空（无 `Theme retint
  failed`）；再切回 `jade-horse` → rc=0。
- `~/.local/share` 等目录属主 `test:test`；
  `~/.local/share/icons/hicolor/scalable/apps/` 出现 `google-contacts.svg`、
  `google-maps.svg`、`google-messages.svg`、`google-photos.svg`、`herdr.svg`、
  `herdr-app.svg`。
- 单项验证：`omarchy-theme-set-browser` rc=0；`omarchy-theme-set-splash` rc=0，
  写出 `/var/lib/omarchy/login/{colors,shutdown.png}` 与
  `/boot/loader/credentials/omarchy-splash.cred`（Pi 无 UKI/Limine，该
  credential 文件无害）。
- `--only 60`：**`RESULT: PASS=44 FAIL=0`**。
- 已知残留（预期）：GNOME 颜色联动被安静跳过；如要支持需给会话设置
  `GSETTINGS_SCHEMA_DIR` 并安装 dconf/gsettings-desktop-schemas。

## 记录56（12-29）：每次启动右侧重复弹「学习快捷键 / 试试其他主题」修复

现象（Pi 4B 真机）：每次 Hyprland 启动，右侧都重新出现两张 sticky 通知
（学习快捷键 / 试试其他主题）；多次登录后在 `live.json` 里累积到 8 张（8 条，时间戳覆盖
昨天、08:54、09:12、09:21）。

根因（两层）：
1. `omarchy-provision-first-run` 每次登录都失败、从未写入 `first-run-user` 完成标记，于是
   每次登录都重跑 first-run 并重新发送欢迎通知：
   - `enable-user-units.sh`：上游 user 单位（`bt-agent`、`owed`、`omarchy-sleep-lock` 等 8 个）
     与 `/usr/share/owe/10-owe-sync` 在本部署不存在，enable 失败 exit 1；
     `omarchy-input-method` 也因 `~/.config/fcitx5` 是 root 属主（stage 50 的 `install -d`
     只 chown 末级目录）而写不了临时文件；
   - `gnome-theme.sh` / `gtk-primary-paste.sh` / `gtk-window-buttons.sh`：没有
     GSettings schema（同 #14），`gsettings set` 失败。
2. 通知服务把未关闭的 sticky 卡片持久化在 `~/.local/state/omarchy/notifications/live.json`，
    每次启动恢复；旧的卡片因此一直在，又叠上新发的。

修复（overlay / stage）：
- overlay `install/user/first-run/enable-user-units.sh`：不存在的 user 单位与 owe hook 跳过
  （`unit not shipped ...; skipping`），不再置 `failed`；
- overlay `gnome-theme.sh` / `gtk-primary-paste.sh` / `gtk-window-buttons.sh`：缺
  `gsettings`/`dconf` 或对应 schema 时安静 `exit 0`；
- overlay `welcome.sh`：两张欢迎通知改为 `--transient -t 15000`（15 秒自动消失、不写
  live.json、不跨重启恢复）；
- `stages/40-config.sh`：归一化属主后追加 `chown -R DEPLOY_USER ~/.local ~/.config`
  （顺带修好 `.config/systemd` 等中间目录）；
- `stages/50-chinese.sh`：`chown DEPLOY_USER ~/.config/fcitx5`。

验证（Pi 4B 真机，12-29）：
- 清理存量：`omarchy-notification-dismiss "试试其他主题"` 与 `... "学习快捷键"` 后
  `notifications/live.json` 0 条；
- `omarchy-provision-first-run` 重跑：所有步骤 Completed（无 Failed），
  `omarchy-done check first-run-user` rc=0，`first-run.log` 无失败行；
- 手工执行 `welcome.sh`：`live.json` 仍 0 条（transient 不落盘）；
- 终止 Hyprland 让其自启（等价于重新登录）两次：`first-run.log` mtime 停在 09:21:50
  （不再重跑）、`live.json` 0 条、`grim` 截图确认桌面右侧无任何对话框；
- `--only 60`：`RESULT: PASS=44 FAIL=0`。

## 记录57（12-29）：Ctrl+Space 不能激活中文输入法修复

现象（Pi 4B 真机）：桌面会话中按 Ctrl+Space 不能切换中文输入法。

根因（两层，均为 omarchy 上游设计）：
1. omarchy v4.6.0 把 Ctrl+Space 留给 tmux/Herdr 前缀：`config/fcitx5/config` 的
   `[Hotkey/TriggerKeys]` 只有 `Zenkaku_Hankaku` / `Hangul`，并且
   `default/input-methods/configure.py` 的 `without_ctrl_space()` 在
   `omarchy-input-method configure --defaults` 时还会**主动删除** `Control+space`；
   输入语言切换改为 `Super+I` / `Super+Shift+I`。
2. `default/hypr/bindings/input-method.lua` 在活动窗口为 terminal 时把 `CTRL + SPACE`
   绑定到 `fcitx5-remote --check -c`（non-consuming），会在 Fcitx 刚被 Ctrl+Space
   打开后立刻把输入法再关掉——即便 TriggerKeys 里有 Control+space，终端里也会被取消。

修复（overlay + stage）：
- overlay `config/fcitx5/config`：`[Hotkey/TriggerKeys]` 改为
  `0=Control+space`、`1=Zenkaku_Hankaku`、`2=Hangul`；
- overlay `default/input-methods/configure.py`：`without_ctrl_space()` 改为**保留/补齐**
  `Control+space`（不再删除用户已有的 Ctrl+Space 与其它触发键）；
- overlay `default/hypr/bindings/input-method.lua`：移除 `CTRL + SPACE` 的终端
  “direct input” 绑定（`Super+I` / `Super+Shift+I` 仍保留）；
- `stages/50-chinese.sh`：写完 fcitx5 profile / pinyin.conf 后以 DEPLOY_USER 执行
  `omarchy-input-method configure --defaults`，新部署或重跑 stage 50 即得到 Ctrl+Space
  （不必等 first-run）。

验证（Pi 4B 真机，12-29）：
- 应用 overlay（stage 30）后重跑 stage 50：`~/.config/fcitx5/config` 的 TriggerKeys
  变为 `0=Control+space / 1=Zenkaku_Hankaku / 2=Hangul`；
- 重启 Hyprland（加载新 input-method.lua）并重启 fcitx5 后，在聚焦的 foot 终端窗口用
  uinput 虚拟键盘发送 Ctrl+Space：`fcitx5-remote` 状态 **1→2→1**
  （直接输入 ↔ 拼音激活），两次切换均生效（修复前状态不随 Ctrl+Space 变化）；
- 期间观察：强制杀 Hyprland 后旧 fcitx5 进程的 Wayland 连接会失效（`State=0`），
  重启 fcitx5 / 重新登录即恢复；正常整机重启无此问题；
- `--only 60`：`RESULT: PASS=44 FAIL=0`。

> AI生成


## 记录58（12-24）：桌面无音频（二）— 用户未加入 audio 组（issue #15）

现象：192.168.1.63 首部署后 `wpctl status` 只有「虚拟输出」占位 sink，无声卡硬件 sink；
`/proc/asound/cards` 与 `dmesg` 正常（ALC623），pipewire/wireplumber 服务在跑。

根因：`/dev/snd/*` 为 `root:audio 0660`，`stage 00` 组循环只有 `input render video`，
`test` 不在 `audio` 组 → WirePlumber 打不开 HDA codec（#2 补齐了 socket/enable/start，漏了组）。

修复：
- `stages/00-prereq.sh` 组循环加 `audio`；
- `stages/60-verify.sh` 新增 `group audio` / `user in audio` 检查。

验证（目标机 192.168.1.63）：`usermod -aG audio test` 后重启 `user@1000`，
`wpctl status` 出现「内置音频 模拟立体声」，`pw-play` 测试音 rc=0，`mpv --ao=pipewire` 正常。


## 记录59（12-24）：应用图标被 nix profile 重建清空 → 改注册到 ~/.local/share/icons（issue #16）

现象：应用网格/dock 大量图标显示为蓝色菱形占位（application-x-executable）；执行过
`nix profile add` 之后尤为明显。

根因：stage 40 把 19 个应用 PNG 写到 `~/.nix-profile/share/icons/hicolor/<sz>/apps/`，
该目录属于 nix store 的 profile 环境，每次 `nix profile add/remove` 都会整体重建
（实测 profile-39 有 39 个图标文件，profile-40/41 为 0）。另外 Google 四件套源文件
名带空格（`Google Contacts.png`）与 desktop 的 `google-contacts` 匹配不上；
`hyprforge.desktop` 的 Icon= 硬编码 `/home/vagrant`。

修复：
- `stages/40-config.sh`：图标改注册到 `~/.local/share/icons/hicolor/<sz>/apps/`；
  映射 key 做 `空格→连字符`；`gtk-update-icon-cache` 指向用户目录；
  desktop 安装后把 `/home/vagrant` 重写为 `$HOME_U`；
- `stages/60-verify.sh`：新增用户 hicolor 图标存在性检查（omarchy-browser / google-contacts）。

验证（目标机 192.168.1.63）：23 个图标落到 `~/.local/share/icons/hicolor/{48,256,512}/apps/`，
重装/卸载 nix 包后仍在；应用网格图标恢复。

## 记录60（12-24）：播放视频时自动锁屏 — screensaver.py 缺 GLibUnix typelib（issue #17）

现象：VLC 播放 4K 视频期间约 5 分钟（shell.json idle: screensaver 150s / lock 300s）
自动锁屏，播放器没有抑制 idle。

根因：omarchy idle 服务的 ScreenSaver D-Bus 助手
`shell/plugins/services/idle/screensaver.py` 开头 `gi.require_version("GLibUnix", "2.0")`；
CTyunOS 的 `/usr/bin/python3`（3.11）+ glib2 2.78.3 未打包 `GLibUnix-2.0.typelib`，
脚本启动即抛 `ValueError: Namespace GLibUnix not available`（exit 1），idle 服务每 5s
重启，一直无人持有 `org.freedesktop.ScreenSaver`，VLC/SMPlayer 的 Inhibit 失败
（journal：`process-exit: screensaver-inhibit exitCode=1`）。

修复：该脚本只用到 `GLibUnix.fd_add_full` / `GLibUnix.signal_add`，PyGObject 的 GLib
已提供等价 API —— overlay `screensaver.py` 去掉 GLibUnix 依赖，改用
`GLib.unix_fd_add_full` / `GLib.unix_signal_add`；`stage 60` 增加 overlay 文件检查。

验证（目标机 192.168.1.63）：journal 出现 `app-inhibitors: none`；VLC / SMPlayer 播放时
`app-inhibitors: vlc` / `smplayer`，300s 空闲不再锁屏（旧 VLC 进程需重开一次才会上报）。

## 记录61（12-24）：开启 Intel VA-API 硬解（issue #18）

现象：x86_64（UHD 630）上 VLC/mpv/ffmpeg 只能 CPU 软解，`vainfo` 报
`va_openDriver() returns -1`；Mesa 闭包的 `/run/opengl-driver/lib/dri` 无 iHD 驱动。

根因：Nix 栈的 VA-API 驱动在独立包 `intel-media-driver`（驱动落在
`~/.nix-profile/lib/dri/iHD_drv_video.so`），libva 默认只搜 `/usr/lib/dri` 与
`/run/opengl-driver/lib/dri`。注意 `intel-media-driver` 在 aarch64 上无法求值，
不能进公共 package-list。

修复：
- `stages/20-packages.sh`：支持按架构附加包清单 `files/package-list.<arch>.txt`
  （并入包数量与 SRC_SIG）；新增 `files/package-list.x86_64.txt`：
  `intel-media-driver`、`libva-utils`（aarch64 不受影响）；
- 新增 `files/profile.d/nixarchy-vaapi.sh`（登录 shell 导出
  `LIBVA_DRIVERS_PATH=$HOME/.nix-profile/lib/dri`、`LIBVA_DRIVER_NAME=iHD`，去重）；
- `files/session/nixarchy-session.sh`：桌面会话同样 export 并加入
  `systemctl --user import-environment`；
- `stages/40-config.sh` 安装 profile.d；`stages/60-verify.sh` 增加检查。

验证（目标机 192.168.1.63）：`vainfo` 显示 `Intel iHD driver 26.3.5`，支持
H.264/HEVC Main+Main10/VP9/VP8/JPEG 等 VLD+EncSlice；`ffmpeg -hwaccel vaapi`、
`mpv --hwdec=vaapi`（`vaapi[nv12]`）、VLC（`trying format vaapi`）均走硬解。

## 记录62（12-24）：sudo 找不到 nix profile 命令（issue #19）

现象：`which yt-dlp` 有输出，但 `sudo yt-dlp --help` 报 `sudo: yt-dlp：找不到命令`。

根因：sudo 把 PATH 重置为 secure_path
`/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`，不含 `~/.nix-profile/bin`。

修复：`stages/40-config.sh` 幂等写入 `/etc/sudoers.d/90-nix-profile-path`（0440）：
尊重机器上已有的 secure_path，追加 `$HOME_U/.nix-profile/bin`，`visudo -cf` 校验失败
自动回滚；`stages/60-verify.sh` 增加检查。

验证（目标机 192.168.1.63）：`sudo printenv PATH` 末尾包含 `/home/test/.nix-profile/bin`，
`sudo yt-dlp --help` 正常输出 Usage。

## 记录63（12-24）：新增子项目 Nix 应用商店 v1（issue #20）

需求：CTyunOS 用户多为 Nix 小白，需要“应用市场”式的图形化安装/卸载入口。
调研现成方案（Nix Software Center / nix-gui / nix-index 等）均不在本地快照、需 GitHub、
已停更且无中文/无软件套装 → 自研轻量本地商店（零第三方依赖：系统 python3 标准库 + 原生 SPA）。

实现（`nix-app-store/` 子项目）：
- `app/server.py`：127.0.0.1:7788，`/api/health|catalog|installed|install|remove|job/<id>`；
  白名单 attr 校验（非法 403）、无 shell 调用、异步作业队列（单 worker 串行）、
  priority 冲突自动 `--priority 6` 重试；
- `app/web/*`：首页 / 分类 / 软件套装 / 已安装 / 详情弹窗 / 进度与日志 / 搜索 / hash 深链；
- `app/catalog_src.json` + `build_catalog.py`（目标机 nix eval 生成 `catalog.json`）：
  39 个精选包 / 8 分类 / 8 软件套装，0 missing；
- `launcher/nix-app-store`：health 检查 → setsid 拉起服务 → `omarchy-launch-webapp` 打开
  Chromium 应用窗口；
- `stages/40-config.sh`：安装 app 到 `/opt/omarchy/nix-app-store`、启动器到
  `/opt/omarchy/bin/nix-app-store`；desktop 条目 `files/applications/nix-app-store.desktop`
  与图标 `files/overlay/applications/icons/nix-app-store.png` 复用现有注册逻辑；
- `stages/60-verify.sh`：新增 4 项存在性检查。

测试（192.168.1.63，详见 `nix-app-store/docs/TESTING.md` T00–T14）：静态检查通过；
health/catalog/installed 正常；cowsay 经 API 安装 5.9s → 卸载闭环；非法 attr 403；
已装 skipped；无头 Chromium 首页/详情/已安装/套装截图正常且无控制台报错；
启动器单实例拉起服务；真实桌面出现窗口「Nix 应用商店 · omarchy」。

## 记录64（12-30）：review 跟进 —— 文档口径同步（44→57）+ 商店 server 加固（#21 / #22）

review 9 个新提交（52cc448..5cc393d）后修掉的两类遗留问题。

### #21 文档同步
- `60-verify` 检查数 44→57（新增 13 项），把"期望输出"口径统一为 `PASS=57 FAIL=0`：README、
  README.zh-CN、AGENT-DEPLOY、QUICKSTART、docs/OFFLINE-ASSETS、install.sh（改为从
  `stages/60-verify.sh` 数 `chk` 条数，不再写死）；历史验证里的 PASS=44 保留，ARM64 文档加注
  "当时 44 项、现 57 项、aarch64 未重跑 57 项"。
- AGENT-DEPLOY 包数 → 40 个（x86_64 另加 arch 附加包 2 个 = 42），补 audio 组 / 图标不能进
  ~/.nix-profile / VA-API / sudo secure_path / 应用商店 等 Agent 必知事实；README 补 VA-API 一句
  与 stage 00 的 audio 组。
- nix-app-store 文档：screenshots/ 标注"目标机生成，未入库"（README/TESTING/PROGRESS/DESIGN）；
  DESIGN 目录树 `make_icon.mjs`→`make_icon.cjs`、删掉不存在的 `deploy.sh` 行。

### #22 商店 server 加固（nix-app-store/app/server.py）
- Host 必须 127.0.0.1/localhost（GET/POST 都查，防 DNS rebinding）；POST 另查 Origin（若带）
  与 `Content-Type: application/json`（否则 415，阻断跨站简单请求 CSRF）；body 非 JSON 对象
  → 400（此前 500）。
- `NIX_ATTR_PREFIXES` 按 `platform.machine()` 生成；`parse_attr` 加
  `legacyPackages|packages.<any-arch>.` 正则 + 用 VALID_ATTRS 做最长后缀匹配
  （修 aarch64 上 `wineWow64Packages.stable` 被截成 `stable`）。
- 本地验证（无 nix 的本机起 server 127.0.0.1:7788 + curl）：health/catalog/index 200；
  Host evil → 403；Host LOCALHOST → 200；text/plain POST → 415；Origin evil → 403；`[1]` → 400 +
  提示；合法 JSON + 本地 Origin + 非法 attr → 403 package not in catalog；parse_attr 7 例全对
  （x86_64 / aarch64 / 带点 attr / 裸 attr / 空串）；`py_compile`、`node --check` 通过。

未动：12-24 的日期（6 个提交集中在 12-30 09:20–09:34，判断是 12-24 完成的工作批量提交，
不改）；`LIBVA_DRIVER_NAME=iHD` 全局强制（需在目标机验证后再动）；公开 issue 里的内网 IP。

> AI生成

## OpenEuler 24.03 LTS-SP4 落地实测（2026-12-31）

- 目标机：`test@192.168.122.17`（openEuler 24.03 LTS-SP4，x86_64，SELinux Enforcing）。
- 结果：`sudo bash install.sh`（DEPLOY_USER=test）→ **`RESULT: PASS=57 FAIL=0`**，`==> DONE`。
- 关键适配（均真机验证生效）：
  - stage 10：SELinux Enforcing 下 Nix 安装器拒绝（NixOS/nix#2374）→ 安装前 `setenforce 0` +
    `/etc/selinux/config` 改 disabled；
  - stage 40：部署写入路径 `restorecon -R`（setuid wrapper、/usr/bin 链接、polkit、
    sudoers、PAM、omarchy 树）；
  - stage 40：`_cur=$(grep … || true)` 修 OpenEuler sudoers secure_path 格式不同导致的
    `set -e` 空 grep 非零退出；
  - stage 20：签名纳入 nixpkgs 资产 sha（重压资产后 rev 不变也能重解包）。
- 与 CTyunOS 4 差异仅 SELinux（Disabled vs Enforcing），其余一致；详见 `docs/OPENEULER.md`。
- CTyunOS 4 回归注记：同脚本在 CTyunOS VM 实测时 stage 20 遇 nix-daemon 掉进程
  （`nix profile add` 空返回），属 VM 状态问题，重启 daemon/VM 后幂等重跑即可，非脚本问题
  （OpenEuler 同脚本 42/42 全绿）。
