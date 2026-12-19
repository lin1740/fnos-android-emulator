#!/bin/bash
### ============================================================================
### hwenc_guard.sh — 硬件视频编码安全闸（2026-12-06，D30）
###
### 用法：
###   bash hwenc_guard.sh hostcheck   宿主是否真有可用硬件编码器（0=可用 / 1=不可用，原因打到 stdout）
###   bash hwenc_guard.sh patrol      巡检：硬编处于启用/请求态时出现 system_server 崩循环
###                                   → 自动关闭硬编、删请求、落 hwenc.blocked（不再重试），
###                                     必要时重启一次容器把媒体栈拉回来（只做一次）
###
### 背景（测试总报告 2026-12-06 18:55，D30 / P0）：
###   没有可用硬件编码器的宿主（实测 AMD radeon）上，$VAR_DIR/hwenc.requested 仍被写入，
###   看护随后去启用硬编 → media.swcodec 崩 → app_process(CodecLooper) 崩 →
###   system_server / systemui 的 NDK MediaCodec_ 线程 SIGSEGV 崩循环（空跑 3 分钟崩 16 次）。
###   A/B 决定性验证：删掉 hwenc.requested 后 docker restart，system_server PID 连续 3 分钟
###   不变、崩溃计数 0。
###
###   hwenc_ctl.sh 的 detect() 只看 vainfo 有没有编码入口，AMD 传统 radeon 上会「通过」，
###   随后注入 + 重启媒体栈就把系统拖进崩循环。所以本脚本补两道闸：
###     1) hostcheck：写请求/启用之前先判定宿主能力，不可用就不写、不启用；
###     2) patrol   ：即使已经启用，一旦出现崩循环立即回退软编并自愈。
###
### 开关：
###   YUNXIA_HWENC_FORCE=1        跳过宿主能力判定，直接视为可用（仅用于排查/试验）
###   YUNXIA_HWENC_AUTORECOVER=0  关闭 patrol 的自动回退（只保留 hostcheck）
###
### 判定口径与 hwenc_ctl.sh detect() 的宿主部分保持一致，不引入新的探测方式；
### 不做「某类驱动一律不启用」的一刀切：只要 vainfo 报得出编码入口就允许启用，
### 真出问题由 patrol 的崩循环自愈兜底回退软编。
### ============================================================================
set +e

APP_DIR="${TRIM_APPDEST:-/vol1/@appcenter/yunxia}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
CT="${CNAME:-yunxia-redroid}"
RUN_USER="${TRIM_RUN_USERNAME:-docker-yunxia}"
LOG="$VAR_DIR/hwenc_guard.log"
BLOCKED="$VAR_DIR/hwenc.blocked"
STATE="$VAR_DIR/hwenc_guard.state"
RESTART_MARK="$VAR_DIR/.hwenc_restarted"
FORCE="${YUNXIA_HWENC_FORCE:-0}"
AUTORECOVER="${YUNXIA_HWENC_AUTORECOVER:-1}"

log() {
    local m="[$(date '+%F %T')] $*"
    echo "$m"
    echo "$m" >>"$LOG" 2>/dev/null
}
### 防止日志无限增长
[ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 131072 ] \
    && tail -c 65536 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null

### ---------------------------------------------------------------------------
### 宿主能力判定（不依赖容器是否已创建）
### ---------------------------------------------------------------------------
host_capable() {
    _WHY=""
    _ARCH="$(uname -m 2>/dev/null)"
    case "$_ARCH" in
        x86_64|aarch64|arm64) ;;
        *) _WHY="架构 $_ARCH 无预编译硬编产物（仅 x86_64 / arm64）"; return 1 ;;
    esac
    _SUF=""
    case "$_ARCH" in aarch64|arm64) _SUF="-arm64" ;; esac
    _BIN="$APP_DIR/hwenc/bin/daemon${_SUF}"
    ### 2026-12-15：包内曾以 644 发布，[ -x ] 直接判成「缺少二进制」→ 永久软编。
    ### 这里先补一次 +x（本进程用户对应用树有写权限，失败不影响判定）。
    [ -f "$_BIN" ] && [ ! -x "$_BIN" ] && chmod +x "$_BIN" 2>/dev/null
    [ -x "$_BIN" ] || { _WHY="缺少本架构硬编守护二进制：$_BIN"; return 1; }
    [ -d "$APP_DIR/hwenc/artifacts/android11-hidl" ] \
        || { _WHY="缺少组件产物目录 $APP_DIR/hwenc/artifacts/android11-hidl"; return 1; }

    if ! command -v vainfo >/dev/null 2>&1; then
        case "$(uname -m 2>/dev/null)" in
            aarch64|arm64) _WHY="ARM 架构不走 VA-API（无硬件编码入口属正常），按软件编码运行" ;;
            *) _WHY="宿主缺少 vainfo（libva-utils），无法判定 GPU 编码能力" ;;
        esac
        return 1
    fi

    ### GPU 节点与容器启动参数保持一致；取不到就退到第一个 renderD*
    _NODE="$(docker inspect -f '{{join .Config.Cmd " "}}' "$CT" 2>/dev/null \
        | sed -n 's/.*androidboot\.redroid_gpu_node=\([^ ]*\).*/\1/p' | head -n1)"
    if [ -z "$_NODE" ] || [ ! -e "$_NODE" ]; then
        _NODE=""
        for _n in /dev/dri/renderD*; do
            [ -e "$_n" ] && { _NODE="$_n"; break; }
        done
    fi
    [ -n "$_NODE" ] || { _WHY="宿主没有可用的 /dev/dri/renderD* 节点"; return 1; }

    _VA="$(vainfo --display drm --device "$_NODE" 2>/dev/null)"
    if [ -z "$_VA" ]; then
        _WHY="vainfo 执行失败（运行用户 $RUN_USER 可能不在 render/video 组，打不开 $_NODE）"
        return 1
    fi
    printf '%s\n' "$_VA" | grep -qE 'VAEntrypointEnc(Slice|Picture|SliceLP)' \
        || { _WHY="GPU 无 VA-API 硬件编码入口（只有解码）"; return 1; }

    ### Kaveri + radeon：与 hwenc_ctl.sh detect() 一致硬阻断（实测会挂起驱动）
    for _n in /sys/class/drm/renderD*/device; do
        [ -e "$_n" ] || continue
        _v="$(cat "$_n/vendor" 2>/dev/null)"
        _d="$(cat "$_n/device" 2>/dev/null)"
        _drv="$(basename "$(readlink -f "$_n/driver" 2>/dev/null)")"
        if [ "$_v" = "0x1002" ] && [ "$_d" = "0x1313" ] && [ "$_drv" = "radeon" ]; then
            _WHY="Kaveri 1002:1313 / radeon 编解码链路实测会挂起驱动"
            return 1
        fi
    done

    ### 不做「AMD 传统 radeon 一律不启用」的一刀切：有编码入口就允许启用，
    ### 真出问题由 patrol 的崩循环自愈回退软编（见文件头）。
    return 0
}

