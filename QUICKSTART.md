# 手动部署指南（超简版）

目标机：**x86_64 / aarch64 CTyunOS 4**（aarch64 已在 Raspberry Pi 4B 真机
验证，见 `docs/ARM64-RPI4.md`），目标用户有 sudo。网络只需能到清华镜像
（`mirrors.tuna.tsinghua.edu.cn`）；github 可选。GRUB/内核/系统身份不动。

## 三步

```bash
# 1. 把整个 ctyunos-omarchy-online/ 拷到目标机（必须带 assets/）
tar czf cty.tar.gz ctyunos-omarchy-online/
scp cty.tar.gz <目标机>:~ && ssh <目标机> 'tar xzf ~/cty.tar.gz'

# 2. 跑（幂等，重跑安全）—— 静默单次执行，无人值守不提问
cd ctyunos-omarchy-online && sudo bash install.sh
#    控制台只出阶段标记 / 警告 / 心跳；完整过程写入 install-<时间戳>.log
#    想看全过程：sudo bash install.sh --verbose（等价 sudo ./deploy.sh --yes）

# 3. 控制台末行出现 ==> DONE in N min  RESULT: PASS=57 FAIL=0 即完成。
#    脚本结束前会自动拉起桌面（kick 步骤），无需重启或手动启动；
#    开机后同样自启。手动等价：sudo systemctl start nixarchy-desktop.service
```

## 验证

```bash
systemctl status nixarchy-desktop.service   # active
pgrep -c -f "[H]yprland"                    # 1
```

重启后自动进桌面；锁屏/解锁、中文输入法（fcitx5 拼音）见 `verification.md`。

## 说明

- stage 10（Nix）、20（nixpkgs 源）、30（omarchy 树）只用 `assets/` 本地 tarball，**零境外流量**
- stage 20 软件包二进制走清华镜像 substituters，冷机约 5–10 分钟
- 换目标用户：`sudo DEPLOY_USER=<user> ./deploy.sh`
- 失败：看 `deploy.log` 对应 stage 行；耗时分析见 `docs/TIMINGS.md`
- 校验和见 `assets/SHA256SUMS.txt`
- 资产使用/换版/全离线办法见 `docs/OFFLINE-ASSETS.md`

> AI生成
