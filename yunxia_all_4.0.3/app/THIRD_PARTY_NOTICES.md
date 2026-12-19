# 第三方组件与分发说明（4.0.0）

仓库根目录的 Apache-2.0 许可证继续保留。带独立许可证和版权声明的组件适用各自条款。
许可证原文随包放在 `app/licenses/`，索引见 `app/licenses/INDEX.txt`。

## 一、随包分发的开源组件

| 组件 | 版本 | 许可证 | 在包内的形态 |
| --- | --- | --- | --- |
| Go 运行时与标准库 | 构建用 go1.24.x | BSD-3-Clause + PATENTS | 编译进 `fncast`、`fncastavd`、`virtkbd`、`yunxia-supervisor` 二进制 |
| Pion WebRTC 及子模块 | webrtc/v4 v4.2.29、ice/v4 v4.4.9、rtcp v1.2.20、rtp v1.10.6、srtp/v3 v3.1.3、dtls/v3 v3.1.16、sctp v1.12.1、sdp/v3 v3.0.20、stun/v4 v4.0.1、turn/v5 v5.1.3、transport/v5 v5.1.5、interceptor v0.1.51、datachannel v1.6.4、logging v0.2.4、mdns/v2 v2.2.2、randutil v0.1.0 | MIT | 编译进 `fncast` |
| github.com/google/uuid | v1.6.0 | BSD-3-Clause | 编译进 `fncast` |
| golang.org/x/net、crypto、sys、time | v0.50.0、v0.48.0、v0.41.0、v0.14.0 | BSD-3-Clause + PATENTS | 编译进 `fncast` |
| github.com/wlynxg/anet | v0.0.5 | MIT | 编译进 `fncast` |
| github.com/quic-go/quic-go、webtransport-go、qpack，github.com/dunglas/httpsfv | v0.59.0、v0.10.0、v0.6.0、v1.1.0 | MIT | 编译进 `fncast`（4.0.3 新增 WebTransport/HTTP3 第三投屏通道） |
| golang.org/x/text | v0.34.0 | BSD-3-Clause + PATENTS | 编译进 `fncast`（quic-go 依赖） |
| scrcpy | 5.1 | Apache-2.0（见 https://github.com/Genymobile/scrcpy/tree/v5.1） | `agent_binaries/scrcpy-server`，运行时推入容器为 `sc.jar` |
| redroid-hwenc | v0.4.0（含本项目 2 处补丁） | Apache-2.0（见 https://github.com/fogelmanjg/redroid-hwenc） | `app/hwenc/` 源码 + 编码/解码 daemon 二进制 |
| adb、Android libbase/libcutils/liblog、BoringSSL | Debian bookworm：adb/AOSP 库 1:29.0.6-28，android-libboringssl 13.0.0+r24-2 | adb 与 AOSP 库主要为 Apache-2.0；BoringSSL 适用 ISC/BSD/OpenSSL 等各自声明 | `server/adb-runtime-{amd64,arm64}/`，原始 Debian copyright 在同目录 `licenses/` |

4.0.0 新增的自研组件 `fncastavd`（采集）、`virtkbd`（内置键盘）、`yunxia-supervisor`（守护）只使用 Go 标准库，没有第三方依赖。

## 二、运行期下载、不随包分发的组件

| 组件 | 来源 | 说明 |
| --- | --- | --- |
| redroid 镜像 11.0.0 ~ 16.0.0 | docker.fnnas.com/redroid | 首次运行时拉取。镜像内 Android AOSP、内核等组件适用各自许可（多数 Apache-2.0，Linux 内核 GPL-2.0）。上游开发者：remote-android 组织（主要维护者 zhouziyang），文档 https://github.com/remote-android/redroid-doc |
| GMS 载体镜像 | `ghcr.io/lin1740/androidemu-gms:<版本>-<架构>` | 由 `install_gms.sh` 从 GHCR 拉取后解包写入容器。内含 Google Mobile Services、Play 商店等**专有**文件，再分发授权由使用者自行确认。 |
| Intel Houdini | 外部源 | 仅在启用 houdini 时下载，同样是**专有**组件。 |

