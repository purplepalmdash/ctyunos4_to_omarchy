# OpenEuler 24.03 LTS-SP4 vs CTyunOS 4 — "跑通 Omarchy" 差异对比

> 调研日期：2026-12-31。方法：**两台 VM 实测并排**——CTyunOS 4 取自本地 vagrant box
> `vagrant@192.168.121.24`（CTyunOS 4 25.07，内核 6.6.0-0001.ctl4）；OpenEuler 24.03
> LTS-SP4 取自 `test@192.168.122.17`（内核 6.6.0-159.4.3.154.oe2403sp4）。
> 范围：仅围绕"把 omarchy 桌面部署跑通"这一环节，不涉及 OS 身份/内核/GRUB。

## 一、结论

两者同属 OpenEuler 系 rpm/dnf，**部署链路约 90% 直接复用**。因为本部署全程不碰系统包管理器
（只装 Nix + 用户 profile），dnf/rnf 差异不构成障碍。真正需要处理的差异集中在
**SELinux** 与少量**默认状态**差异。

## 二、逐项对比（两台 VM 实测）

| 环节 | CTyunOS 4（vagrant@…121.24） | OpenEuler 24.03 SP4（test@…122.17） | 是否需改 |
|---|---|---|---|
| 包管理 | rpm/dnf | rpm/dnf（dnf4） | 否（部署不用它） |
| systemd | 有 | 有 | 否 |
| 桌面用户 | vagrant uid1000 wheel 免密 sudo | test uid1000 wheel 免密 sudo | 否（同构） |
| 组 input/render/video/audio | 已存在（999/998/39/63） | **已存在**（999/998/39/63） | 否（stage 00 幂等） |
| 组 shadow | 缺失，stage 40 建组 | **缺失**，stage 40 建组 | 否（一致） |
| `/etc/shadow` 权限 | **000 root:root** | **000 root:root** | 否（一致，stage 40 改 640） |
| `/etc/pam` 目录 | 不存在 | **不存在** | 否（一致） |
| `/etc/polkit-1/rules.d` | 存在 | 存在 | 否 |
| fontconfig/fc-cache | 系统自带 `/usr/bin/fc-cache` | **系统自带** `/usr/bin/fc-cache` | 否（都省事） |
| PAM 锁屏模块路径 | nix linux-pam，store1 双段已修 | 同（nix 提供） | 否 |
| shadow 组 exec 冻结 | 首部署会话缺 shadow，kick 重启 manager | 同机制 | 否 |
| **SELinux** | **Disabled** | **Enforcing** | **是**（见三） |
| 磁盘 / 内存 | 44G / 6.3G | 52G / 5.3G | 都满足 |
| nix / omarchy | 均不存在（净机） | 均不存在（净机） | 一致 |

## 三、唯一实质差异：SELinux

两台 VM 实测：CTyunOS 4 `getenforce` = **Disabled**；OpenEuler = **Enforcing**。
部署会写入/触碰：

- setuid wrapper `/run/wrappers/bin/unix_chkpwd`（stage 40 安装）；
- `/usr/bin` 下 omarchy 主题助手符号链接；
- `/etc/polkit-1/rules.d/*.rules`、`/etc/sudoers.d/90-nix-profile-path`。

这些在 enforcing 下可能因文件类型/上下文被拦。**处理策略**：OpenEuler 实测时若阻断，
优先 `restorecon`/补类型标签；确属部署无法绕开时，给出 `setenforce 0` 提示（不改机器
默认 enforcing 状态）。这是落地 OpenEuler 时唯一需要现场验证的环节。

## 四、下一步

两台 VM 均已就位，可直接做同脚本双系统并排实测，量化"改动量"；随后按
Issue #2 落地适配（脚本幂等加固 + 文档泛化 + OpenEuler 实测），产出
`openeuler-to-omarchy` 分支（见 Issue #3）。

## 附：CTyunOS 4 vagrant box 还原（踩坑记录）

从别的机器拷来的 box 目录多了一层 `amd64`（`…/vagrant_ctyunos4/0/amd64/libvirt/`），
vagrant 期望的是 `…/vagrant_ctyunos4/0/libvirt/`，故 `vagrant box list` 不识别。
修正：`cd ~/.vagrant.d/boxes/vagrant_ctyunos4/0 && mv amd64/libvirt libvirt && rmdir amd64`。
另：vagrant 报 "guest OS could not be detected" 只是缺少 CTyunOS 识别插件的警告，
SSH 可正常用（vagrant ssh -c '…'），不影响。
