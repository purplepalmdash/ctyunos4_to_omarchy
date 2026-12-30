# Nix 应用商店（omarchy / CTyunOS）

给不熟悉命令行的 CTyunOS + omarchy 桌面用户的图形化 Nix 软件中心：图文卡片、分类、搜索、
**软件套装**，点一下「安装」即可把包装进当前用户的 Nix profile，点一下「卸载」即可移除。

## 功能

- 首页 Hero + 软件套装 + 全部软件；分类页；软件套装页；已安装页；`#item=` / `#group=` / `#tab=` / `#cat=` 深链
- 39 个精选软件 / 8 个分类 / 8 个套装（全部 attr 在目标机 nixpkgs 快照逐一验证存在）
- 安装 / 卸载异步作业：步骤进度 + 实时日志 + 失败提示；已安装自动跳过；priority 冲突自动 `--priority 6` 重试
- 只监听 127.0.0.1:7788；只允许目录白名单 attr；校验 Host/Origin/Content-Type（防 CSRF 与 DNS rebinding）；无需 root；零第三方依赖（系统 python3 标准库 + 原生前端）

## 在交付包中的集成

交付包仓库的 `stages/40-config.sh` 会把本子项目的 `app/` 安装到 `/opt/omarchy/nix-app-store`、
`launcher/nix-app-store` 安装到 `/opt/omarchy/bin/nix-app-store`，并通过
`files/applications/nix-app-store.desktop` + `files/overlay/applications/icons/nix-app-store.png`
注册到 omarchy 应用网格（图标由 stage 40 注册到 `~/.local/share/icons`）。

## 运行

- 桌面入口：应用网格 → **Nix 应用商店**（Exec=`/opt/omarchy/bin/nix-app-store`）
- 手动：`/opt/omarchy/bin/nix-app-store`（自动拉起本地服务并打开 Chromium 应用窗口）
- 服务：`/usr/bin/python3 /opt/omarchy/nix-app-store/server.py --port 7788`（日志 `/tmp/nix-app-store.log`）
- 打开 `http://127.0.0.1:7788/` 可直接调试

## 目录

```
PROGRESS.md                 # 进度/续做入口
docs/REQUIREMENTS.md        # 需求文档
docs/DESIGN.md              # 调研 + 设计 + 工期
docs/TESTING.md             # 测试用例与结果
app/                        # 后端 + 目录 + 前端源码
launcher/                   # 启动器与 .desktop
icons/                      # 图标 PNG（48/128/256/512）
screenshots/                # 无头截图与桌面实拍（目标机生成，未入库）
tools/make_icon.cjs         # 图标生成脚本（sharp）
```

## 重新生成目录版本号

在目标机执行：`cd /opt/omarchy/nix-app-store && /usr/bin/python3 build_catalog.py`（依赖 `/opt/nixpkgs-src`）。
或本地改 `app/catalog_src.json` 后在目标机运行 `build_catalog.py` 重新生成。

> AI生成
