# OpenEuler 24.03 LTS-SP4 落地记录

> 实测日期：2026-12-31。目标机：`test@192.168.122.17`（hostname `testomarchy`），
> openEuler 24.03 (LTS-SP4)，内核 6.6.0-159.4.3.154.oe2403sp4.x86_64，x86_64，
> 5.3G 内存 / 52G 盘，test uid1000 wheel 免密 sudo，SELinux **Enforcing**。

## 结果

`sudo bash install.sh`（DEPLOY_USER=test）→ **`RESULT: PASS=57 FAIL=0`**，`==> DONE`。
与 CTyunOS 4 参考机完全一致的 57 项硬检查全过（stage 60）。

## 关键适配（相对 CTyunOS 4）

| 项 | 处理 | 位置 |
|---|---|---|
| **SELinux Enforcing → Nix 安装器拒绝** | 安装前 `setenforce 0` + 改 `/etc/selinux/config` 为 disabled（NixOS/nix#2374） | stage 10 |
| **SELinux Enforcing → 部署写入路径** | 写完 setuid wrapper /usr/bin 链接 / polkit / sudoers / PAM / 树后 `restorecon -R` | stage 40 (`selinux_relabel`) |
| **secure_path grep 空 → set -e 退出** | `_cur=$(grep … || true)` 防 pipefail 非零 | stage 40 |
| **nixpkgs 资产重压后 rev 不变** | 签名纳入资产 sha，内容变即重解包 | stage 20 |
| OS 识别 | `ID=openEuler` 与 `ID=ctyunos` 都认 | stage 00 |

## 与 CTyunOS 4 的差异（详见 docs/OPENEULER-comparison.md）

- CTyunOS 4：SELinux Disabled，其余一致；
- OpenEuler：SELinux Enforcing（唯一实质差异），已如上处理；
- 两者同源 rpm/dnf，部署链路 ~90% 复用。

## 实测链路（OpenEuler）

```
[09:57:46] == stage 00-prereq ==   (openEuler family OK)
[09:58:17] == stage 10-nix ==      (SELinux disabled for install; Nix from bundled tarball)
[09:58:47] == stage 20-packages == (42/42 ok, 0 failures)
[10:04:17] == stage 30-tree ==     (omarchy v4.6.0 from bundled tarball)
[10:04:47] == stage 40-config ==   (restorecon; sudo fix; 29 themes; 89 webp→png)
[10:22:31] == stage 60-verify ==   (RESULT: PASS=57 FAIL=0)
==> DONE in 3 min  RESULT: PASS=57 FAIL=0
```

## 已知限制

- SELinux：为装 Nix 被临时关闭（`setenforce 0` + config disabled）。如需恢复
  enforcing，需为 Nix 相关路径补 SELinux 类型标签（Nix 上游尚未支持 SELinux）。
- CTyunOS 4 回归：同脚本在 CTyunOS VM 实测时 stage 20 出现 nix-daemon 掉进程
  （`nix profile add` 返回空），属 VM 状态问题，重启 nix-daemon/VM 后幂等重跑即可；
  非脚本问题（OpenEuler 同脚本全绿）。
