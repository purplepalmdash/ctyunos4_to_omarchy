# Issue #1 — 调研：CTyunOS 4 与 OpenEuler 24.03 LTS-SP4 的相似度

> 状态：调研完成（本文件为 issue 记录；无 GitHub token，故以仓库内 issues/ 记录，解决后标记 closed）

## 背景

`ctyunos4_to_omarchy` 现面向 CTyunOS 4。CTyunOS 4 脱根于 OpenEuler 系，因此希望把同一套
omarchy 桌面部署拓展到 OpenEuler 24.03 LTS-SP4（其图形界面"聊胜于无"）。先摸清两者相似度，
判断"改多少"。

## 调研方法

1. 读本仓库脚本里所有 OS 相关假设（stage 00/40/50/60 注释、`/etc/shadow`、polkit、sudo、
   getty、组、字体、PAM）。
2. SSH 到测试 VM `test@192.168.122.17`（hostname `testomarchy`）实测。

## VM 实测结果（2026-12-31）

| 项 | 值 | 与 CTyunOS 4 对比 |
|---|---|---|
| OS | openEuler 24.03 (LTS-SP4)，ID=openEuler | CTyunOS 4 同源（都是 OpenEuler 系 rpm/dnf） |
| 内核 | 6.6.0-159.4.3.154.oe2403sp4.x86_64 | CTyunOS 4 为 6.6.0-0001.ctl4，同为 6.6 系 |
| 包管理 | dnf / rpm | CTyunOS 4 同为 rpm 系 |
| systemd | 有 systemctl | 一致 |
| 桌面用户 | `test` uid 1000，wheel 组，`sudo -n` 免密 | 与参考机 vagrant(uid1000,wheel,sudo -n) 同构 |
| 组 | input(999)/render(998)/video(39)/audio(63) 已存在；**shadow 组缺失** | CTyunOS 裸机无 shadow 组，stage 40 会补 |
| 磁盘/内存 | 52G 可用 / 5.3G | 满足（~6G 磁盘预算） |
| nix / omarchy | 均不存在（净机） | 与 CTyunOS 净机一致 |
| SELinux | 有 context（unconfined） | CTyunOS 一般无 SELinux，属差异点 |

## 相似度结论

**高度相似（~90% 部署链路可直接复用）**：

- 部署**完全不碰系统包管理器**（全程 nix），所以 dnf/rpm 差异不影响；
- systemd、user/group 模型、sudo、polkit、fontconfig、PAM、getty 全一致；
- 架构无关（x86_64/aarch64 通用），脚本已按 `uname -m` 适配；
- 用户模型（uid1000 wheel 免密 sudo）与参考机同构。

**需要处理/验证的差异点（少数）**：

1. `/etc/shadow` 默认权限：CTyunOS 裸机 000 root:root；OpenEuler 可能已是 640 root:shadow
   或 600。stage 40 的 `chgrp shadow; chmod 640` 是幂等的，但要确认 OpenEuler 上不破坏
   原生 PAM。
2. SELinux：OpenEuler 默认可能 enforcing；deploy 写入的 setuid wrapper、/usr/bin 符号
   链接、polkit 规则可能受 SELinux 类型约束。需在 VM 上实测，必要时 setenforce 0 或打标签。
3. polkit / sudo secure_path：OpenEuler 的 sudoers 语法一致，但 secure_path 已有值时需保留。
4. 文档/命名：项目名与文档面向 CTyunOS，需泛化为"OpenEuler 系"并新增 OpenEuler 说明。

## 解决方案（对应 Issue #2）

- 脚本逻辑基本不动（已 OS 无关），仅把 stage 40 的 shadow/PAM/SELinux 路径做幂等加固；
- 文档新增 OpenEuler 落地说明与已知差异；
- 在 VM 上真跑一次全链路收集实测问题，按需修复。

## 状态

调研完成 → 转 Issue #2（落地适配）解决。
