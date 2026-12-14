# 实战排障与优化手册

本文档整理自真实校园网（对称 NAT）+ 阿里云 200M 私有 DERP + Windows 宿主 + 三星安卓手机端联调踩坑经验，供部署与排查参考。

---

## 1. 国内云服务器运行 `tailscale.com/install.sh` 超时

- **现象**：在阿里云、腾讯云等国内机器执行官方 `curl -fsSL https://tailscale.com/install.sh | sh` 时卡死或报错 `Failed to connect to tailscale.com port 443`，或者 `apt-get install tailscale` 从海外软件源拉包卡住。
- **原因**：`tailscale.com` 官网页面在国内部分机房受限，而实际控制面 `controlplane.tailscale.com` 与静态发行站 `pkgs.tailscale.com` 通常均可正常连接。
- **解决**：本仓库 [install-private-derp.sh](../deploy/install-private-derp.sh) 已内置自动兜底逻辑——检测到官方安装脚本或 `apt` 超时后，自动通过 `https://pkgs.tailscale.com/stable/?mode=json` 拉取静态二进制包并配置 `tailscaled.service`，Go 工具链与 `derper` 编译则自动走 `https://golang.google.cn/dl/` 与 `https://goproxy.cn`。

---

## 2. 没有备案域名，能否在 443 端口跑私有 DERP？

- **可以**。最新版 `derper` 支持 `-certmode=manual` 按 IP 自动生成 ECDSA 自签证书，并在 Tailscale ACL 的 `derpMap` 里通过 `CertName: "sha256-raw:<证书DER摘要>"` 做**证书指纹钉扎（Pinning）**。
- **安全与续期**：
  - 必须加上 `-verify-clients` 并在服务器上登录自己的 Tailscale 账号（`sudo tailscale up --accept-dns=false`），否则你的 443 中转会被外网扫描器当作公开公共节点白嫖。
  - 按 `derper` 苹果兼容性限制，IP 自签证书有效期为 **1 年**。到期前运行仓库自带的 [renew-derp-cert.sh](../deploy/renew-derp-cert.sh) 一键轮换并更新 ACL 中的 `CertName` 即可。

---

## 3. 手机三星浏览器连接报 `No video frames decoded` / `decFrames=0`

- **典型报错**（来自浏览器端 `Copy for AI`）：
  `rxBytes=340027, decFrames=0, ice=disconnected`
- **原因**：
  1. Windows 端默认通过 Media Foundation 输出 `hevc_mf`（H.265）码流，部分安卓自带浏览器（实测如 `SamsungBrowser/31.1`）在 WebRTC 下无法成功解出首帧；
  2. 手机侧 5G / Wi-Fi 瞬时延迟抖动导致高分辨率 IDR 关键帧超时丢包。
- **解决**：
  1. 改用手机 **Chrome**（或 Edge）访问 `https://<你的电脑>.<你的tailnet>.ts.net:7443`，实测即刻正常出画，并可通过 Chrome 菜单 **「添加到主屏幕」** 生成类似独立 App 的全屏桌面快捷方式；
  2. 在弱网或抖动较大的移动网络下，把网页顶部控制条里的流模式从 `Maxxing` 切为 `Data Saver`；
  3. 在手机系统设置里将 **Tailscale App 电池策略设为「不受限制」**，避免切到浏览器后 Tailscale 后台被限速或休眠。

---

## 4. 电脑开了代理软件（Clash Verge / Mihomo / v2rayN）导致无法打洞或断连

- **现象**：开启 TUN 虚拟网卡模式后，`tailscale netcheck` 异常、`100.64.0.0/10` 流量被代理软件接管绕远。
- **解决**：
  - 如果代理软件开的是 **TUN 模式**，务必在规则或 TUN 排除列表（`route-exclude-address` / 绕过进程）中加入：
    - IPv4 虚拟网段：`100.64.0.0/10`
    - IPv6 虚拟网段：`fd7a:115c:a1e0::/48`
    - 进程直连：`tailscaled.exe`、`tailscale-ipn.exe`、`TailRemote.exe`
    - 放行 UDP 监听端口：`41641`
  - 可随时用本仓库 `powershell -ExecutionPolicy Bypass -File .\scripts\verify-windows.ps1` 查看 `100.x` 路由是否干净地指向 `Tailscale` 网卡。

---

## 5. 电脑合盖 / 自动睡眠后无法远程连接

- **现象**：出门后手机打开链接转圈打不开。
- **原因**：Windows 默认会在空闲 15~30 分钟后进入**睡眠（Sleep）**，网卡和 CPU 断电后无法响应网络。
- **解决**：
  - 在 Windows「电源和睡眠」设置中，将 **「接通电源时，在此时间后使设备进入睡眠状态」设为 `从不`**，仅保留「几分钟后关闭屏幕」即可；
  - 电脑端 `TailRemote` 窗口右上角可直接关闭，只要在窗口里勾选过 **「开机自启」** 与 **「远程解锁」**，后台服务即自动常驻；
  - 若希望电脑**重启停留在登录界面、从未在本地输过一次密码**时也能直接远程连入，可右键右下角 Tailscale 托盘图标 → `Preferences` → 勾选 **`Run unattended`**。

---

## 6. 笔记本混合显卡模式省电优化

- **现象**：`nvidia-smi` 中有时会看到 `tailscale-ipn.exe`（仅托盘 UI 进程）挂在独显进程列表中。
- **建议**：若常带电脑外出拔电使用，可在 Windows **「设置 → 系统 → 屏幕 → 显示卡」** 中，将 `C:\Program Files\Tailscale\tailscale-ipn.exe` 指定为 **「节能（核显）」**；`TailRemote.exe` 本身在空闲不远控时不会占独显，远控时会自动按需调用硬件编码器。
