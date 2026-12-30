# Nix 应用商店（omarchy）测试文档

版本：v1.0 ｜ 测试环境：192.168.1.63（CTyunOS 4 25.07 + omarchy v4.6.0，用户 test）
测试时间：2026-12-24 14:25–14:50（CST）｜ 服务版本：NixAppStore/1.0

## 1. 测试范围

| 层级 | 内容 | 方法 |
|---|---|---|
| 静态/语法 | Python `py_compile`、JS `node --check`、JSON 合法性 | 本地命令 |
| 后端 API | health / catalog / installed / 非法 attr 拒绝 / 安装作业 / 卸载作业 / 作业轮询 | curl + 真实 nix profile |
| 前端 UI | 首页、分类、套装、已安装、详情弹窗、搜索、安装状态 | 无头 Chromium 截图 + DOM 断言 |
| 集成 | 桌面入口 .desktop、图标注册、启动器单实例与自动拉起、Chromium 应用窗口 | 目标机检查 |
| 回归 | 安装/卸载后 nix profile 状态、图标目录不受影响 | `nix profile list --json` |

## 2. 用例与执行结果

| 用例 | 期望 | 实际 | 结论 |
|---|---|---|---|
| T00 静态检查 | py_compile / node --check / JSON 合法 | PY_OK / JS_OK / JSON_OK(39 items) | PASS |
| T01 `GET /api/health` | ok:true | `{"ok":true,"version":"1.0","home":"/home/test",...}` | PASS |
| T02 `GET /api/catalog` | items/groups/categories 完整、带版本 | 39 items / 8 groups / 8 cats / 0 missing，版本由 nix eval 生成 | PASS |
| T03 `GET /api/installed` | 准确识别目录内已装项 | attrs=`chromium,glmark2,intel-gpu-tools,libva-utils,mesa-demos,mpv,smplayer,vlc,wineWow64Packages.stable`；共 49 组件，其他 40 | PASS |
| T04 安装 `cowsay` | 作业 done → profile 出现 cowsay | 5.9s done；`~/.nix-profile/bin/cowsay -> /nix/store/...-cowsay-3.8.4/bin/cowsay`；installed 列表新增 cowsay | PASS |
| T05 卸载 `cowsay` | 作业 done → bin 消失 | done；bin 已不存在；installed 列表恢复 | PASS |
| T06 非法 attr `../etc/passwd` | 403 拒绝 | HTTP 403 `package not in catalog` | PASS |
| T07 已安装项再装 | 步骤 skipped，作业 done | `{"status":"done","steps":[{"attr":"chromium","state":"skipped"}]}` | PASS |
| T08 无头首页截图 | 可见 hero、套装、卡片 | `screenshots/home.png`（1440×2200）显示正常 | PASS |
| T09 详情弹窗 | 居中弹窗显示描述/特性/版本/按钮 | `screenshots/detail.png`（#item=vlc）居中显示完整 | PASS |
| T10 已安装页 / 套装页 | 列表与套装正常渲染 | `screenshots/installed.png`、`screenshots/groups.png` | PASS |
| T11 无头控制台 | 无 Uncaught/TypeError | 控制台日志无相关报错；DOM 断言 8 个 group-card（`#tab=groups`） | PASS |
| T12 启动器单实例 | 服务未起时自动拉起；重复调用不再起第二个进程 | health 返回 ok；`pgrep -fc server.py` = 1 | PASS |
| T13 桌面真实启动 | 生成 Chromium 应用窗口 | hyprctl clients：`Nix 应用商店 · omarchy`；进程 `chromium --app=http://127.0.0.1:7788/` | PASS |
| T14 桌面文件与图标 | .desktop/图标就位 | `~/.local/share/applications/nix-app-store.desktop`（396B）；图标 48/256/512 已注册到 `~/.local/share/icons/hicolor/*/apps/nix-app-store.png` | PASS |

## 3. 证据路径

- 截图：`nix-app-store/screenshots/{home,detail,installed,groups,desktop_store}.png`
- 服务日志：目标机 `/tmp/nix-app-store.log`
- 目录产物：`/opt/omarchy/nix-app-store/{server.py,catalog.json,catalog_src.json,web/}`

## 4. 已知限制与待办

1. 桌面处于锁屏时无法看到窗口（需用户输入密码解锁）；测试通过 `hyprctl clients` 与无头 Chromium 截图双向验证。
2. `nix profile remove` 按 element name 删除；若同一 attr 被多次以不同优先级安装，需要重复卸载（v1 记录为已知行为）。
3. 大包（如 supertuxkart、imagemagick）首次安装耗时取决于 TUNA 缓存命中；UI 已提供进度与日志，但未做超时取消按钮。
4. 套装卸载目前仅在“全部成员已安装”时提供一键卸载按钮；部分安装时可在“已安装”页逐个卸载。
5. 服务重启后内存作业历史不保留（安装结果仍在 profile 中可读）。
6. 搜索只覆盖内置精选目录（39 项），不检索全量 nixpkgs。

> AI生成
