# 离线资产（assets/）使用指南

`assets/README.md` 回答"里面是什么"；**本文件回答"怎么用"**：部署前检查、
每个资产被哪个 stage 怎么消费、缺了会怎样、怎么换版本、怎么做到全离线。
面向人类操作员与 AI agent，假设你手里只有本交付包（zip 或 git 快照）。

## 0. 部署前检查（30 秒）

> **`deploy.sh` 每次启动会自动做资产审计**（除 `--only 60`）：逐项列出资产→
> 消费 stage；缺件则明确 `WARN: … WILL fall back to the network` 并提示去
> 发布 zip 取件；**sha256 不匹配则直接 `FATAL: refusing to deploy with invalid
> assets` 停掉**（防止带损坏资产默默走网络）。控制开关：
> `--require-assets`（缺件也停）、`ASSET_STRICT=0`（校不符仍继续）。
> 日志里看到 `asset audit:` 块即表示审计已跑。

```sh
# 0) 20261228 起的发布 zip（ctyunos-omarchy-online-20261228.zip）同时带 x86_64 与
#    aarch64 两个 Nix tarball，SHA256SUMS.txt 5 行；下面目录结构两种架构都适用。
# 1) 目录结构必须是这样（assets/ 与 deploy.sh 同级）：
#    ctyunos-omarchy-online/
#    ├── deploy.sh  revert_to_ctyunos.sh  stages/  lib/  files/
#    └── assets/
#        ├── SHA256SUMS.txt
#        ├── nix/nix-2.36.1/nix-2.36.1-x86_64-linux.tar.xz   (x86_64 用; aarch64 换 nix-2.36.1-aarch64-linux.tar.xz)
#        ├── nixpkgs/nixpkgs-unstable-nixexprs.tar.xz + GIT-REVISION
#        ├── omarchy-v4.6.0.tar.gz
#        └── omarchy-backgrounds.tar.gz
ls assets/ assets/nix/nix-2.36.1/ assets/nixpkgs/
# 2) 完整性校验（在仓库根目录跑，必须全 OK）：
sha256sum -c assets/SHA256SUMS.txt
# 3) 磁盘：/nix 目标至少留 ~20G（store + profile）
df -h /
```

校验不过 = 传输损坏或资产被换过：**先解决再继续**，不要带着坏资产部署
（stage 10/30 会静默走网络回退，浪费流量且版本不可复现）。

## 1. 每个资产怎么被消费、缺了会怎样

| 资产 | 消费方 | 消费方式 | 缺失时的真实行为 |
|---|---|---|---|
| `nix/nix-*/…tar.xz` | stage 10 | 解包后跑包内 `install --daemon`，**零网络** | 回退到网络安装器（`NIX_INSTALL_URL` / `NIX_TARBALL_PREFIX` 可改）；无网则 stage 10 失败 |
| `nixpkgs/nixpkgs-unstable-nixexprs.tar.xz` | stage 20 | 解到 `/opt/nixpkgs-src` 当 `path:` flake 求值包定义 | 回退 `NIXPKGS_REF`（默认 github:nixos-unstable）→ 走网络且**不可复现** |
| `omarchy-v4.6.0.tar.gz` | stage 30 | 解到 `/opt/omarchy`（桌面树/会话/锁屏/i18n/图标） | 回退 `OMARCHY_URL`（github 下载）；无网则 stage 30 失败 |
| `omarchy-backgrounds.tar.gz` | stage 40 | 种子 24 主题壁纸到 `~/.config/omarchy/backgrounds` | **只 warn 不致命**：桌面能起但主题全黑壁纸 |
| `SHA256SUMS.txt` / `GIT-REVISION` | 校验/复现记录 | `sha256sum -c`；rev 决定 stage 20 签名 | 无 |

要点：**四个 tarball 全在 = 部署只产生国内/本地流量**（stage 20 的二进制闭包
仍走 substituters，见下节）；缺任何一个都不会"装出错的东西"，只会静默回退
到网络——所以部署前校验是纪律不是仪式。

## 2. 网络依赖矩阵与全离线办法

| 阶段 | 离线？ | 说明 |
|---|---|---|
| 00 | ✔ | 只探测网络，告警不致命 |
| 10 | ✔ | 用 assets 内 nix tarball |
| 20 | ✘（默认） | 包**定义**离线（path: flake），但 hyprland/chromium 等**二进制闭包**要从 substituters（TUNA 优先）拉或本地构建 |
| 30/40/50 | ✔ | 全用本地 tarball/overlay |
| 60 | ✔ | 纯检查 |

**真·全离线**（目标机无任何外网）两条路：
1. 在**同架构**的有网机器上把闭包做出来，搬 store：
   `nix path-info -r /etc/nixos#…` 或直接 `nix-store --export` 打包 →
   目标机 `nix-store --import`（import 后 substituters 不再被命中）；
2. 或架本地 pull-mirror（`NIX_CONFIG= substituters=…` 指向局域网 mirror），
   然后照常跑 stage 20。
VM 实测参考：纯 TUNA 可达时全量约 12–15 分钟。

## 3. 换/升级资产的正确姿势

