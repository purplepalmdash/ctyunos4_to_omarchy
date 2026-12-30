# Nix 应用商店（omarchy 桌面）进度文件

> 最后更新：2026-12-24 14:55（CST）
> 维护规则：每完成一个阶段/里程碑即更新本文件；跨会话先读本文件再继续。

## 当前状态

- 阶段：**M6 完成 — v1 已上线并同步交付包**
- 总工期评估：约 1 人日（6h），实际本会话完成，**可控**
- 目标机：192.168.1.63（CTyunOS 4 + omarchy v4.6.0，桌面用户 test）
- 交付位置：
  - 本地工程：`ctyunos_omarchy/nix-app-store/`
  - 目标机运行：`/opt/omarchy/nix-app-store/`（应用）、`/opt/omarchy/bin/nix-app-store`（启动器）
  - 桌面入口：`~/.local/share/applications/nix-app-store.desktop`；图标 `~/.local/share/icons/hicolor/{48,256,512}/apps/nix-app-store.png`
  - 交付包：`ctyunos-omarchy-online/files/overlay/nix-app-store/`、`files/overlay/bin/nix-app-store`、`files/overlay/applications/icons/nix-app-store.png`、`files/applications/nix-app-store.desktop`

## 里程碑

| 编号 | 内容 | 状态 | 产出 |
|---|---|---|---|
| M0 | 保存前期实验结果（音频/图标/VA-API/Wine）到文档与交付包 | 已完成 | `ctyunos_omarchy/docs/EXPERIMENT_LOG.md`、交付包补丁 |
| M1 | 市面 Nix 图形化应用市场调研 + 可行性判断 | 已完成 | docs/DESIGN.md §1 |
| M2 | 需求文档 + 技术设计 + 工期评估 | 已完成 | docs/REQUIREMENTS.md、docs/DESIGN.md |
| M3 | v1 实现：后端 API + 前端界面 + 软件套装 + 目录 | 已完成 | app/server.py、app/web/*、app/catalog.json（39 项/8 套/8 类） |
| M4 | 目标机部署 + omarchy 图形入口集成（app grid/菜单） | 已完成 | 启动器、桌面条目、图标、真实窗口验证 |
| M5 | 测试：API、无头 Chromium 截图、真实安装/卸载闭环 | 已完成 | docs/TESTING.md、screenshots/ 6 张（目标机生成，未入库） |
| M6 | 同步回交付包（overlay + desktop + icon）并复核 | 已完成 | ctyunos-omarchy-online 更新 + 目标机 ~/cty 副本同步 |

## 进度日志

- [18:00] 市面调研：Nix Software Center（snowfallorg，GTK4/libadwaita/Relm4，已停更 0.1.2）与 nix-gui（旧 Qt，已停更）、nix-index/nix-search-tui（TUI）均存在，但不在本地 nixpkgs 快照、需依赖 GitHub、面向 NixOS configuration.nix、无中文与“软件套装”，不适合本场景 → 自研轻量本地应用商店。
- [18:05] 需求与设计文档完成；工期评估约 1 人日，可控，立即实现 v1。
- [18:10] 目录 39 个包 / 8 分类 / 8 软件套装在目标机快照逐一 `nix eval` 验证全部存在（poppler-utils 正确、poppler_utils 不存在）。
- [18:15–14:20] 编写后端 `server.py`（stdlib HTTP + 异步作业队列 + 白名单校验 + 两次尝试 priority 6）、前端 SPA（首页/分类/套装/已安装/详情/进度/搜索/深链 hash）、`catalog_src.json`、图标生成。
- [14:23] 目录构建 `build_catalog.py`：39 items / 8 groups / 0 missing。
- [14:24] 部署到 `/opt/omarchy/nix-app-store`，启动器 `/opt/omarchy/bin/nix-app-store`，桌面文件与图标注册。
- [14:25] API 验证：health/catalog/installed 正常；无头 Chromium 首页截图通过。
- [14:30] 修复：`[hidden]` 被 `.job-panel{display:flex}` 覆盖 → 加 `[hidden]{display:none!important}`；静态资源禁用缓存（避免更新后取到旧 CSS/JS）；加 hash 深链（`#tab=`, `#cat=`, `#item=`, `#group=`）。
- [14:35] 功能闭环：cowsay 通过 API 安装（5.9s）→ 卸载；非法 attr 403；已安装跳过；详情/已安装/套装截图通过；弹窗 margin:auto 居中修复。
- [14:47] 真实桌面启动：`hyprctl clients` 出现 `Nix 应用商店 · omarchy`（chromium --app=http://127.0.0.1:7788/）；启动器重复调用单实例验证通过。
- [14:55] 测试文档 TESTING.md 完成；同步 overlay/desktop/icon 到交付包 `ctyunos-omarchy-online` 及目标机 `~/cty` 副本。
- 剩余/可选：父级“应用”菜单内加专属引导卡片（当前通过应用网格搜索“Nix”或应用图标进入）；套装部分卸载优化；大包取消按钮。

## 阻塞/风险（当前）

- 无阻塞。桌面锁屏时用户需输入密码解锁后可见窗口（测试已验证窗口存在）。
- `nix profile remove` 按 element name 精确删除；若同名多次安装需重复卸载一次。

> AI生成
