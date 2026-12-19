#!/bin/bash
### ============================================================================
### system_guard.sh — system_server 崩溃循环自愈（2026-12-06）
###
### 用法：
###   bash system_guard.sh patrol     巡检（boot_guard 每轮调用，自带 120 秒节流）
###   bash system_guard.sh status     打印当前采样与封锁状态
###
### 背景（2026-12-06 实测，AOSP 11 容器）：
###   音频守护（audio_fix.py）每 30 秒执行 setprop ctl.restart media.swcodec / media，
###   system_server 持有的 MediaCodec 客户端（NDK MediaCodec_ 线程）访问已被销毁的
###   codec2 组件 → C2AllocatorIon 空指针 SIGSEGV → system_server 崩溃循环（约 10 秒一次）。
###   后果：input / activity / window / package 等系统服务全部消失
###   → scrcpy 无画面、控制注入失败（"No service published for: input"）、
###     文件中心 / 单应用投屏 / 终端全部异常，网关回落「状态页」。
###
###   A/B 决定性验证：
###     · 停止 media 重启后 120 秒 0 次新增崩溃，服务全部恢复；
###     · 仅开启 Codec2（ccodec=1）而不重启 media，同样 0 次崩溃且 Opus 正常可用
###       → Codec2 本身无罪，元凶是「反复重启 media」。
###
### 处置顺序：
###   1) 采样 logcat -b crash 里 ">>> system_server" 的条数；两个采样点之间
###      新增 >=3 次且间隔 <=600 秒 → 判定崩溃循环。
###   2) 立刻落 $VAR_DIR/codec2.blocked —— audio_fix.py 读到后不再重启 media、
###      不再启用 Codec2（打破死亡螺旋）。
###   3) 若容器当前 ccodec != 0 → 置 0（回 OMX 软件编码）并重启一次 media.swcodec。
###   4) 20 秒后复测：系统服务仍缺失（service check activity/input 报 not found）
###      → docker restart 一次容器（$VAR_DIR/.system_restarted 只做一次）。
###
### 开关：
###   YUNXIA_SYSTEM_GUARD=0   关闭本巡检
### ============================================================================
set +e

APP_DIR="${TRIM_APPDEST:-/vol1/@appcenter/yunxia}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
CT="${CNAME:-yunxia-redroid}"
LOG="$VAR_DIR/system_guard.log"
BLOCKED="$VAR_DIR/codec2.blocked"
STATE="$VAR_DIR/system_guard.state"
RESTART_MARK="$VAR_DIR/.system_restarted"
ENABLED="${YUNXIA_SYSTEM_GUARD:-1}"

log() {
    local m="[$(date '+%F %T')] $*"
    echo "$m"
    echo "$m" >>"$LOG" 2>/dev/null
}
### 防止日志无限增长
[ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 131072 ] \
    && tail -c 65536 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null

container_up() { timeout 10 docker exec "$CT" true >/dev/null 2>&1; }

crash_count() {
    local _c
    _c="$(timeout 25 docker exec "$CT" logcat -b crash -d 2>/dev/null \
        | grep -c '>>> system_server' 2>/dev/null)"
    case "${_c:-}" in ''|*[!0-9]*) return 1 ;; esac
    printf '%s\n' "$_c"
    return 0
}

### 系统服务是否齐全：activity 与 input 必须都在（缺任一即判定不健康）
services_ok() {
    local _o
    _o="$(timeout 15 docker exec "$CT" sh -c 'service check activity; service check input' 2>/dev/null)"
    case "$_o" in *"not found"*) return 1 ;; esac
    [ -n "$_o" ]
}

prop() { timeout 10 docker exec "$CT" getprop "$1" 2>/dev/null | tr -d '\r\n'; }

case "${1:-patrol}" in
patrol)
    [ "$ENABLED" = "0" ] && exit 0
    container_up || exit 0

    _now="$(date +%s)"
    _prev_ts="$(sed -n 's/^ts=//p' "$STATE" 2>/dev/null | head -n1)"
    _prev_cnt="$(sed -n 's/^cnt=//p' "$STATE" 2>/dev/null | head -n1)"
    case "${_prev_ts:-}" in ''|*[!0-9]*) _prev_ts=0 ;; esac
    case "${_prev_cnt:-}" in ''|*[!0-9]*) _prev_cnt=0 ;; esac

    ### 120 秒节流：logcat -b crash 在大缓冲下并不便宜
    if [ "$_prev_ts" -gt 0 ] && [ $((_now - _prev_ts)) -lt 120 ]; then
        exit 0
    fi

    _cnt="$(crash_count)" || exit 0
    printf 'ts=%s\ncnt=%s\n' "$_now" "$_cnt" >"$STATE" 2>/dev/null || true

    _delta=$((_cnt - _prev_cnt))
    if [ "$_prev_ts" -gt 0 ] && [ "$_delta" -ge 3 ] && [ $((_now - _prev_ts)) -le 600 ]; then
        log "检测到 system_server 崩溃循环（$((_now - _prev_ts))s 内新增 $_delta 次）"
        printf '%s\n' "$(date '+%F %T') system_server 崩溃循环（新增 $_delta 次/$((_now - _prev_ts))s）：已封锁 Codec2 与音频修复的 media 重启，回退 OMX 软件编码" \
            >"$BLOCKED" 2>/dev/null || true
        log "已写入 $BLOCKED（audio_fix.py 读到后不再重启 media、不再启用 Codec2）"

        _cc="$(prop debug.stagefright.ccodec)"
        if [ -n "$_cc" ] && [ "$_cc" != "0" ]; then
            log "容器 ccodec=$_cc → 置 0（回 OMX 软件编码），并重启一次 media.swcodec"
            docker exec "$CT" setprop debug.stagefright.ccodec 0 >/dev/null 2>&1 || true
            docker exec "$CT" setprop debug.stagefright.c2software 0 >/dev/null 2>&1 || true
            docker exec "$CT" setprop ctl.restart media.swcodec >/dev/null 2>&1 || true
        fi

        sleep 20
        if services_ok; then
            log "系统服务已恢复（activity/input found），不重启容器"
        elif [ -f "$RESTART_MARK" ]; then
            log "系统服务仍缺失，但本轮已重启过容器一次，不再重复（需应用中心手动处理）"
        else
            : >"$RESTART_MARK" 2>/dev/null || true
            log "系统服务仍缺失（activity/input not found），重启一次容器 $CT 恢复（只做一次）"
            docker restart -t 10 "$CT" >/dev/null 2>&1 || true
        fi
    fi
    exit 0
    ;;
status)
    echo "system_guard: $([ "$ENABLED" = "0" ] && echo 关闭 || echo 启用)"
    echo "崩溃采样: $(tr '\n' ' ' <"$STATE" 2>/dev/null || echo 无)"
    echo "Codec2 封锁: $([ -f "$BLOCKED" ] && cat "$BLOCKED" || echo 未封锁)"
    echo "已重启过容器: $([ -f "$RESTART_MARK" ] && echo 是 || echo 否)"
    if container_up; then
        echo "ccodec: $(prop debug.stagefright.ccodec)"
        services_ok && echo "系统服务: 正常" || echo "系统服务: 缺失（activity/input not found）"
    else
        echo "容器: 未运行"
    fi
    exit 0
    ;;
*)
    echo "用法：$0 {patrol|status}"
    exit 2
    ;;
esac
