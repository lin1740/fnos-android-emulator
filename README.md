# 云匣（redroid 容器投屏）

**中文** | [English](README.en.md)

![version](https://img.shields.io/badge/version-v4.0.3-blue) ![arch](https://img.shields.io/badge/arch-x86__64%20%7C%20arm64-orange) ![image](https://img.shields.io/badge/image-~2GB-green) ![stars](https://img.shields.io/github/stars/lin1740/fnos-android-emulator) ![last-commit](https://img.shields.io/github/last-commit/lin1740/fnos-android-emulator) ![license](https://img.shields.io/github/license/lin1740/fnos-android-emulator)

📚 **使用手册与常见问题**：见本文档下方各章节

在飞牛 fnOS 上一键运行 AOSP 11～16 容器（默认 AOSP 12，升级时保留已选版本），通过浏览器远程操控，支持 WebSocket（默认）、WebRTC 与 WebTransport 三种投屏通道（H.264/H.265）、ADB 连接、APK 安装、文件管理等。

基于 redroid 容器（redroid）+ 宿主侧 fncast 投屏服务架构，适配飞牛统一网关；不依赖任何第三方投屏镜像或授权组件。
<img width="1288" height="891" alt="firefox exe_20261128_173237" src="https://github.com/user-attachments/assets/04f97a04-5c0f-4567-aebe-8ec5c30f4f35" />

---

## 目录

- [功能特性](#功能特性)
- [安装要求](#安装要求)
- [端口说明](#端口说明)
- [安装方法](#安装方法)
- [GMS 服务](#gms-服务)
- [访问方式](#访问方式)
- [局域网直连与 OVS 说明](#局域网直连与-ovs-说明)
- [登录账号](#登录账号)
- [快速上手（面板操作指南）](#快速上手面板操作指南)
- [ADB 连接](#adb-连接)
- [APK 安装](#apk-安装)
- [性能优化](#性能优化)
- [应用兼容性（如实分级）](#应用兼容性如实分级)
- [硬件直通与硬件加速能力](#硬件直通与硬件加速能力)
- [串口控制台（开发者调试）](#串口控制台开发者调试)
- [容器架构](#容器架构)
- [技术栈与翻译层](#技术栈与翻译层)
- [root 判定自查（审核视角）](#root-判定自查审核视角)
- [容器权限级别（安装向导可选）](#容器权限级别安装向导可选)
- [审核合规性说明](#审核合规性说明)
- [常见问题](#常见问题)
- [已知限制](#已知限制)
- [问题、建议反馈链接和渠道](#问题建议反馈链接和渠道)
- [对发布者和其他贡献者的支持](#对发布者和其他贡献者的支持)
- [开源许可和免责声明](#开源许可和免责声明)
- [致谢和导向链接](#致谢和导向链接)

---



## 功能特性

**系统与性能**
- AOSP 11～16 可在安装向导中选择（默认 AOSP 12，升级保留已选版本）；按 NAS 架构（amd64/arm64）自动匹配 redroid 镜像；内置 Google libndk_translation ARM 翻译层
- 原生竖屏 576×1280；帧率按容器虚拟屏刷新率与设备/驱动实际能力显示，不写死固定帧率上限，也不再用降分辨率换帧率；GPU 直通按能力判定（Intel/AMD/ARM 驱动齐全才启用，无 GPU 自动回退软件渲染）
- 启动优化：容器就绪检测 ≤30 秒、dex 预编译、CPU 动态调频
- VAAPI 硬件编解码动态检测（支持才启用，不支持自动回退软解；老 AMD Kaveri VCE 例外，见「已知限制」）
- 内存与后台优化（不再全局限制后台，主流应用可正常后台运行）

**接入与操控**
- 浏览器远程操控（免客户端）：WebSocket（默认）、WebRTC、WebTransport 三种投屏通道（H.264/H.265），可在「更多操作 → 投屏通道」切换；画面优先走 scrcpy 低延迟通道，异常自动回退 screenrecord
- 飞牛统一网关适配：应用中心一键打开，自动注入登录态
- ADB 调试（5556）、文件管理、终端访问、串口控制台（默认关闭）
-  fncast 投屏服务：不依赖第三方投屏 Agent，支持多设备统一管理

**安装与运维**
- 安装预检查：binder 驱动、内存（<1GB 阻断）、Docker、磁盘（<2GB 阻断）、GPU 能力，不通过给出明确原因
- GMS 可选安装（向导选择，独立载体镜像提取，装后自动清理释放空间；失败自动重试）
- 镜像多源测速加速：飞牛 CDN（docker.fnnas.com）优先，失败自动依次回退 DaoCloud、1ms、aityp、dockerproxy、xuanyuan，最后兜底官方 Docker Hub
- 安装/升级中断安全：中途取消自动清理临时数据
- 容器健康检查（boot/运行时长/OOM/关键进程）+ 友好状态页；「设备与功能」页可一键重建 redroid 容器（保留已装应用与账号）
- 连接稳定：断线自动重连；按 pid 文件 + 进程名双重判定投屏进程，不会重复拉起第二份投屏进程打断画面

**安全**
- 应用本体非 root 运行（Go 网关等以低权用户运行）
- 容器「新手机画像」：user 构建、release-keys、ro.debuggable=0、无 su/magisk（应用侧检测不到 root）
- seccomp 安全加固：屏蔽加载内核模块、kexec、reboot、改系统时间等作用于整机 NAS 的调用
- 权限最小化：fncast 以包用户非特权运行，不保留额外 capability；受限档由 runtime_guard.sh 运行期持续复核并写入 runtime_guard.status

**兼容与生态**
- ARM 翻译层：x86_64 镜像内置 libndk_translation（64 位）；32 位 ARM 应用可按需自行获取翻译桥（scripts/fetch_nb32.sh）
- 默认简体中文 + 中国时区；网络连通性检测已国内化（避免"无网络"误判）
- 局域网直连可选（安装向导开启后容器获得局域网 IP，飞牛 APP 等可自动发现 NAS；外网访问不受影响）。**宿主开启 OVS（虚拟机网络）时该选项会被自动跳过，只保留外网通道**，详见「局域网直连与 OVS 说明」

## 安装要求

| 项目 | 最低要求 | 推荐配置 |
|------|----------|----------|
| 系统 | 飞牛 fnOS 1.1.8+ | fnOS 最新版 |
| 架构 | x86_64 / aarch64 | x86_64 |
| CPU | 2 核 | 4 核+ |
| 内存 | 2 GB | 4 GB+ |
| 存储 | 4 GB 可用 | 8 GB+（含镜像约 2GB） |
| 网络 | 局域网 | — |

> **依赖应用（两种架构都需要）**：本应用在应用清单中声明了依赖应用「binder_linux」（应用中心 appname = `binder_linux_driver`），用于提供容器化 AOSP 必需的内核 binder 支持。请在应用中心先安装并启用该依赖应用；未安装或未启用时，应用中心会阻止安装/启用本应用并给出提示。x86 及尚未内建 binder 的内核由该依赖应用拉起内核模块并挂载 binderfs（飞牛 6.18.18 及以后内核已内建 binder，依赖应用仅作拉起与校验）。
> **端口调整**：首次安装时可在安装向导中分别设置画面、TURN/STUN 和 ADB 对外端口；**升级不会改动端口**。安装后可用 `bash /vol1/@appcenter/yunxia/scripts/set_ports.sh --show` 查看，用 `--web 18445 --turn 3478 --adb 5556` 修改。三项端口不能重复；改完请同步调整路由器、防火墙或穿透工具。
> **X86 设备**：GPU 直通按能力判定（renderD 节点 + 对应 Mesa/DRI 驱动、且非虚拟显卡）；满足条件才启用，否则自动回退软件渲染。
> **ARM 设备**：Mali/Adreno 等有可用 panfrost/lima/freedreno 驱动时同样走 GPU 直通，驱动缺失才软件渲染；多数 ARM 内核已内建 binder/binderfs，但依赖应用「binder_linux」同样需要安装并启用。
>
> **架构兼容性说明**：X86_64 与 ARM64（aarch64）均已在飞牛 fnOS 实体机上安装并测试；ARM 设备同样支持硬件渲染与硬件编码（无 arm64 硬解产物，解码走软解），如有问题欢迎通过下方渠道反馈。

### 资源分配规则（安装时按宿主硬件自动计算）

redroid 容器与画面服务容器的 CPU / 内存上限不是固定值，安装、升级、每次启用时都会按当前宿主硬件重算一次：

**CPU（redroid 容器）**
- 2 核及以下：`cpus = 核数`（不额外限制，把能用的都给 AOSP）
- 3 核及以上：`cpus = 核数 − 1`（留 1 核给飞牛自身与画面服务）
- 画面服务容器：`cpus = 核数 ÷ 2`（最少 1 核）

**内存（redroid 容器）**

| 步骤 | 规则 |
|---|---|
| 基准 | 总内存 × 65% |
| 宿主保留 | 总内存 < 12GB 时留 3GB；≥ 12GB 时留 4GB |
| 取小 | 基准与「总内存 − 保留量」取较小值 |
| 下限 / 上限 | 不低于 2048MB，不高于 12288MB |

常见机器的实际结果：

| 宿主配置 | redroid 容器 | 画面服务 | 实测算例 |
|---|---|---|---|
| 2 核 / 4GB | 2 核 / 2048MB | 1 核 / 768MB | 能开机，但跑重应用会卡 |
| 4 核 / 8GB | 3 核 / 4750MB | 2 核 / 768MB | 日常够用 |
| 8 核 / 16GB | 7 核 / 10316MB | 4 核 / 768MB | 宽裕 |
| 16 核 / 32GB | 15 核 / 12288MB（封顶） | 8 核 / 768MB | AOSP 用不到更多内存 |

**低于最低配置的后果（实测，不是推测）**
- **CPU 少于 2 核 / 虚拟化未开启**：Docker 会拒绝创建容器。典型报错是 `range of CPUs is from 0.01 to 2.00, as there are only 2 CPUs available`——说明资源校准没生效、compose 里还是模板兜底值 `cpus: "3.0"`。处理办法：编辑 `/vol1/@appcenter/yunxia/docker/docker-compose.yaml`，把 `cpus: "3.0"` 改为 `"2.0"` 或删掉该行，再回应用中心重试。
- **内存 2GB**：redroid 容器被压到 2048MB 下限，宿主几乎没有余量。表现为开机超过 5 分钟、切换应用卡死、已装应用被 lmkd 反复回收、容器被 OOM 杀掉后自动重启（`docker inspect` 的 RestartCount 会持续增长）。
- **内存 4GB**：能开机正常使用，但同时跑飞牛其他服务或装 GMS 后，剩余内存不足，长时间使用会出现应用闪退。
- **存储不足 4GB**：镜像约 2GB + redroid 数据 1.5~2GB，空间不足会导致镜像拉取失败或容器写入报错 `no space left on device`。
- **ARM 设备**：有可用 DRI 驱动时走 GPU 直通，否则软件渲染；不再固定降为 30fps/长边 960，分辨率与码率保持原生，低配 ARM 只能跑轻量应用。

---

## 端口说明

本应用实际使用以下端口，其中 18445 由飞牛应用中心自动反代，其余端口需根据使用场景自行处理：

| 端口 | 协议 | 用途 | 局域网使用 | 外网访问 |
|------|------|------|-----------|---------|
| 18445 | TCP | HTTP 控制台 + 默认 WebSocket 投屏通道 | 自动可用（飞牛反代） | 映射此端口即可（反向代理/内网穿透） |
| 18446 | TCP + UDP | HTTPS 控制台（自签名证书）；UDP 18446 为 WebTransport（HTTP/3 QUIC）可选投屏通道 | 自动可用 | 映射 TCP 18446 即可；用 WebTransport 需放行 UDP 18446 |
| 3478（可自定义） | TCP + UDP | 内置 STUN/TURN 对外端口；WebRTC P2P 失败时提供中继 | 局域网通常不需要中继 | 需同时映射 TCP、UDP |
| 50000-50029（可自动换段） | UDP | TURN 中继媒体端口段 | 通常无需处理 | 使用内置 TURN 时需映射该段 |
| 51000-51100 | UDP | WebRTC 媒体直连（可选） | 默认自动使用 | 外网直连需 1:1 映射此段，并设置 `FNCAST_STUN` |
| 5556 | TCP | ADB 调试（外部 adb connect） | **默认仅本机可用**（需手动开放后局域网可用） | 不建议暴露公网 |

> **注意**：
> - 飞牛应用中心的 `service_port` 声明 18445，用于统一网关反代，不代表软件只监听这一个端口。
> - 投屏默认走 WebSocket（TCP），不需要 STUN/TURN；在「更多操作 → 投屏通道」切换到 WebRTC 时，才是局域网/公网 P2P 直连优先、失败后才尝试 TURN。安装向导自定义的 3478 是本机内置 STUN/TURN 的**对外端口**，不会关闭 P2P。
> - 设置页的 STUN/TURN 地址是客户端要访问的服务器地址。若把本机端口改为 3479，应填写 `stun:域名或公网IP:3479`、`turn:域名或公网IP:3479?transport=udp`，并同时放行 `3479/TCP` 与 `3479/UDP`。
> - Cloudflare 3478、Google 19302 等外部公共 STUN 不受本机自定义端口影响，可以填写多个地址作为备选。
> - ADB 5556 由宿主机转发到 redroid 容器的 5555，非 Docker 映射，默认仅监听 `127.0.0.1`。
> - 18445、18446 在局域网内自动可用，无需额外配置；HTTPS 为自签名证书，浏览器首次访问需确认。
> - 升级不会改动已设置的 HTTP / TURN / ADB 端口；如需手动调整，用 `bash /vol1/@appcenter/yunxia/scripts/set_ports.sh` 统一修改。
> - 需要外网访问时，默认 WebSocket 只需映射控制台 18445 或 18446；如改用 WebRTC，再映射 UDP 51000-51100 并设置 STUN，或放行内置 TURN 的 TCP/UDP 端口及中继 UDP 端口段（也可填写自备 TURN）；用 WebTransport 需放行 UDP 18446。

## 安装方法

### 方法一：飞牛应用中心（推荐）

1. 打开飞牛 fnOS 应用中心
2. 搜索「云匣」
3. 点击安装，按向导完成设置：
   - **redroid 系统版本**：可选 AOSP 11～16（默认 12）
   - **运行级别**：无 root / 仅必要权限（默认，推荐）/ 全部权限
   - **控制台账号与密码**：必填，安装后用它登录控制台
   - **谷歌服务（GMS）**：选择是否安装谷歌服务框架和 Play 商店（默认不安装，轻量稳定）
   - **分辨率**：可选，分别设置电脑 / 手机 / 平板三端分辨率
   - **硬件视频编码**：默认启用，支持时自动生效
   - **端口**：画面 / TURN / ADB，默认即可
   - **局域网直连**：可选，开启后容器获得局域网独立 IP
4. 等待镜像拉取完成（约 2GB，优先飞牛自带加速源）
5. 安装完成后点击「打开」即可进入云匣控制台

> **注意**：选择安装GMS后，容器首次启动会自动检测系统架构（x86_64/arm64），拉取对应架构的GMS镜像并提取文件安装到系统分区，然后自动重启容器，整个过程约需 3-5 分钟（取决于网络速度）。GMS服务需网络环境支持才能正常登录和使用。

### 方法二：手动安装 fpk

**第一步：获取安装包（以下渠道任选其一）**

1. **加入交流内测群（获取最新内测安装包）**：进入交流、反馈和内测体验 QQ 群 https://qm.qq.com/q/DF7nsBatFu ，群内获取最新内测安装包，优先体验新功能和最新修复
2. **官网下载公测版**：访问官方网站 https://www.lin1740.de5.net/ 下载公测版安装包
3. **GitHub Releases 发行版**：在 [GitHub Releases](https://github.com/lin1740/fnos-android-emulator/releases/latest) 下载最新发行版 fpk（文件名形如 `yunxia_all_4.0.3.fpk`）

**第二步：安装**

1. 在飞牛应用中心选择「手动安装」，上传下载好的 fpk 文件
2. 等待安装和镜像拉取完成

### 镜像加速（多源自动回退）

redroid 容器镜像**不再依赖单一镜像名**（画面服务 fncast 已随应用包提供，不再拉取镜像）。安装/升级时会先对下列加速源测速，优先用最快的那个拉取，失败自动换下一个：

| 顺序 | 加速源 | 说明 |
|---|---|---|
| 1 | `docker.fnnas.com` | 飞牛官方 CDN，国内最快，偶发 401 |
| 2 | `docker.m.daocloud.io` | DaoCloud 免注册加速，稳定但会限流 |
| 3 | `docker.1ms.run` | 第三方加速 |
| 4 | `docker.aityp.com` | 第三方加速 |
| 5 | `dockerproxy.net` | 第三方代理 |
| 6 | `docker.xuanyuan.me` | 第三方代理 |
| 7 | 官方 `docker.io` | 国内通常不可达，最后兜底 |

**同一个镜像在本地会存在多个名字（tag 别名）**，这是设计使然，不是重复占用空间（指向同一 image ID）：

| 用途 | redroid 容器镜像 |
|---|---|
| 加速源规范化名 | `docker.fnnas.com/redroid/redroid:12.0.0-latest` |
| 官方原名 | `redroid/redroid:12.0.0-latest` |
| 本地缓存名 | `yunxia-cache/redroid:12` |

- 投屏服务 fncast 已随应用包提供，不再拉取任何第三方画面服务镜像。

- 为什么保留多个名字：拉取时按可用源打上不同前缀，排障时能直接看出是从哪个源来的；升级/回滚/卸载清理时按名字精确匹配，不会误删其他应用镜像；某个源拉取失败时可直接用另一个名字启动，不用重新下载。
- 想指定源：安装前设置环境变量 `YUNXIA_MIRRORS="docker.fnnas.com docker.1ms.run"`（空格分隔，按顺序尝试），安装脚本会按你的列表走。
- 安装脚本还会读取飞牛 Docker 配置（`/etc/docker/daemon.json`）里你自配的 `registry-mirrors`，自动追加到内置加速源之后一并尝试。
- 全部源都失败时，请在飞牛「Docker → 镜像仓库 → 设置 → 加速源设置」里配置可用加速器后重试安装。

> **下载速度说明**：首次安装需拉取约 2GB 的 redroid 容器镜像，晚间网络高峰期（通常 20:00-24:00）国际出口带宽紧张，下载速度较慢属正常现象，可耐心等待或换至白天重试。建议在飞牛「Docker → 镜像仓库 → 设置 → 加速源设置」中自行配置相应加速源提升速度。

---

## GMS 服务

### 概述

GMS（Google Mobile Services，谷歌移动服务）是 Google 提供的一套专有服务组件，包括 Google Play 服务、Google Play 商店、Google 服务框架、Google 账户管理等。安装 GMS 后可使用 Play 商店下载应用、接收 Google 推送通知、使用基于 Google 服务的应用等。

本应用的 GMS 为**可选安装**：安装向导中默认选择「不安装」，保持纯 AOSP 系统，轻量稳定；用户需主动选择「安装」并确认法律声明后才会触发安装。应用安装包本身**不包含任何 GMS 二进制文件**，GMS 文件在安装时从独立的文件载体镜像中提取。

### 架构支持

GMS 服务支持 x86_64 和 arm64 双架构，安装时自动检测系统架构（`uname -m`）并拉取对应版本：

| 项目 | 说明 |
|------|------|
| 镜像仓库 | `ghcr.io/lin1740/androidemu-gms`（GHCR，公开可拉取） |
| tag 规则 | `<AOSP 版本>-<架构>`，例如 `10-x86_64`、`11-x86_64`、`12-x86_64`、`15-arm64`；AOSP 12 额外兼容旧 tag `x86_64`／`arm64` |
| 版本锁定 | 脚本会校验「载体版本 = 容器 AOSP 版本」，不一致直接拒绝安装并写明原因，不会跨版本硬装 |
| 载体格式 | 统一为「成品文件树」（`system/{app,priv-app,framework,etc}` 或 `system/{product,system_ext}`），4.0.0 起不再使用 Open GApps 安装器格式 |

- 4.0.0 起 GMS 与所选 AOSP 版本、NAS 架构严格对应，不再固定安装 AOSP 12 组件
- AOSP 11 的载体已于 2026-12-05 重建为成品树（digest `sha256:27bcc8be…`，约 231MB），11 现在可正常安装 GMS
- AOSP 16 的容器依赖宿主内核 ashmem，内核不满足时容器无法启动（与 GMS 无关）

### 安装方式

**第 1 步：安装向导中选择**

在安装向导的「谷歌服务（GMS）」步骤中，选择「安装 GMS 服务和 Play 商店」，阅读并确认法律声明后继续。

**第 2 步：自动检测架构并拉取镜像**

容器首次启动后，安装脚本自动检测系统架构，从 GHCR 拉取对应架构的 GMS 文件载体镜像（约 230-700MB）。拉取支持多源 fallback，可用加速源在前、官方源兜底：
1. `ghcr.milu.moe`
2. `ghcr.1ms.run`
3. `ghcr.chenby.cn`
4. `ghcr.1panel.top` / `ghcr.amingg.com`（限流备选）
5. GHCR 官方 `ghcr.io`

> **下载速度说明**：晚间网络高峰期下载速度较慢属正常现象。如拉取失败或超时，脚本会自动尝试下一个镜像源。安装成功后载体镜像会保留，切换 AOSP 版本重装时直接复用，无需重新下载。

**第 3 步：提取文件并安装到系统分区**

镜像拉取完成后，脚本通过 `docker create` 创建临时容器，用 `docker export` 导出到临时文件（超时 900 秒，不再使用容易早退的管道），再按 `gms/` → `system/` → 整包三种顶层布局解包，兼容 `product`／`system_ext` 布局；随后复制到 `/system/priv-app/`、`/system/app/`、`/system/framework/`、`/system/etc/` 等目录并设置权限（chmod 644/755）。校验改为统计 `.apk` 数量（少于 1 个即判失败），失败时打印真实原因与 APK 清单，不再一律报「镜像拉取失败」。

**第 4 步：等待系统就绪并重启容器**

脚本等待 `sys.boot_completed=1` 且 surfaceflinger/mediaserver/adbd 等核心服务就绪后，重启 redroid 容器使 GMS 生效。

**第 5 步：自动清理**

GMS 安装成功后，脚本自动删除 GMS 文件载体镜像（约 560-700MB），释放磁盘空间，无需手动清理。

整个安装过程约需 3-10 分钟（取决于网络速度和 NAS 性能）。

### 安装后验证

安装完成后，可通过以下方式确认 GMS 是否安装成功：

**方法一：查看应用列表**

打开 fncast 面板，在 AOSP 应用列表中应能看到「Play 商店」（Google Play Store）图标。

**方法二：命令行检查**

```bash
docker exec androidemu-android pm list packages | grep google
```

应能看到以下包：
- `com.google.android.gsf` — Google 服务框架
- `com.google.android.gms` — Google Play 服务
- `com.android.vending` — Google Play 商店

**方法三：查看安装日志**

```bash
cat /var/apps/androidemu/var/gms_install.log
```

日志中会记录每一步的执行情况和结果。

### GMS常见问题

**Q: GMS 镜像拉取失败怎么办？**

A: 脚本会按顺序逐个尝试 GHCR 加速源：`ghcr.milu.moe` → `ghcr.1ms.run` → `ghcr.chenby.cn` → `ghcr.1panel.top` / `ghcr.amingg.com`（限流备选）→ GHCR 官方 `ghcr.io`，每个源限时尝试，失败自动换下一个。如全部失败，可：
1. 检查 NAS 网络连接和 DNS 配置
2. 在飞牛「Docker → 镜像仓库 → 设置 → 加速源设置」中配置可用的加速源
3. 在飞牛「Docker → 镜像仓库 → 设置 → 代理设置」中配置代理（如网络出口受限）
4. 手动拉取镜像后重试（标签格式为 `AOSP版本-架构`，AOSP 12 为纯架构标签）：AOSP 12 x86_64 用 `docker pull ghcr.io/lin1740/androidemu-gms:x86_64`，AOSP 12 arm64 用 `docker pull ghcr.io/lin1740/androidemu-gms:arm64`；其他版本如 AOSP 13 x86_64 用 `docker pull ghcr.io/lin1740/androidemu-gms:13-x86_64`

**Q: 安装 GMS 后 fncast 面板反复连接/离线，过一会儿才正常？**

A: 这是正常现象。GMS 安装完成后会重启 redroid 容器，容器重启后 GMS 核心组件（GmsCore、GoogleServicesFramework、Play 商店等）需要进行首次启动的 dex 优化、服务注册、权限初始化和网络握手，这个过程通常持续数分钟至十余分钟。期间面板会显示「正在连接」或反复离线重连，耐心等待即可，不要频繁刷新或重启容器。

**Q: 安装 GMS 后画面黑屏或启动不了怎么办？**

A: GMS 安装失败可能导致系统异常。解决方法：
1. 查看安装日志：`cat /var/apps/androidemu/var/gms_install.log`
2. 如确认安装失败，卸载当前应用（选择「保留数据」），重新安装时选择「不安装 GMS」
3. 安装完成后系统恢复正常，数据不会丢失

**Q: 已经装了标准版，想加装 GMS 怎么办？**

A: 目前 GMS 只能在安装时选择。已安装标准版的用户需要：
1. 卸载当前应用（选择「保留数据」，已安装的应用和数据不会丢失）
2. 重新安装，安装向导中选择「安装 GMS 服务和 Play 商店」
3. 安装完成后数据保留，GMS 自动安装

**Q: GMS 安装完成后，GMS 镜像可以删除吗？**

A: 可以。GMS 镜像仅在安装时用于提取文件，安装完成后不再需要。3.8.7+ 版本安装脚本会在安装成功后**自动删除** GMS 镜像。如需手动清理：
```bash
docker rmi ghcr.io/lin1740/androidemu-gms:x86_64   # x86_64
docker rmi ghcr.io/lin1740/androidemu-gms:arm64    # arm64
```
删除后如将来需要重新安装 GMS（如卸载重装），会重新从镜像仓库拉取。

**Q: GMS 和之前的 GMS 版镜像有什么区别？**

A:
- **旧 GMS 版（3.8.7 之前）**：直接使用第三方 whojk/redroid 镜像作为 redroid 容器，GPU host 模式与部分硬件不兼容导致黑屏
- **新版 GMS（3.8.7+）**：始终使用官方 redroid 标准版镜像作为 redroid 容器，GPU 模式正常；安装时自动检测架构，从独立的 GMS 文件载体镜像中提取文件安装到系统分区，不会有黑屏问题；应用包本身不包含 GMS 二进制文件

### 卸载与重装

- **卸载应用**：在飞牛应用中心点击「卸载」，可选择是否保留数据。保留数据时，redroid 容器内的应用和数据不会丢失，但 GMS 服务会随容器一起移除
- **重新安装**：重新安装时在向导中再次选择「安装 GMS」，脚本会重新拉取 GMS 镜像并安装
- **仅移除 GMS 不重装**：目前不支持单独卸载 GMS，如需移除 GMS 需卸载应用后重新安装并选择「不安装 GMS」

### 法律声明

GMS（Google Mobile Services）是 Google LLC 的专有软件，受著作权法和相关国际条约保护。本应用安装包本身不包含任何 GMS 二进制文件，仅在用户主动选择「安装 GMS 服务」后，运行时从独立的 GMS 文件载体镜像中提取文件安装到 redroid 容器。

- GMS 的使用需遵守 Google 的相关服务条款和隐私政策
- 本项目未获得 Google 的官方授权或 MADA 认证，GMS 的分发和使用可能存在法律风险，仅限个人学习和研究用途
- 如用于商业用途或大规模分发，需自行获得 Google 的正式授权
- 建议商业用户优先考虑 microG 等开源合规替代方案

> 完整的 GMS 法律声明、许可条款和免责内容详见本文档「开源许可和免责声明」章节。

---

## 访问方式

### 局域网（推荐，功能最完整）

在飞牛应用中心点击「打开」，或直接访问：
```
https://<NAS_IP>:<NAS_端口>/app/yunxia/
```
也可直接访问 fncast 端口：
```
http://<NAS_IP>:18445
https://<NAS_IP>:18446
```

局域网下默认 WebSocket 投屏即可使用，WebRTC / WebTransport 也可在「更多操作 → 投屏通道」中切换；所有功能（文件、终端、投屏设置等）均可用。HTTPS 为自签名证书，浏览器首次需确认。

### 飞牛官方远程域名（xxx.fnos.net）

通过飞牛官方远程域名访问时：
- ✅ 控制台、登录、文件、终端可经 HTTPS 反向代理使用
- ✅ 投屏默认走 **WebSocket（TCP）**，可直接经飞牛反向代理使用，不需要额外端口或中继
- ⚠️ 若在「更多操作 → 投屏通道」切到 WebRTC（UDP），媒体流无法穿过只透传 TCP 的反向代理，需要 TURN 中继（默认对外端口 3478、中继段 50000-50029，也可自备）
- ⚠️ 帧率和延迟受上行带宽影响

### 飞牛 APP

通过飞牛手机 APP 内置浏览器访问时：
- 建议在手机浏览器（Chrome / Edge / 系统浏览器）中直接打开使用，兼容性更好

### 公网 IP / 内网穿透 / 反向代理

如果你有公网 IP 或使用内网穿透（如 frp、ZeroTier、Tailscale 等）：
- ✅ 默认 WebSocket 投屏走 TCP，只需将 18445（HTTP）或 18446（HTTPS）映射到外网即可打开控制台并投屏
- ✅ 如需使用 WebRTC 打洞直连：在「设置 → 投屏与连接 → 连接与中继」中配置 STUN/TURN，并把 WebRTC 媒体直连端口 51000-51100（UDP）映射到外网；不能直连时走 TURN（默认对外端口 3478、中继媒体端口段 50000-50029）或自备 TURN
- ✅ 如需使用 WebTransport（HTTP/3 QUIC）：需放行 UDP 18446，且浏览器要求 HTTPS 安全上下文

#### 外网访问专项说明（重要）

- 飞牛反向代理只透传 TCP：默认 WebSocket 投屏可直接使用；WebRTC（UDP）无法直接穿过，需要 TURN 中继（内置或自备）；WebTransport 需要 UDP 18446 可达
- 文件、终端等功能经 HTTPS 接口与画面通道工作，外网经反向代理同样可用

**推荐的外网访问方案：**

使用 frp 或其他内网穿透工具，暴露 TCP 18445/18446 即可（WebSocket 默认通道直接可用）；若还想用 WebRTC，再按你的配置放通相应 UDP/TURN 端口：

```ini
# frpc.ini 示例
[yunxia_web]
type = tcp
local_ip = 127.0.0.1
local_port = 18445
remote_port = 18445
```

配置后通过 `http://<你的域名>:18445` 访问控制台。

---

## 局域网直连与 OVS 说明

安装向导「网络访问方式」里可以选「开启局域网直连」。开启后应用会用 macvlan 给 redroid 容器分配一个局域网独立 IP，局域网设备（含飞牛 APP）可以直接发现并访问容器，外网访问不受影响。

**但有一种情况会被自动跳过：宿主开启了 OVS（Open vSwitch，飞牛「虚拟机」功能会用到）。**

- 判定条件（满足任一即跳过）：
  - `ovs-vsctl list-br` 能列出网桥；
  - 默认路由网卡名带 `-ovs` 后缀或以 `ovs` 开头（实测机型为 `enp3s0-ovs`）。
- 跳过后的表现：
  - 容器保持 Docker bridge（NAT）网络，例如 `yunxia_default` / `172.19.0.2`；
  - 宿主上不会出现 macvlan 接口，也不会创建 `yunxia_lan` 网络；
  - 安装日志只有一行：`lan_bridge: 默认路由网卡是 OVS 虚拟口（enp3s0-ovs）→ 局域网直连不支持，已跳过（保持 NAT，不影响使用）`。
- 影响范围：**只影响「局域网直连」这一项**。面板、投屏、ADB、文件中心、终端、外网访问都照常工作（走宿主端口映射）；受影响的是「局域网设备直接访问容器 IP」「飞牛 APP 靠广播／mDNS 自动发现」这类能力。
- 为什么要跳过：在 OVS 虚拟口上创建 macvlan 能建出来但接不通，会让容器引用一个不可用网络，应用启用／升级阶段直接失败，因此脚本选择明确跳过而不是硬试。
- 如何确认自己是否被跳过：

```bash
grep lan_bridge /var/apps/yunxia/var/install.log
docker network ls | grep yunxia
ip -br addr | grep -i ovs
```

- 如何真正用上局域网直连：关闭飞牛的 OVS／虚拟机网络（让默认路由回到物理网卡）后重新安装，或在应用中心重新执行一次启用；也可以保持现状用 NAT，功能不受影响。
- 现状提示：向导页说明文字已写明「飞牛 OVS 开启时会自动跳过」，但**面板与安装完成页目前不会额外提示**，属于已知不足（见「已知限制」）。

---
## 登录账号

fncast 投屏服务的控制台账号在**安装向导「控制台账号」**里设定：两项都必填，不填不能进入下一步；装完直接用这组账号密码登录，**没有默认账号**，也不需要事后强制改密。

| 项目 | 说明 |
|------|-----|
| 用户名 | 向导里填写的控制台账号：3~32 位，只能用字母、数字、下划线、点和短横线 |
| 密码 | 向导里填写的控制台密码：8~64 位，须同时包含字母和数字；admin、12345678 这类弱口令和 1234、abcd 这类连续片段会被拒绝 |

> 通过飞牛统一网关访问时会自动注入登录态，无需手动输入。直接访问 18445/18446 端口时用这组账号登录；需要更换时登录后到「设置 → 账号与安全」修改。
>
> 升级或重装并保留数据时会沿用已有控制台账号，不会覆盖成安装向导里新填的账号；登录页只保留账号框、密码框与登录按钮。忘记旧密码可在 NAS 上执行 `cmd/reset_admin` 重置。

---

## 快速上手（面板操作指南）

### 1. 登录

- 通过飞牛应用中心点击「打开」进入，自动注入登录态
- 直接访问 `http://<NAS_IP>:18445` 或 `https://<NAS_IP>:18446` 时，用安装向导里设定的控制台账号登录（没有默认账号）

### 2. 主界面

控制台为单页应用，左侧（窄屏为底部）导航包含 7 个页面，侧边栏可收起/展开：

| 页面 | 功能 |
|------|------|
| 投屏 | 连接设备、实时画面、连接状态信息（分辨率/帧率/码率/解码方式）与画面工具栏 |
| 设备与功能 | 查看设备与容器状态、选择目标设备、设置目标帧率并重建 redroid 容器（保留已装应用与账号） |
| 终端 | 直接在 AOSP 中执行 shell 命令（参数原样传递、不经宿主 shell，带超时与输出上限；不做命令白名单，请自行注意风险） |
| 文件 | 文件中心（浏览、上传、下载、新建目录、删除），以及拖放 APK 直接安装（上传到 Download，单文件上限 200 MB） |
| 日志 | 查看应用日志、redroid 容器日志、数据自检，支持导出诊断日志 |
| 设置 | 分组管理：投屏与连接（画质与编码 / 连接与中继 / 连接诊断）、个性化与控制（外观 / 游戏手柄映射）、安全与分享（账号与安全 / 限时分享）、开发者工具（开放 API / Agent 密钥 / 命令行工具） |
| 关于与反馈 | 版本信息、官网、项目链接、赞赏、问题反馈、开放源代码许可 |

> 设置页改动后需点击对应卡片里的「保存设置」才会生效，否则刷新会恢复默认值。

### 3. 连接设备

1. 在「投屏」页点「连接设备」（也可在「设备与功能」确认目标设备）
2. 页面显示正在连接，成功后面板顶部显示「已连接」及实时分辨率/帧率/码率
3. 页面默认以 WebSocket 通道起步；可在「更多操作 → 投屏通道」本次页面内切换 WebSocket / WebRTC / WebTransport
4. 若失败，页面直接显示原因（HTTP 状态、SDP、ICE 超时、连接中断等）

### 4. 投屏操作

- **单击**：鼠标左键点击 = AOSP 触摸
- **滑动**：按住左键拖动 = AOSP 滑动手势
- **键盘输入**：直接打字输入到当前聚焦的输入框
- **画面工具栏**：连接 / 返回 / 主页 / 菜单 / 全屏 / 旋转 / 截图 / 粘贴；「更多操作」内还有投屏通道切换、音量 + −、录屏、复制到设备、游戏手柄映射
- 手机端为响应式布局，窄屏自动切换底部导航

### 5. 安装 APK

1. 打开「文件」页，把 APK 拖到「拖放 APK 到这里」区域（或点击选择），上传到容器 Download 后确认安装
2. 也可以在「终端」执行 `pm install -r /data/local/tmp/<文件名>.apk`，或用 ADB 安装
3. 安装完成后可在应用抽屉或桌面找到图标（未上桌面时开机巡检会自动补图标）

### 6. 终端（ADB 调试）

1. 打开「终端」，输入要执行的 AOSP shell 命令（如 `pm list packages`、`getprop sys.boot_completed`），点「执行」
2. 命令以参数数组直接传给容器内 adb，不经宿主 shell；也可以在外部用 `adb connect <NAS_IP>:5556` 连接

### 7. 文件管理

- 「文件」页可浏览、上传、下载、删除 AOSP 设备内的文件
- 文件操作仅允许在 `/sdcard` 与 `/data/local/tmp` 下进行，路径规范化后必须仍在允许根内，禁止目录穿越

### 8. 常见操作速查

| 操作 | 方法 |
|------|------|
| 截图 | 画面工具栏「截图」 |
| 旋转屏幕 | 画面工具栏「旋转」 |
| 修改账号/密码 | 「设置 → 账号与安全」 |
| 查看启动诊断 | 应用数据目录 `/vol1/@appdata/yunxia/boot_diag.status` |

---

## ADB 连接

> **重要说明**：ADB 是 AOSP 调试通道，**只用于执行命令、安装 APK、调试，不传输画面**。查看 AOSP 画面请通过浏览器面板（`http://<NAS_IP>:18445` 或 `https://<NAS_IP>:18446`）。画面服务内置 scrcpy 通道，面板通过应用自己的受控连接使用，不需要也不建议再开第三方 scrcpy 客户端。

> **adbd 自愈**：redroid 镜像的 adbd 不是开机自启的。开机巡检每轮都会检查，未运行就立即拉起（实测停掉后 10 秒内恢复），所以升级、去 root 画像、崩溃自愈导致容器重启后，ADB 通道会自己回来，不需要手动处理。

ADB 5556 **默认仅监听 127.0.0.1**（安全考虑，ADB 无密码），NAS 本机可直接连接。如需从局域网其他设备（如电脑）连接，需先手动开放端口：

> ⚠️ **安全提醒**：容器已做「新手机画像」处理——user 构建、release-keys、`ro.debuggable=0`、无 su/magisk，普通应用的 root 检测不会命中。adb（5556 端口）以 shell（非 root）身份运行，但它仍是宿主到容器的管理入口，请只在可信局域网内开放，**用完立刻改回 `ADB_BIND=127.0.0.1`**，切勿把 5556 映射到公网（详见《权限说明》第 7 条与本文档「审核合规性说明」第 9 节）。

### 一、开放 ADB 5556 端口

**第 1 步：SSH 登录 NAS，编辑配置文件**

```bash
nano /var/apps/yunxia/var/ports.conf
```

添加或修改以下内容：

```
ADB_BIND=0.0.0.0
```

> nano 操作：按 `Ctrl+O` 保存，按 `回车` 确认文件名，按 `Ctrl+X` 退出。

**第 2 步：重启 ADB 转发进程**

```bash
sudo pkill -f redroid_adb_forward.sh && sudo bash /vol1/@appcenter/yunxia/scripts/redroid_adb_forward.sh install
```

**第 3 步：验证端口是否开放**

```bash
ss -tln | grep 5556
```

应显示 `0.0.0.0:5556`，表示已监听所有网卡。

### 二、连接 redroid 容器

**第 4 步：从电脑连接**

将 `<NAS_IP>` 替换为你的 NAS 实际局域网 IP 地址：

```bash
adb connect <NAS_IP>:5556
```

连接成功会显示 `connected to <NAS_IP>:5556`。

**第 5 步：进入 AOSP shell**

```bash
adb shell
```

进入后即可执行 AOSP 命令（如 `pm list packages` 查看已安装应用）。

> 也可以不连 ADB，直接在云匣控制台的「终端」中使用 AOSP shell。

> ⚠️ **安全提醒**：ADB 无密码验证，用完后建议改回 `ADB_BIND=127.0.0.1` 并重启转发，避免端口长期暴露。

---

## APK 安装

1. 在云匣控制台打开「文件」页
2. 把 APK 拖到上传区或点击选择，上传到容器 Download 后确认安装
3. 也可以上传后在「终端」中手动执行 `pm install -r /data/local/tmp/<文件名>.apk`

> **注意**：x86_64 设备上的 redroid 镜像已内置 ARM 翻译层（64 位 libndk_translation；32 位 ARM 应用需按需自行获取翻译桥，见「技术栈与翻译层」），大多数 ARM 应用可运行；但含反模拟器检测/复杂 JIT 的加固应用可能启动即闪退（属翻译层能力边界）。ARM 设备原生运行，无翻译层问题。

---

## 性能优化

本应用内置多项性能优化，降低访问延迟和使用延迟：

### 1. 进程优先级提升

fncast 以单个宿主进程运行，采集与编码按低延迟调度；参考 NAS 上容器空闲约 16% CPU、691MiB 内存，不需要额外的 `SYS_NICE` capability，也不涉及容器调度优先级调整。

### 2. 后台服务精简

容器启动后自动禁用以下不必要的 AOSP 系统服务，释放 CPU 和内存：
- 蓝牙服务（`com.android.bluetooth`、`com.android.bluetoothmidiservice`）— 容器无蓝牙硬件
- NFC 服务（`com.android.nfc`）— 容器无 NFC 硬件
- 打印服务（`com.android.printspooler`）— 容器无需打印
- 备份服务（`com.android.backupconfirm`、`com.android.sharedstoragebackup`）— 容器无需备份

> **注意**：`com.android.location.fused`（位置融合服务）不能禁用，它是 LocationManagerService 的依赖项，禁用会导致 system_server 崩溃，AOSP 无法启动。

### 3. CPU 动态调频

安装时自动配置 CPU 调度器为动态调频模式（schedutil/ondemand），并设置最低频率为最大频率的 40%：
- 轻载时 CPU 不会降频过低，保证操作响应速度
- 重载时自动升到最高频率，发挥全部性能
- 仅在支持 cpufreq 的设备上生效，不支持则静默跳过
- 不低于四核 CPU 的极限（动态调整，不会过度限制性能）

### 4. 串口控制台默认关闭

AOSP 串口控制台（`androidboot.console=0`）默认关闭，减少内核日志输出带来的性能损耗。开发者如需调试可手动开启（见下文）。

### 5. GPU 硬件加速

- **X86 设备**：自动检测 `/dev/dri`，有 GPU 时使用 `gpu_mode=host` 硬件加速；无可用 DRI 驱动时自动回退软件渲染
- **ARM 设备**：有可用 panfrost/lima/freedreno 驱动时同样走 GPU 直通，否则软件渲染

> GPU/Vulkan/视频硬编解码的完整支持名单见下方「[硬件直通与硬件加速能力](#硬件直通与硬件加速能力)」章节。


### 6. 国内 APP 专项优化

针对抖音、快手等国内 APP 后台服务多、占用高的问题，做了以下系统级优化：

| 优化项 | 说明 |
|--------|------|
| **限制后台进程** | `background_process_limit=4`，超过后系统更积极回收 |
| **禁用自动同步** | `auto_sync=0`，减少后台同步开销 |
| **禁用后台数据** | `mobile_data_always_on=0`，防止后台偷跑流量和 CPU |
| **禁用扫描** | WiFi/BLE 扫描关闭，减少定位和后台唤醒 |
| **禁用网络优化** | 关闭网络推荐、自适应连接等后台服务 |
| **动画半速** | 窗口/过渡/动画师缩放设为 0.5，既流畅又省 CPU |
| **GPU 强制渲染** | `debug.hwui.renderer=skiagl`，用 GPU 渲染 UI |
| **图层合成优化** | `disable_backpressure=1`、`latch_unsignaled=1`，减少合成延迟 |
| **内存管理优化** | 调整 lmkd 阈值，更积极回收后台 APP 内存 |

### 7. 可选资源限制

如果 NAS 性能有限，可在 `docker-compose.yaml` 中启用资源限制（默认注释，取消注释即可）：

```yaml
deploy:
  resources:
    limits:
      cpus: '4.0'      # 最多使用4核
      memory: 4G       # 最多使用4GB内存
```

> 安装和每次启用时容器资源上限已按宿主硬件自动重算（见「安装要求 → 资源分配规则」），一般无需手动修改。修改后需重启容器生效：`docker compose -f /vol1/@appcenter/yunxia/docker/docker-compose.yaml restart`

---


## 应用兼容性（如实分级）

本应用在 x86_64（redroid 容器 + ARM 翻译层）与 arm64（原生 arm64 容器）上运行 AOSP 应用，兼容性存在明确边界，按实测结果分级说明：

### ✅ 支持（正常运行）

纯 32 位 ARM 应用（armeabi-v7a）在 x86_64 上需按需补齐 32 位翻译桥：4.0.0 起 nb32 不再随安装包分发（Google 专有组件），默认只带 64 位翻译层；需要时用 `bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh <下载地址或压缩包>` 获取后即可直接安装运行；ARM 设备原生运行

绝大多数工具类、办公类、影音类、系统类应用（x86 原生或 ARM 翻译常规路径均可运行）；**微信**等常见应用可正常运行。

### ⚠️ 部分支持（可运行但体验受限）

- **大型应用冷启动慢**：ARM 应用在低算力 CPU 上首次启动可能需 20-40 秒（翻译开销），启动后正常
- **依赖 GMS 的应用**：仅在选择安装谷歌服务后可用

### ❌ 不支持（已知边界，无法通过配置解决）

| 类型 | 代表应用 | 原因 |
|---|---|---|
| 加固壳应用 | 酷安（新版） | 使用网易易盾加固，其 native 校验库在翻译层下符号解析失败 |
| 待实测类 | 华为应用市场 | 该应用在普通手机上可跨设备使用（不依赖 HMS）；容器内失败原因待定位（疑似加固/native 兼容），拿到崩溃日志后更新结论 |
| 反模拟器检测应用 | 酷安 | 检测到容器/模拟器环境后主动退出 |
| 依赖自身 SDK 稳定性的应用 | 哔哩哔哩（部分版本） | 应用自身崩溃上报模块在容器环境下异常 |

> 以上为 x86 redroid 容器方案的共性边界（AOSP-x86 / BlissOS 等同类方案同样存在）。请按实际需求评估适用场景：本应用定位为 AOSP 环境的挂机、自动化与工具类使用场景，社交类应用不在支持范围内。

## 硬件直通与硬件加速能力

本应用把宿主 GPU 的**图形**能力直通给 redroid 容器（GPU host 模式：`/dev/dri` 设备直通 + 共享宿主 mesa/驱动栈），按平台能力自动选路线、自动回退，无需用户干预。

> **视频硬件编码与硬件解码均已提供，且默认开启**：包内附带宿主 GPU 硬件编码组件（redroid-hwenc v0.4.0，x86_64 与 arm64 均有产物）与基于上游的 H.264/HEVC/VP9 VA-API 解码组件。两者都在运行时按 `vainfo` 报告的**实际能力**决定：驱动不支持、宿主未授予包用户 `/dev/dri/renderD*` 访问权、或 VA-API 没有对应入口时，自动回退软件编解码，不影响出图。编码尺寸上限按驱动分档（现代 Intel/AMD 可到 3840×2160，传统 radeon 驱动保守取 1920×1088），可用 `hwenc.maxsize` 覆盖。硬编可在安装向导关闭；硬解可执行 `hwenc_ctl.sh decode off` 关闭。实际状态以 `hwenc.status` / `hwenc.decode` 为准。

### 1. 视频硬编解码（三层架构）

```
容器内播放器/应用 → C2 插件（转发层） → 宿主 daemon（VAAPI/NVDEC） → GPU 硬件
```

- **宿主编码 daemon**：随包附带并按需启动，经标准 VAAPI 接口（Intel iHD/i965、AMD radeonsi/r600）对接宿主 GPU，把容器内的编码请求落到显卡上；安装向导里可以关闭；
- **自动能力探测**：`hwenc_ctl.sh` 读取 vainfo 的编码能力，不在受支持驱动族内、或画面尺寸超出编码上限时直接使用软件编码，不会出现「硬编失败导致黑屏/花屏」；
- **容器内解码组件**（默认登记）：上游 HIDL 组件随包附带，内含 `c2.hardware.decoder.{h264,hevc,vp9}`；`hwenc_ctl.sh enable` 时会按本次探测到的解码能力登记到 `media_codecs.xml` 并换用带硬解的宿主 daemon。缺 `daemon-hwdec`、`vainfo` 不可用或 VA-API 未报解码入口时，自动只登记编码器、播放走软解，编码链路不受影响。

**宿主 GPU 能力评估**（硬编已交付并默认开启；硬解按 `vainfo` 探测结果自动启用，下表为驱动与上游实机结论，最终以本机探测为准）：

| 宿主 GPU | 视频硬解 | 视频硬编 | 备注 |
|---|---|---|---|
| Intel 核显/独显（iHD 驱动，HD 500 系+） | ✅ | ✅ | 新核显自动走 iHD |
| Intel 老核显（i965 驱动，HD 2000 系+） | ✅ | 部分型号 | 同走 VAAPI 标准接口 |
| AMD 独显 RX 400 ~ RX 7000 全系（amdgpu） | ✅ | ✅ | RDNA2+ 连 AV1 解码都支持 |
| AMD R9 285~390 / R7 260X（可切 amdgpu） | ✅ | ✅ | 需 grub 切驱动（进阶选项） |
| AMD GCN 早期卡（R9 270/280 等，radeon 驱动） | ❌ | ✅ | 驱动架构性限制（源码级确认） |
| AMD legacy（HD 2000~6000，TeraScale） | ✅ H264 | 部分型号 | 老卡 UVD 通道 |
| AMD APU（Kaveri 等 GCN APU） | ❌ | ✅ | 同独显逻辑，切 amdgpu 可解硬解 |
| NVIDIA（NVDEC / NVENC，GTX 10 系+） | ✅（NVDEC，VA-API 报 VLD 时） | 取决于 `vainfo` 是否报 EncSlice | 上游只验证了 NVDEC 解码；编码走 `nvidia-vaapi-driver` 时通常无 EncSlice，会自动回退软编，硬解不受影响 |
| ARM Mali（Panfrost，arm64） | ❌（无 arm64 硬解产物，走软解） | ✅（包内提供 arm64 硬编产物） | 图形渲染已实测 ✅ |

> 以上为宿主 GPU 自身能力，实际是否启用以 `vainfo` 探测为准，不按厂商一刀切。**视频编码**由宿主侧 daemon 接管（默认开启）；**视频解码**默认开启 H.264/HEVC/VP9 VA-API 硬解，能力不足自动回退软解。传统 radeon 驱动的 1920×1088 上限来自一台 Kaveri APU 的实测，仅对该档保守生效；现代 AMD 独显/APU 与 Intel 走更大上限。NVIDIA 的 `nvidia-vaapi-driver` 通常只报 `VAEntrypointVLD`（NVDEC 解码），没有 `EncSlice` 时硬编会如实回退软编，但硬解仍可用；ARM（aarch64）只有硬编产物、没有硬解产物，播放走软解。

### 2. 音频路径（无需硬件加速）

音频采用 Codec2 软件编码（OPUS）——OPUS 编码对 CPU 占用极低（单核 <2%），音频硬件上不存在通用的硬编码器，因此音频不依赖 GPU 直通。OPUS 初始化由 `audio_fix.py` 守护（30 秒巡检，异常自动补回）。

### 3. OpenGL / Vulkan 直通

- **OpenGL（EGL/GLES）**：容器内直接加载宿主 mesa 驱动栈——Intel/AMD（mesa）✅、ARM Mali（Panfrost）✅ 实测、NVIDIA 经 GPU host 模式 ✅；
- **Vulkan**：跟随宿主 ICD——ARM Mali（panvk）✅ ARM 实机验证、Intel/AMD/NVIDIA 视驱动支持；
- **无 GPU / 不支持的平台**：自动回退 `swiftshader` 软件渲染保证开机与显示。

### 4. 能力自检

投屏连接卡片与「设备与功能」页实时显示当前 GPU 模式（硬件/软件）、编解码能力与渲染路线；容器异常时可在「设备与功能」页一键重建 redroid 容器（保留已装应用与账号）。

---

## 串口控制台（开发者调试）

串口控制台默认关闭以减少性能损耗。如需开启用于调试：

**第 1 步：开启串口控制台**（临时开启，容器重启后失效）

```bash
docker exec -u 0 yunxia-redroid setprop persist.sys.serialconsole 1
```

```bash
docker exec -u 0 yunxia-redroid start console
```

**第 2 步：查看控制台输出**

```bash
docker exec -u 0 yunxia-redroid dmesg -w
```

> 按 `Ctrl+C` 退出实时日志查看。

**第 3 步：调试完成后关闭**

```bash
docker exec -u 0 yunxia-redroid stop console
```

```bash
docker exec -u 0 yunxia-redroid setprop persist.sys.serialconsole 0
```

> 注意：开启串口控制台会增加内核日志输出，可能略微影响性能，调试完成后建议关闭。

---

## 容器架构

```
┌─────────────────────────────────────────────┐
│  飞牛 fnOS 主机                              │
│                                             │
│  ┌──────────────────┐  ┌─────────────────┐  │
│  │  yunxia-redroid  │  │  fncast         │  │
│  │  (redroid)       │  │  (宿主侧服务)    │  │
│  │                  │  │                 │  │
│  │ AOSP 11～16      │  │  HTTP  :18445   │  │
│  │  ADB :5555       │  │  HTTPS :18446   │  │
│  │  bridge 网络     │  │  UDP   :18446   │  │
│  │  privileged      │  │  (WebTransport) │  │
│  │                  │  │  非 root 用户    │  │
│  └──────────────────┘  └─────────────────┘  │
│            │                    ▲           │
│            └────── scrcpy ──────┘           │
│                  (ADB over TCP)             │
└─────────────────────────────────────────────┘
                       │
                       ▼
                 飞牛统一网关
                       │
                       ▼
                    浏览器
```

---

## 技术栈与翻译层

云匣从硬件到浏览器画面共经过 **3 个核心翻译/转换层**，另有 1 个可选的指令集翻译层：

### 第 1 层：容器化层（Docker）

- 不是全虚拟机，而是**进程级容器隔离**，AOSP 用户态直接运行在宿主 Linux 内核上
- 与宿主共享同一个内核，**不翻译 CPU 指令**，性能接近原生
- 提供文件系统、网络、进程隔离；redroid 容器以 `privileged` 模式运行（redroid 上游官方要求，用于 binder 设备访问）

### 第 2 层：GPU 渲染翻译层

| 模式 | 适用场景 | 原理 | 帧率 |
|------|----------|------|------|
| GPU 直通（host） | X86/ARM 有可用 DRI 驱动 | AOSP 的 OpenGL ES 指令直接发给宿主 GPU 驱动，几乎无翻译开销 | 取决于设备/驱动实际能力 |
| 软件渲染（swiftshader） | 无 GPU / 驱动缺失 / 虚拟显卡 | **swiftshader** 把 OpenGL ES 指令翻译成 CPU 指令执行，有翻译开销 | 低于硬件渲染 |

- 安装脚本按能力检测：有 `renderD` 节点且对应 Mesa/DRI 驱动齐全、非 vmwgfx/virtio_gpu 时才用 GPU 直通，否则自动回退软件渲染
- AMD、Intel、ARM Mali/Adreno 使用同一套判据，不按厂商一刀切；NVIDIA 专有驱动通常无 DRI 节点，默认软渲染

### 第 3 层：画面采集与编码层

- **scrcpy** 通过 AOSP 的 surfaceflinger 采集画面帧（异常时回退 `screenrecord`）
- 编码成 **H.264**（可选 H.265）视频流，采集长边默认 960（可在「设置 → 画质与编码」中调整）、码率 2.5～10Mbps
- 通过 **WebSocket（默认）**、**WebRTC** 或 **WebTransport（HTTP/3 QUIC）** 传输到浏览器，可在「更多操作 → 投屏通道」中切换
- 浏览器解码后显示，**系统媒体音已启用**（`audio_source=output`，Opus 回传；Codec2 软件编码由 `audio_fix.py` 守护巡检）

### 第 4 层：ABI 指令集翻译层（仅 x86_64）

- x86 镜像内置 Google 的 **libndk_translation**，通过 Native Bridge 机制把 ARM 指令翻译到 x86 执行
- 当前配置（AOSP 12 镜像）：`ro.dalvik.vm.native.bridge=libnb.so`（指向 `libndk_translation.so`），`ro.enable.native.bridge.exec=1`
- **64 位 ARM（arm64-v8a）**由镜像自带的 64 位翻译层运行；**32 位 ARM（armeabi-v7a）**默认不能运行（应用能装上，启动时因缺 32 位翻译层而失败）。需要运行只发 32 位包的应用时，可自行获取 32 位翻译桥（nb32）并用 `bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh <下载地址或压缩包>` 补齐（nb32 为 Google 专有组件，4.0.0 起不随安装包分发，由用户自行获取）
- 镜像内**不包含** libhoudini（Intel 的另一套方案，闭源，需自行获取）与 QEMU translator（仅有相关属性文件，非实际翻译器）
- ARM 设备：AOSP arm64 原生运行，无需翻译层

### 完整数据流

```
用户点击浏览器
    │
    ▼
WebSocket（默认）/ WebRTC / WebTransport 接收 H.264 流 ←── scrcpy 编码 ←── surfaceflinger 采集
    │                                                          │
    │                                                          ▼
    │                                                  AOSP（redroid）
    │                                                          │
    │                                                          ▼
    │                                                   GPU 渲染翻译层
    │                                                   (GPU直通 / swiftshader)
    │                                                          │
    ▼                                                          ▼
浏览器显示 ←──── 飞牛统一网关 ←──── Docker 容器 ←──── 宿主 Linux 内核
```

---

## root 判定自查（审核视角）

关于「哪里算 root」，实务上有两条判定口径，本应用两条都已处理，并给出可自行复核的命令。

**口径一：应用权限声明（`config/privilege`）**

```bash
cat /var/apps/yunxia/config/privilege
# 期望 run-as 为 package
```

`run-as` = `package`：应用本体以专用包用户（`docker-yunxia`，非 root）运行，未向系统申请宿主 root。同机其它第三方应用（如 `opencode`、`fygo-browser`、`python312`）采用相同配置。

**口径二：运行中的进程**

```bash
# 宿主侧：本应用是否有以 root 运行的进程（期望无输出）
ps -eo user,pid,args | grep -E '/@appcenter/yunxia|/var/apps/yunxia' | grep '^root'

# 容器内：AOSP 系统服务的身份（容器命名空间）
docker top yunxia-redroid | awk 'NR>1 && $1=="root"' | head
```

本应用各部件的实际运行身份：

| 进程 | 运行身份 |
|---|---|
| 应用本体（`cmd/main`，网关与守护入口） | `docker-yunxia`（包用户） |
| `boot_guard` / `fncast_daemon` / `audio_fix` 等守护脚本 | `docker-yunxia` |
| fncast 投屏服务（视频/音频/输入） | `docker-yunxia`（宿主侧，非 root） |
| 后台 dexopt 排程 | 容器内 `shell`（uid 2000） |
| AOSP 系统服务（init / netd / vold / installd / ueventd / storaged / zygote） | 容器内 `root`（系统运行必需） |

AOSP 系统服务这一行属**容器命名空间内**的进程，不是宿主侧进程。容器内 root 无法操作宿主：没有宿主目录的可写挂载，没有额外 capability，另有自定义 seccomp 过滤 `insmod` / `kexec` / `reboot` / `swapon` 等。

**若需要「用户拿不到 root」**：安装向导选「无 root」档——功能全部可用，但容器内不留 su、`adb root` 被系统拒绝、ADB 转发只绑 127.0.0.1，运行期由 `scripts/runtime_guard.sh` 持续复核（状态见 `var/runtime_guard.status`）。

**同类应用对照（同一账号下已上架的应用，实测/源码核对）**

| 应用 | `run-as` | 容器 | 容器内 root 进程 |
|---|---|---|---|
| OpenCode 1.19.x（已上架） | `package` | 无容器（CLI + unix socket） | 0 |
| 本应用 | `package` | `yunxia-redroid`（特权，redroid 必需） | `yunxia-redroid` 内为 AOSP 系统服务（init/netd/vold/installd/ueventd/storaged/zygote），跑 AOSP 必然存在；fncast 在宿主侧以包用户运行 |

差异来自产品形态：OpenCode 不运行 AOSP 用户态，因此没有 AOSP 系统进程；本应用要跑 AOSP，`init`/`netd`/`vold` 等必须由 root 启动。应用自身与其全部辅助进程（网关、守护、fncast、dexopt 排程）在宿主侧均为非 root。

---

## 容器权限级别（安装向导可选）

安装向导「权限级别」会让用户选择运行级别，默认「仅必要权限」：

| 级别 | 内容 | 适用 |
|---|---|---|
| **无 root**（最严格） | 功能全开（AOSP、投屏、ADB 装应用都正常）；但容器内不留 `su`、`adbd` 不以 root 运行、`adb root` 被系统拒绝、ADB 转发强制只绑 `127.0.0.1`；容器内高危系统调用仍按 denylist 拒绝。运行期由 `scripts/runtime_guard.sh` 幂等复核（删除 su 类二进制、恢复 adbd 为 shell、强制 ADB 转发只绑本机，结果写入 `var/runtime_guard.status`） | 不想让任何人（包括自己）从外部拿到容器 root 的场景 |
| **仅必要权限**（默认） | 保留自定义 seccomp 过滤：禁止加载/卸载内核模块、`kexec`、重启整机、开关交换分区、修改系统时间、直接访问 IO 端口。AOSP 正常使用（开机、投屏、音频、ADB、安装应用、运行游戏）不受影响 | 绝大多数用户 |
| **全部权限** | 解除上述过滤（`seccomp=unconfined`），容器内可执行这些高危操作 | 明确知道后果、NAS 只有自己使用的调试场景 |

- 选择结果会写到 `/vol1/@appdata/yunxia/profile-level`，升级和后续启用都会沿用，不会因为重启被重置；想改级别就重新安装并在向导里改选。
- **三档的 redroid 容器都以 Docker 特权模式运行**——这是 redroid 跑 AOSP 的硬性前提（非特权容器 `/sys` 只读，`system_server`、`installd`、`netd` 会直接崩溃，系统起不来；已实测，即使给足全部 capability 与设备权限也一样）。因此「无 root」档的含义是**关闭用户可达的 root 入口**（无 su、`adb root` 被拒、ADB 只绑本机），而不是不使用特权容器；应用本体在所有档位都不申请宿主 root。向导里已明确提示：不接受可以取消安装。
- 本应用**不申请宿主 root**：应用本体 `run-as=package`，宿主侧不存在以 root 常驻的本应用进程；安装、升级、卸载过程也不会创建任何以 root 身份运行的临时容器（删除数据在应用自带的 redroid 容器内完成、由包用户收尾；显卡节点的放权也在应用自己的容器内进行，不改宿主设备权限、不额外起容器）。容器内的 root 只在该容器命名空间内生效，与宿主机 root 是两回事。
- 选择后可在容器内核对：`docker exec yunxia-redroid grep Seccomp /proc/1/status`——「仅必要权限」为 `Seccomp: 2`，「全部权限」为 `Seccomp: 0`。

---

## 审核合规性说明

本应用已通过飞牛官方 7 条自查（基本信息、权限声明、网络端口、数据存储、启动停止、卸载清理、兼容性），以下为审核关注要点的详细说明：

### 1. 特权容器（privileged）

- **现状**：仅 `yunxia-redroid`（redroid AOSP 主容器）使用 `privileged: true`；fncast 是宿主侧普通进程，以包用户非特权运行，没有独立的画面服务容器
- **必要性**：redroid 上游（remote-android/redroid-doc）官方部署方式即要求 `--privileged`，AOSP 依赖内核 binder 通信，容器需要挂载/访问 binder 设备并创建设备节点
- **非特权方案已实测不可行**：非特权 + device_cgroup_rule + 挂载 binderfs + cap-add=ALL + seccomp=unconfined，容器以 ExitCode 0 静默退出、无法开机（redroid-doc issue #591 至今为开放议题）
- **影响面控制**：特权仅作用于容器内部（容器内 root = AOSP 系统自身初始化所需），不等于宿主 root；应用本体以 `docker-yunxia` 用户运行，不申请宿主 root

### 2. 应用本体非 root 运行

- Go 网关（gateway_amd64/arm64）、audio_fix.py 等后台进程均以 `docker-yunxia` 用户运行
- 网关启动时检测到 uid=0 会自动降权
- config/privilege 声明 `run-as=package`

### 3. 网络模式（fncast 宿主服务 + Docker 端口）

- `yunxia-redroid` 使用 bridge 网络运行 AOSP；fncast 在宿主侧监听 18445（HTTP）与 18446（HTTPS，UDP 18446 为可选 WebTransport 通道），不占用额外容器
- 投屏默认走 WebSocket（TCP）；页面内可切换 WebRTC / WebTransport。WebRTC 时 P2P 直连优先，复杂 NAT 可使用内置可配置 TURN，也可填写用户自备 TURN
- **影响面**：对外仅 18445/18446（控制台与投屏通道）+ 3478/50000-50029（可选内置 TURN）+ 5556（ADB，默认仅本机）；TLS 由 fncast 自签证书或前置反代提供

### 4. Docker 组权限

- 应用用户 `docker-yunxia` 属于 `docker` 组
- 这是飞牛 Docker 应用的标准配置，运行容器必须
- 仅用于应用脚本对本应用容器的编排与清理，不涉及其他应用

### 5. 多端口监听

| 端口 | 协议 | 用途 | 鉴权 |
|------|------|------|------|
| 18445 | TCP | HTTP 控制台 + fncast 控制信令 | 账号登录 |
| 18446 | TCP | HTTPS 控制台 + fncast 控制信令 | 账号登录 + 自签证书 |
| 5556 | TCP | ADB 调试 | 默认仅本机，需手动开放 |

- 应用侧不做任何自动端口映射（无 UPnP/打洞），公网暴露由用户自行决定
- 各端口均有独立鉴权机制

### 6. 付费说明

- 本应用自身完全免费
- 投屏服务为 fncast，不依赖任何第三方授权，无设备数量限制、无激活码
- 不包含任何付费功能

### 7. GMS（谷歌服务）合规说明

- **应用包本身不包含GMS二进制文件**：FPK安装包仅约8MB，不含任何Google专有软件
- **GMS为可选安装**：安装向导默认选择「不安装」，用户需主动选择「安装」并确认法律声明后才会触发
- **安装时实时获取**：选择安装后，脚本自动检测系统架构（x86_64/arm64），从独立的GMS文件载体镜像中提取文件，安装到标准版redroid容器的系统分区
- **GMS来源**：x86_64版本GMS文件提取自第三方redroid衍生镜像（whojk/redroid），arm64版本来自MindTheGapps公开项目；两者均为Google专有软件的第三方重新打包
- **法律责任**：GMS（Google Mobile Services）是Google LLC的专有软件，受版权保护。本项目不直接分发GMS二进制文件，仅供个人学习研究使用。使用GMS需遵守Google服务条款，相关法律责任由使用者自行承担
- **合规替代方案**：如仅需推送通知、定位、地图等基础功能，推荐使用开源的microG（Apache 2.0协议），无法律风险

### 8. TUN 设备与 VPN/代理应用兼容性

- **现状**：在 redroid 容器中挂载 `/dev/net/tun` 虚拟网络设备，安装脚本自动检测并创建宿主机 tun 设备
- **用途**：仅用于兼容需要虚拟网络接口的应用（如企业远程办公、合法 VPN 服务等），作用域仅限于容器内部，不影响宿主机网络安全
- **安全声明**：本应用不鼓励、不支持任何利用代理或 VPN 工具违反国家通信管理法律法规的行为；使用者应自行遵守所在地法律法规，因违法使用产生的一切责任由使用者自行承担
- **权限影响**：tun 是 Linux 标准虚拟网络设备，不新增宿主权限，不突破容器隔离边界

### 9. SELinux、容器内 root 与 seccomp 加固说明

- **SELinux 状态**：容器内 `getenforce` 返回 `Disabled`。原因是飞牛默认内核**未加载 SELinux LSM**（实测 `/sys/kernel/security/lsm` = `capability,landlock,lockdown,yama,bpf,apparmor,ima,evm`，宿主 LSM 体系是 AppArmor），容器内也看不到 `/sys/fs/selinux`。因此 SELinux 在本应用层面**无法启用**（不是"没补"，是内核未提供该模块）；强行用 redroid 启动参数指定 enforcing 会拦截容器内系统服务、导致容器无法启动（实测已回退）
- **容器内 root 的实际边界（如实说明）**：AOSP 主容器 `yunxia-redroid` 因 redroid 上游要求必须 `privileged`（非特权方案实测无法进入启动流程，见 [redroid-doc #591](https://github.com/remote-android/redroid-doc/issues/591)）。因此容器内 root **不等于**普通非特权容器的 root：Docker 在 privileged 下会解除默认 seccomp/AppArmor 约束，且 `cap_drop`、device 规则都**不再生效**（实测 CapEff 仍为全量 `0x1ffffffffff`）。本应用的收敛做法是：①直通设备裁剪到 `/dev/dri`、`/dev/binder`、`/dev/net/tun` 三个必需项；②用自定义 seccomp 把最危险的系统调用挡回 `EPERM`（见下条）
- **seccomp 加固**：`docker-compose.yaml` 的 redroid 服务挂 `security_opt: seccomp=<应用目录>/docker/yunxia-redroid-seccomp.json`（默认放行 + 拒绝下列调用：`init_module`/`finit_module`/`delete_module` 内核模块加载、`kexec_load`/`kexec_file_load` 换内核、`reboot` 重启整机、`swapon`/`swapoff`、`acct`、`iopl`/`ioperm`、`settimeofday`/`clock_settime` 改系统时间）。这些调用在容器内原本可直接作用于整台 NAS（例如容器内重启会重启 NAS、改时间会影响 NAS 上其它服务），现一律被拒。实测：容器内 `Seccomp: 2`、`insmod` 返回 Operation not permitted；AOSP 正常开机、投屏/音频（Codec2 Opus）/ADB/APK 安装/容器停止与重建全部正常
- **缩小攻击面的既有措施**：ADB 5556 默认仅绑定 `127.0.0.1`（需在面板手动开放；镜像为 userdebug 构建，即"连上 5556 即容器 root"，用完建议关闭）；容器内 `su` 在六个常见路径（`/system/bin`、`/system/xbin`、`/sbin` 等）均不存在（比收紧权限位更彻底，容器重建后仍保持）；容器内不预置 Magisk；应用本体以 `docker-yunxia` 用户（run-as=package）运行，无任何宿主 root 常驻进程
- **剩余风险（不粉饰）**：若容器内 root 被取得（例如自行开放 ADB 后从外部连入，或安装了带提权漏洞的来路不明 APK），其能力**不止于容器内部**——privileged 容器的 `/dev` 中包含宿主设备节点（磁盘、`/dev/mem` 等），这是上游 redroid 强制 privileged 带来的固有属性，Docker 层面无法在保留 privileged 的前提下收窄（`cap_drop` 无效，已实测）。seccomp 过滤封掉了其中最直接的逃逸/破坏路径，但无法消除该固有属性。因此请：不要把本应用端口直接暴露到公网；ADB 只在局域网按需开放、用完即关；只安装可信来源的 APK
- **自查命令**（容器运行中，可自行核对）：
  ```bash
  docker exec yunxia-redroid sh -c 'grep ^Seccomp /proc/1/status'   # 期望 Seccomp: 2
  docker exec yunxia-redroid ls -l /system/xbin/su                   # 期望 ----------
  ss -tln | grep 5556                                                    # 期望 127.0.0.1
  cat /vol1/@appdata/yunxia/runtime_guard.status                    # 运行级别复核状态（无 root 档时由 runtime_guard.sh 写入）
  ```
- **与飞牛审核的关系**：飞牛安全审核关注应用是否以宿主 root 运行、是否突破容器隔离影响宿主机。本应用容器内 root 是 AOSP 系统运行的必要条件（redroid 上游技术要求），应用本体不申请宿主 root；对容器内 root 的收敛措施与剩余风险如上，全部可在设备上复现核对

---

## 常见问题

### Q: 以前每隔约 1 分钟断一次流，现在还这样吗？

A: 已修复。根因不是 GPU，而是 `fncast.pid` 丢失后 `fncast_daemon.sh status` 误报 `stopped`，`boot_guard` 每 60 秒拉起第二份投屏进程，与已占 18445 的进程冲突并打断 scrcpy 视频通道。

现已改为「pid 文件 + 进程名」双重判定，`start` 幂等，不会再起第二份。

如果你仍遇到周期性断流，先看：
```bash
grep "视频流结束" /vol1/@appdata/yunxia/avd.log | tail
tail -20 /vol1/@appdata/yunxia/boot_guard.log
sh /vol1/@appcenter/yunxia/scripts/fncast_daemon.sh status
```
若 `boot_guard.log` 仍有「画面服务进程不在」，说明装的版本过旧，升级到最新版即可。

### Q: 手机飞牛 APP 应用中心安装时弹出「无法安装 云匣 - 未知错误」

A: 这是飞牛 **手机 APP 端**应用中心的通用报错，发生在应用中心层面（还未执行安装脚本），不是本应用的问题。

**可能原因与解决方法：**
1. **优先用网页版安装**：在电脑浏览器打开飞牛管理页面，通过网页版应用中心安装。手机 APP 端应用中心偶发此类「未知错误」，网页版通常正常
2. **检查磁盘空间**：redroid 镜像约 2GB，加上临时文件需至少 4GB 空闲空间
3. **重启飞牛 APP**：完全关闭 APP 后重新打开再试
4. **手动安装**：下载 fpk 安装包，通过网页版「手动安装」上传安装

若以上方法均无效，请通过下方「问题反馈」章节反馈，并附上 NAS 型号、系统版本和截图。

### Q: 手机飞牛 APP 安装时弹出「无法安装 - 状态操作不支持，并返回当前应用状态和业务状态」

A: 这是飞牛 **手机 APP 端**应用中心的状态机错误，通常是因为应用处于异常状态（如上次安装/更新中途取消、重复点击安装按钮、安装进程残留）导致状态冲突。

**解决方法：**
1. **不要重复点击**：等待当前操作完成，安装过程中不要反复点击安装/更新按钮
2. **重启飞牛 APP**：完全关闭 APP 后重新打开，刷新应用状态
3. **网页版操作**：在电脑浏览器打开飞牛管理页面，通过网页版应用中心进行安装/更新/卸载操作
4. **清理残留状态**：如果应用显示「已安装」但实际无法使用，先在网页版中卸载，再重新安装

### Q: 首次安装时弹出「无法安装 云匣 - 执行脚本出错且原因未知」

A: 优先检查 **依赖应用「binder_linux」**是否已安装并启用：
- 本应用清单中声明了依赖应用 `binder_linux_driver`（显示名「binder_linux」）。请在飞牛应用中心先安装并启用它，再安装本应用；应用中心在依赖未满足时会直接拦住安装（提示"依赖的 binder_linux 未安装或未启用"）。
- **x86 及尚未内建 binder 的内核**：由该依赖应用拉起内核模块并挂载 `/dev/binderfs`、建立 `/dev/binder` 等设备节点（飞牛 6.18.18 及以后内核已内建 binder，依赖应用仅作拉起与校验）。
- **ARM 设备**：多数设备内核已内置 binder（如 RK3588 等），依赖应用同样需要在应用中心安装并启用；若内核确实未启用 `CONFIG_ANDROID_BINDER_IPC` / binderfs，请联系内核/固件提供方。

若已安装驱动（或 ARM 设备本身支持）但仍弹出此错误，请务必通过下方「问题反馈」章节中的任一链接反馈，并提供 `/tmp/yunxia-uninstall-init.log`、`/vol1/@appdata/yunxia/install.log` 或 `/tmp/yunxia-install.log` 等安装日志，以便排查具体原因。

### Q: 安装时提示「应用 云匣 安装失败。原因：执行应用回调脚本异常。」

A: 这是飞牛应用中心在执行安装回调脚本（install_callback）时出错导致的，常见原因及排查：

**1. 检查安装日志**
```bash
cat /var/apps/yunxia/var/install.log
```
日志中会记录脚本执行的每一步和具体错误信息。

**2. 常见原因：**
| 原因 | 解决方法 |
|------|---------|
| 依赖应用未安装/未启用 | 先在应用中心安装并启用依赖应用「binder_linux」`(binder_linux_driver)`，再重试安装 |
| 磁盘空间不足（<4GB） | 清理磁盘空间，确保至少 4GB 可用 |
| 内存不足（<2GB） | 关闭其他占用内存的应用，确保至少 2GB 可用 |
| Docker 服务异常 | 在飞牛 Docker 中重启 Docker 服务后重试 |
| 脚本无执行权限 | 极少数情况下 fpk 解包后脚本权限丢失，可尝试重新下载 fpk 安装包 |
| 旧版本残留 | 先卸载旧版本（选择删除数据），再重新安装 |

**3. 手动排查步骤：**
```bash
# 检查 binder 设备
ls -la /dev/binder*

# 检查磁盘空间
df -h /

# 检查内存
free -h

# 检查 Docker 状态
docker info | head -5
```

如以上方法均无法解决，请将 install.log 内容通过下方反馈渠道发给我们。

### Q: 安装后打不开，页面显示 400 错误（可能多个应用同时出现）

A: 这是飞牛系统 nginx 网关的请求头大小限制导致的，**不是本应用的问题**。

**原因**：飞牛 nginx 默认 `large_client_header_buffers 4 8k`，当浏览器 cookie 过大（飞牛网关注入的 `fnos-token`、`osrt` 等 cookie 累计超过 8KB）时，nginx 会直接返回 400。此问题会同时影响所有走飞牛网关的应用（如 gxsales、hddlocator 等），清除浏览器缓存后短暂恢复，但重新登录后 cookie 又会变大。

**解决方案 A（推荐，立即可用）：绕开飞牛 nginx，直接访问端口**

局域网内直接访问：
```
http://<NAS_IP>:18445
```

或通过自己的反向代理（如 Lucky、Nginx Proxy Manager）访问，不经过飞牛网关。

**解决方案 B（根治）：修改飞牛 nginx 配置，增大请求头缓冲区**

> 需要 SSH 登录 NAS 并具有 root 权限，修改前请备份配置文件。

第 1 步：备份 nginx 配置
```bash
sudo cp /usr/trim/nginx/conf/nginx.conf /usr/trim/nginx/conf/nginx.conf.bak
```

第 2 步：编辑配置文件
```bash
sudo nano /usr/trim/nginx/conf/nginx.conf
```

在 `http {}` 块中添加以下两行：
```
client_header_buffer_size 16k;
large_client_header_buffers 4 32k;
```

第 3 步：测试配置并重新加载
```bash
sudo nginx -t && sudo nginx -s reload
```

> 注意：飞牛系统更新可能会覆盖 nginx 配置，若更新后问题复现，重新添加即可。

### Q: 打开后显示「Bad Gateway」（502 错误）

A: 这是飞牛 nginx 网关找不到后端服务时的默认提示，**不是本应用的报错页面**。

**最常见原因：刚安装/刚启动，后端服务还没起来**

redroid 容器首次启动需要 1-2 分钟（下载镜像、初始化、启动系统服务），此时 Go 网关或 fncast 尚未就绪，飞牛网关直接返回 502。**等待 1-2 分钟后刷新页面即可**。

**正常情况下**上游未就绪时会显示友好状态页（带容器状态表格和刷新按钮）。如果仍然显示纯文本「Bad Gateway」，说明网关进程根本没启动，需要排查：

第 1 步：检查 18445 端口是否在监听
```bash
ss -tln | grep 18445
```

第 2 步：检查网关进程是否在运行
```bash
ps aux | grep -E "gateway_(amd64|arm64)" | grep -v grep
```

第 3 步：如果端口没在监听或进程不存在，在应用中心点击「停用」再「启用」，或直接重启应用。

第 4 步：也可以绕开飞牛网关直接访问，确认是不是网关层的问题：
```
http://<NAS_IP>:18445
```

### Q: 打开后显示「未授权」或「0 台在线」？

A: 投屏服务已移除第三方投屏 License 授权与设备数量限制，不再有「未授权」概念。若「设备与功能」里没有出现设备，按顺序检查：

```bash
docker exec yunxia-redroid getprop sys.boot_completed
sh /vol1/@appcenter/yunxia/scripts/fncast_daemon.sh status
tail -30 /vol1/@appdata/yunxia/boot_diag.status
```

容器未启动完成时等待 1～2 分钟；`fncast_daemon.sh status` 不是 `running` 时执行一次 `start` 即可。

### Q: 18446 的 HTTPS 证书是什么策略？

A: fncast 在 18446 上使用自签证书（保存在应用数据目录 `fncast.crt` / `fncast.key`，私钥权限 600），浏览器首次访问需手动确认。需要无警告证书时，用匹配域名的真实 CA 证书替换这两个文件并重启 fncast；也可以在前置反向代理终止 TLS，只把 18445 暴露给代理。

### Q: 容器反复重启

A: 常见原因及排查：

**1. 查看 redroid 容器日志**

```bash
docker logs yunxia-redroid
```

**2. 根据日志关键词判断原因：**

| 日志关键词 | 原因 | 解决方法 |
|-----------|------|---------|
| 与 `gpu`、`dri`、`SurfaceFlinger` 相关的报错 | GPU 直通失败 | 见下文「redroid 容器内存很低」中的 GPU 修复命令 |
| `out of memory`、`lowmemory` | 内存不足 | 关闭其他应用，至少保留 2GB 可用内存 |
| `binder`、`binderfs` 相关报错 | binder 支持缺失 | 先在应用中心安装并启用依赖应用 `binder_linux`（`binder_linux_driver`） |

**3. ARM 设备额外检查：** 有可用 DRI 驱动时可用 GPU 直通；驱动缺失或虚拟显卡会回退 `gpu_mode=guest`，不要强行设 host。

**4. fncast 投屏服务反复重启：** 看 `/vol1/@appdata/yunxia/fncast.log` 是否 `bind: address already in use`；若是 pid 文件丢失导致的重复启动，执行 `fncast_daemon.sh status` 确认，再 `restart` 一次。该问题现已修复。

### Q: 安装时选择了GMS，怎么确认安装成功了？

A: 安装完成后，打开云匣控制台，在应用列表里应该能看到「Play 商店」图标。也可以通过命令检查：
```bash
docker exec yunxia-redroid pm list packages | grep google
```
应该能看到 `com.google.android.gsf`（服务框架）、`com.google.android.gms`（Play服务）、`com.android.vending`（Play商店）。

如果没有，查看GMS安装日志：
```bash
cat /var/apps/yunxia/var/gms_install.log
```

### Q: 安装GMS后画面黑屏或启动不了怎么办？

A: GMS安装失败可能导致系统异常。解决方法：
1. 卸载当前应用（选择保留数据）
2. 重新安装，安装向导中选择「不安装GMS」
3. 安装完成后系统恢复正常

GMS安装日志在 `/var/apps/yunxia/var/gms_install.log`，可以查看具体失败原因。

### Q: 已经装了标准版，想加装GMS怎么办？

A: 目前GMS只能在安装时选择。已安装标准版的用户需要：
1. 卸载当前应用（选择「保留数据」，已安装的应用和数据不会丢失）
2. 重新安装，安装向导中选择「安装GMS服务和Play商店」
3. 安装完成后数据保留，GMS自动安装

### Q: GMS和之前的GMS版镜像有什么区别？

A:
- **旧GMS版（3.8.7之前）**：使用第三方 whojk/redroid 镜像，GPU host模式与部分硬件不兼容导致黑屏
- **新版GMS（3.8.7+）**：使用官方 redroid 标准版镜像，GPU模式正常；安装时自动检测架构（x86_64/arm64），从独立的GMS文件载体镜像中提取文件安装到系统分区，不会有黑屏问题；应用包本身不包含GMS二进制文件，体积仅约150KB

### Q: 安装时提示"所有加速源与 Docker Hub 官方源均不可达"怎么办？

A: 这是 NAS 的 Docker 无法访问镜像仓库导致的（约 2GB 的 Redroid 系统镜像拉取失败）。

**原因：** 飞牛默认镜像加速器（docker.fnnas.com）或 Docker Hub 官方源在当前网络环境下不可达。

**解决方法（按推荐顺序）：**

1. **配置国内镜像加速器（推荐）**：打开飞牛 fnOS 的 **Docker → 镜像仓库 → 设置 → 加速源设置**，添加以下任一可用地址（即安装脚本内置的加速源，按实测顺序）：
   - 飞牛官方 CDN：`https://docker.fnnas.com`
   - DaoCloud：`https://docker.m.daocloud.io`
   - 1ms：`https://docker.1ms.run`
   - aityp：`https://docker.aityp.com`
   - dockerproxy：`https://dockerproxy.net`
   - 轩辕镜像：`https://docker.xuanyuan.me`

   保存后等待 Docker 重启，再重新安装。安装脚本会自动读取这里配置的 `registry-mirrors` 并追加到内置加速源之后一起尝试；也可以安装前设置 `YUNXIA_MIRRORS` 指定。

2. **检查代理设置**：如果 NAS 配置了代理，在 **Docker → 镜像仓库 → 设置 → 代理设置** 中确认代理能正常访问 Docker Hub；如果没有代理但网络出口受限，建议先配置加速器。

3. **手动导入镜像（离线方案）**：在能联网的电脑上执行 `docker save redroid/redroid:12.0.0-latest -o redroid.tar`，将 tar 文件传到 NAS 后执行 `docker load -i redroid.tar`，再重新安装。

> 安装预检查会在拉取镜像前检测网络，失败时中止安装且**不会删除已有数据**，修复网络后直接重试即可。

### Q: 安装 GMS 后控制台反复连接/离线，过一会儿才正常，是怎么回事？

A: 这是正常现象，不是 bug。

**原因：** GMS 安装完成后会重启 redroid 容器，容器重启过程中系统需要重新初始化 GMS 核心组件（GmsCore、GoogleServicesFramework、Play商店等），这些组件会在后台进行：
- 首次启动的 dex 优化（dex2oat）
- Google 服务框架注册和权限初始化
- Play 商店的应用列表同步
- 网络连接和 Google 服务器握手（国内网络下可能超时重试）

这个过程通常持续 **数分钟至十余分钟**，期间面板会显示"正在连接"或反复离线重连，属于正常现象。

**建议：**
- 安装 GMS 后耐心等待 3 分钟，不要频繁刷新或重启容器
- 如果 5 分钟后仍无法连接，查看容器日志：`docker logs yunxia-redroid --tail 50`
- 国内网络下 Google 服务器连接超时属正常，不影响本地应用运行，仅影响 Play 商店登录和云同步

### Q: GMS 安装完成后，GMS 镜像可以删除吗？

A: 可以。GMS 镜像（`ghcr.io/lin1740/androidemu-gms:x86_64` 或 `arm64`，约 700MB）仅在安装时用于提取 GMS 文件，安装完成后不再需要。

**自动清理（3.8.7+ 默认开启）：** 安装脚本在 GMS 安装成功后会自动删除 GMS 镜像，释放约 700MB 空间。

**手动删除：** 如果需要手动清理，执行：
```bash
docker rmi ghcr.io/lin1740/androidemu-gms:x86_64   # x86_64
docker rmi ghcr.io/lin1740/androidemu-gms:arm64    # arm64
```

> 注意：删除后如果将来需要重新安装 GMS（如卸载重装），会重新从镜像仓库拉取，约 700MB。

### Q: 终端执行 docker 命令报 `permission denied while trying to connect to the Docker daemon socket`

A: 当前用户不在 docker 组中，没有权限直接访问 Docker daemon。

**解决方法（任选一种）：**
1. **临时方案**：在所有 docker 命令前加 `sudo`，例如 `sudo docker ps`、`sudo docker exec yunxia-redroid ...`
2. **永久方案**：将用户加入 docker 组，重新登录后生效：
```bash
sudo usermod -aG docker <你的用户名>
```
> 注意：加入 docker 组后需要**退出终端重新登录**才能生效。

### Q: 如何设置多端分辨率并手动切换？

A: 安装向导中可分别填写**电脑端、手机端、平板端**的分辨率，容器默认以手机端分辨率启动；使用过程中可通过安装时生成的切换脚本手动切换（即时生效，无需重启容器）。

**1. 安装时设置（推荐）**

安装向导的分辨率步骤中分别填写三端分辨率（格式：宽×高，如 1920×1080）：

- **电脑端**：如 1920×1080（横屏）或 1280×720
- **手机端**：如 576×1280（默认竖屏）或 720×1440（9:18 全面屏）
- **平板端**：如 1200×2000（3:5）或 800×1280

留空则该端使用默认值（默认手机端 576×1280）；三端都不填则全部使用默认。

> 分辨率宽高会被自动向下对齐到 16 的倍数（H.264 宏块要求，避免浏览器硬解花屏），由 `scripts/resolution_guard.sh` 兜底，运行期手动 `wm size` 改动也会被纠正。

**2. 手动切换分辨率**

```bash
# 切换到电脑端分辨率
bash /vol1/@appcenter/yunxia/scripts/switch_resolution.sh pc

# 切换到手机端分辨率
bash /vol1/@appcenter/yunxia/scripts/switch_resolution.sh phone

# 切换到平板端分辨率
bash /vol1/@appcenter/yunxia/scripts/switch_resolution.sh tablet

# 直接指定自定义分辨率
bash /vol1/@appcenter/yunxia/scripts/switch_resolution.sh 1080x1920
```

切换通过 `adb shell wm size` 实现，**即时生效**，不需要重启容器或重新连接。

**3. 查看当前配置**

```bash
cat /var/apps/yunxia/var/resolution.conf
```

**4. 永久修改默认分辨率（修改 compose）**

如果需要修改容器启动时的默认分辨率（重启后生效），编辑 compose 文件：

```bash
nano /vol1/@appcenter/yunxia/docker/docker-compose.yaml
```

找到 `redroid` 服务的 `command` 部分，修改：

```yaml
- androidboot.redroid_width=576
- androidboot.redroid_height=1280
```

然后重启容器：

```bash
cd /vol1/@appcenter/yunxia/docker
docker compose up -d --force-recreate redroid
```

> **注意**：
> - 容器同一时间只能使用一个分辨率，切换后所有连接的客户端都会看到新分辨率
> - 动态切换不丢失容器内数据和已安装应用
> - 分辨率比例与设备屏幕一致时，可实现沉浸式真全屏（无黑边）
> - 1080p 及以上分辨率对 NAS 性能要求较高，低配设备建议 720p 系列

### Q: 容器卡顿、无法点击或移动、一动不动

A: 打开云匣控制台，如果上游服务暂时不可用，会自动显示友好状态页（含健康状态）；「设备与功能」页也可以重建 redroid 容器（保留已装应用与账号），「设置 → 投屏与连接 → 连接诊断」可运行连接诊断。

**通用排查步骤：**
1. 先关闭软件页面（或网页），重新打开后再尝试点击/移动
2. 若仍无效，在飞牛应用中心的软件详情页点击「停用」，停用后再「启用」
3. 如果只有单个容器出现卡顿，可在 Docker 中找到对应容器点击「重启」即可
4. 手动检查健康状态（逐条执行）：

   查看容器是否在运行：
   ```bash
   docker ps --filter name=yunxia
   ```

   查看 AOSP 是否启动完成：
   ```bash
   docker exec yunxia-redroid getprop sys.boot_completed
   ```

   查看是否被OOM杀死：
   ```bash
   docker inspect -f '{{.State.OOMKilled}}' yunxia-redroid
   ```
5. 若以上方法均无效，请将软件卡顿的截图或录屏，以及 Docker 容器中复制的日志打包为文本文档，通过下方反馈渠道任选一项进行反馈

### Q: redroid 容器内存很低（<300MB）、设备一直不在线

A: 正常 AOSP 12 启动后内存应在 300MB 以上（单个 redroid 容器内的系统占用，不含宿主其他服务）。若容器在运行但内存只有 100-200MB，说明 AOSP 系统未完成启动（`boot_completed != 1`），agent 无法部署，设备会一直不在线。按以下步骤排查：

> ⚠️ **先看自动诊断，不要用 `docker logs` 排查**：本应用为省性能关闭了串口控制台（`androidboot.console=0`），因此 **`docker logs yunxia-redroid` 恒为空是正常的**（实测 0 字节、0 行），`docker logs | grep error` 只会一片空白——这不是故障，也不是"没有日志"。真实启动日志只存在于容器内 logcat。
> **内置「开机守护」**（`scripts/boot_guard.sh`）：持续巡检 boot 状态，把诊断（含真实 logcat 证据）写入 `/var/apps/yunxia/var/boot_diag.status`；**并在有明确 GPU/DRM 崩溃证据时自动回退软件渲染并重建容器**（一次性），通常无需人工干预。
> **GPU 检测**：安装时读取 `/sys/class/drm/card*/device/uevent` 的 `DRIVER`，识别到虚拟显卡（`vmwgfx` / `virtio_gpu` / `bochs` / `simpledrm` / `qxl` / `cirrus` / `vboxvideo` 等）或占位节点时**直接预置软件渲染**，不再进入 GPU 直通；开机守护在 90 秒内发现 `surfaceflinger` 反复重启也会提前回退。旧版本残留的「已回退」标记现在会与当前渲染模式做一致性校验，不会再挡死自愈。
> **画面服务重建策略**：看护发现画面端口（默认 18445）未监听时不会立刻重建，而是要求「端口持续不通满 90 秒」并且期间没有命中「用户停用」「redroid 容器刚重建（120 秒内）」这两类信号，才执行重建。这样做的原因是飞牛停用会先停画面服务、后停 redroid 容器，停用全过程最长可达一分钟：若在窗口内重建，用户会看到「点了停用、面板却还能打开」。代价是真实故障的自愈时间最长约 1.5 分钟（正常情况下画面容器自身的重启策略会在几秒内恢复，看护只是兜底）。
> **端口与日志归属**：画面端口以 `/var/apps/yunxia/var/ports.conf` 的实际值为准，自定义端口后 AOSP 侧巡检同样按该值判断；`docker/.env` 与 `var/*.log` 在安装、升级收尾统一交还应用用户，保证后台守护（以应用用户运行）能继续读写。

**1. 确认启动状态：**
```bash
docker exec yunxia-redroid getprop sys.boot_completed
```
- 返回 `1` → 已启动，跳到第3步
- 返回空或 `0` → 未启动，继续第2步

**2. 查看诊断文件（真实日志在这里，不在 docker logs）：**
```bash
cat /var/apps/yunxia/var/boot_diag.status         # 守护自动写的诊断
bash /var/apps/yunxia/scripts/boot_guard.sh once  # 立刻再诊断一次
bash /var/apps/yunxia/scripts/boot_guard.sh status
```

| 诊断结论 / 关键词 | 原因 | 修复方法 |
|------------------|------|---------|
| `privileged=false` | 容器丢了特权（AOSP 无法初始化） | 应用中心「停用 → 启用」重建容器；仍不行请反馈 |
| logcat 里有 `binder` 报错、`container_binder` 为空 | 内核 binder 不可用 | 应用中心安装并启用依赖应用 `binder_linux`，再 `docker restart yunxia-redroid` |
| `logcat_gpu_drm_hits` 很大 / `EGLConfig` / `Failed to open /dev/dri` | GPU 直通在容器内失败 | 守护会自动回退软件渲染并重建；也可执行下方 GPU 修复命令 |
| `out of memory`、`lowmemory` | 内存不足 | 关闭其他应用，至少保留 2GB 可用内存 |
| `zygote` 反复重启 | 系统服务崩溃 | 删除数据卷重新初始化（会清空 redroid 数据）：`docker compose -p yunxia down && docker volume rm yunxia-data && docker compose -p yunxia up -d` |

> 反馈启动问题时请直接附上 `boot_diag.status` 的内容（它已包含容器状态、privileged/设备、binder、GPU 命中数与 logcat 关键行），无需再手工收集。

**3. GPU 修复命令（画面异常或 SurfaceFlinger 崩溃时用，按顺序执行）：**

第 1 步：修复 GPU 设备权限
```bash
docker exec -u 0 yunxia-redroid chmod 666 /dev/dri/card0 /dev/dri/renderD128
```

第 2 步：重启画面服务
```bash
docker exec -u 0 yunxia-redroid sh -c 'setprop ctl.restart surfaceflinger'
```

第 3 步：等待 60 秒让服务重启完成
```bash
sleep 60
```

第 4 步：确认 AOSP 启动完成
```bash
docker exec yunxia-redroid getprop sys.boot_completed
```

**4. fncast 未启动 / 设备一直离线（按顺序执行）：**

```bash
sh /vol1/@appcenter/yunxia/scripts/fncast_daemon.sh status
sh /vol1/@appcenter/yunxia/scripts/fncast_daemon.sh start
curl -s http://127.0.0.1:18445/health
tail -30 /vol1/@appdata/yunxia/fncast.log
```

画面服务由 fncast 直接通过 scrcpy 连接容器，`health` 返回 `ok` 即正常；不再需要注入任何第三方 agent。若 `status` 显示 stopped 但进程实际存在，会按进程名补写 pid，不会重复启动。

### Q: redroid 容器启动很慢（超过5分钟）、内存波动大、系统不稳定

A: 早期版本 lmkd（低内存杀手）阈值过低，启动期会频繁杀空进程、系统服务反复重启，导致启动慢、设备长时间不在线。当前版本已将 lmkd 阈值调高到 512/768/1024/1280/2048/3072MB，dex2oat 首次启动用 verify-only 模式加快启动，启动后自动提升关键进程优先级。

若仍有问题，请检查：
1. 宿主可用内存是否 ≥2GB（`free -h`）
2. 是否有其他应用占用大量内存（如飞牛照片、下载等）
3. 容器日志是否有 OOM 或崩溃（`docker logs yunxia-redroid --tail 50`）

### Q: 投屏连接失败、黑屏或一直转圈

A: 投屏默认走 WebSocket（TCP）通道，不依赖 STUN/TURN。按顺序检查：

1. 设备是否已连接：面板显示「已连接」还是停在「连接中」
2. 容器是否 boot 完成：`docker exec yunxia-redroid getprop sys.boot_completed`
3. 画面服务是否在跑：`sh /vol1/@appcenter/yunxia/scripts/fncast_daemon.sh status`
4. 本机健康检查：`curl -s http://127.0.0.1:18445/health`，确认 `video`/`audio` 字段
5. 看日志：`tail -40 /vol1/@appdata/yunxia/fncast.log` 与 `avd.log`
6. 如手动切到了 WebRTC / WebTransport：在「更多操作 → 投屏通道」切回 WebSocket 验证。WebRTC 在外网需要 STUN/TURN 且 UDP 可达；WebTransport 需要 HTTPS 安全上下文且 UDP 18446 可达

### Q: 没有声音 / 声音很小

A: 回传的是**AOSP 系统播放声音**（`audio_source=output`，Opus），不含麦克风。按顺序检查：

1. 连接设置里确认音频开关已打开
2. 同时检查容器内媒体音量与浏览器/系统音量（最终音量是两者相乘）
3. 容器内 Opus 编码器是否正常：`python3 /vol1/@appcenter/yunxia/server/audio_fix.py status`（守护每 30 秒巡检，Codec2 未启用会自动补）
4. 看 `audio_fix.log` / `fncast.log` 是否有 `opus` 初始化失败

技术说明：通过 `debug.stagefright.ccodec=1` 启用 Codec2 软件编码器，使 redroid 自带的 `c2.android.opus.encoder` 正常注册；音频与画面共用当前投屏通道。

### Q: 外网访问画面卡顿

A: 默认投屏通道 WebSocket 走 TCP，可经飞牛远程域名与反向代理直接使用，外网画质主要受 NAS 上行带宽影响；如改用 WebRTC，飞牛反向代理只透传 TCP，UDP 媒体需要内置或自备 TURN 中继并放行对应端口，否则会一直转圈。

### Q: 文件中心上传的 APK 怎么删除 / 安装失败怎么手动装？

A: 「文件」页上传的文件落在 redroid 容器 `/data/local/tmp`，不使用第三方投屏容器的下载目录，可直接管理：

```bash
# 查看已上传的 APK
docker exec yunxia-redroid ls -la /data/local/tmp/*.apk
# 删除单个文件
docker exec yunxia-redroid rm -f /data/local/tmp/你的应用.apk
# 手动安装
docker exec yunxia-redroid pm install -r /data/local/tmp/你的应用.apk
```

安装失败时先看 `pm install` 的报错：`INSTALL_FAILED_INVALID_APK` 多为包损坏，`INSTALL_FAILED_ABI_MISMATCH` 需换 64 位安装包，`INSTALL_FAILED_INSUFFICIENT_STORAGE` 清理容器空间。

### Q: 如何卸载

A: 在飞牛应用中心点击「卸载」，向导里可勾选**「删除数据」**：勾选后 redroid 数据卷、应用数据目录与容器会被彻底清除，卸载日志保留在 `/tmp/yunxia-uninstall.log` 便于事后排查；不勾选则保留 redroid 数据，下次重装继续使用。


### Q: 安装/更新中途取消后无法重新安装

A: 安装/更新中途取消会自动清理临时数据。若遇到残留导致无法重装，可手动清理：
第 1 步：清理临时文件
```bash
rm -rf /tmp/yunxia_*
```

第 2 步：删除残留容器
```bash
docker rm -f yunxia-redroid 2>/dev/null
```

### Q: 视频为什么不走硬件解码？播放器提示「硬解失败已切换软解」
硬解默认开启，不是刻意走软解：随包附带上游 H.264/HEVC/VP9 VA-API 解码组件，`hwenc_ctl.sh enable` 时按 `vainfo` 实际报告的解码入口决定是否登记。若缺 `daemon-hwdec`、`vainfo` 跑不起来（常见于包用户缺 `video`/`render` 组）或没有解码入口，就自动只保留编码链路、播放回退软解（主流核显 1080p 软解 40~60fps，抖音、飞牛影视正常使用）。投屏推流这一侧是硬件编码，尺寸超限、驱动不支持或宿主 DRI 节点不可访问时同样自动回退软编。

### Q: 重启容器或重启 NAS 后，开启音频连接失败 / 没声音
音频修复守护已处理容器重启后的锁竞争问题：守护会等待重试并在必要时无锁执行修复，容器重启后音频编码器自动恢复。如仍遇到，可手动执行 `bash /vol1/@appcenter/yunxia/scripts/audio_watchdog.sh fix` 立即修复。

### Q: 应用的 root 检测会命中吗？容器内是 root 吗？
容器内系统层以 root 运行（容器化 AOSP 的技术必需，仅限容器命名空间内），但会自动应用「新手机」去 root 画像：删除镜像自带 su、构建属性调整为 user/release-keys/非 debuggable（开机巡检自动执行、重启持久）。绝大多数应用的 root 检测（找 su 文件/Magisk 特征）不会命中；对安装的应用不提供 root；应用本体在宿主侧全部以专用账号运行，不申请宿主 root。

### Q: 支持哪些 AOSP 版本？GMS 支持哪些版本？
**安装向导提供「redroid 系统版本」选择，可选 AOSP 11～16，默认 AOSP 12**；升级时保留你已选的版本，不会被改回 12。镜像按 NAS 架构（amd64／arm64）自动匹配对应 redroid 镜像。

GMS 载体按「版本 + 架构」严格对应（tag 形如 `11-x86_64`），跨版本安装会被拒绝。实测结论：11／12／15 的 GMS 可正常安装；13／14 的载体与 15 同为 `product`／`system_ext` 布局，提取逻辑已支持；16 受宿主内核 ashmem 限制，容器本身可能起不来（与 GMS 无关）。

各版本差异与已知限制见「已知限制」：AOSP 11 镜像缺少 H.264 软编库，无硬编可用时投屏无画面。

### Q: 安装了新应用，为什么桌面上看不到？
开机巡检会自动补：每 60 秒对比已安装的第三方应用与桌面（Launcher3 `favorites`），发现有应用没上桌面就自动补一格（4×4 网格找空位，不改动已有布局）。所以面板或 ADB 装完应用后，最多 1 分钟图标就会出现在主屏。两种例外：一是桌面网格已经排满，脚本会停手并写日志（`/vol1/@appdata/yunxia/app_desktop.log`），腾出位置后下一轮自动补；二是启动器被系统回收、巡检刚好没赶上，等下一轮即可。仍看不到时可在桌面上滑打开应用抽屉，或长按抽屉里的图标手动固定到桌面。

### Q: GPU 加速支持哪些硬件？OpenGL/Vulkan 呢？

> 虚拟显卡（VMware SVGA / virtio-gpu / VirtualBox 等）及无真实 DRM 驱动的环境不再尝试 GPU 直通，安装阶段直接切换软件渲染（swiftshader，30fps 上限），分辨率与码率保持原生，避免 `surfaceflinger` 反复崩溃导致 AOSP 无法开机、面板长期 0 台在线。
OpenGL ES 渲染：主流 ARM SoC（Mali/Adreno/VideoCore）与 x86 AMD/Intel 均为硬件加速（实测 Mali Panfrost GLES 3.1、AMD radeonsi GLES 3.2）；x86 NVIDIA 装专有驱动时容器内无 DRI 节点，自动回退软件渲染。Vulkan：镜像内置 9 个厂商 HAL（intel/hasvk/radeon/nouveau/panfrost/freedreno/broadcom/virtio/lvp），现代硬件自动启用硬件 Vulkan（实测 Mali Panfrost 激活），旧设备回退软件 Vulkan。视频编解码见「硬件直通与硬件加速能力」章节（硬编硬解默认开启，按 vainfo 探测自动启用或回退）。

### 技术说明与开发踩坑

以下是开发过程中验证过的关键技术结论，供二次开发参考：

- **com.android.location.fused 不能禁用**：它是 LocationManagerService 的依赖项，禁用会导致 system_server 崩溃，AOSP 无法启动
- **androidboot.use_memfd=1 在 redroid 12 上不安全**：会导致 LocationManagerService 崩溃，init 杀掉 zygote，内存从 600-700MB 降到 400MB，容器无法启动
- **检测依赖应用应检测设备节点而非目录名**：应用中心显示名和实际目录名可能不一致，检测 `/dev/binder` 比检测 `/var/apps/binder_linux_driver` 更可靠
- **BusyBox su 会重置环境变量**：非 root 改造时不能用 su -c 内部 export 传递环境变量，应直接在 docker-compose environment 中设置
- **禁用蓝牙要用 pm disable 而非 svc disable**：svc disable 会被系统自动重启，pm disable 才能禁用
- **fnOS Docker 无宿主回环能力**：bridge 容器无法访问宿主局域网 IP，ADB 端口需要用 socat 转发
- **redroid AOSP 主容器必须 privileged**：上游官方要求，非特权方案实测无法开机，但仅作用于容器内部，应用本体不申请宿主 root
- **升级脚本必须健壮**：飞牛升级流程先执行旧版本 uninstall_init，任何命令失败或 stdout 输出都会导致「执行脚本出错且原因未知」，必须 set +e + 输出重定向 + 所有命令 || true
- **CRLF 行尾会导致 Linux 脚本报错**：所有 shell/Python 脚本必须使用 LF 行尾，否则会出现 `$'\r': command not found`
- **应用本体降权需注意进程间通信**：gateway.py 降权后 `is_mine(pid)` 只能检查当前用户进程，音频守护也必须降权到同一用户，否则会被反复拉起
- **redroid 容器不能强制 selinux=enforcing**：Docker 容器共享宿主机内核，容器内 SELinux 策略不完整，强制 enforcing 会拦截系统服务，导致容器崩溃、内存掉到 0B；保持默认 Disabled 是上游 redroid 的标准配置
- **redroid 容器不能 ro.secure=1/adb.secure=1**：会阻断 fncast 的 adb 连接与 scrcpy 通道，设备会一直不在线；保持默认 ro.secure=0 是 redroid 容器的标准配置
- **FPK 顶层 `scripts/` 目录飞牛不会部署**：实测该机器上 30+ 个应用的安装目录结构都是 `cmd/ config/ etc→ home→ ICON* LICENSE manifest meta→ target→ tmp→ var→ wizard/`，没有 `scripts/`。历史上我们放在 FPK 顶层 `scripts/` 的 Go 版统一守护与 supervisor **从未落地过**（cmd/main 每次启动只记一句「未找到脚本」），已把这些二进制移出包并清理启动入口；要发布可执行文件必须放进 `app/`（会随 `app.tgz` 落到 `${TRIM_APPDEST}/`）
- **OPUS 编码器靠 Codec2 启用**：redroid 镜像内 opus 库（/system/lib64/libcodec2_soft_opusenc.so）与 swcodec 的 c2.android.opus.encoder 均存在，但默认未启用 Codec2 软件编解码器；通过 setprop debug.stagefright.ccodec=1 + c2software=1 并重启 media 服务启用（无需再注入 OMX 别名，旧的 media_codecs_google_audio.xml 方案已弃用）
- **privileged 下 cap_drop 无效，seccomp 才是可用的收敛手段**：实测 `privileged: true` + `cap_drop` 时容器内 CapEff 仍是全量 `0x1ffffffffff`（Docker 记录 CapDrop 但不生效），因此无法用减能力的方式给 privileged 容器收窄权限；但 `security_opt: seccomp=<profile>` 在 privileged 下**会生效**（容器内 `Seccomp: 2`），即用此方式屏蔽内核模块加载/kexec/reboot/swap/改时间等调用
- **no-new-privileges 本应用未启用**：实测该选项会破坏 redroid 容器内进程权限（音视频编码异常），故未启用；提权防护改由“ADB 仅绑 127.0.0.1 + 收紧容器内 userdebug su + fncast 以包用户非特权运行 + redroid 容器自定义 seccomp 过滤”实现
- **keystore 修复必须容忍文件不存在**：`/data/misc/keystore/persistent.sqlite` 是 keystore2（AOSP 11+）的库；若按「属主不对=损坏」判，没有该文件的更早系统会被判损坏 → 每 60 秒删库重启容器 → 无限重启循环。现改为「文件不存在=不适用，跳过」
- **网关资源改写正则要容忍子目录**：上游前端资源从 `/assets/<name>.js` 换成 `/assets/js/chunk-*.js` 时，扁平正则会让 `?v=` 缓存戳失效（旧 chunk 被缓存）；现字符类含 `/`，是严格超集
- **`docker logs` 恒为空是设计结果，不是故障**：compose 设了 `androidboot.console=0`（为省性能关闭串口控制台），AOSP 启动日志只进**容器内 logcat**（实测 docker logs 0 字节、logcat 1.4 万行）。因此任何"grep docker logs 找启动错误"的检测都会永久失效——早期旧 watchdog 的 GPU 自动回退就是这么失效的（且回退后还重建错了容器）。启动问题请用 `bash scripts/boot_guard.sh once` 与 `var/boot_diag.status`
- **开机卡死要有持续守护，不能只靠一次性检查**：`fix_gpu_perms.sh` 只在安装流程跑一次，错过窗口（容器还没起 / 崩溃还没发生）就不再补救；现由 `boot_guard.sh` 持续巡检，判定依据是「boot 卡住超阈值 **且** logcat 有 GPU/DRM 证据」，两个条件同时满足才自动回退软件渲染并重建 **redroid** 容器（一次性标记防循环）
- **镜像版本必须单一可信源，禁止在多处写死**：`app/docker/runtime.conf` 是「用哪个 AOSP 版本 / 哪个 redroid 镜像」的唯一配置点（`ANDROID_VER` 支持 11~16，镜像名按 redroid 官方命名自动拼出）。所有脚本经 `scripts/rtconf.sh` 取值，`tune_compose.sh` 负责把配置写进 compose 的 `image:` 行；换版本只改这一个文件（`bash scripts/rtconf.sh show` 可查看当前生效值，`YUNXIA_ANDROID_VER=13` 之类的环境变量可临时覆盖）。fncast 随应用包提供，没有第三方画面服务镜像 digest 需要锁定。
- **版本相关能力要按「能力探测」启停，而不是按版本号打补丁**：例如音频 Codec2 修复先判断平台是否使用 Codec2 框架（`ro.build.version.sdk >= 29` 或探测到 Codec2 库/属性），不适用时明确说明并跳过，而不是误报成"缺少 Opus 编码器库"；`su` 加固按候选路径探测（`/system/xbin/su`、`/system/bin/su`、`/sbin/su`）；houdini 下载地址按实际 AOSP 版本拼装。版本相关资产（GMS 载体包、houdini 各版本包）按版本分别提供：GMS 载体覆盖 AOSP 11～15，缺失时脚本会明确跳过而不是硬套

---

## 已知限制

> **关于独立 Docker 容器版**：本项目目前以飞牛应用中心 FPK 包形式发布，暂不提供独立 Docker Compose 部署方案。独立 Docker 容器版本计划在应用中心上架稳定后另行提供，敬请期待。

1. **音频**：OPUS 音频编码器（Codec2）默认开启，容器重启后由音频修复守护自动恢复。注意：音量大小与宿主系统实际音量匹配（容器内设100但宿主系统只设50，则按50输出）
7. **视频编码/解码**：**硬件编码与硬件解码默认开启**，按 `vainfo` 实际能力生效；驱动不支持、尺寸超限或宿主 DRI 节点不可访问时分别自动回退软编/软解。尺寸上限按驱动分档，不按厂商一刀切。硬编可在安装向导关闭，硬解用 `hwenc_ctl.sh decode off` 关闭。
2. **外网访问**：默认投屏通道为 WebSocket（TCP），可经飞牛反向代理直接使用；WebRTC 的 UDP 媒体无法直接穿过只透传 TCP 的反向代理，需要 TURN 中继（内置可配置 TURN，默认对外端口 3478、中继段 50000-50029；也可自备）；也可在「更多操作 → 投屏通道」切换 WebSocket / WebRTC / WebTransport
3. **飞牛 APP**：建议用手机浏览器直接打开，兼容性更好
4. **ARM 应用兼容性**：含反模拟器检测或复杂 JIT 的 ARM64 应用可能闪退（属翻译层能力边界）
5. **redroid 特权模式**：AOSP 主容器需要 privileged（redroid 上游官方要求，非特权方案实测无法开机），但仅作用于容器内部，应用本体不申请宿主 root
6. **投屏授权**：投屏服务为 fncast，无第三方授权、无设备数量限制、无激活码
8. **局域网直连在 OVS 宿主上会被跳过**：宿主开启 OVS（虚拟机网络）时，向导里选了「开启局域网直连」也会被自动跳过，容器保持 NAT，只保留外网／端口映射通道；目前只在安装日志留一行记录，面板不会提示。详见「局域网直连与 OVS 说明」
9. **AOSP 11 可能无画面**：11 镜像的 `media_codecs.xml` 只有 `OMX.redroid.h264.encoder`，没有 H.264 软编库；硬编实例创建失败时没有任何可用编码器，投屏会一直无首帧。应用会明确判定「无可用编码器」并写入 `var/encoder.status`，但不会凭空造出编码器——建议改用 AOSP 12／13／14／15，或在硬编可用的机器上使用
10. **AOSP 12 及以上编码器为动态探测**：按容器内实际 `media_codecs.xml` 选编码器（redroid → google → c2 顺序），不再写死 `OMX.google.h264.encoder`；探测失败会顺延候选，全部失败才判失败
11. **ARM（aarch64）只有硬件编码、没有硬件解码**：包内提供 arm64 硬件编码产物（`daemon-arm64`），ARM 设备可使用硬件编码；但没有 arm64 硬解产物（硬解组件依赖 x86 专有指令），ARM 机器的视频解码全程走软解，帧率偏低属预期
12. **AOSP 16 依赖宿主内核 ashmem**：内核不提供 ashmem 时容器无法启动（zygote 崩溃），与镜像、GMS 无关
13. **文件中心权限**：文件类操作以带 `sdcard_rw`（1028）／`inet`（3003）组的 shell 身份执行，失败时回退 root；终端 `/api/exec` 仍保持 2000:2000 不变

---

## 问题、建议反馈链接和渠道

1. **发布者邮箱**：andforlin@foxmail.com
2. **建议、问题反馈问卷**：https://wj.qq.com/s2/28029808/2aab/
3. **交流、反馈和内测体验 QQ 群**：https://qm.qq.com/q/DF7nsBatFu
4. **源码与构建问题**：https://github.com/lin1740/fnos-android-emulator/issues

> 前三条渠道都会回复；GitHub Issues 适合代码、构建与兼容性问题。如果在反馈之后对处理结果不满意，或想为软件添砖加瓦，可以直接使用仓库源码修改，按飞牛官方打包教程打包后通过前三条渠道提交；发布者审计后会邀请你一起成为贡献者。具体详见官方网站：https://www.lin1740.de5.net/

---

## 对发布者和其他贡献者的支持
如果你觉得这个软件很好，或者对发布者本身感到满意的，通过官网主页：https://www.lin1740.de5.net/ ，点击"赞赏支持一下"进行扫对应的码即可完成赞赏，希望能多多赞赏支持一下，让发布者和其他贡献者得以继续维护软件，无论赞赏多少或者是不赞赏，都在此感谢；在支付的时候请在备注上标注赞赏，感谢。
或者给一个 star 支持一下项目也行。


---

## 开源许可和免责声明

### 许可适用范围

本仓库根目录的 Apache License 2.0 仅适用于由本项目原创并明确纳入该许可证的打包脚本、配置文件、适配代码和文档。它不改变、替代或覆盖任何第三方组件的许可证，也不授予对专有组件或 fncast 投屏服务源码的权利。

以下内容明确排除在本项目 Apache License 2.0 授权范围之外：

- fncast 投屏服务的服务端、采集端、控制逻辑、协议实现及其未公开源码；fncast 为本项目专有组件，仅随应用以编译形式提供，未经权利人书面许可不得复制、修改、反编译、再分发或用于其他产品。
- Google libndk_translation、GMS，Intel Houdini 等厂商专有组件；其权利归对应权利人所有，本项目许可证不对其授权。
- redroid、AOSP、Linux 内核、scrcpy、Pion WebRTC、Go 运行时、FFmpeg、redroid-hwenc 及其他第三方开源组件；这些组件始终适用各自上游许可证。
- 用户自行安装的 APK、插件、镜像、字体、媒体和其他内容。

### 第三方组件与许可

1. **redroid 与 redroid 容器**：redroid 主体采用 Apache License 2.0；redroid-modules 和 Linux 内核相关代码适用 GPL-2.0 或其对应上游许可证；AOSP 各模块分别适用 Apache-2.0、BSD、GPL、LGPL 等许可证。完整义务以实际使用版本随附的 LICENSE、NOTICE 和源码声明为准。
2. **scrcpy**：采用 Apache License 2.0。再分发时保留版权声明、许可证文本、NOTICE（如有）并标明修改。
3. **Pion WebRTC、Go 与 Go 模块**：分别采用 MIT、BSD、Apache-2.0 等宽松许可证。二进制闭源分发不免除保留版权、许可证和免责声明的义务；具体版本见安装包内的 THIRD_PARTY_NOTICES.md 与 licenses/INDEX.txt。
4. **redroid-hwenc、AOSP Codec2 系统库与 FFmpeg 接口**：redroid-hwenc 上游采用 Apache-2.0；随附的 AOSP 库及运行时调用的 FFmpeg 分别适用其自身许可证。若实际 FFmpeg 构建启用了 GPL 组件，则必须按照该 GPL 版本履行对应源码和再分发义务，不能仅按 LGPL 或本项目 Apache-2.0 处理。
5. **ARM 翻译组件**：Google libndk_translation 与 Intel Houdini 为专有组件，用于提高 x86 redroid 容器运行 ARM 应用的兼容性。它们不属于本项目开源部分，权利与使用限制归 Google、Intel 等对应权利人；本项目仅作兼容性集成与事实说明，不声称获得其商标、再许可或商业分发授权。用户使用、提取或再分发时应自行遵守权利人的条款。
6. **GMS（Google Mobile Services）**：安装向导默认选择“不安装”。只有用户主动选择安装并确认提示后，程序才会从独立载体提取并安装；FPK 本身不包含 GMS 二进制。GMS 属 Google 专有软件，不受本项目 Apache License 2.0 授权，使用者应遵守 Google 服务条款、隐私政策及所在地法律。公开可获取或由开源项目整理，不等于专有二进制获得了自由再分发授权。

### 开源义务说明

1. **强互惠许可证优先适用**：任何 GPL、AGPL、LGPL 以及具有类似源码公开、网络提供源码、可重新链接、文件级公开或修改公开义务的组件，均必须严格按照其具体版本和上游作者的许可证履行义务。相应组件及其依法覆盖的修改或衍生部分，不适用本项目本体的 Apache License 2.0，也不能通过本项目声明改成闭源。
2. **GPL / AGPL 类组件**：分发对应二进制或构成许可证所定义的传播、修改、链接或网络服务行为时，应提供完整且对应版本的源代码、构建脚本、修改记录和许可证文本，并给予接收者许可证规定的权利。是否触发以及覆盖范围以具体许可证版本和实际组合方式为准，不能仅以“单纯聚合”一句概括所有场景。
3. **LGPL 类组件**：除保留许可证和版权声明外，还应满足对应源代码、修改公开、反向工程调试许可及重新链接等要求；静态链接与动态链接的义务可能不同。
4. **MPL、EPL、CDDL 等文件级或弱互惠许可证**：至少应按对应许可证公开被覆盖文件及其修改，并保留通知、专利和源码获取要求。不同许可证之间是否兼容必须逐项判断。
5. **Apache-2.0、MIT、BSD、ISC、zlib 等宽松许可证**：允许在满足条件时用于闭源或商业发行，但必须保留上游版权、许可证、NOTICE、免责声明及修改说明；本项目不会把第三方版权声明改写为自己的版权。
6. **专有组件**：不因与开源项目一起分发、公开可下载或写入本说明而变成开源。本项目许可证不授予复制、修改、反编译、再许可或再分发权；需要授权的，应由使用者或发行者向权利人取得。
7. **选择性源码公开**：本项目原创的安装脚本、配置、合规修复及依法必须公开的第三方修改，按照各自标注的许可证公开；fncast 和其他明确标注为专有的原创组件不公开源码。任何依法必须公开的 GPL、AGPL、LGPL、MPL、EPL、CDDL 等组件或修改，不得被“选择性公开”条款排除。
8. **源码对应性**：公开源码必须与实际发布二进制和版本对应，并包含许可证要求的构建信息、补丁及获取方式。仓库中没有某项源码，不代表其开源义务被免除。

### 免责声明

1. 本项目是非官方第三方应用，与飞牛、redroid、Google、Intel、Genymobile、Pion、FFmpeg及其他上游组织不存在隶属、授权、合作或背书关系，除非另有书面说明。
2. 软件按“现状”（AS IS）提供。在法律允许的最大范围内，发布者不对适销性、特定用途适用性、不中断运行、无错误或不侵权作保证；但本声明不排除法律不得排除的责任。
3. 用户应在安装、升级、卸载、修改镜像、启用硬件加速、开放 ADB/投屏端口及安装第三方应用前自行备份重要数据，并评估容器共享宿主内核、特权模式和公网暴露风险。
4. 本应用默认不安装 GMS；用户主动安装 GMS、Houdini、第三方 APK、插件或镜像后产生的账号、隐私、兼容、授权与地区合规问题，由相应使用者依据权利人条款处理。
5. 第三方项目的功能、安全、维护状态和许可证可能变化。发行前应以实际发布版本的上游许可证、NOTICE、源码和构建配置为准；本说明发现遗漏或错误后将及时更正。
6. 本应用本体不以出售许可证、设备数量授权或激活码方式收费。赞赏属于自愿支持，不改变第三方许可证，也不产生专有组件授权。
7. 商标、项目名称和标识仅用于识别兼容组件，其权利归各自权利人所有。

### 其他说明

- 安装包中的第三方许可证索引以 THIRD_PARTY_NOTICES.md 和 licenses/INDEX.txt 为准；两者与实际二进制不一致时，应先停止发布并补齐。
- 对 GPL 或类 GPL 组件，不能仅标注许可证名称；发布者还应保存对应源码、构建配置、补丁、版本和可持续访问的源码获取地址。
- 对专有翻译层和 GMS，本说明用于披露权属与风险，不构成授权。若权利人要求停止使用或分发，应及时移除或切换到获得明确授权的替代方案。

## 致谢和导向链接

### 导向链接

1. redroid 容器项目链接：https://github.com/remote-android/redroid-doc
2. scrcpy 项目链接：https://github.com/Genymobile/scrcpy
3. 云匣项目与源码：https://github.com/lin1740/fnos-android-emulator
4. 云匣官方网站：https://www.lin1740.de5.net/

### 致谢

我们非常尊重每一位开源项目的作者：本项目按各组件的开源协议使用它们，并在应用内「关于与反馈 → 开放源代码许可」、随包许可文件与项目页面等各个渠道展示作者署名与许可信息。如任何权利人对署名方式、许可标注或使用方式有异议，请通过本 README 末尾的联系渠道告知，我们会第一时间核实并调整或停止相关使用。

- [redroid 项目] — AOSP in Docker
- [scrcpy] — 视频采集与低延迟控制通道
- [Pion WebRTC] — WebRTC 传输
- fncast — 本项目投屏服务
- 飞牛 fnOS 开发社区
- QQ 用户「还得你老汪」— 提供 ARM 实机设备，支持双平台真机测试与适配验证
