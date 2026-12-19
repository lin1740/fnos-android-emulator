#!/bin/bash
### rtconf.sh — 统一加载「运行时版本配置」（单一可信源）
###
### 目的：镜像名/版本号只在一处维护（app/docker/runtime.conf），其它脚本一律从这里取，
###       避免把版本写死在多处，换 AOSP 版本只改一个文件。
###
### 用法：
###   . /path/to/rtconf.sh   然后调用 rtconf_load        # 在脚本里（推荐）
###   bash rtconf.sh show                                # 打印当前生效值
###
### 查找顺序：$YUNXIA_RUNTIME_CONF → $TRIM_APPDEST/docker/runtime.conf →
###           与本脚本同级的 ../docker/runtime.conf
### 找不到配置文件时使用与 runtime.conf 相同的默认值（行为与历史一致）。

rtconf_file(){
    for _c in "${YUNXIA_RUNTIME_CONF:-}" \
              "${TRIM_APPDEST:-/var/apps/yunxia/target}/docker/runtime.conf" \
              "$(cd "$(dirname "${BASH_SOURCE[0]}")/../docker" 2>/dev/null && pwd)/runtime.conf"; do
        [ -n "${_c:-}" ] && [ -f "$_c" ] && { printf '%s' "$_c"; return 0; }
    done
    return 1
}

rtconf_load(){
    _rt_f="$(rtconf_file)" || _rt_f=""
    if [ -n "$_rt_f" ]; then
        # shellcheck disable=SC1090
        . "$_rt_f"
    else
        # 兜底默认（与 app/docker/runtime.conf 完全一致；配置文件缺失时行为不变）
        ANDROID_VER="${YUNXIA_ANDROID_VER:-12}"
        REDROID_REPO="${YUNXIA_REDROID_REPO:-redroid/redroid}"
        REDROID_TAG="${YUNXIA_REDROID_TAG:-${ANDROID_VER}.0.0-latest}"
        ACCEL_PREFIX="${YUNXIA_ACCEL_PREFIX:-docker.fnnas.com}"
        CACHE_PREFIX="${YUNXIA_CACHE_PREFIX:-yunxia-cache}"
        GMS_IMAGE_BASE="${GMS_IMAGE_BASE:-ghcr.io/lin1740/androidemu-gms}"
        CANON_REDROID="${ACCEL_PREFIX}/${REDROID_REPO}:${REDROID_TAG}"
        OFF_REDROID="${REDROID_REPO}:${REDROID_TAG}"
        CACHE_REDROID="${CACHE_PREFIX}/redroid:${ANDROID_VER}"
    fi
    ### 派生值兜底（配置文件若被裁剪掉派生段也不会空）
    : "${CANON_REDROID:=${ACCEL_PREFIX}/${REDROID_REPO}:${REDROID_TAG}}"
    : "${OFF_REDROID:=${REDROID_REPO}:${REDROID_TAG}}"
    : "${CACHE_REDROID:=${CACHE_PREFIX}/redroid:${ANDROID_VER}}"
    export ANDROID_VER REDROID_REPO REDROID_TAG ACCEL_PREFIX \
           CACHE_PREFIX GMS_IMAGE_BASE CANON_REDROID OFF_REDROID CACHE_REDROID
}

if [ "${BASH_SOURCE[0]:-$0}" = "$0" ]; then
    case "${1:-show}" in
        show|"")
            rtconf_load
            echo "配置来源       : $(rtconf_file || echo '（未找到 runtime.conf，使用内置默认）')"
            echo "ANDROID_VER    : $ANDROID_VER"
            echo "redroid 容器镜像   : $CANON_REDROID   （别名 $OFF_REDROID）"
            echo "升级缓存标签   : $CACHE_REDROID"
            echo "GMS 载体镜像   : $GMS_IMAGE_BASE"
            ;;
        *) echo "用法：$0 [show]"; exit 1 ;;
    esac
fi
