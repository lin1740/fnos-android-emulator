#!/bin/bash
### cred_guard.sh — TURN 凭据一致性自愈（3.9.9-r59）
###
### 背景（2026-11-20 实测）：TURN 口令自 3.9.4 起改为安装时随机生成，但凭据在四处出现：
###   ① coturn 的 /etc/coturn/turnserver.conf 里 user=user:pass   ← 真正校验的一方
###   ② 容器 env TURN_PASSWORD / ICE_SERVERS
###   ③ 前端 index.html 注入的 credential（浏览器/桌面客户端强制套用）
###   ④ agent 启动参数 -ice-servers 里的口令（它会上报给信令，再分发给客户端）
### 任意一处用了别的口令（历史默认值 cloudphone_secure_password 最常出现），
### 客户端连 TURN 就 401 → 中继不通。同网能直连时看不出来，跨网/电脑版必失败。
###
### 本脚本每轮巡检做一次比对，**只修不改架构**：
###   · 前端注入不一致 → 就地重新注入（容器内 sed，不重建）
###   · agent 口令不一致 → 后台触发一次 agent 重部署（脚本自带锁与冷却）
###   · 容器 env 与 coturn 不一致 → 说明容器启动时没把口令传给 coturn，重建容器
### 全部带冷却标记，不会反复重建。
set -u

W="${ANDROID_WEBRTC_CONTAINER:-androidemu-webrtc}"
C="${CNAME:-androidemu-android}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/androidemu/var}"
APP_DIR="${TRIM_APPDEST:-/var/apps/androidemu/target}"
STATE="$VAR_DIR/.cred_guard"
mkdir -p "$STATE" 2>/dev/null || true

log() { echo "[$(date '+%F %T')] cred_guard: $*"; }

### 容器没跑就不管（其它自愈负责拉起）
docker inspect -f '{{.State.Running}}' "$W" 2>/dev/null | grep -q true || exit 0

CRED="$(docker exec "$W" sh -c 'grep -m1 "^user=" /etc/coturn/turnserver.conf 2>/dev/null' 2>/dev/null | sed 's/^user=//' | tr -d '\r\n ')"
[ -n "$CRED" ] || exit 0
CU="${CRED%%:*}"
CP="${CRED#*:}"
[ -n "$CP" ] || exit 0

### 口令只允许字母数字下划线，避免 sed/JS 注入
case "$CP" in
    *[!A-Za-z0-9_]*) log "coturn 口令含特殊字符，跳过自动修复（需人工确认）"; exit 0 ;;
esac

### ① 前端注入
IPW="$(docker exec "$W" sh -c 'grep -o "credential: \"[^\"]*\"" /app/assets/index.html 2>/dev/null | head -1' 2>/dev/null | sed 's/.*"\(.*\)"/\1/' | tr -d '\r\n')"
if [ -n "$IPW" ] && [ "$IPW" != "$CP" ]; then
    if docker exec "$W" sh -c "sed -i 's/credential: \"[^\"]*\"/credential: \"$CP\"/g' /app/assets/index.html" 2>/dev/null; then
        log "前端注入口令已纠正（与 coturn 对齐）"
    else
        log "前端注入口令纠正失败（index.html 不可写）"
    fi
fi

### ② agent 启动参数
APW="$(docker exec -u 0 "$C" sh -c 'for p in /proc/[0-9]*; do c=$(tr "\0" " " < $p/cmdline 2>/dev/null); case "$c" in *cloudphone-agent*) echo "$c"; break;; esac; done' 2>/dev/null \
        | grep -o 'cloudphone_user:[^@]*' | head -1 | cut -d: -f2 | tr -d '\r\n')"
if [ -n "$APW" ] && [ "$APW" != "$CP" ]; then
    _mark="$STATE/agent_redeploy_at"
    _last="$(cat "$_mark" 2>/dev/null || echo 0)"
    _now="$(date +%s)"
    if [ $((_now - _last)) -gt 600 ]; then
        echo "$_now" > "$_mark" 2>/dev/null || true
        log "agent 口令与 coturn 不一致 → 后台触发重部署（10 分钟冷却）"
        if [ -x "$APP_DIR/scripts/agent_autodeploy.sh" ]; then
            ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
              timeout 240 bash "$APP_DIR/scripts/agent_autodeploy.sh" --force >/dev/null 2>&1 & ) 2>/dev/null || true
        fi
    fi
fi

### ③ 容器 env 与 coturn 不一致（说明启动时没把口令交给 coturn）→ 重建，带 30 分钟冷却
EPW="$(docker exec "$W" sh -c 'printf %s "$TURN_PASSWORD"' 2>/dev/null | tr -d '\r\n')"
if [ -n "$EPW" ] && [ "$EPW" != "$CP" ]; then
    _mark="$STATE/recreate_at"
    _last="$(cat "$_mark" 2>/dev/null || echo 0)"
    _now="$(date +%s)"
    if [ $((_now - _last)) -gt 1800 ]; then
        echo "$_now" > "$_mark" 2>/dev/null || true
        log "容器 env 口令与 coturn 不一致 → 重建画面服务容器"
        if [ -f "${APP_DIR}/docker/docker-compose.yaml" ]; then
            ( cd "${APP_DIR}/docker" && timeout 180 docker compose -p androidemu up -d --force-recreate webrtc >/dev/null 2>&1 & ) 2>/dev/null || true
        fi
    fi
fi

exit 0
