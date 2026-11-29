# 第三方组件与分发说明

仓库根目录的 Apache-2.0 许可证继续保留。带独立许可证和版权声明的组件适用各自条款。

| 组件 | 在 3.9.9 安装包中的情况 |
| --- | --- |
| Go、Pion WebRTC、其他 Go 模块 | 投屏服务二进制使用这些代码。按构建版本附上许可证和现有专利声明。Pion WebRTC v4.2.29 使用 MIT。 |
| scrcpy 2.4 | 服务器二进制随包提供。上游采用 Apache-2.0，见 https://github.com/Genymobile/scrcpy/tree/v2.4 。 |
| redroid-hwenc | 包内包含代码和预编译文件。上游 v0.2.0 采用 Apache-2.0，见 https://github.com/fogelmanjg/redroid-hwenc 。随附的 Android 系统库和硬件解码程序的 FFmpeg 依赖仍需核对具体来源和构建。 |
| redroid 镜像 | 安装时下载。镜像内的 Android、内核和其他组件各自适用对应许可。 |
| Google ARM 翻译库、Intel Houdini、GMS | 3.9.9 包内实际有 Google 的 32 位 ARM 翻译库。Houdini 和 GMS 由安装脚本从外部来源下载。当前未确认这些专有文件的再分发授权。 |

许可证随包提供，表示保留上游的原始声明。专有组件需要核对单独的授权。公开发包前应核实翻译库的来源与许可，或准备移除这些文件的发行构建。

2026-11-29 实机核对发现，硬件解码程序动态链接宿主的 libavcodec.so.59 与 libavutil.so.57。这台 NAS 的库通过 `avcodec_license()` 和 `avutil_license()` 返回 GPL version 2 or later，构建配置含 `--enable-gpl`。因此该部署不能按纯 LGPL 构建描述。包内没有捆绑这些 FFmpeg 共享库，但硬解程序、修改源码及对应构建的许可适用范围和源码提供方式仍须单独核实。官方许可说明见 https://ffmpeg.org/legal.html 。编码专用 daemon 的依赖与硬解程序应分别核对。
