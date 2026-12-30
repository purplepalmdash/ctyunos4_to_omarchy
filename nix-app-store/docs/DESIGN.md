# Nix 应用商店（ctyunos omarchy）技术设计与实现文档

版本：v1.0 ｜ 日期：2026-12-23

## 1. 市面方案调研结论

| 方案 | 形态 | 结论（为何不直接集成） |
|---|---|---|
| **Nix Software Center**（snowfallorg/nix-software-center） | Rust + GTK4/libadwaita/Relm4 的 GUI 应用商店；支持 `nix profile/nix-env` 安装、搜索、更新查看；灵感来自 GNOME Software | 需从 GitHub flake 安装（不在本地 nixpkgs 快照内）；GNOME 风格、无中文界面、无“软件套装”概念；依赖 `configuration.nix`/pkexec 等 NixOS 假设，且已停更（0.1.2） |
| **nix-gui**（nix-gui/nix-gui） | Qt/Python 的 NixOS 配置图形化工具 | 面向 NixOS 配置生成，停更多年；不适用于 CTyunOS 的 `nix profile` 场景 |
| **nix-index / nix-search-tui** | 命令行/TUI 包搜索 | 仍是 CLI，非图形化市场，不满足“小白用户不碰命令行” |
| **search.nixos.org / nixhub 等网站** | 网页搜索 | 需联网、只能搜索不能一键安装、无套装概念 |
| **Flatpak/Bazaar 等其它生态应用店** | — | 无法管理 nix profile，不相关 |
| **自制方案** | 本地 Web 应用（Python 标准库服务 + 原生前端）+ omarchy 桌面入口 | ✅ 采用：零第三方依赖、100% 离线、可完全中文化、支持图文卡片与软件套装，安装/卸载直接驱动 `nix profile`，与现有交付包/桌面无缝集成 |

结论：**市面有类似品，但均不适合 CTyunOS + omarchy 的离线交付场景与中文小白用户**；本项目具备自研能力且工程量可控（约 1 人日），采用 v1。

## 2. 与 centos_to_omarchy 图形界面的集成方式

```
omarchy 应用网格 / 应用菜单
  └─ nix-app-store.desktop（uwsm-app / gtk-launch 拉起）
       └─ /opt/omarchy/bin/nix-app-store（bash 启动器）
            ├─ 检查 http://127.0.0.1:7788/api/health，未运行则
            │   setsid nohup /usr/bin/python3 /opt/omarchy/nix-app-store/server.py --port 7788 &
            └─ 打开 Chromium 应用窗口（--app=URL，复用 omarchy 的 chromium 配置/输入法标志）
                 └─ 前端 SPA（/api/* 调用本地服务）
                      └─ nix profile add/remove（/nix/var/nix/profiles/default/bin/nix，用户 test 的 ~/.nix-profile）
```

- 桌面入口、图标、应用代码都放在交付包 overlay 中（`files/overlay/nix-app-store`、`files/overlay/bin/nix-app-store`、`files/overlay/applications/icons/nix-app-store.png`、`files/applications/nix-app-store.desktop`），重新部署即可复现。
- 应用网格（quickshell dock AppLibrary）自动扫描 `~/.local/share/applications/*.desktop`，无需改 shell 代码。

## 3. 总体架构

```
┌──────────────────────── Chromium app window (127.0.0.1:7788) ────────────────────────┐
│  index.html + style.css + app.js  (vanilla SPA)                                      │
│   首页  · 分类  · 软件套装  · 已安装  · 搜索  · 详情弹窗  · 安装进度/日志            │
└───────────────────────────────────┬──────────────────────────────────────────────────┘
                                    │ JSON / HTTP (localhost only)
┌───────────────────────────────────▼──────────────────────────────────────────────────┐
│ server.py (Python 3.11 stdlib: ThreadingHTTPServer / json / subprocess / threading)  │
│  GET  /api/health /api/catalog /api/installed /api/job/<id>                          │
│  POST /api/install {"attrs":[...]}   → 创建作业（队列串行执行）                      │
│  POST /api/remove  {"attrs":[...]}                                                    │
│  NixRunner: run(["nix","profile","add","--accept-flake-config",                      │
│                  "path:/opt/nixpkgs-src#"+attr])；priority 冲突失败则 --priority 6 重试│
│  InstalledReader: nix profile list --json → attr 映射                               │
└──────────────────────────────────────────┬───────────────────────────────────────────┘
                                           │ subprocess（参数数组，无 shell）
                                   nix 2.36.1（daemon）+ /opt/nixpkgs-src 快照 + TUNA 缓存
```

## 4. 数据设计

- `app/catalog_src.json`：人工维护的条目 + 套装（中文名/简介/描述/特性/分类/图标名/attr）。
- `app/catalog.json`：部署时由 `build_catalog.py` 生成 = catalog_src + 逐 attr `nix eval` 的版本号（失败条目剔除）。
- 运行态已安装集合：不落盘，每次 `GET /api/installed` 实时读 `nix profile list --json`：
  - `elements` 的 key 为元素名（如 `vlc`、`NF-CN`）；
  - `attrPath` 形如 `legacyPackages.x86_64-linux.<attr>` → 取后缀与目录 attr 比对；
  - `originalUrl` 以 `path:/opt/nixpkgs-src` 开头视为本店/快照来源。