## 三、需要单独核实的授权（重要）

1. **Google ndk_translation（nb32）**：4.0.0 起**已从安装包移除，不再随包分发**。该组件是 Google 专有的 ARM→x86 翻译层（27 文件 / 约 4.51MB），没有明确的再分发授权。安装包内不再包含它，改为由使用者按需自行获取，并通过 `scripts/fetch_nb32.sh` 安装到本地运行时目录（`<应用数据>/translation/nb32`）。**分发方不再承担该组件的再分发责任**；使用者自行获取后的使用仍受 Google 相应条款约束。缺少该组件时仅影响 32 位 ARM 应用，64 位与 x86/x86_64 应用不受影响。
2. **GMS 载体**：不在 FPK 内，但安装脚本会联网拉取并写入容器。分发 GMS 通常需要 Google 授权。
3. **硬件解码 daemon 的 FFmpeg 依赖**：该 daemon 动态链接宿主的 `libavcodec.so.59` 与 `libavutil.so.57`。本机 NAS 上的库通过 `avcodec_license()` / `avutil_license()` 返回 GPL version 2 or later，构建配置含 `--enable-gpl`，因此该部署不能按纯 LGPL 构建描述。包内没有捆绑这些 FFmpeg 共享库，但硬解程序、修改源码及对应构建的许可适用范围与源码提供方式仍须单独核实。官方说明见 https://ffmpeg.org/legal.html

## 四、变更记录

- 2026-12-12（4.0.0）：**版权与署名整顿**。应用更名为「云匣」，名称不再带系统平台字样与版本标识；「关于与反馈」开发者一栏改为上游 redroid 项目并链到 https://github.com/remote-android/redroid-doc，打包发布者单独标注；`LICENSE`、`app/LICENSE`、README 中英文、应用简介统一加入「尊重每一位开源作者、按协议使用、多渠道展示署名、有异议即联系」的表述；redroid 条目补开发者（remote-android / zhouziyang）与文档地址。

- 2026-12-10（4.0.0 晚·二）：**nb32 从安装包移除**（`app/translation/nb32/` 27 文件 / 4.51MB 不再随包），改为使用者自行获取 + `scripts/fetch_nb32.sh` 安装到运行时目录；`tune_compose.sh` 查找顺序改为「运行时缓存 → 包内（兼容自建包）」，两者皆无时只提示不阻断。同步修正 `LICENSE` 与 `translation/README.md` 中「安装包另带 32 位 ARM 翻译文件」的旧表述。
- 2026-12-10（4.0.0 晚）：补充修复（`/health` 增 `transport`/`rx_valid`、`/api/fps` 增 `measured`、APK 安装加内存预检）只用 Go 标准库，未引入任何新第三方依赖。同轮评估 `nvidia-vaapi-driver`：该项目仅以 NVDEC 为后端做**解码**、明确不支持编码，与本项目「scrcpy 出帧 → H.264 编码」链路不匹配，**不引入、不随包分发、不进清单**。
- 2026-12-10（4.0.0）：许可证目录补 `redroid-hwenc v0.4.0` 索引（原文件名误标 v0.2.0）；登记 4.0.0 自研组件无第三方依赖；复核 nb32 仍随包分发；复核硬解 daemon 仍链接 GPL 版 FFmpeg。
- 2026-11-29（3.9.9）：登记 adb/AOSP/BoringSSL 随包文件与 Debian copyright；登记 FFmpeg GPL 依赖。

- 4.0.3：新增 WebTransport（HTTP/3 QUIC）第三投屏通道，引入 quic-go v0.59.0、webtransport-go v0.10.0、qpack v0.6.0、httpsfv v1.1.0（MIT）与 x/text v0.34.0（BSD-3-Clause + PATENTS）；许可证原文与索引已随包补齐。
