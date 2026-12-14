# tailremote-private-derp

> **零月费私有远程桌面实战部署套件**：`Tailscale` 私有组网 + 国内云自建 `443` 防白嫖 `DERP` 中转 + [`TailRemote`](https://github.com/LewisOrton/tailremote) 浏览器免装端远控，专为**校园网对称 NAT、无公网 IPv6、无备案域名**环境打通稳定低延迟远控。

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![OS](https://img.shields.io/badge/Server-Ubuntu%2022.04%2F24.04%20%7C%20Debian%2012-orange.svg)](#快速开始4-步完成部署)
[![Client](https://img.shields.io/badge/Host-Windows%2010%2F11%20x64-0078D6.svg)](#第-3-步安装电脑端-tailscale--tailremote)

---

## 一、这套仓库解决什么问题？

在高校校园网或公司严苛防火墙环境下做远程桌面，通常会遇到三个痛点：

1. **P2P 打洞直接失败**：校园网普遍是多层对称 NAT（`MappingVariesByDestIP: true`）且关闭 IPv6，普通 P2P 方案根本无法直连；
2. **Tailscale 官方中转节点全在海外**：没有国内节点，走官方香港/纽伦堡/东京中转延迟常在 `150ms ~ 370ms+`，看代码糊成马赛克、根本带不动高刷画面；
3. **自建传统中转还要域名和备案**：国内小鸡没有备案域名，Nginx 又占着 80/443，一不留神还会被陌生人扫端口“白嫖带宽”。

本套件把完整实操方案沉淀成**可直接复用的一键部署脚本、ACL 模板与 Windows 验证工具**：
- **不用域名、不用备案**：直接基于服务器公网 IP 自动签发自签证书 + `sha256-raw` 指纹锁定；
- **自带防白嫖开关**：默认启用 `-verify-clients`，只服务你自己的 Tailnet 账号；
- **TCP 443 伪装穿透**：校园网/移动网极难拦截（若宿主机 443 已被 Nginx 占用，脚本会自动检查提醒，不破坏你原有网站和服务）；
- **自动兜底切换**：回家/同 Wi-Fi 自动切 **P2P 直连（0 服务器流量）**，校园网/5G 自动切你的 **私有 DERP 中转**；
- **手机零远控 App**：手机仅装 `Tailscale` 开关，打开 **Chrome** 访问固定专属 HTTPS 网址并「添加到主屏幕」，点开就像原生 App 一样全屏操作电脑。

---

## 二、系统架构与双路径示意

```mermaid
flowchart LR
    Phone["手机端（Android / iOS）<br/>Tailscale 开关 + Chrome 添加到桌面<br/>（免装远控客户端）"]
    HomeP2P["路径 A：同 Wi-Fi / 家庭宽带<br/>自动 WireGuard P2P 直连<br/>（0 服务器流量）"]
    PrivateDERP["路径 B：校园网对称 NAT / 5G<br/>私有 DERP 中转（TCP 443 + UDP 3478）<br/>IP 证书指纹校验 + -verify-clients 防白嫖"]
    PC["Windows 电脑端（常驻后台）<br/>TailRemote v2（GPU 硬编 / 远程解锁）<br/>Tailscale 守护服务（仅内网 HTTPS）"]

    Phone <-->|"能打洞时自动直连"| HomeP2P <--> PC
    Phone <-->|"打洞失败自动走中转"| PrivateDERP <--> PC
```

---

## 三、实测性能数据（已脱敏）

在一台 **2 核 2G、200M 峰值带宽的国内入门轻量服务器（Ubuntu 24.04）** + **Windows 10 游戏本（RTX 4060）** + **校园网对称 NAT + 安卓 5G 手机** 环境下实测：

| 评测指标 | 实测结果 | 说明 |
| --- | --- | --- |
| **DERP 节点 RTT 延迟** | **`23.1 ms ~ 26 ms`** | 对比 Tailscale 官方香港 `148.8 ms` / 纽伦堡 `161.9 ms` / 东京 `376.4 ms`，**延迟降低约 6.4 倍** |
| **云端 `derper` 内存占用** | **`4.4 MB`** | 限制上限 `256 MB`，1 核 1G 甚至 512M 入口机也能轻松与个人博客等服务共存 |
| **电脑端后台空闲资源** | **`0% CPU` / `~320 MB RAM`** | `TailRemote`（~83 MB）+ `Tailscale`（~236 MB）合并空闲 `0% CPU`、编码器 `0%` 负载 |
| **校园网中转实测画质** | **`2560×1600 @ 60fps`（H.265/H.264）** | 支持双屏无缝切换、锁屏远程解锁；弱网下可一键切至 `Data Saver` |

---

## 四、方案对比：为什么日常留在这一套？

| 对比维度 | 本方案（Tailscale + 私有 443 DERP + TailRemote） | 商业远控（UU 远程 / ToDesk） | 纯原生 WireGuard 中心转发 | Sunshine + Moonlight |
| --- | --- | --- | --- | --- |
| **费用与画质限制** | **完全免费**，2K 60fps 无会员限速 | 高画质/高帧/多屏多需会员付费 | 免费 | 免费 |
| **回家自动 P2P 直连** | **自动无感切换**（0 中转流量） | 视会员策略与网络而定 | 需自己额外做打洞，否则全走服务器 | 依赖底层组网 |
| **校园网强防火墙穿透** | **极强**（伪装 TCP 443 TLS） | 强（商业 BGP） | 仅纯 UDP，限速/封 UDP 环境易断流 | 需另配组网，且移动端触控偏手柄向 |
| **手机端维护成本** | **极轻**：仅开 Tailscale，Chrome 桌面直开 | 需装商业大客户端 | 需手写配置 + 另装远控客户端 | 需装 Moonlight + 电脑装后台服务与虚拟驱动 |
| **隐私与数据可控** | **极高**：全开源、端到端加密、中转仅过自己机器 | 闭源、依赖厂商云中转 | 极高 | 高（需配合自有组网） |
| **最适合场景** | **日常办公、写代码、开发调试、看盘、轻量极简主义** | 追求免折腾打大型游戏 + 虚拟手柄 | 完全排斥海外控制面的纯 Linux 运维 | 专注手机玩高刷大型端游 |

> 小结：在写代码/日常办公/查资料场景下，`TailRemote` 的锁屏解锁、免装手机客户端、极低后台占用和双屏切换体验非常趁手；如果你专注远程打大型 3A 游戏，可直接在本仓库搭建好的同一套 Tailscale 网络上叠加 `Sunshine + Moonlight` 共存使用。

---

## 五、快速开始（4 步完成部署）

### 准备工作

1. **一台国内云主机（Ubuntu 22.04/24.04 或 Debian 12）**：最便宜的 1 核 1G 起即可（建议带宽 10M+，30M~200M 轻量云体验最佳）。
2. **一个免费的 Tailscale 账号**。
3. **注意端口规划**：如果你这台服务器还没跑占 443 的网站，直接把私有 DERP 放 **`443`**（穿透力最强）；如果 443 已被 Nginx 占用，请换用 **`8444`** 或 **`12443`** 等空闲端口（与本机原有 Web 服务互不干扰）。

---

### 第 1 步：放行云防火墙并部署私有 DERP

1. 登录云厂商控制台，在**防火墙 / 安全组**放行入站规则：
   - **`TCP 443`**（如果你改用了其他 DERP 端口，请放行对应端口）
   - **`UDP 3478`**（用于 STUN 探测）
2. SSH 连上服务器，克隆本仓库并执行一键脚本（将 `<你的服务器公网IP>` 替换为真实公网 IP）：

```bash
git clone https://github.com/Tsaiguohua/tailremote-private-derp.git
cd tailremote-private-derp
sudo bash deploy/install-private-derp.sh <你的服务器公网IP> 443 3478
```

脚本会自动完成：
- 检查目标端口是否被原有服务占用（安全退出不覆盖）；
- 自动安装官方 `tailscale`（若 `tailscale.com` 超时则自动切换 `pkgs.tailscale.com` 静态包）；
- 自动从 `golang.google.cn` 安装 Go 并走 `goproxy.cn` 编译安装最新版 `derper`；
- 创建带 `-verify-clients` 防白嫖参数和 `256M` 内存上限的 `tailscale-derper.service`；
- 等待自签 IP 证书生成并计算好 `sha256-raw:...` 指纹，在屏幕末尾直接吐出可用的 **`derpMap` 配置片段**。

3. 紧接着把服务器接入你自己的 Tailscale 账号（**开启 `-verify-clients` 后这一步必须做，否则中转会拒收所有客户端**）：

```bash
sudo tailscale up --accept-dns=false
```

按终端输出链接在浏览器完成登录授权即可。

---

### 第 2 步：配置 Tailscale 控制台

1. 打开 [Tailscale Admin Console → DNS](https://login.tailscale.com/admin/dns)：
   - 开启 **MagicDNS**
   - 拉到下方开启 **HTTPS Certificates**（`TailRemote` 自动签发内网受信任证书全靠这一步）
2. 打开 **Access Controls (ACL) → JSON editor**，在末尾合适位置贴入第 1 步脚本打印出来的 `"derpMap": { ... }` 片段（格式可参考 [tailscale-acl-derpMap.example.json](./config/tailscale-acl-derpMap.example.json)），点击 **Save**。

---

### 第 3 步：安装电脑端 Tailscale + TailRemote

1. 从官网安装 Windows 版 [Tailscale](https://tailscale.com/download/windows) 并登录同一账号。
2. 从上游官方发布页下载并安装 [TailRemote](https://github.com/LewisOrton/tailremote/releases/latest)（建议核对官方提供的 SHA-256 与 Windows EV 数字签名）。
3. 打开 `TailRemote` 桌面窗口：
   - 确认顶部显示 **`Tailscale`** 绿点连接；
   - 勾选右下角 **「开机自启」** 与 **「远程解锁」**；
   - 复制或记下电脑的专属远程网址（形如 `https://<你的电脑名>.<你的tailnet>.ts.net:7443`）；
   - **点右上角 `×` 关掉窗口即可**（系统服务已自动在后台常驻）。
4. 运行本仓库自带的一键自检脚本，确认私有 DERP 是否已成为首选且本地无代理拦截：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-windows.ps1
```

如果 `Nearest DERP` 已显示你的私有节点且延迟显著下降（如 `2x ms`），说明中转完全打通！需要发到网上排查时可加上 `-Redact` 自动脱敏。

---

### 第 4 步：手机端加入并将网页放到桌面（免装远控 App）

1. 在手机安装并登录同一个 **Tailscale** 账号（Google Play / 官网 APK / App Store 均可，建议安卓端把 Tailscale 电池优化设为「不受限制」）。
2. 连接 Tailscale 开关后，用手机 **Chrome**（*注意：部分国产/三星内置浏览器在 WebRTC H.265 下可能报 `decFrames=0` 黑屏，优先用 Chrome*）打开你的电脑专属地址：
   `https://<你的电脑名>.<你的tailnet>.ts.net:7443`
3. 点 Chrome 右上角 **`⋮` →「添加到主屏幕」→「安装 / 创建快捷方式」**，改个名字（如「远程电脑」），以后在手机桌面点一下就能像原生 App 一样全屏控电脑！

---

## 六、仓库文件结构

```text
tailremote-private-derp/
├── README.md                              # 项目总览与 4 步快速指南
├── LICENSE                                # MIT 开源协议（部署脚本与文档）
├── .gitignore
├── config/
│   └── tailscale-acl-derpMap.example.json # Tailscale ACL 私有 DERP 配置模板
├── deploy/
│   ├── install-private-derp.sh            # Ubuntu/Debian 一键部署 443 防白嫖 DERP 脚本
│   ├── renew-derp-cert.sh                 # 一键续期 1 年 IP 自签证书并打印新指纹
│   └── uninstall-private-derp.sh          # 干净卸载脚本（不破坏原有 Nginx/网站）
├── scripts/
│   └── verify-windows.ps1                 # Windows 全链路验收、代理排查与资源占用测试脚本（支持 -Redact）
└── docs/
    └── troubleshooting.md                 # 国内拉包超时、三星浏览器黑屏、Clash TUN 绕过、防睡眠等排障手册
```

---

## 七、日常使用习惯 & 一年维护

- **平时电脑端**：完全不用开窗口，两个后台服务开机即跑；记得把 Windows 电源里的「接通电源自动睡眠」设为 **`从不`**（只关屏幕即可）。
- **平时手机端**：需要远程时下拉快捷开关打开 `Tailscale` → 点桌面上的网页快捷图标秒连；不用时关掉浏览器并顺手关闭 `Tailscale` 开关，零耗电。
- **1 年一次证书续期**：直接 IP 模式的自签证书有效期为 1 年。到期前在服务器运行一次即可换新：
  ```bash
  sudo bash deploy/renew-derp-cert.sh
  ```
  然后把终端打印的新 `sha256-raw:...` 指纹填回 Tailscale ACL 里的 `CertName` 保存即可。

---

## 八、开源协议与上游致谢

- 本仓库自带的部署脚本、配置模板、Windows 验证脚本与中文文档采用 **[MIT License](./LICENSE)** 开源。
- 本项目依赖并致谢以下优秀的上游开源项目（各自遵循其原有开源协议，请一并尊重与遵守）：
  - **[Tailscale](https://github.com/tailscale/tailscale)**（BSD-3-Clause）— 极简可靠的 WireGuard Mesh 组网与 `derper` 中转服务端；
  - **[TailRemote](https://github.com/LewisOrton/tailremote)**（AGPL-3.0）— 极轻量的零客户端浏览器远程桌面宿主软件。

---

**如果这套开箱指南帮你省下了商业远控会员费或顺利搞定了校园网穿透，欢迎顺手点一个 Star 支持一下！**
