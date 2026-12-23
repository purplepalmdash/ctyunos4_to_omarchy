# 耗时记录（TIMINGS）

记录在线部署链路中**耗时的大户**：下载与解包过程。本链路**没有编译环节**
（全部包走 substitute 预构建；唯一形似"编译"的是 nixpkgs flake 树解包与
nixbld 用户创建，二者本质仍是下载/IO）。

实测环境：宿主机 Manjaro（<mirror-host>），VM 经 NAT 出网；
测试机 166 / 249（x86_64 CTyunOS 4）。时间戳取自 `deploy-*.log`。

## 一、下载耗时表

| # | 对象 | 源 | 体积 | 机器/日志 | 实测速率 | 耗时 | 结果 |
|---|---|---|---|---|---|---|---|
| 1 | Nix 官方二进制 tarball | releases.nixos.org | 27.2 MB | 166 `deploy-166.log` | ~50 KB/s | ~5–6 min | **失败**：curl(18) 36% 断流 |
| 2 | 同上（重试 attempt 1） | releases.nixos.org | 27.2 MB | 166 `deploy-166-s10b.log` 13:07:23→13:17:13 | ~47 KB/s | 9 min 50 s | **失败**：49% 断流 |
| 3 | 同上（attempt 2） | releases.nixos.org | 27.2 MB | 166 同上 13:17:13→~13:26 | ~47 KB/s | ~9 min | 成功（含 installer 建用户阶段） |
| 4 | 同上（早期对照） | releases.nixos.org | 27.2 MB | 249 `deploy-online.log` 11:35:31 起 | ~75 KB/s | ~6 min | 下载完成但 installer 因"已存在 Nix"中止 |
| 5 | nixpkgs flake 树解包 | github.com/NixOS/nixpkgs | ~数十 MB | 249 `deploy-full3.log` 12:07:58→12:15:23 | — | **7 min 25 s** | 解包完成；批量 add 因优先级冲突中止 |
| 6 | 28 个运行时包 realization | TUNA substitute + cache.nixos.org | 数 GB 闭包 | 249 `deploy-s20b.log` 12:17:11→12:17:16 | — | **5 s** | store 已热 + substitute 命中 |
| 7 | 同上（复跑对照） | 同上 | 同上 | 249 `deploy-full4.log` 12:22:44→12:22:49 | — | 5 s | 同上 |
| 8 | omarchy tree tarball v4.6.0 | github.com/omacom/omarchy | ~20 MB | 249 `deploy-full4.log` 12:22:49→12:24:22 | ~170–220 KB/s | **1 min 33 s** | 成功（含解包 + overlay 应用） |
| 9 | stage 40/50/60（配置/中文/校验） | 本地 | — | 249 `deploy-full4.log` | — | 各 <1 s | 成功 |
| 10 | 交付包推送（tar over ssh） | 局域网 | 3 MB | 166 / 249 | 局域网 | 数秒 | 成功 |

## 二、为什么下载这么久

1. **境外源被限速且不稳**：`releases.nixos.org` 实测 35–75 KB/s，且两次
   中途断流（`curl: (18) Transferred a partial file`）——27.2 MB 的 tarball
   单次尝试就要 6–10 分钟，断流即前功尽弃（官方 installer 的 fetch 不支持续传）。
2. **github 同样只有 100–220 KB/s**：nixpkgs flake 树解包 7 min、omarchy
   tarball 1.5 min，都是被这一个量级的速率拖出来的。
3. **国内镜像反而快**：TUNA substitute 命中后，28 个包的 realization 只要 5 s
   ——慢的从来不是 nix 生态的产物分发，而是**境外二进制分发点**。
4. **无编译耗时**：本链路所有包均有 x86_64 substitute；唯一"像编译"的步骤是
   flake 解包（下载+写 git cache）与 nixbld×32 用户创建（IO，秒级）。

## 三、缓解手段（已入库 / 建议）

| 手段 | 位置 | 说明 |
|---|---|---|
| `NIX_TARBALL_PREFIX` | stage 10 | 安装器原生支持 `--tarball-url-prefix`；可指 Domestic 镜像，或指 `file:///tmp/x` 配合人工 `curl -C -` 续传预下载 |
| 安装器 3 次重试 | stage 10 | 断流自动重试（本次 166 即靠 attempt 2 成功） |
| `OMARCHY_URL` | stage 30 | tree tarball 可换国内镜像/gitee 副本 |
| `NIXPKGS_REF` | stage 20 | 钉 nixpkgs rev，避免漂移后闭包变大变慢 |
| substituters TUNA 在前 | stage 10 写 `/etc/nix/nix.conf` | substitute 走国内 |
| 建议的"人类操作" | docs | 冷机部署前人工 `curl -C -` 续传两个 tarball，再经 prefix/URL 喂给安装器，可把 stage 10/30 从 ~10 min 压到秒级 |

## 四、国内镜像实测（Nix installer tarball，2026-12-21 于 166 探测）

问题：`https://releases.nixos.org/nix/nix-2.36.1/nix-2.36.1-x86_64-linux.tar.xz`
有无国内下载源？**实测结论：没有。**

| 候选 | 结果 |
|---|---|
| mirrors.tuna.tsinghua.edu.cn/nix-binary/… | 404（TUNA 只镜像 substitutes，不镜像 installer tarball） |
| mirrors.ustc.edu.cn/nix-binary/… | 404 |
| mirror.nju.edu.cn/nix-binary/… | 404 |
| mirrors.bfsu.edu.cn/nix-binary/… | 404 |
| mirrors.aliyun.com/nix-binary/… | 404 |
| mirrors.zju.edu.cn / sjtug.sjtu.edu.cn | 404 |
| mirrors.huaweicloud.com/nix-binary/… | **假 200**：返回固定 12434 字节的 Angular 兜底 HTML 页，非 tarball |
| github.com/NixOS/nix/releases（API tag 2.36.1） | 404，GitHub release 未挂该 tarball 资产 |

国内能镜像到的只有 **substitutes**（TUNA `nix-channels/store`，本交付 stage 10
已前置写入 `/etc/nix/nix.conf`），而 substitutes 覆盖除 installer tarball 之外的
全部运行期闭包——所以慢的只有冷机第一次装 Nix 这一段。

内网/离线化的三条实路（均不需要改代码）：

1. `NIX_TARBALL_PREFIX` + 内网 HTTP 源：任意外网机下载一次 tarball，放到内网
   `python3 -m http.server`（或 nginx），部署时 `NIX_TARBALL_PREFIX=http://内网IP:8000/ ./deploy.sh`；
2. 续传预下载：人工 `curl -C -` 把 tarball 拉到 `/tmp`，再 `file:///tmp/…` 喂给安装器；
3. 整状态搬运：从已装好的同架构机器 `tar` 打包 `/nix`（含 nixbld 用户表与
   `/etc/nix`）scp 进目标机——arm64 的 `ctyunos-deploy` 套件即此路线，x86 同理。

## 五、结论

冷机全链路的墙钟时间几乎全部消耗在 **stage 10（Nix tarball，~10 min/次尝试）**
与 **stage 20 首次 realization 的 flake 解包（~7 min）**；一旦 store 热了或
走国内镜像，剩余阶段合计 **<2 min**。交付物已提供镜像/续传钩子，无需改代码
即可规避境外限速。