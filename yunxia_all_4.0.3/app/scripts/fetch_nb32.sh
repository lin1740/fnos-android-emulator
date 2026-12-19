#!/bin/bash
### fetch_nb32.sh — 获取 32 位 ARM 翻译桥（nb32）到运行时缓存目录
###
### 为什么有这个脚本：
###   4.0.0 起 nb32（Google ndk_translation 的 32 位产物，27 文件 / 4.51MB）
###   **不再随安装包分发**。它是 Google 的专有组件，没有明确的再分发授权，
###   放在安装包里等于替使用者承担合规风险。需要跑 32 位 ARM 应用的用户
###   自行获取后放到本脚本的落盘目录即可。
###
### 用法：
###   fetch_nb32.sh <URL>             从 URL 下载（支持 .tar.gz / .tgz / .zip）
###   fetch_nb32.sh <本地文件路径>     从已有压缩包安装
###   fetch_nb32.sh --check           只看当前状态，不下载
###   fetch_nb32.sh --remove          清掉已缓存的 nb32
###
### 落盘位置：${TRIM_PKGVAR:-/var/apps/yunxia/var}/translation/nb32
### 生效方式：重新创建 redroid 容器（重启应用或点「重启设备」）
###
### 说明：64 位应用、x86/x86_64 应用完全不受影响；只有 32 位 ARM 应用依赖它。

set -u

case ":${PATH:-}:" in
    *:/usr/sbin:*) ;;
    *) export PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}:/usr/sbin:/sbin" ;;
esac

VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
DEST="$VAR_DIR/translation/nb32"
TMP="$(mktemp -d 2>/dev/null || echo "${TMPDIR:-/tmp}/nb32.$$")"
trap 'rm -rf "$TMP"' EXIT

say() { echo "[nb32] $*"; }

verify() {
    if [ -f "$DEST/lib/libndk_translation.so" ]; then
        say "校验通过：$DEST/lib/libndk_translation.so"
        say "文件数：$(find "$DEST" -type f 2>/dev/null | wc -l)"
        return 0
    fi
    say "校验失败：$DEST/lib/libndk_translation.so 不存在"
    return 1
}

case "${1:---check}" in
    --check)
        say "落盘目录：$DEST"
        if verify; then
            say "状态：已就绪（32 位 ARM 应用可用）"
        else
            say "状态：未安装（32 位 ARM 应用无法启动；64 位与 x86 应用不受影响）"
            say "安装方法：$0 <下载地址|本地压缩包路径>"
        fi
        exit 0 ;;
    --remove)
        if [ -d "$DEST" ]; then
            rm -rf "$DEST"
            say "已删除 $DEST（重启容器后 32 位 ARM 应用将不可用）"
        else
            say "目录不存在，无需删除"
        fi
        exit 0 ;;
esac

SRC="$1"
if [ -z "$SRC" ]; then
    say "缺少参数：需要下载地址或本地压缩包路径"
    exit 2
fi

mkdir -p "$VAR_DIR/translation" || { say "无法创建 $VAR_DIR/translation"; exit 3; }

case "$SRC" in
    http://*|https://*)
        say "下载：$SRC"
        if command -v curl >/dev/null 2>&1; then
            curl -fL --connect-timeout 15 --max-time 600 -o "$TMP/nb32.pkg" "$SRC" || { say "下载失败"; exit 4; }
        elif command -v wget >/dev/null 2>&1; then
            wget -O "$TMP/nb32.pkg" "$SRC" || { say "下载失败"; exit 4; }
        else
            say "宿主既没有 curl 也没有 wget，无法下载"
            exit 4
        fi
        PKG="$TMP/nb32.pkg" ;;
    *)
        [ -f "$SRC" ] || { say "本地文件不存在：$SRC"; exit 4; }
        PKG="$SRC" ;;
esac

say "解压到临时目录"
mkdir -p "$TMP/x"
case "$PKG" in
    *.zip)
        if command -v unzip >/dev/null 2>&1; then
            unzip -q "$PKG" -d "$TMP/x" || { say "解压失败"; exit 5; }
        else
            say "缺少 unzip，无法处理 zip"
            exit 5
        fi ;;
    *)
        tar -xzf "$PKG" -C "$TMP/x" 2>/dev/null || { say "解压失败（需要 .tar.gz/.tgz）"; exit 5; } ;;
esac

### 兼容两种包内结构：顶层直接是 lib/ bin/，或外面多套一层 nb32/
if [ -d "$TMP/x/nb32" ]; then
    SRCROOT="$TMP/x/nb32"
else
    SRCROOT="$TMP/x"
fi

if [ ! -f "$SRCROOT/lib/libndk_translation.so" ]; then
    say "包内容不符合预期：缺 lib/libndk_translation.so"
    find "$TMP/x" -maxdepth 2 -type d | head -10
    exit 6
fi

say "写入 $DEST"
rm -rf "$DEST"
mkdir -p "$DEST"
cp -a "$SRCROOT"/. "$DEST"/ || { say "复制失败"; exit 7; }

if verify; then
    say "完成。重启 redroid 容器后生效（应用内点「重启设备」，或执行 fncast_daemon.sh restart）"
    exit 0
fi
exit 8
