#!/bin/bash
### install_prepare.sh — 安装阶段一次性准备
###
### 4.0.3：把原本分散在 boot_guard 开机巡检里的「一次性、影响首帧/系统状态」任务
### 前移到安装阶段执行，避免安装结束、用户刚点开投屏时后台还在重启媒体栈/改系统。
###
### 这里只承接明确适合前移的任务：
###   1) cgroups.json 写入容器 overlay（幂等、不重启）
###   2) 容器内 GPU /dev/dri 放权与 GPU 权限自愈检查
###   3) harden_system（去 su / 新手机画像，AOSP 只读挂载时不会重启）
###   4) 硬件视频编码 enable（用户向导选择开启且宿主能力检测通过时）
###
### 明确不在这里跑：
###   - perf_probe.sh 会真实改分辨率/注入手势，脚本本身禁止后台自动运行，保持仅维护时手动；
###   - agent_* 脚本在当前代码库中不存在，不伪造调用；
###   - 常驻守护（音频、ADB、看护、存储权限守护等）仍由原有链路启动。
###
### 幂等与并发：flock 互斥，完成后写 .install_prepare.done（内容=容器 ID + 时间）。
### 等待超时/容器还没拉起来时写 .install_prepare.pending 后退出，由 boot_guard 兜底。

set -u

APP_DIR="${TRIM_APPDEST:-/var/apps/yunxia/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
C="${CNAME:-yunxia-redroid}"
RUN_USER="${TRIM_RUN_USERNAME:-docker-yunxia}"
WAIT_SECS=75
WAIT_BOOT_AFTER_HARDEN=45

while [ $# -gt 0 ]; do
    case "$1" in
        --wait) WAIT_SECS="${2:-75}"; shift 2 ;;
        *) shift ;;
    esac
done
case "$WAIT_SECS" in ''|*[!0-9]*) WAIT_SECS=75 ;; esac

### 以系统身份调用时，脚本内部先降权到包用户，避免日志/状态文件变成 root 属主。
if [ "$(id -u)" = "0" ] && command -v runuser >/dev/null 2>&1 && id "$RUN_USER" >/dev/null 2>&1; then
    exec runuser -u "$RUN_USER" -- env \
        TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" TRIM_RUN_USERNAME="$RUN_USER" \
        CNAME="$C" YUNXIA_INSTALL_HWENC="${YUNXIA_INSTALL_HWENC:-yes}" \
        bash "$0" "$@"
fi

mkdir -p "$VAR_DIR" 2>/dev/null || true
LOG="$VAR_DIR/install_prepare.log"
if ! { : >> "$LOG"; } 2>/dev/null; then
    LOG="${TMPDIR:-/tmp}/yunxia_install_prepare_$(id -u).log"
    mkdir -p "$(dirname "$LOG")" 2>/dev/null || true
fi
log() {
    local m="[$(date '+%F %T')] install_prepare: $*"
    echo "$m" >> "$LOG" 2>/dev/null || true
}
### 日志上限 128KB，避免反复重装累积
if [ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 131072 ]; then
    tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null || true
fi

DONE="$VAR_DIR/.install_prepare.done"
PENDING="$VAR_DIR/.install_prepare.pending"
LOCK="$VAR_DIR/.install_prepare.lock"

container_cid() {
    docker inspect -f '{{.Id}}' "$C" 2>/dev/null | tr -d '\r\n'
}
container_running() {
    [ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | tr -d '\r\n')" = "true" ]
}
booted() {
    [ "$(timeout 8 docker exec "$C" getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ')" = "1" ]
}
wait_boot() {
    local max="$1" i=0
    while [ "$i" -lt "$max" ]; do
        booted && return 0
        sleep 2
        i=$((i + 2))
    done
    return 1
}

### 已对当前容器完成过则直接返回（快速路径，避免重装恢复/重复调用）。
CID="$(container_cid)"
if [ -n "$CID" ] && [ -f "$DONE" ]; then
    read -r _done_cid _done_ts < "$DONE" 2>/dev/null || true
    if [ "${_done_cid:-}" = "$CID" ]; then
        exit 0
    fi
fi

### 互斥：同一时刻只允许一个安装准备实例；拿不到锁直接退出，由持有者完成。
if command -v flock >/dev/null 2>&1; then
    exec 8>"$LOCK" 2>/dev/null || true
    if ! flock -n 8 2>/dev/null; then
        log "已有安装准备实例在运行，跳过重复调用"
        exit 0
    fi
