# 翻译层目录

## 说明
本目录用于存放可选的ARM翻译层，支持在x86_64设备上运行ARM应用。

## ndk（默认）
容器内已内置Google libndk_translation，无需额外文件。
- 优点：稳定，redroid官方默认
- 缺点：不支持ARMv8.1+指令，部分新应用（如使用Go 1.16+的应用）可能SIGILL崩溃

## nb32（32 位 ARM 桥，4.0.0 起不再随包提供）

> **重要变更（2026-12-10）**：`nb32/` 已从安装包中移除。
> 它是 Google 专有的 `ndk_translation` 32 位产物，没有明确的再分发授权，
> 随包分发等于替使用者承担合规风险。需要跑 32 位 ARM 应用请自行获取后安装。

原本 `nb32/` 是从谷歌官方 `system-images;android-30;google_apis;x86_64` 抽出的完整 32 位翻译层
（27 文件，约 4.51MB）：
- `lib/libndk_translation.so` + `lib/libnative_bridge_vdso.so`
- `lib/libndk_translation_proxy_*.so` 共 22 个代理库（补齐 libc / libandroid_runtime / libmediandk /
  libicui18n / libicuuc / libvulkan 等，缺代理会让 32 位应用链接失败报 UnsatisfiedLinkError）
- `bin/app_process`、`bin/linker`（32 位 ARM 入口）

### 如何安装到本机

```bash
# 从下载地址安装（.tar.gz / .tgz / .zip）
bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh https://你的地址/nb32.tar.gz

# 或从本地压缩包安装
bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh /tmp/nb32.tar.gz

# 查看状态 / 移除
bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh --check
bash /vol1/@appcenter/yunxia/scripts/fetch_nb32.sh --remove
```

落盘位置：`/vol1/@appdata/yunxia/translation/nb32`，重启 redroid 容器后生效。

`scripts/tune_compose.sh` 的查找顺序：运行时缓存目录 → 包内 `translation/nb32`（兼容自建包）。
两者都没有时**只提示、不阻断启动**：64 位应用与 x86/x86_64 应用完全不受影响，
只有 32 位 ARM 应用起不来。

`YUNXIA_TRANSLATION=houdini` 时整块跳过（两套 32 位桥不能同时挂）。
只有 AOSP 11 镜像原生自带这套 32 位桥，12 及以上为借用，不保证。

## houdini（可选）
Intel libhoudini翻译层，对较新ARM指令支持更好。
- 优点：支持ARMv8.1+指令，兼容性更好
- 缺点：体积较大，可能不如ndk稳定

### 如何获取houdini
1. 从 AOSP-x86或BlissOS镜像中提取
2. 或从可信第三方来源下载
3. 将libhoudini.so及依赖库放入对应目录：
   - 64位库：houdini/lib64/
   - 32位库：houdini/lib/

### 如何启用
在飞牛应用中心的环境变量中设置：
YUNXIA_TRANSLATION=houdini

然后重启应用即可。
