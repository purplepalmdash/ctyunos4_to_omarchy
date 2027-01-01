# Issue #2 — 落地适配：把部署拓展到 OpenEuler 24.03 LTS-SP4

> 状态：调研完成，落地待 CTyunOS 4 VM（用户稍后提供）后并排实测再动手（无 GitHub token，以仓库内 issues/ 记录；解决后标记 closed）

## 前置：差异对比已完成

见 [`docs/OPENEULER-comparison.md`](../docs/OPENEULER-comparison.md) 与 Issue #1。
结论：同源 rpm/dnf，部署链路 ~90% 复用；唯一实质差异是 **SELinux Enforcing**，
其余（shadow 000、/etc/pam 缺失、组缺失、fontconfig 缺）CTyunOS 与 OpenEuler 一致，
stage 脚本已幂等覆盖。

## 目标

在保持 CTyunOS 4 部署不受影响的前提下，让同一套 `deploy.sh` 也能在
OpenEuler 24.03 LTS-SP4（x86_64）上完成 omarchy 桌面 + 中文输入法部署。

## 基于对比的改动清单

### A. 脚本（逻辑基本不动，做幂等加固）

1. **stage 40 — SELinux（新增，唯一实质差异）**：部署写入 setuid wrapper、
   /usr/bin 符号链接、polkit/sudoers 规则时，若 `getenforce` 为 Enforcing，
   尝试 `restorecon`/类型兼容；无法绕开则记录并提示 `setenforce 0`（不改默认状态）。
2. **stage 40 — shadow/PAM**：`chgrp shadow; chmod 640` 前探测当前属主/权限，
   幂等；确保不破坏 OpenEuler 原生 PAM。
3. **stage 00 — OS 识别**：`ID=openEuler` 与 `ID=ctyunos` 都视为支持目标并记录。
4. **stage 10/20/30**：无改动（nix 与架构无关）。

### B. 文档

1. README / README.zh-CN / QUICKSTART / AGENT-DEPLOY：标题泛化为
   "CTyunOS 4 / OpenEuler 24.03（LTS-SP4）"，新增 OpenEuler 落地小节；
2. `docs/OPENEULER.md`：OpenEuler 实测记录（SELinux/shadow/耗时）；
3. `verification.md` 追加 OpenEuler 实测记录。

### C. 验证

CTyunOS 4 VM 到位后：先双系统并排跑同脚本量化差异，再在 OpenEuler VM
`test@192.168.122.17` 真跑 `sudo bash install.sh`，收集实测问题并修复，
直到 `RESULT: PASS=… FAIL=0` 且桌面拉起。

## 验收

- OpenEuler SP4 VM 上 `install.sh` 全流程 PASS，桌面 + 锁屏 + 中文输入可用；
- CTyunOS 4 原有部署不受影响（脚本幂等、分支隔离）；
- 产出 `openeuler-to-omarchy` 分支，默认分支切换（Issue #3）。

## 状态

调研完成；落地等 CTyunOS 4 VM 并排实测后推进。