fi

### 再检查一次（防止等锁期间另一个实例刚完成）
CID="$(container_cid)"
if [ -n "$CID" ] && [ -f "$DONE" ]; then
    read -r _done_cid _done_ts < "$DONE" 2>/dev/null || true
    if [ "${_done_cid:-}" = "$CID" ]; then
        exit 0
    fi
fi

### 容器尚未创建：若镜像仍在后台拉取，不在这里空等；start_pull_bg 拉完后会再调用本脚本。
_waited=0
while ! container_running; do
    if ! docker inspect "$C" >/dev/null 2>&1; then
        _ppid="$(cat "$VAR_DIR/pull.pid" 2>/dev/null | tr -d '\r\n ')"
        case "$_ppid" in ''|*[!0-9]*) _ppid="" ;; esac
        if [ -n "$_ppid" ] && kill -0 "$_ppid" 2>/dev/null; then
            echo "$(date +%s)" > "$PENDING" 2>/dev/null || true
            log "容器尚未创建（镜像仍在后台拉取），退出等待拉取完成后执行"
            exit 0
        fi
    fi
    if [ "$_waited" -ge 25 ]; then
        echo "$(date +%s)" > "$PENDING" 2>/dev/null || true
        log "等待容器运行超时（${_waited}s），交由后台拉取/看护兜底"
        exit 0
    fi
    sleep 1
    _waited=$((_waited + 1))
done

CID="$(container_cid)"
[ -n "$CID" ] || { log "无法读取容器 ID，退出"; exit 0; }
rm -f "$PENDING" 2>/dev/null || true
log "开始安装阶段准备（容器 $CID，等待上限 ${WAIT_SECS}s）"

### 1) cgroups.json 写入 overlay：不需要等 boot_completed，幂等且不重启容器。
if [ -x "$APP_DIR/scripts/fix_cgroups_json.sh" ] || [ -f "$APP_DIR/scripts/fix_cgroups_json.sh" ]; then
    TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
        timeout -k 5 20 bash "$APP_DIR/scripts/fix_cgroups_json.sh" >>"$LOG" 2>&1 || true
fi

### 2) 等待 AOSP boot_completed（harden/hwenc 都要求系统已启动完成）。
if ! wait_boot "$WAIT_SECS"; then
    echo "$(date +%s)" > "$PENDING" 2>/dev/null || true
    log "等待 boot_completed 超过 ${WAIT_SECS}s，未执行的硬编/系统精简留给 boot_guard 兜底"
    ### 用户选硬编时保留请求，交给 boot_guard 在系统就绪后执行
    if [ "${YUNXIA_INSTALL_HWENC:-yes}" != "no" ] && [ ! -f "$VAR_DIR/hwenc.blocked" ] \
       && ! grep -q "^${CID}$" "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null; then
        echo yes > "$VAR_DIR/hwenc.requested" 2>/dev/null || true
    fi
    exit 0
fi

### 3) GPU 权限：启动时的 gpu_release 已在容器 running 后执行过；这里再幂等校验一次，
###    并跑一次 fix_gpu_perms（boot 已完成时它立即返回，不重启）。
if [ -f "$APP_DIR/scripts/gpu_release.sh" ]; then
    TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" CNAME="$C" timeout -k 5 15 bash "$APP_DIR/scripts/gpu_release.sh" --wait 5 >>"$LOG" 2>&1 || true
fi
if [ -f "$APP_DIR/scripts/fix_gpu_perms.sh" ]; then
    TRIM_PKGVAR="$VAR_DIR" TRIM_PKGDEST="$APP_DIR" TRIM_APPDEST="$APP_DIR" \
        CNAME="$C" timeout -k 5 20 bash "$APP_DIR/scripts/fix_gpu_perms.sh" >>"$LOG" 2>&1 || true
fi