- 作业（job）：内存字典 `{id, type, status, created, steps:[{attr,name,state,log}], ...}`，前端 500ms 轮询。重启服务后历史作业不保留（已落地效果仍可从 profile 读出）。

## 5. API 契约

| 方法 | 路径 | 请求 | 响应 |
|---|---|---|---|
| GET | `/api/health` | — | `{"ok":true,"version":"1.0"}` |
| GET | `/api/catalog` | — | `{meta:{snapshot,generated,count}, categories:[...], items:[...], groups:[...]}` |
| GET | `/api/installed` | — | `{attrs:[...], elements:[...], others:[...]}` |
| POST | `/api/install` | `{"attrs":["vlc", ...]}`（必须∈目录白名单） | `{"job":"j-xxxx"}` |
| POST | `/api/remove` | `{"attrs":["..."]}` | `{"job":"j-xxxx"}` |
| GET | `/api/job/<id>` | — | `{id,type,status,steps:[{attr,state,log}],...}` |

错误统一 `{"error":"..."}` + 400/403/404。

## 6. 关键实现细节

- **Nix 调用**：`NIX_BIN=/nix/var/nix/profiles/default/bin/nix`；env 补 `HOME`（用户 home）；不依赖交互 shell 的 PATH。
- **安装**：先查 installed 跳过已装；`nix profile add --accept-flake-config path:/opt/nixpkgs-src#<attr>`；若失败信息含 priority 冲突，改用 `--priority 6` 重试一次（复用 deploy stage 20 经验）。
- **卸载**：从 list json 找到 attr 对应元素 Name（key），`nix profile remove <name>`。
- **并发**：全局锁 + 单后台 worker 线程按 FIFO 执行作业；每个 job 的 steps 状态 `pending/running/done/failed/skipped`。
- **安全**：只接受目录白名单 attr；请求体限制 64KB；服务绑定 `127.0.0.1`；不提供任意命令接口；子进程 `shell=False`。
- **前端**：无构建原生 SPA；数据驱动渲染；分类色卡 + 内联 SVG 图标；深色主题（#0e1014 / #161a22 / #7aa2f7）；`<dialog>` 详情弹窗；底部进度抽屉。
- **启动器**：`/opt/omarchy/bin/nix-app-store`：health 检查 → 拉起服务（setsid nohup，日志 `/tmp/nix-app-store.log`）→ `omarchy-launch-webapp http://127.0.0.1:7788/`；失败回退 `chromium --app=...`。
- **图标**：自绘 SVG 商店图标 → sharp 生成 512/256/48 PNG；放入 overlay/applications/icons 供 stage 40 注册到 `~/.local/share/icons/hicolor`。

## 7. 目录结构

```
nix-app-store/
├── PROGRESS.md                  # 进度文件（跨会话续做入口）
├── README.md
├── docs/{REQUIREMENTS,DESIGN,TESTING}.md
├── app/
│   ├── server.py                # 后端（stdlib）
│   ├── catalog_src.json         # 目录源（人工维护）
│   ├── catalog.json             # 构建产物（含版本）
│   ├── build_catalog.py         # 在目标机上生成 catalog.json
│   └── web/{index.html,style.css,app.js,icon.svg}
├── launcher/{nix-app-store,nix-app-store.desktop}
├── tools/make_icon.mjs          # 生成图标 PNG（本地开发用）
├── screenshots/                 # 测试截图
└── deploy.sh                    # 部署到 192.168.1.63 的脚本
```

## 8. 工期评估

| 阶段 | 估算 |
|---|---|
| 调研（市面方案 + 快照可用性） | 0.5 h |
| 需求 + 设计文档 | 1 h |
| 后端 + 前端 + 目录实现 | 3 h |
| omarchy 集成（桌面入口/图标/启动器） | 0.5 h |
| 测试（API/UI 截图/安装卸载闭环/文档） | 1 h |
| **合计** | **约 6 h（1 人日）—— 可控，本会话完成 v1** |

## 9. 风险与应对

| 风险 | 应对 |
|---|---|
| 大包下载慢/TUNA 未缓存 | 异步作业 + 步骤日志 + 前端进度；失败可重试 |
| `nix profile remove` 按名找不到/重名 | 以 `nix profile list --json` key 精确匹配；失败回退按序号 |
| Chromium `--app` 在 Wayland 下首启异常 | 启动器失败回退普通窗口；已验证 `omarchy-launch-webapp` 机制 |
| profile 每次重建影响桌面图标 | 图标已在 `~/.local/share/icons`，不写入 profile（前一轮已修复） |
| 服务残留/端口占用 | health 检查 + 固定端口 7788（可用 `NIX_STORE_PORT` 覆盖） |

> AI生成
