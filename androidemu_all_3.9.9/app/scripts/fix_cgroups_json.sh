#!/bin/bash
### fix_cgroups_json.sh — 把精简版 cgroups.json 真正写进容器的 overlay 可写层
###
### 为什么需要这个脚本（2026-11-18 实测定位）：
###   Android init 在 first stage 自己执行 `mount --bind /system/etc /etc`。
###   compose 里的 `cgroups.json:/system/etc/cgroups.json:ro` 是**单文件** bind，
###   只是 /system/etc 下的一个子挂载；目录 bind 不会把它带过去，于是 init 在
###   /etc 下看到的仍是 overlay 底层的镜像原版（877B，含 v1 memory 项）→ 内核打
###   `cgroup: Unknown subsys name 'memory'`（prio=3，console_loglevel=4 时会打宿主 tty）。
###   用 nsenter -t 1 -m 进 init 的 namespace 可直接证实两份文件不同。
###
### 做法：docker cp 写进容器 overlay 上层 → 重启一次容器让 init 重新读取。
###   写完后用 nsenter 校验 init 视角的 md5；同一容器 10 分钟内失败过就不再反复重启，
###   避免把人锁在重启循环里。
###
### 幂等：容器内已是目标内容时直接退出，不做任何重启。
set -u

APP_DIR="${TRIM_APPDEST:-/var/apps/androidemu/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/androidemu/var}"
C="${REDROID_NAME:-androidemu-android}"
SRC="$APP_DIR/docker/cgroups.json"
DST="/system/etc/cgroups.json"
STAMP="$VAR_DIR/.cgroups_injected"
LOG="$VAR_DIR/boot_guard.log"

log(){ echo "[$(date '+%F %T')] fix_cgroups: $*" >>"$LOG" 2>/dev/null || true; }

[ -f "$SRC" ] || exit 0
_id=$(docker inspect -f '{{.Id}}' "$C" 2>/dev/null) || exit 0
[ -n "$_id" ] || exit 0

_src_md5=$(md5sum "$SRC" 2>/dev/null | awk '{print $1}')
[ -n "$_src_md5" ] || exit 0

### 取 init 自己 namespace 里的真实内容（/proc/1/root 是 exec 的视图，会骗人）
init_md5(){
    docker exec -u 0 "$C" sh -c \
        "nsenter -t 1 -m -- md5sum $DST 2>/dev/null | awk '{print \$1}'" 2>/dev/null | tr -d '\r'
}
exec_md5(){
    docker exec -u 0 "$C" sh -c "md5sum $DST 2>/dev/null | awk '{print \$1}'" 2>/dev/null | tr -d '\r'
}

_cur=$(init_md5)
if [ "$_cur" = "$_src_md5" ]; then
    printf '%s' "$_id" > "$STAMP" 2>/dev/null || true
    exit 0
fi

### 冷却：同一容器 10 分钟内试过就跳过
if [ -f "$STAMP" ]; then
    _rec=$(cat "$STAMP" 2>/dev/null)
    _rid=${_rec%% *}
    _rat=${_rec##* }
    case "$_rat" in ''|*[!0-9]*) _rat=0 ;; esac
    if [ "$_rid" = "$_id" ] && [ $(( $(date +%s) - _rat )) -lt 600 ]; then
        exit 0
    fi
fi

log "容器内 init 视角 cgroups.json 与包内不一致（当前=${_cur:-未知} 期望=$_src_md5）→ 写入 overlay"
if ! docker cp "$SRC" "$C:$DST" >/dev/null 2>&1; then
    log "docker cp 失败（可能仍有 bind 挂着），本次放弃"
    echo "$_id $(date +%s)" > "$STAMP" 2>/dev/null || true
    exit 1
fi

_after=$(exec_md5)
if [ "$_after" != "$_src_md5" ]; then
    log "写入后容器内 md5 仍不符（${_after:-空}），放弃重启"
    echo "$_id $(date +%s)" > "$STAMP" 2>/dev/null || true
    exit 1
fi

### 3.9.9-r63：**不再主动重启容器**。
### 实测 2026-11-20 21:10：容器已经跑了 1 小时，巡检又判定不一致 → docker restart →
### 用户正好在 21:12 点连接，安卓还在启动（system_server 的 input 服务没注册完）→
### 前端直接弹「连接失败：No service published for: input」，keystore2 也在这次重启里
### 崩过（tombstone_05/06，SIGABRT 打不开 persistent.sqlite）。
### 而且这个写入在容器重启后会被 init 的 /system 挂载顶回镜像原版（21:10 又变回旧 md5），
### 所以「写+重启」这条路本身不可靠，重启的代价（打断用户连接）远大于收益
### （它只影响 dmesg 里 cgroup v1 memory 的提示，不影响任何功能）。
### 现在：只写 overlay，由**下一次自然重启**（安装/升级/用户重启）生效，绝不主动重启。
log "已写入容器 overlay（$SRC → $C:$DST），下次容器重启时由 init 读取（本次不重启，避免打断连接）"
printf '%s' "$_id" > "$STAMP" 2>/dev/null || true
exit 0