### 4) 去调试特征 / 新手机画像（正常情况下只读系统分区，删 su + 写标记后快速返回）。
if [ -f "$APP_DIR/scripts/harden_system.sh" ]; then
    TRIM_PKGVAR="$VAR_DIR" TRIM_PKGDEST="$APP_DIR" TRIM_APPDEST="$APP_DIR" \
        YUNXIA_CONTAINER="$C" timeout -k 5 90 bash "$APP_DIR/scripts/harden_system.sh" >>"$LOG" 2>&1
    _hrc=$?
    if [ "$_hrc" -eq 124 ] || [ "$_hrc" -eq 137 ]; then
        log "harden_system 超时（${_hrc}），等待容器恢复后由看护兜底"
    fi
    ### 若 harden 走了可写属性 + 重启路径，等容器重新 boot 完成再做硬编
    if ! wait_boot "$WAIT_BOOT_AFTER_HARDEN"; then
        echo "$(date +%s)" > "$PENDING" 2>/dev/null || true
        log "harden_system 后容器尚未 boot 完成，硬编留给 boot_guard 兜底"
        if [ "${YUNXIA_INSTALL_HWENC:-yes}" != "no" ] && [ ! -f "$VAR_DIR/hwenc.blocked" ] \
           && ! grep -q "^${CID}$" "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null; then
            echo yes > "$VAR_DIR/hwenc.requested" 2>/dev/null || true
        fi
        exit 0
    fi
fi

### 5) 硬件视频编码：用户选开启 + 宿主能力通过时，在安装阶段直接 enable。
###    与 boot_guard 保持同一口径：每个容器只尝试一次，失败自动保持软件编码，
###    同时清掉 hwenc.requested 避免看护对同一容器反复重试把媒体栈拖崩。
_hw_sel="${YUNXIA_INSTALL_HWENC:-yes}"
if [ "$_hw_sel" = "no" ]; then
    rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
    echo "$CID" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
    log "用户未启用硬件视频编码，保持软件编码"
elif [ -f "$VAR_DIR/hwenc.blocked" ]; then
    rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
    echo "$CID" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
    log "硬编已被自动回退封锁（$(head -n1 "$VAR_DIR/hwenc.blocked" 2>/dev/null)），跳过启用"
else
    _hc_ok=1
    _hc_out=""
    if [ -f "$APP_DIR/scripts/hwenc_guard.sh" ]; then
        _hc_out="$(TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" CNAME="$C" \
            timeout 20 bash "$APP_DIR/scripts/hwenc_guard.sh" hostcheck 2>&1)"
        [ $? -eq 0 ] || _hc_ok=0
    fi
    if [ "$_hc_ok" != "1" ]; then
        rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
        log "宿主无可用硬件编码器（${_hc_out:-检测失败}），保持软件编码"
    else
        ### 当前容器若已记录过尝试则不再重复；否则现在执行 enable / repair
        _attempt="$(cat "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null | tr -d '\r\n')"
        if [ "$_attempt" = "$CID" ]; then
            rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
            log "当前容器已尝试过硬编启用，跳过重复执行"
        elif [ "$(cat "$VAR_DIR/hwenc.status" 2>/dev/null | tr -d '\r\n')" = "enabled" ]; then
            log "检测到已启用硬编状态，检查注入完整性（repair）"
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" TRIM_RUN_USERNAME="$RUN_USER" CNAME="$C" \
                timeout -k 5 75 bash "$APP_DIR/scripts/hwenc_ctl.sh" repair >>"$LOG" 2>&1
            _rc=$?
            if [ "$_rc" -eq 75 ]; then
                log "启用期间容器已被替换，留给新容器处理"
                exit 0
            fi
            echo "$CID" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
            date +%s > "$VAR_DIR/hwenc.last_run" 2>/dev/null || true
            rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
            [ "$_rc" -eq 0 ] && log "硬件视频编码 repair 完成" || log "硬件视频编码 repair 未成功（rc=${_rc}），保持软件编码"
        else
            log "在安装阶段启用硬件视频编码（容器已 boot 完成）"
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" TRIM_RUN_USERNAME="$RUN_USER" CNAME="$C" \
                timeout -k 5 75 bash "$APP_DIR/scripts/hwenc_ctl.sh" enable >>"$LOG" 2>&1
            _rc=$?
            if [ "$_rc" -eq 75 ]; then
                log "启用期间容器已被替换，留给新容器处理"
                exit 0
            fi
            echo "$CID" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
            date +%s > "$VAR_DIR/hwenc.last_run" 2>/dev/null || true
            rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
            if [ "$_rc" -eq 0 ]; then
                log "硬件视频编码已在安装阶段启用"
            else
                log "硬件视频编码启用未成功（rc=${_rc}，详见 hwenc.log），保持软件编码"
            fi
        fi
    fi
fi

### 完成标记：内容为「容器 ID + 完成时间」，boot_guard 用同容器短时跳过重复一次性任务。
echo "$CID $(date +%s)" > "$DONE" 2>/dev/null || true
rm -f "$PENDING" 2>/dev/null || true
log "安装阶段准备完成（容器 $CID）"
exit 0