| 想换什么 | 动哪个文件 | 签名自动失效？ | 需要手工清理？ |
|---|---|---|---|
| omarchy 版本 | `omarchy-v4.6.0.tar.gz`（换名换内容均可） | ✔（stage 30 签名 = tarball hash:overlay hash） | 否，重跑 `deploy.sh` 自动重装树 |
| 壁纸包 | `omarchy-backgrounds.tar.gz` | ✔（`/var/lib/nixarchy-deploy/s-backgrounds`） | 否 |
| nixpkgs 快照 | nixexprs tarball + **同步改 `GIT-REVISION`** | ✔（stage 20 签名含 rev） | 否 |
| Nix 版本 | `nix/nix-*/…tar.xz` | ✘（stage 10 见 `/nix` 存在即跳过） | 是：先 `sudo ./revert_to_ctyunos.sh` 卸净再装，或手动删 `/nix` 后 `--only 10` |
| Nix 架构（x86_64↔aarch64） | 换对应的 `nix-<ver>-<arch>-linux.tar.xz` + **同步替换 `SHA256SUMS.txt` 的 Nix 行** | ✘ 同上 | 是同上；不换校验行会 FATAL（见 docs/ARM64-RPI4.md） |
| 包列表 | `files/package-list.txt` | ✔（stage 20 签名含列表 hash） | 否 |

换完资产**必须**重算校验和：`cd assets && sha256sum <新文件> >> 旧行替换`，
保持 `SHA256SUMS.txt` 与实物一致（git 快照里的校验和才不会误导下一个人）。跨架构
换 Nix tarball 的具体校验行见 `docs/ARM64-RPI4.md`（`assets/nix/` 里两架构的 tarball
可以混放，stage 10 按 `uname -m` 选包）。

## 4. 常见失败签名（对着日志查）

| 日志/现象 | 含义 | 处置 |
|---|---|---|
| `bundled Nix tarball found` 没出现 | assets/nix 缺或路径不对 | 核对第 0 节结构 |
| `nixpkgs source: … (revision …)` 与 `GIT-REVISION` 不符 | 解包源被换过/半损坏 | 删 `/opt/nixpkgs-src` 重跑 `--only 20` |
| `theme background bundle missing: …` | 壁纸包缺 | 补包重跑 `--only 40`（黑壁纸即此因） |
| stage 20 卡在某个包 | substituters 不可达 | 见第 2 节全离线办法 |

## 5. Agent 检查清单

1. 看日志开头的 `asset audit:` 块：四行 **OK** + `checksums: all match` 才继续；
   出现 `MISSING`/`MISMATCH` 先修资产（从发布 zip 补）再部署；
   离线交付建议直接用 `sudo bash install.sh --require-assets`（缺资产会直接终止）；
2. 部署后 `sudo ./deploy.sh --only 60` 期望 `PASS=57 FAIL=0`（检查数随版本增长，以脚本里 `chk` 条数为准）；
3. 日志里**不应该**出现 github.com 下载行（出现 = 资产缺失走了回退）；
4. 卸载用 `sudo ./revert_to_ctyunos.sh --yes`（见 AGENT-DEPLOY.md）；
5. 换资产按第 3 节表格操作，不要手删半截状态目录。

## 6. 已知残留陷阱（装过 Nix 的机器）

官方 Nix 安装器发现**自己的备份文件已存在**（如
`/etc/profile.d/nix.sh.backup-before-nix`）就会中止，于是 stage 10 回退网络安装——
现象酷似"assets 无效"，其实资产完好。`revert_to_ctyunos.sh` 现在会删掉这些钩子与
备份，stage 10 也会先 `find /etc -maxdepth 3 -name '*backup-before-nix*'` 清理；
日志里看到 `Nix installed from bundled asset` 才叫真离线。

## 7. 运行期海外请求（与部署无关，诚实记录）

桌面自身的 omarchy shell 小组件会访问 `wttr.in`、`api/geocoding.open-meteo.com`
（天气/定位）。这与"部署零海外"是两件事；如需运行期也零海外，需在主题/组件层
关闭天气小组件（另案处理）。

## 8. 自己重建 assets（tools/bundle-assets.sh）

不想依赖维护者的发布 zip，可用仓库自带的 [`tools/bundle-assets.sh`](../tools/bundle-assets.sh)
从公开源重建同一份离线资产——**五项资产全部自动拉取**：

```sh
./tools/bundle-assets.sh            # 自动拉取全部五项（含壁纸）
# 壁纸默认来自 omacom/omarchy-themes-backgrounds（tag v2026.12.28，对齐 20261228 发布）；
# 可换 tag/仓库：BACKGROUNDS_TAG=v2026.12.30 ./tools/bundle-assets.sh
# 或显式给一个已是成品的壁纸包文件 / 仓库归档 URL：
./tools/bundle-assets.sh --backgrounds <文件或URL>
# 可选：顺带打发布 zip（仓库 + assets/，对标线上 zip 布局）
./tools/bundle-assets.sh --zip
# 只想重算校验和、复用已下载文件
./tools/bundle-assets.sh --skip-download
```

要点：

- 默认从 **GitHub 拉钉死的 nixpkgs rev**（`1e69be93…`）与 omarchy v4.6.0，保证重建包
  与发布 zip **内容一致**（可复现）；TUNA 只给最新版 nixexprs，无法复现这份快照。
- 壁纸来自公开仓库 `omacom/omarchy-themes-backgrounds`（stills 静态图，也是 nix 包
  `omarchy-themes-backgrounds` 的来源），脚本拉取后把主题目录重打包到顶层
  `backgrounds/` 下，使 stage 40 的 `tar xzf … -C ~/.config/omarchy` 正好落到
  `~/.config/omarchy/backgrounds/<theme>`。
- 脚本会把 GitHub 的 gzip 归档**重压成真 `.tar.xz`**（`file` 显示 XZ），因为 stage 20
  用 `tar xJf` 按 xz 解，gzip 文件会解不开。
- 产出结构完全对齐 §0；`sha256sum -c assets/SHA256SUMS.txt` 全 OK 才算成功。

> AI生成
