#!/bin/bash
### fix_frontend_timeout.sh — 把面板前端的「等待推流」超时从 10 秒放宽到 70 秒
###
### 背景（2026-11-19 实测定位）：
###   agent 的编码器在**画面静止**时几乎不产帧，只在每分钟的定时点输出一帧。
###   实测首帧耗时随连接时刻变化：05:08:53 连 → 05:09:00 出帧(7s)；
###   05:12:45 连 → 05:13:00(15s)；05:16:10 连 → 05:17:00(50s)。全部落在整分钟。
###   而前端 bundle 里写死 `const w=1e4`（10 秒）后弹
###   「等待设备推流超时：设备可能离线…」并置为 disconnected —— 于是即使服务端
###   20 秒后就把画面推过来了，用户看到的仍是「连接失败」。
###   实测证据：13:13 客户端已连上、首帧 16.3s 送达、右侧画面正常显示，
###   左侧卡片却仍是「正在连接」，正是这个 10 秒定时器造成的。
###
### 方案：只把这一个常量 1e4 改成 7e4（70 秒），其余逻辑一点不动 ——
###   70 秒覆盖「最坏等满一个整分钟 + 传输」，不会把真实故障藏起来
###   （真离线时 70 秒后照样报错，只是多等一会儿）。
### 幂等：已补丁则直接退出；同一容器 30 分钟内不重复处理。
### 调用方：boot_guard 巡检（健康分支）；容器运行时执行。
set +e
VAR_DIR="${TRIM_PKGVAR:-/var/apps/androidemu/var}"
mkdir -p "$VAR_DIR" 2>/dev/null || true

_ae_wpath(){ # $1=文件名，输出一个可写的路径
    local n="$1" fb="${TMPDIR:-/tmp}/androidemu_$(id -u)"
    if [ -d "$VAR_DIR" ] && [ -w "$VAR_DIR" ] && { [ ! -e "$VAR_DIR/$n" ] || [ -w "$VAR_DIR/$n" ]; }; then
        printf '%s\n' "$VAR_DIR/$n"
    else
        mkdir -p "$fb" 2>/dev/null
        printf '%s\n' "$fb/$n"
    fi
}
STAMP=$(_ae_wpath fe_timeout.stamp)
log(){ echo "[$(date '+%F %T')] fe_timeout: $*"; }

### 容器必须是运行中的画面服务；安卓容器停用时不碰（与 disable_update_popup 同一套判定）
C=""
for CAND in androidemu-webrtc cloudphone-webrtc; do
    [ "$(docker inspect -f '{{.State.Running}}' "$CAND" 2>/dev/null)" = "true" ] && { C="$CAND"; break; }
done
[ -z "$C" ] && exit 0
for _AC in androidemu-android cloudphone-android; do
    docker inspect "$_AC" >/dev/null 2>&1 || continue
    _ast=$(docker inspect -f '{{.State.Status}}' "$_AC" 2>/dev/null)
    case "$_ast" in
        exited|created|dead) exit 0 ;;
    esac
    break
done

_CID=$(docker inspect -f '{{.Id}}' "$C" 2>/dev/null | cut -c1-12)
if [ -f "$STAMP" ]; then
    read -r _scid _sts < "$STAMP" 2>/dev/null || true
    if [ "$_scid" = "$_CID" ]; then
        _age=$(( $(date +%s) - ${_sts:-0} ))
        [ "$_age" -lt 1800 ] && exit 0
    fi
fi

OLD='const w=1e4;'
NEW='const w=7e4;'

### 已经补过 → 记 stamp 走人
if docker exec "$C" sh -c "grep -q 'const w=7e4;' /app/assets/assets/index-*.js 2>/dev/null"; then
    echo "$_CID $(date +%s)" > "$STAMP" 2>/dev/null || true
    exit 0
fi

TARGETS=$(docker exec "$C" sh -c "grep -l 'const w=1e4;' /app/assets/assets/index-*.js 2>/dev/null")
[ -z "$TARGETS" ] && exit 0    # 该版本前端结构不同，不乱改

for T in $TARGETS; do
    docker exec "$C" sh -c "sed -i 's/const w=1e4;/const w=7e4;/g' '$T'" \
        || { log "补丁失败: $T"; exit 1; }
    log "已将推流等待超时 10s → 70s: $C:$T"
done

### 3.9.9-r67：有活跃投屏客户端时，绝不重启容器 —— 重启会直接掐断用户的画面。
### 补丁本身已 sed 写进 JS 文件（新连接的页面下次加载即生效），只需推迟重启。
_active_clients=0
for _AC2 in androidemu-android cloudphone-android; do
    [ "$(docker inspect -f '{{.State.Running}}' "$_AC2" 2>/dev/null)" = "true" ] || continue
    _n=$(docker exec "$_AC2" sh -c 'grep -ac "state: connected" /data/local/tmp/agent.log 2>/dev/null' 2>/dev/null | tr -d '\r\n ')
    _d=$(docker exec "$_AC2" sh -c 'grep -ac "state: disconnected\|state: closed\|state: failed" /data/local/tmp/agent.log 2>/dev/null' 2>/dev/null | tr -d '\r\n ')
    [ -n "$_n" ] && [ "$_n" -gt 0 ] && [ "${_n:-0}" -gt "${_d:-0}" ] && _active_clients=$((_active_clients+1))
done
if [ "$_active_clients" -gt 0 ]; then
    log "检测到活跃投屏客户端（$_active_clients），跳过重启以免掐断画面"
    exit 0
fi

log "重启容器使前端生效..."
echo "$_CID $(date +%s)" > "$STAMP" 2>/dev/null || true
docker restart "$C" >/dev/null 2>&1
for i in $(seq 1 12); do
    sleep 5
    ss -tln 2>/dev/null | grep -qE ":8443 " && { log "服务已恢复（$((i*5))s）"; break; }
done
exit 0
