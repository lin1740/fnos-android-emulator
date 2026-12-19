#!/bin/bash
### keep_awake.sh — 保持 AOSP 设备唤醒，防止长时间无操作自动息屏/休眠导致连接断开。
###
### 作用：
###   1. 设置屏幕超时为最大值（约24.8天），避免自动息屏
###   2. 设置充电时保持屏幕常亮（任何电源状态都保持）
###   3. 如屏幕已息屏则发送唤醒命令
###   4. 幂等：重复执行结果一致，可由守护进程定期调用
###
### 用法：
###   keep_awake.sh          # 执行一次保持唤醒设置
###   keep_awake.sh --check  # 仅检查当前状态，不修改
###
### 在 boot_completed 后调用，并由 boot_guard 定期兜底。

set -u
APP_DIR="${TRIM_APPDEST:-/var/apps/yunxia/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
LOG="$VAR_DIR/keep_awake.log"
C="yunxia-redroid"
### 3.9.9-r27：容器未运行时一律退出，绝不在「已停用」状态下把容器拉起来。
### 2026-11-15 21:11 实测：用户点「停用」→ 容器 exited → 本脚本的 docker exec 全部失败，
### 被判为「异常」→ 走修复路径 → docker restart，容器 1 秒后又被拉起，
### 用户看到「停用了但容器还在跑」。容器没在跑时，修容器内的问题没有意义。
_st=$(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null || echo none)
case "$_st" in
    exited|created|dead) exit 0 ;;
esac

mkdir -p "$VAR_DIR" 2>/dev/null || true

log() { echo "[$(date '+%F %T')] keep_awake: $*" >> "$LOG" 2>/dev/null || true; }

# 容器是否在运行（Docker 繁忙时最多等 5 秒，绝不无限卡住看护）
running() { [ "$(timeout 5 docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | tr -d '\r\n')" = "true" ]; }

# AOSP 是否启动完成
boot_done() { [ "$(timeout 5 docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" = "1" ]; }

# 2026-12-17：Android 14+ 的 settings/svc 由 app_process 启动，缺 BOOTCLASSPATH 会 SIGABRT，
# 导致常亮设置静默失败、屏幕一黑就「已连接 + fps 0 + 全黑」。从 zygote 环境提取后显式传入。
_APP_BP=""
_APP_DP=""
_ZP="$(timeout 5 docker exec -u 0 "$C" sh -c 'p=$(pidof zygote64); [ -n "$p" ] || p=$(pidof zygote); [ -n "$p" ] && strings /proc/$p/environ 2>/dev/null' 2>/dev/null | tr -d '\r' | grep '^BOOTCLASSPATH=' | head -n1 | cut -d= -f2-)"
_ZDP="$(timeout 5 docker exec -u 0 "$C" sh -c 'p=$(pidof zygote64); [ -n "$p" ] || p=$(pidof zygote); [ -n "$p" ] && strings /proc/$p/environ 2>/dev/null' 2>/dev/null | tr -d '\r' | grep '^DEX2OATBOOTCLASSPATH=' | head -n1 | cut -d= -f2-)"
[ -n "$_ZP" ] && _APP_BP="$_ZP"
[ -n "$_ZDP" ] && _APP_DP="$_ZDP"

# 在容器内执行命令（全部带超时 + zygote 启动类路径，兼容 AOSP 11~16）
exec_android() {
    if [ -n "$_APP_BP" ]; then
        timeout 8 docker exec -u 0 -e "BOOTCLASSPATH=$_APP_BP" -e "DEX2OATBOOTCLASSPATH=$_APP_DP" "$C" sh -c "$1" 2>/dev/null
    else
        timeout 8 docker exec -u 0 "$C" sh -c "$1" 2>/dev/null
    fi
}

### 检查模式
if [ "${1:-}" = "--check" ]; then
    if ! running; then echo "容器未运行"; exit 1; fi
    if ! boot_done; then echo "AOSP 尚未启动完成"; exit 1; fi
    TIMEOUT=$(exec_android 'settings get system screen_off_timeout' | tr -d '\r\n')
    STAYON=$(exec_android 'settings get global stay_on_while_plugged_in' | tr -d '\r\n')
    echo "屏幕超时: $TIMEOUT"
    echo "充电常亮: $STAYON"
    [ "$TIMEOUT" = "2147483647" ] && [ "$STAYON" = "7" ] && echo "状态: 已保持唤醒" || echo "状态: 未完全保持唤醒"
    exit 0
fi

### 执行模式
if ! running; then log "容器未运行，跳过"; exit 0; fi
if ! boot_done; then log "AOSP 尚未 boot_completed，跳过（守护会重试）"; exit 0; fi

# 1. 设置屏幕超时为最大值（约24.8天）
exec_android 'settings put system screen_off_timeout 2147483647'
log "屏幕超时已设为最大值 (2147483647ms)"

# 2. 设置充电时保持屏幕常亮（7=AC/USB/无线充电任何状态都保持）
exec_android 'settings put global stay_on_while_plugged_in 7'
log "充电常亮已开启 (stay_on_while_plugged_in=7)"

# 3. svc power stayon（双重保险）
exec_android 'svc power stayon true' 2>/dev/null
log "svc power stayon true 已执行"

# 4. 如屏幕已息屏则唤醒
exec_android 'input keyevent KEYCODE_WAKEUP' 2>/dev/null
log "屏幕唤醒命令已发送"

# 5. 【3.8.9 性能加强】修剪应用缓存（防国内 APP 缓存膨胀挤占内存）。
#    3.9.9-r32：本脚本由看护每 60 秒调用一次，原来每次都跑 trim ——
#    实测（2026-11-16 用户反馈「点一下没没多久像重启，内存从 3G 掉到 2G」）
#    等于每分钟清一次缓存：应用每次都要重新加载、内存曲线周期性跳水。
#    这里改为「每 6 小时最多一次」，保留防膨胀能力，去掉高频副作用。
_TRIM_MARK="$VAR_DIR/.trim_caches_at"
_now_ts=$(date +%s)
_last_ts=$(cat "$_TRIM_MARK" 2>/dev/null || echo 0)
case "$_last_ts" in ''|*[!0-9]*) _last_ts=0 ;; esac
if [ $(( _now_ts - _last_ts )) -ge 21600 ]; then
    exec_android 'pm trim-caches 1G' 2>/dev/null
    echo "$_now_ts" > "$_TRIM_MARK" 2>/dev/null || true
    log "应用缓存修剪已执行 (trim-caches 1G，每 6 小时一次)"
fi

log "保持唤醒设置完成"
exit 0
