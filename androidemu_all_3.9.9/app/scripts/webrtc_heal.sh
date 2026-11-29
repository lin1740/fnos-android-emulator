#!/bin/bash
### webrtc_heal.sh —— 画面服务（8443）不通时的定点自愈
###
### 为什么需要（2026-11-19 22:01 实测，用户看到「画面服务未响应」页）：
###   飞牛自带的 upnp_service 在开机时会占一个 UDP 端口（这次是 127.0.0.1:50016）。
###   webrtc 容器要映射整段 50000-50029/udp，只要撞上任意一个端口就整段绑定失败：
###     failed to bind host port for 0.0.0.0:50016: address already in use
###   容器停在 Created / Exited(128/255)，8443 拒连 → 面板显示「画面服务未响应」。
###   turn_ports.sh 早就有「换空闲段」的能力，但只在安装/升级时跑，开机撞车没人管。
###
### 这里做的事（只在 8443 不通时才动作，健康时是一次 ss 查询就退出）：
###   1. 跑 turn_ports.sh 做端口段预检（无冲突时它完全不动）
###   2. 端口段变了、或容器是 Created（配置过期）→ 重建 webrtc 容器
###   3. 容器活着只是端口不通 → 重启它
###   4. 最多等 24 秒确认恢复
###
### 安全边界：
###   * 用户点过「停用」（.app_disabled）→ 一律不动
###   * 容器刚起来不到 30 秒 → 让它自己起，不抢
###   * 只在 8443 不通时动手，绝不影响正在使用的会话
set -u

APP_DIR="${TRIM_APPDEST:-/var/apps/androidemu/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/androidemu/var}"
LOG="$VAR_DIR/boot_guard.log"
C="androidemu-webrtc"

log(){ echo "[$(date '+%F %T')] webrtc_heal: $*" >>"$LOG" 2>/dev/null || true; }

### 端口取 ports.conf 的实际值
_wp=8443
if [ -f "$VAR_DIR/ports.conf" ]; then
    _v=$(sed -n 's/^WEB_PORT=//p' "$VAR_DIR/ports.conf" 2>/dev/null | head -n1)
    case "$_v" in ''|*[!0-9]*) : ;; *) _wp="$_v" ;; esac
fi
port_ok(){ ss -tln 2>/dev/null | grep -q ":$_wp "; }

port_ok && exit 0
[ -f "$VAR_DIR/.app_disabled" ] && exit 0

### 容器刚创建/刚起来不久就让它自己起（compose up 的正常启动窗口）
_st=$(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null)
_cr=$(docker inspect -f '{{.Created}}' "$C" 2>/dev/null | sed 's/\.[0-9]*Z//; s/Z$//' | tr 'T' ' ')
_crats=$(date -d "$_cr" +%s 2>/dev/null || echo 0)
case "$_crats" in ''|*[!0-9]*) _crats=0 ;; esac
if [ "$_crats" -gt 0 ] && [ $(( $(date +%s) - _crats )) -lt 180 ]; then
    exit 0
fi
if [ "$_st" = "running" ]; then
    _sa=$(docker inspect -f '{{.State.StartedAt}}' "$C" 2>/dev/null | sed 's/\.[0-9]*Z//; s/Z$//' | tr 'T' ' ')
    _sats=$(date -d "$_sa" +%s 2>/dev/null || echo 0)
    case "$_sats" in ''|*[!0-9]*) _sats=0 ;; esac
    if [ "$_sats" -gt 0 ] && [ $(( $(date +%s) - _sats )) -lt 30 ]; then
        exit 0
    fi
fi

### 1) 端口段预检（只在冲突时换段）
_before=$(grep -E '^TURN_RELAY_(MIN|MAX)=' "$VAR_DIR/ports.conf" 2>/dev/null | tr '\n' ' ')
if [ -x "$APP_DIR/scripts/turn_ports.sh" ]; then
    TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/turn_ports.sh" >>"$LOG" 2>&1 || true
fi
_after=$(grep -E '^TURN_RELAY_(MIN|MAX)=' "$VAR_DIR/ports.conf" 2>/dev/null | tr '\n' ' ')
_changed=0
[ "$_before" != "$_after" ] && _changed=1

_st=$(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null)

if [ "$_st" = "running" ]; then
    log "8443 不通但容器在运行 → 重启 webrtc（端口段变更=${_changed}）"
    docker restart "$C" >/dev/null 2>&1 || true
elif [ "$_changed" = "1" ] || [ "$_st" = "created" ] || [ "$_st" = "" ]; then
    ### 端口段变了或容器是 Created（记着旧端口）→ 必须重建，docker start 用的是旧配置
    log "webrtc 状态=${_st:-不存在} 且端口段变更=${_changed} → 重建容器"
    docker rm -f "$C" >/dev/null 2>&1 || true
    ( cd "$APP_DIR/docker" 2>/dev/null && docker compose -p androidemu up -d webrtc ) >>"$LOG" 2>&1 || true
else
    log "webrtc 处于 ${_st} → 直接启动"
    docker start "$C" >/dev/null 2>&1 || \
        ( cd "$APP_DIR/docker" 2>/dev/null && docker compose -p androidemu up -d webrtc ) >>"$LOG" 2>&1 || true
fi

### 2) 等恢复（最多 24 秒）
_i=0
while [ "$_i" -lt 12 ]; do
    sleep 2
    _i=$((_i + 1))
    if port_ok; then
        log "已恢复：$_wp 在监听（等待 $((_i * 2))s）"
        exit 0
    fi
done

log "仍未恢复（$_wp 不通）→ 交给看护下一轮 / 用户手动重启投屏服务"
exit 1