### 取容器内 system_server 崩溃计数（logcat -b crash 里 ">>> system_server" 的条数）
crash_count() {
    local _c
    _c="$(timeout 20 docker exec "$CT" logcat -b crash -d 2>/dev/null \
        | grep -c '>>> system_server' 2>/dev/null)"
    case "${_c:-}" in ''|*[!0-9]*) return 1 ;; esac
    printf '%s\n' "$_c"
    return 0
}

case "${1:-hostcheck}" in
hostcheck)
    if [ "$FORCE" = "1" ]; then
        echo "ok (forced)"
        exit 0
    fi
    if host_capable; then
        echo "ok"
        exit 0
    fi
    echo "unsupported: $_WHY"
    exit 1
    ;;
patrol)
    [ "$AUTORECOVER" = "0" ] && exit 0
    [ -f "$BLOCKED" ] && exit 0
    _st="$(cat "$VAR_DIR/hwenc.status" 2>/dev/null | tr -d '\r\n')"
    _req=0
    [ -f "$VAR_DIR/hwenc.requested" ] && _req=1
    ### 硬编既没启用也没有待处理请求时，与本脚本无关，直接退出（零开销）
    if [ "$_st" != "enabled" ] && [ "$_req" = "0" ]; then
        exit 0
    fi

    ### 120 秒节流：logcat -b crash 在大缓冲下并不便宜
    _now="$(date +%s)"
    _prev_ts="$(sed -n 's/^ts=//p' "$STATE" 2>/dev/null | head -n1)"
    _prev_cnt="$(sed -n 's/^cnt=//p' "$STATE" 2>/dev/null | head -n1)"
    case "${_prev_ts:-}" in ''|*[!0-9]*) _prev_ts=0 ;; esac
    case "${_prev_cnt:-}" in ''|*[!0-9]*) _prev_cnt=0 ;; esac
    if [ "$_prev_ts" -gt 0 ] && [ $((_now - _prev_ts)) -lt 120 ]; then
        exit 0
    fi
    _cnt="$(crash_count)" || exit 0
    printf 'ts=%s\ncnt=%s\n' "$_now" "$_cnt" >"$STATE" 2>/dev/null || true

    ### 判定：两个采样点之间新增 >=3 次 system_server 崩溃，且间隔不超过 10 分钟
    _delta=$((_cnt - _prev_cnt))
    if [ "$_prev_ts" -gt 0 ] && [ "$_delta" -ge 3 ] && [ $((_now - _prev_ts)) -le 600 ]; then
        log "检测到 system_server 崩循环（$((_now - _prev_ts))s 内新增 $_delta 次崩溃，硬编状态=$_st 请求=$_req）"
        log "自动关闭硬件编码并回退软件编码（D30 自愈）"
        TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
            bash "$APP_DIR/scripts/hwenc_ctl.sh" disable >>"$LOG" 2>&1 || true
        rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
        printf '%s\n' "$(date '+%F %T') 自动关闭硬编：system_server 崩循环（新增 $_delta 次/$((_now - _prev_ts))s）" \
            >"$BLOCKED" 2>/dev/null || true

        ### 关闭后仍继续崩 → 媒体栈已卡死，只有重启容器能恢复（只做一次）
        sleep 20
        _c2="$(crash_count)" || _c2="$_cnt"
        if [ "$_c2" -gt "$_cnt" ] && [ ! -f "$RESTART_MARK" ]; then
            : >"$RESTART_MARK" 2>/dev/null || true
            log "关闭硬编后 system_server 仍在崩溃（$_cnt → $_c2），重启一次容器 $CT 恢复（只做一次）"
            docker restart -t 10 "$CT" >/dev/null 2>&1 || true
        else
            log "关闭硬编后未观察到新的崩溃（$_cnt → $_c2），不重启容器"
        fi
    fi
    exit 0
    ;;
*)
    echo "用法：$0 {hostcheck|patrol}"
    exit 2
    ;;
esac
