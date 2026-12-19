#!/bin/bash
### 3.9.9-r2：飞牛看护进程 environ 实测无 PATH，补 /usr/sbin（runuser 所在目录），
### 保证本看护调用护栏 start 等降权分支时不因找不到 runuser 而失败。
case ":${PATH:-}:" in
    *:/usr/sbin:*) ;;
    *) export PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}:/usr/sbin:/sbin" ;;
esac

### boot_guard.sh — 开机卡死诊断与自愈守护（3.8.9 新增）
###
### 【它解决什么问题】（群友实测反馈：容器 Up，但 sys.boot_completed 永远为空）
###   ① compose 设了 androidboot.console=0（3.3.6 为减少性能损耗关闭串口控制台），
###      因此 AOSP 的启动日志**不会进入 `docker logs`**（实测 0 字节、0 行）。
###      用户按常规 `docker logs yunxia-redroid | grep error` 只能看到一片空白，
###      真实日志只在容器内 `logcat`——本守护把诊断写进 boot_diag.status，便于取证。
###   ② 原 webrtc_watchdog 里的「GPU 直通失败自动回退」grep 的正是 docker logs，
###      恒为空 → 该检测**永远不会触发**；且它回退后重建的是 webrtc 容器（改的却是
###      redroid 的 compose）→ 重建错了容器。本守护统一接管：用容器内 logcat 取证，
###      回退后重建 **redroid** 容器。
###   ③ fix_gpu_perms.sh 只在安装流程里跑一次，错过窗口（容器还没起/崩溃还没发生）
###      就不再补救；本守护持续巡检。
###
### 【自动动作的边界（保守设计）】
###   只有在「boot 卡住超过阈值」**且**「logcat 出现明确 GPU/DRM/EGL 崩溃证据」时才自动
###   回退软件渲染并重建容器；只命中其一则仅记录诊断、不改任何配置。
###   回退为一次性（标记文件），不会反复重建打断会话。
###
### 3.9.9：先切到根目录。守护是长驻进程，若它的工作目录在安装/升级时被替换掉
### （实测 2026-11-09：cwd 变成 /vol1/@appcenter/yunxia/docker (deleted)），
### 之后每 spawn 一个子 bash 都会打印
###   shell-init: error retrieving current directory: getcwd: ...
### 后台日志被这类噪音刷了 450 行。切到 / 之后不再依赖原目录是否存在。
cd / 2>/dev/null || true

### 用法：boot_guard.sh {start|stop|status|once|supervise}
### 环境变量（测试/排障用）：
###   BG_CNAME        容器名，默认 yunxia-redroid
###   BG_COMPOSE      compose 路径，默认 $TRIM_APPDEST/docker/docker-compose.yaml
###   BG_STUCK_SECS   判定「卡住」的秒数，默认 240
###   BG_INTERVAL     巡检间隔（守护模式），默认 60
###   BG_GPU_MIN      判定为 GPU 问题所需的 logcat 命中数，默认 3
###   BG_NO_RECREATE=1  只诊断不重建（测试用）
###   BG_ASSUME_GPU=1   无视 logcat 证据按 GPU 处理（测试用）

set -u
APP_DIR="${TRIM_APPDEST:-/var/apps/yunxia/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
C="${BG_CNAME:-${REDROID_NAME:-yunxia-redroid}}"
C_WEB="${REDROID_NAME_WEB:-yunxia-webrtc}"
COMPOSE="${BG_COMPOSE:-$APP_DIR/docker/docker-compose.yaml}"
STUCK_SECS="${BG_STUCK_SECS:-240}"
INTERVAL="${BG_INTERVAL:-60}"
GPU_MIN="${BG_GPU_MIN:-3}"
LOG="$VAR_DIR/boot_guard.log"
STATUS="$VAR_DIR/boot_diag.status"
PIDFILE="$VAR_DIR/boot_guard.pid"
STAMP="$VAR_DIR/boot_guard.stamp"
MARK="$VAR_DIR/gpu_fallback.done"

### 3.9.9-r28：按官方口径「前台进程不要 root，后端可酌情 root」重建职责边界。
###   · 本守护由 systemd 以 root 托管 → 开机自启、能杀卡死进程、能起容器（后端）
###   · 但它拉起的一切用户可见服务（前端网关）与修复脚本仍降权到包用户
PKG_USER="${TRIM_RUN_USERNAME:-docker-yunxia}"
RUNUSER_BIN=""
for _ru in /usr/sbin/runuser /sbin/runuser /usr/bin/runuser /bin/runuser; do
    [ -x "$_ru" ] && { RUNUSER_BIN="$_ru"; break; }
done
### 记忆铁律：runuser 在 /usr/sbin，看护的 PATH 常不含它，必须用绝对路径。
### 找不到 runuser 时退回「原身份执行」，绝不因为降权失败而让守护拒绝工作。
as_pkg(){
    if [ "$(id -u)" = "0" ] && [ -n "$PKG_USER" ] && [ "$PKG_USER" != "root" ] && [ -n "$RUNUSER_BIN" ]; then
        "$RUNUSER_BIN" -u "$PKG_USER" -- "$@"
    else
        "$@"
    fi
}
### 「用户主动停用」标记，内容写本机 boot_id：
###   同一次开机内存在 → 说明是用户在应用中心点了停用（或飞牛停的），
###   本守护不得把容器拉回来；重启后 boot_id 变化 → 标记自动失效，恢复自愈。
USER_STOP="$VAR_DIR/.user_stopped"
boot_id(){ cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r\n'; }
mark_user_stop(){
    mkdir -p "$VAR_DIR" 2>/dev/null || true
    boot_id > "$USER_STOP" 2>/dev/null || true
}
clear_user_stop(){ rm -f "$USER_STOP" 2>/dev/null || true; }
user_stopped(){
    ### 3.9.9-r50：持久停用标记。用户点「停用」后即使重启 NAS 也不许自愈把容器拉回来
    ### （.user_stopped 里的 boot_id 重启后会过期，靠它挡不住重启场景）。
    ### 只有 cmd/main start（用户点启用）才清这个文件。
    [ -f "$VAR_DIR/.app_disabled" ] && return 0
    [ -f "$USER_STOP" ] || return 1
    _us_saved=$(cat "$USER_STOP" 2>/dev/null | tr -d '\r\n')
    _us_now=$(boot_id)
    if [ -n "$_us_saved" ] && [ -n "$_us_now" ] && [ "$_us_saved" != "$_us_now" ]; then
        clear_user_stop
        log "重启后检测到停用标记已过期（boot_id 变化）→ 清除，恢复自愈"
        return 1
    fi
    return 0
}

mkdir -p "$VAR_DIR" 2>/dev/null || true

### 3.9.9-r40：日志可写自愈 —— 必须先跑，否则整个看护起不来。
### 2026-11-17 实测事故：var 下的 boot_guard.log 曾被非包用户身份（早期手工排障 /
### 旧版本安装流程）创建为 644 且属主不是包用户。包用户启动时下面的
###   nohup bash "$0" supervise >>"$LOG" 2>&1 &
### 会因重定向打开失败而让子进程当场退出 —— 命令本身返回成功，脚本照旧打印
### 「已启动」，宿主 ps 里却一个巡检进程都没有：看护彻底静默失效，
### 之后所有自愈（卡启动、agent 断线、信令端口、临时容器清理）全部不生效。
### 现在入口先确保可写；不可写就把旧文件改名让路（同目录删除/改名只需目录写权限，
### 不需要文件属主），实在不行退化到 /tmp，绝不让日志权限挡住服务。
ensure_log_writable(){
    _d=$(dirname "$LOG")
    mkdir -p "$_d" 2>/dev/null || true
    if [ -e "$LOG" ] && [ ! -w "$LOG" ]; then
        mv -f "$LOG" "$LOG.stale.$(date +%s)" 2>/dev/null || rm -f "$LOG" 2>/dev/null || true
    fi
    : >>"$LOG" 2>/dev/null || LOG="${TMPDIR:-/tmp}/yunxia_boot_guard_$(id -u).log"
    : >>"$LOG" 2>/dev/null || true
    ### PID 文件同理：不可写会导致「已在运行」判断失效，多实例互相抢巡检
    if [ -e "$PIDFILE" ] && [ ! -w "$PIDFILE" ]; then
        mv -f "$PIDFILE" "$PIDFILE.stale.$(date +%s)" 2>/dev/null || rm -f "$PIDFILE" 2>/dev/null || true
    fi
}
ensure_log_writable

log(){ echo "[$(date '+%F %T')] boot_guard: $*" >>"$LOG" 2>/dev/null || true; }

running(){ [ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null)" = "true" ]; }
booted(){ [ "$(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" = "1" ]; }
dex(){ docker exec -u 0 "$C" sh -c "$1" 2>/dev/null | tr -d '\r\n'; }

### GPU/DRM 崩溃证据计数（真实日志来源 = 容器内 logcat）
logcat_gpu_hits(){
    ### 2026-12-17：容器内不再跑 grep（Android 15 toybox grep 长行 SIGSEGV），宿主侧筛选
    _n=$(docker exec -u 0 "$C" sh -c "logcat -d 2>/dev/null" 2>/dev/null | grep -icE 'no suitable EGLConfig|EGL_BAD|Failed to open /dev/dri|gralloc.*(fail|error)|drm.*(fail|error)' | tr -d '\r\n')
    case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
    echo "$_n"
}

### 诊断落盘（用户/远程支持的第一手材料）
collect_diag(){
    _stuck="$1" _gpu="$2" _verdict="$3"
    {
        echo "TS=$(date '+%F %T')"
        echo "CONCLUSION=$_verdict"
        echo "STUCK_SECONDS=$_stuck"
        echo "# ── 容器状态 ──"
        echo "container_running=$(running && echo yes || echo no)"
        echo "boot_completed=$(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')"
        echo "container_state=$(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null)"
        echo "restart_count=$(docker inspect -f '{{.RestartCount}}' "$C" 2>/dev/null)"
        echo "started_at=$(docker inspect -f '{{.State.StartedAt}}' "$C" 2>/dev/null)"
        echo "oom_killed=$(docker inspect -f '{{.State.OOMKilled}}' "$C" 2>/dev/null)"
        echo "mem_cpu=$(docker stats --no-stream --format '{{.MemUsage}} {{.CPUPerc}}' "$C" 2>/dev/null)"
        echo "# ── 关键服务（为空=还没起来）──"
        echo "surfaceflinger=$(dex 'getprop init.svc.surfaceflinger')"
        echo "zygote=$(dex 'getprop init.svc.zygote')"
        echo "servicemanager=$(dex 'getprop init.svc.servicemanager')"
        echo "# ── 权限/设备（启动硬前提）──"
        echo "container_priv=$(docker inspect -f '{{.HostConfig.Privileged}}' "$C" 2>/dev/null)"
        echo "devices=$(docker inspect -f '{{json .HostConfig.Devices}}' "$C" 2>/dev/null)"
        echo "seccomp_opt=$(docker inspect -f '{{range .HostConfig.SecurityOpt}}{{.}} {{end}}' "$C" 2>/dev/null | grep -q seccomp= && echo '自定义 seccomp 已挂载' || echo '无')"
        echo "container_binder=$(dex 'ls -l /dev/binder 2>/dev/null | head -1')"
        echo "container_dri=$(dex 'ls -l /dev/dri 2>/dev/null | tr "\n" " "')"
        echo "host_dri_modes=$(for d in /dev/dri/card* /dev/dri/renderD*; do [ -e "$d" ] && printf '%s:%s ' "$(basename "$d")" "$(stat -c %a "$d" 2>/dev/null)"; done)"
        echo "container_dri_modes=$(docker exec -u 0 "$C" sh -c 'for d in /dev/dri/card* /dev/dri/renderD*; do [ -e "$d" ] && printf "%s:%s " "$(basename "$d")" "$(stat -c %a "$d" 2>/dev/null)"; done' 2>/dev/null | tr -d "\r\n")"
        echo "render_mode=$(sed -n 's/^MODE=//p' "$VAR_DIR/render-mode" 2>/dev/null | head -n1)"
        echo "gpu_fallback_done=$([ -f "$MARK" ] && echo yes || echo no)"
        echo "# ── 启动日志（docker logs 恒为空属正常：compose 关了串口控制台 console=0）──"
        echo "docker_logs_bytes=$(docker logs "$C" 2>&1 | wc -c)"
        _lc=$(docker exec -u 0 "$C" sh -c 'logcat -d 2>/dev/null | wc -l' 2>/dev/null | tr -d '\r\n')
        echo "logcat_lines=${_lc:-0}"
        echo "logcat_gpu_drm_hits=$_gpu"
        echo "# ── logcat 关键行（最后 15 条）──"
        docker exec -u 0 "$C" sh -c "logcat -d 2>/dev/null" 2>/dev/null | grep -iE 'EGLConfig|EGL_BAD|/dev/dri|gralloc|drm|binder|init:|avc: denied' | tail -15 | sed 's/^/  /'
        echo "# ── 建议 ──"
        echo "$4"
        if [ "${_lc:-0}" = "0" ]; then
            echo "  · logcat 无输出：AOSP init 尚未推进到 logd —— 重点核对上面的 container_priv / container_binder / container_dri"
            echo "  · 可手动验证软件渲染：bash scripts/tune_compose.sh --force-software docker/docker-compose.yaml 后重建 redroid 容器"
        elif [ "${_gpu:-0}" -ge 3 ] 2>/dev/null; then
            echo "  · 已有 GPU/DRM 崩溃证据：守护会自动「放权宿主 DRI → 重建」，必要时再回退软件渲染，通常无需手工干预"
        fi
    } > "$STATUS" 2>/dev/null || true
}

### 宿主 DRI 节点权限是否未放开（660 → 容器内渲染进程打不开设备，是"重启后开不了机"的常见根因）
### 3.9.8：只关心「容器内」的 DRI 节点权限。
### 背景（2026-11-07 实测）：compose 用 devices: 直通时，容器内 /dev/dri/* 是创建/重启
### 那一刻按宿主权限生成的副本（容器内 /dev 是 tmpfs）。AOSP 只要容器内节点可读写就能
### 正常开机，宿主 /dev/dri 保持 root:video 660 即可 —— 本应用不再改宿主设备权限。
container_dri_perms_bad(){
    [ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null)" = "true" ] || return 1
    _m=$(docker exec -u 0 "$C" sh -c 'for d in /dev/dri/card* /dev/dri/renderD*; do [ -e "$d" ] && printf "%s " "$(stat -c %a "$d" 2>/dev/null)"; done' 2>/dev/null | tr -d '\r\n')
    [ -n "$_m" ] || return 1
    for _x in $_m; do [ "$_x" = "666" ] || return 0; done
    return 1
}

### 自愈（保守、分两步）：
###   ① 宿主 DRI 权限未放开 → 放权 + 重建（**保住 GPU 加速**，这是最常见、代价最小的修复）；
###   ② 权限正常但 logcat 有 GPU/DRM 崩溃证据 → 回退软件渲染 + 重建（一次性）。
maybe_heal(){
    _mode=$(sed -n 's/^MODE=//p' "$VAR_DIR/render-mode" 2>/dev/null | head -n1)
    _rel=$(docker exec -u 0 "$C" sh -c 'getprop ro.build.version.release' 2>/dev/null | tr -d '\r\n')
    ### AOSP 16 的 redroid 镜像在软件渲染（guest/swiftshader）下 SurfaceFlinger 会持续
    ### abort（output buffer not gpu writeable）导致永远开不了机；有宿主 DRM 渲染节点时
    ### 必须保持 GPU 直通（host），不能因为一次启动慢/日志命中就自动回退软件渲染。
    if [ "$_rel" = "16" ] && ls /dev/dri/renderD* >/dev/null 2>&1; then
        if [ -f "$MARK" ]; then
            log "AOSP 16 检测到宿主 GPU 渲染节点，清除软件回退标记并保持 GPU 直通"
            rm -f "$MARK" 2>/dev/null || true
        fi
        return 0
    fi

    ### ① 容器内 DRI 权限修复（每次开机最多一次；不放权则 surfaceflinger 打不开设备）
    ###    只改容器自己的节点副本，不改宿主、不重建容器；重建反而会把节点权限重置回宿主值。
    if container_dri_perms_bad && [ ! -f "$VAR_DIR/dri_release.done" ]; then
        log "容器内 DRI 节点权限未放开（$(docker exec -u 0 "$C" sh -c 'for d in /dev/dri/card* /dev/dri/renderD*; do [ -e "$d" ] && printf "%s:%s " "$(basename "$d")" "$(stat -c %a "$d" 2>/dev/null)"; done' 2>/dev/null | tr -d '\r\n')）→ 在容器内放权（不改宿主、不重建）"
        date '+%F %T' > "$VAR_DIR/dri_release.done" 2>/dev/null || true
        if [ -f "$APP_DIR/scripts/gpu_release.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/gpu_release.sh" >>"$LOG" 2>&1 || true
        fi
        ### 放权后给 surfaceflinger 一点重试时间；仍未开机则重启一次容器并立刻重新放权
        _w=0
        while [ "$_w" -lt 30 ]; do
            [ "$(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" = "1" ] && break
            sleep 2; _w=$((_w+1))
        done
        if [ "$(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" != "1" ]; then
            if [ "${BG_NO_RECREATE:-0}" = "1" ]; then
                log "BG_NO_RECREATE=1，跳过重启（测试模式）"
                return 0
            fi
            log "放权后仍未开机 → 重启容器并立即重新放权"
            docker restart "$C" >>"$LOG" 2>&1 || true
            if [ -f "$APP_DIR/scripts/gpu_release.sh" ]; then
                TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/gpu_release.sh" --wait 40 >>"$LOG" 2>&1 || true
            fi
        fi
        return 0
    fi

    ### ② 软件渲染回退（一次性）
    if [ -f "$MARK" ]; then
        ### 3.9.8：标记必须和当前渲染模式一致。实测另一台虚拟机残留了 3 天前的
        ### gpu_fallback.done，而重装后 render-mode 又探测成 gpu/host —— 守护以为
        ### 「已经回退过」而永久跳过自愈，surfaceflinger 连续崩 75 分钟、
        ### boot_completed 一直为空、面板 0 台在线。
        _cur_mode=$(sed -n 's/^MODE=//p' "$VAR_DIR/render-mode" 2>/dev/null | head -n1)
        if [ "$_cur_mode" != "software" ]; then
            log "软件渲染回退标记存在但当前模式为 ${_cur_mode:-未知}（标记过期/回退未落地）→ 清除标记，重新回退"
            rm -f "$MARK" 2>/dev/null || true
        else
            log "已回退过软件渲染（$MARK 存在），不再重复动作；诊断见 $STATUS"
            return 0
        fi
    fi
    _gpu=$(logcat_gpu_hits)
    [ "${BG_ASSUME_GPU:-0}" = "1" ] && _gpu=99
    if [ "$_gpu" -ge "$GPU_MIN" ]; then
        log "检出 GPU/DRM 崩溃证据 ${_gpu} 处（render-mode=${_mode:-未知}）→ 回退软件渲染并重建 redroid 容器"
        date '+%F %T' > "$MARK" 2>/dev/null || true
        if [ -f "$APP_DIR/scripts/tune_compose.sh" ] && [ -f "$COMPOSE" ]; then
            bash "$APP_DIR/scripts/tune_compose.sh" --force-software "$COMPOSE" >>"$LOG" 2>&1 || true
        fi
        if [ "${BG_NO_RECREATE:-0}" = "1" ]; then
            log "BG_NO_RECREATE=1，跳过重建（测试模式）"
            return 0
        fi
        ( cd "$(dirname "$COMPOSE")" 2>/dev/null && docker compose -p yunxia up -d --force-recreate redroid ) >>"$LOG" 2>&1 || true
        rm -f "$STAMP" 2>/dev/null || true
        log "已按软件渲染重建 redroid 容器，请等待重新开机（约 1~3 分钟）"
    else
        log "boot 卡住但未发现 GPU/DRM 证据（logcat 命中 ${_gpu}，宿主 DRI 权限正常）→ 仅记录诊断，不改配置"
    fi
}

### 3.9.1：渲染异常（花屏）巡检 —— 已开机成功时也能发现「画面错乱」类问题。
### 背景：GPU 直通（host）在部分驱动上不出崩机、但会持续报渲染错误（buffer 出队失败、
###   EGL surface 失效、gralloc 分配失败、fence 超时…），用户看到的就是花屏/绿屏/条纹。
###   这类问题旧版看护完全覆盖不到（只在 boot 卡住时才动作）。
### 策略：MODE=gpu 且开机满 ART_MIN_UP 秒后，扫描近期 logcat 的「渲染错误特征」，
###   命中数 ≥ BG_ART_MIN（默认 8）→ 一次性回退软件渲染并重建 redroid（写 gpu_artifact.done，
###   不反复横跳；用户可用 scripts/switch_render.sh gpu 手动切回）。
ART_MIN_UP="${BG_ART_MIN_UP:-180}"
ART_HITS_MIN="${BG_ART_MIN:-8}"
ART_MARK="$VAR_DIR/gpu_artifact.done"

art_hits(){
    docker exec -u 0 "$C" sh -c "logcat -d -t 800 2>/dev/null" 2>/dev/null | grep -icE 'dequeueBuffer failed|EGL_BAD_SURFACE|EGL_BAD_ALLOC|gralloc.*(alloc|lock|map).*(fail|error)|hwcomposer.*(fail|error)|Fence.*(timeout|timed out)' | tr -d '\r\n'
}

check_render_artifacts(){
    [ -f "$ART_MARK" ] && return 0
    ### AOSP 16 同上：软件渲染会直接崩 SurfaceFlinger，有宿主 GPU 节点就保持 host，不自动回退。
    _rel=$(docker exec -u 0 "$C" sh -c 'getprop ro.build.version.release' 2>/dev/null | tr -d '\r\n')
    if [ "$_rel" = "16" ] && ls /dev/dri/renderD* >/dev/null 2>&1; then
        return 0
    fi
    _mode=$(sed -n 's/^MODE=//p' "$VAR_DIR/render-mode" 2>/dev/null | head -n1)
    if [ "$_mode" != "gpu" ]; then
        ### render-mode 缺失时退回 compose 判断（gpu_mode=host 才算直通）
        grep -q 'androidboot\.redroid_gpu_mode=host' "$COMPOSE" 2>/dev/null || return 0
    fi
    ### 开机初期渲染错误本就多（SurfaceFlinger/相册等冷启动），给足稳定窗口再判定
    _up=$(docker inspect -f '{{.State.StartedAt}}' "$C" 2>/dev/null)
    if [ -n "$_up" ]; then
        _up_s=$(date -d "$_up" +%s 2>/dev/null || echo 0)
        _now_s=$(date +%s 2>/dev/null || echo 0)
        [ "$_up_s" -gt 0 ] && [ $(( _now_s - _up_s )) -lt "$ART_MIN_UP" ] && return 0
    fi
    _hits=$(art_hits)
    case "$_hits" in ''|*[!0-9]*) return 0 ;; esac
    if [ "$_hits" -lt "$ART_HITS_MIN" ]; then
        return 0
    fi
    log "检出渲染异常特征 ${_hits} 处（阈值 ${ART_HITS_MIN}，GPU 直通模式）→ 判定画面错乱风险，回退软件渲染"
    date '+%F %T' > "$ART_MARK" 2>/dev/null || true
    collect_diag 0 "$_hits" "渲染异常（疑似花屏/错帧，命中 ${_hits}）" \
        "已自动回退软件渲染（swiftshader）并重建容器；如需重新尝试 GPU 直通：bash scripts/switch_render.sh gpu"
    if [ -f "$APP_DIR/scripts/tune_compose.sh" ] && [ -f "$COMPOSE" ]; then
        bash "$APP_DIR/scripts/tune_compose.sh" --force-software "$COMPOSE" >>"$LOG" 2>&1 || true
    fi
    if [ "${BG_NO_RECREATE:-0}" = "1" ]; then
        log "BG_NO_RECREATE=1，跳过重建（测试模式）"
        return 0
    fi
    ( cd "$(dirname "$COMPOSE")" 2>/dev/null && docker compose -p yunxia up -d --force-recreate redroid ) >>"$LOG" 2>&1 || true
    rm -f "$STAMP" 2>/dev/null || true
    log "已按软件渲染重建 redroid 容器（渲染异常回退，一次性；不会反复切换）"
}

### 3.9.4：日志轮转。
###   长期运行下本应用的日志没有任何上限：实测 gateway.log 3.2MB、webrtc_watchdog.log 1.4MB、
###   agent_helper.log 1.2MB、adb_forward.log 1.3MB，都还在持续增长，几个月后会占掉可观存储，
###   也会拖慢用户按日志排查。这里每轮巡检检查一次，单文件超过 2MB 就只保留最近 1MB。
###   用「tail 出尾部 → cat 覆盖回原文件」，保持 inode 不变，正在写入的进程句柄不会失效。
rotate_logs(){
    for _lf in "$VAR_DIR/gateway.log" "$VAR_DIR/webrtc_watchdog.log" "$VAR_DIR/agent_helper.log" \
               "$VAR_DIR/adb_forward.log" "$VAR_DIR/audio_fix.log" "$VAR_DIR/keystore_fix.log" \
               "$VAR_DIR/boot_guard.log" "$VAR_DIR/docker_up_retry.log" "$VAR_DIR/storage_perm_fix.log" \
               "$VAR_DIR/agent_watchdog_loop.log"; do
        [ -f "$_lf" ] || continue
        _sz=$(stat -c%s "$_lf" 2>/dev/null || echo 0)
        case "$_sz" in ''|*[!0-9]*) continue ;; esac
        [ "$_sz" -le 2097152 ] && continue
        if tail -c 1048576 "$_lf" > "$_lf.rt" 2>/dev/null; then
            cat "$_lf.rt" > "$_lf" 2>/dev/null || true
        fi
        rm -f "$_lf.rt" 2>/dev/null || true
    done
}

### 单次巡检
### 3.9.9：升级 / 重装窗口判定（与 webrtc_watchdog.sh 同名函数同义）。
### 飞牛升级是「替换应用文件 → docker-project down/pull/up」，down 之后容器是「不存在」，
### 本守护若在这段时间补建容器，就会和飞牛随后按固定 container_name 的 up 撞车
### （报 container name already in use，升级界面弹「无法更新」，2026-11-08 实测）。
### 判据：应用文件（manifest / 看护脚本 / compose）最近 PKG_FRESH_WINDOW 秒内被替换过；
### 正常运行期这些文件 mtime 不变，所以不影响崩溃自愈。
PKG_FRESH_WINDOW="${AE_PKG_FRESH_WINDOW:-300}"
pkg_files_fresh(){
    if [ -f "$VAR_DIR/.upgrade_window" ]; then
        _uw=$(cat "$VAR_DIR/.upgrade_window" 2>/dev/null || echo "")
        case "$_uw" in
            ''|*[!0-9]*) : ;;
            *) [ $(( $(date +%s) - _uw )) -lt 1800 ] && return 0 ;;
        esac
    fi
    _pnow=$(date +%s)
    # 2026-12-07：不要再看 docker/docker-compose.yaml —— 它正是 boot_guard 自己
    # （tune_resources / set_ports / 每轮资源校准）会周期性重写的文件，把它算进
    # 「包被替换」窗口会让窗口永久成立：实测每轮日志都是「应用文件最近 300s 内被
    # 替换 → 跳过容器重操作」，容器自愈、画面服务拉起、采集进程补拉全部被跳过。
    # 判据只保留真正随包发布、运行期不会被改写的文件。
    for _pf in "$APP_DIR/manifest" "$APP_DIR/scripts/boot_guard.sh" "$APP_DIR/scripts/fncast_daemon.sh"; do
        [ -f "$_pf" ] || continue
        _pm=$(stat -c %Y "$_pf" 2>/dev/null || echo 0)
        case "$_pm" in ''|*[!0-9]*) continue ;; esac
        [ "$_pm" -gt 0 ] || continue
        [ $(( _pnow - _pm )) -lt "$PKG_FRESH_WINDOW" ] && return 0
    done
    return 1
}

once(){

    ### 3.9.9-r14：清掉 redroid 镜像里被拉成常驻 root 的 bugreport 服务。
    ### AOSP 的 /system/etc/init/dumpstate.rc 里 dumpstate / dumpstatez / bugreportd
    ### 都是 disabled + oneshot（按需由 ctl.start 触发），但 redroid 镜像开机把它们
    ### 拉成 running，容器内 ps 平白多 3 条 uid0 常驻进程（实测 2026-11-14）。
    ### 只做运行时 stop：不删文件、不改 rc、不影响任何业务功能；需要 bugreport 时
    ### 仍可 ctl.start 手动触发。实测 stop 后 30 秒未被 init 重新拉起，
    ### boot_completed / agent / launcher / 入口 HTTP 均正常。
    ### 按容器 boot id 去重：容器重建后 init 会重新拉起，标记失效即自动再清一次。
    _ds_boot="$(docker exec -u 0 "$C" sh -c 'getprop ro.boottime.init' 2>/dev/null | tr -d '\r\n')"
    if [ -n "$_ds_boot" ]; then
        _ds_mark="$VAR_DIR/.dumpstate_stopped"
        _ds_done="$(cat "$_ds_mark" 2>/dev/null || echo '')"
        if [ "$_ds_done" != "$_ds_boot" ]; then
            _ds_state="$(docker exec -u 0 "$C" sh -c '
stop dumpstate 2>/dev/null; stop dumpstatez 2>/dev/null; stop bugreportd 2>/dev/null
sleep 1
echo "$(getprop init.svc.dumpstate)/$(getprop init.svc.dumpstatez)/$(getprop init.svc.bugreportd)"
' 2>/dev/null | tr -d '\r\n')"
            case "${_ds_state:-}" in
                stopped/stopped/stopped)
                    echo "$_ds_boot" > "$_ds_mark" 2>/dev/null || true
                    log "容器内 bugreport 常驻服务已停（dumpstate/dumpstatez/bugreportd），减少 3 条 uid0 进程"
                    ;;
                *)  log "bugreport 服务停止未完全生效（${_ds_state:-无返回}），下轮重试" ;;
            esac
        fi
    fi

    ### 2026-12-15：ANR 弹窗收敛（「系统界面没有响应」「系统崩溃」）。
    ### 实测这台 4 核机器上一轮压测（连续滑动 + 软编）会在容器里留下 29 份
    ### /data/anr：最多的是 executing service com.android.systemui/.SystemUIService
    ### 与 com.android.phone，其次是 Input dispatching timed out（等 25 秒）。
    ### 这些都是「system_server 被挤到超时」的产物，不是内核崩溃、也没有 OOM：
    ### 空闲 3.5 小时一份都没有，一压测就成片出现。
    ### 处理：① 关掉系统级错误弹窗（hide_error_dialogs），弹窗不再糊在桌面上；
    ###       ② 把最近一份 ANR 的 Subject 抄进本日志，出问题时能直接看到是谁超时。
    ### 只改 Settings，不重启任何进程，失败也不影响业务。
    if [ -n "${_ds_boot:-}" ]; then
        _anr_mark="$VAR_DIR/.anr_watch_stamp"
        if [ "$(cat "$_anr_mark" 2>/dev/null || echo '')" != "$_ds_boot" ]; then
            _anr_prev="$(docker exec -u 0 "$C" settings get global hide_error_dialogs 2>/dev/null | tr -d '\r\n')"
            if [ "$_anr_prev" != "1" ]; then
                docker exec -u 0 "$C" settings put global hide_error_dialogs 1 >/dev/null 2>&1 || true
                log "已关闭容器内系统错误弹窗（hide_error_dialogs=1），无响应提示不再遮挡桌面"
            fi
            _anr_last="$(docker exec -u 0 "$C" sh -c 'ls -t /data/anr 2>/dev/null | head -1' 2>/dev/null | tr -d '\r\n')"
            if [ -n "$_anr_last" ]; then
                _anr_subj="$(docker exec -u 0 "$C" sh -c "head -c 65536 /data/anr/$_anr_last 2>/dev/null" 2>/dev/null | grep -m1 '^Subject:' | tr -d '\r\n' | cut -c1-120)"
                [ -n "$_anr_subj" ] && log "最近一次 ANR：${_anr_subj}（已记录，不影响使用）"
            fi
            echo "$_ds_boot" > "$_anr_mark" 2>/dev/null || true
        fi
    fi

    ### 3.9.9：分辨率 16 对齐护栏（花屏兜底，与浏览器软/硬解无关）。
    ### 必须放在「升级/重装静默窗口」之前：那 300 秒里整轮容器巡检会跳过，
    ### 而分辨率如果被前端/用户改成非 16 对齐，这 5 分钟就会一直花屏。
    ### 护栏本身幂等：不重建容器、不碰端口、只改 wm size 与两处配置；
    ### 容器未就绪时脚本内 boot_completed 判定会直接返回，不产生副作用。
    ### 常驻护栏（15 秒一轮）由 install/upgrade 回调与 boot_guard start 拉起；
    ### 这里每轮兜底检查：进程不在就重新拉起，防止常驻被意外杀掉。
    if [ -f "$APP_DIR/scripts/resolution_guard.sh" ]; then
        if ! pgrep -f "scripts/resolution_guard.sh supervise" >/dev/null 2>&1; then
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                TRIM_RUN_USERNAME="${TRIM_RUN_USERNAME:-docker-yunxia}" \
                bash "$APP_DIR/scripts/resolution_guard.sh" start >>"$LOG" 2>&1 || true
        fi
    fi

    ### 3.9.9-r4：存储权限守护兜底。容器重建/升级窗口里该守护可能被清掉，
    ### 不恢复的话 /data/media/0/* 会停在 700，文件中心一直报
    ### 「open /sdcard/Download: permission denied」（2026-11-10 实测）。
    if [ -f "$APP_DIR/scripts/fix_storage_perm.sh" ]; then
        if ! pgrep -f "scripts/fix_storage_perm.sh" >/dev/null 2>&1; then
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                nohup bash "$APP_DIR/scripts/fix_storage_perm.sh" >>"$LOG" 2>&1 &
            log "存储权限守护缺失 → 已重新拉起"
        fi
        ### 守护在跑也可能还没轮到本轮；对 Download 做一次幂等快检，最坏 60 秒内补一刀。
        ###
        ### 2026-12-06：以前这里只要 stat 出来不是 777 就无条件跑一次修复并无条件记一行日志，
        ### 群友日志里「存储目录权限非 777 → 已执行一次修复」每分钟刷一次（错误计数被刷到 54）。
        ### 两种情况会一直刷：① 目录根本不存在（stat 返回空）；② sdcardfs 上 chmod 不生效。
        ### 现在：目录不存在直接跳过；修完复查，只在「真的修好了」或「10 分钟一次」时记日志。
        _dl_perm=$(docker exec "$C" sh -c 'stat -c %a /data/media/0/Download 2>/dev/null' 2>/dev/null | tr -d '\r\n')
        if [ -n "$_dl_perm" ] && [ "$_dl_perm" != "777" ]; then
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                bash "$APP_DIR/scripts/fix_storage_perm.sh" --once >>"$LOG" 2>&1 || true
            _dl_after=$(docker exec "$C" sh -c 'stat -c %a /data/media/0/Download 2>/dev/null' 2>/dev/null | tr -d '\r\n')
            if [ "$_dl_after" = "777" ]; then
                log "存储目录权限已修复为 777（原 $_dl_perm）"
            else
                ### 修不动（sdcardfs / 系统重建目录）时用文件记时间戳，10 分钟最多记一行。
                ### 用文件而不是变量：这段可能每轮都在新的子 shell 里跑。
                _warn_f="$VAR_DIR/.storage_perm_warn_at"
                _now=$(date +%s)
                _last=$(cat "$_warn_f" 2>/dev/null || echo 0)
                case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
                if [ $(( _now - _last )) -ge 600 ]; then
                    echo "$_now" > "$_warn_f" 2>/dev/null || true
                    log "存储目录权限仍为 ${_dl_after:-未知}（已尝试修复，10 分钟内不再重复记录）"
                fi
            fi
        fi
    fi

    ### 3.9.9：升级/重装窗口内不碰容器（原因见 pkg_files_fresh 注释）
    if pkg_files_fresh; then
        log "应用文件最近 ${PKG_FRESH_WINDOW}s 内被替换（升级/重装窗口）→ 跳过容器重操作"
        return 0
    fi
    ### 3.9.8：每轮轻量补一次「容器内」DRI 节点放权（容器重启/重建会重置回宿主权限值）。
    ### 幂等：已是 666 时脚本自己跳过；只在容器 running 且确有需要时执行，不产生额外容器。
    if container_dri_perms_bad; then
        TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/gpu_release.sh" --wait 3 >>"$LOG" 2>&1 || true
    fi
    if ! running; then
        collect_diag 0 0 "容器未运行（由 Docker restart 策略或应用中心启用拉起）" \
            "若长期不运行：在应用中心「停用 → 启用」，或查看 $LOG"
        return 0
    fi
    if booted; then
        ### 4.0.3：安装阶段一次性准备（install_prepare.sh）状态。
        ### 它正在执行时，本看护不重复跑 harden/hwenc/cgroups；同一容器刚完成
        ### 10 分钟内，也不再立刻跑一遍 harden/hwenc，避免刚装完就抢资源。
        _ip_cid="$(docker inspect -f '{{.Id}}' "$C" 2>/dev/null | tr -d '\r\n')"
        _ip_busy=0
        if command -v flock >/dev/null 2>&1 && [ -f "$VAR_DIR/.install_prepare.lock" ]; then
            if ! flock -n "$VAR_DIR/.install_prepare.lock" -c true >/dev/null 2>&1; then
                _ip_busy=1
            fi
        fi
        _ip_recent=0
        _ip_same=0
        if [ -f "$VAR_DIR/.install_prepare.done" ]; then
            read -r _ip_done_cid _ip_done_ts < "$VAR_DIR/.install_prepare.done" 2>/dev/null || true
            case "${_ip_done_ts:-}" in ''|*[!0-9]*) _ip_done_ts=0 ;; esac
            if [ -n "$_ip_cid" ] && [ "${_ip_done_cid:-}" = "$_ip_cid" ]; then
                _ip_same=1
                if [ $(( $(date +%s) - _ip_done_ts )) -lt 600 ]; then
                    _ip_recent=1
                fi
            fi
        fi
        ### 开机成功：清掉"卡住计时"与"DRI 放权已做过"的一次性标记（下次开机仍可重新生效）；
        ### gpu_fallback.done（软件渲染回退）保持持久，避免来回切换。
        rm -f "$STAMP" "$VAR_DIR/dri_release.done" 2>/dev/null || true
        ### 3.9.1：开机成功后仍需巡检渲染异常（花屏类问题不崩机，只在日志里留痕迹）
        check_render_artifacts || true
        ### 3.9.1：语言/时区收敛（任何启动路径都能生效；同一次开机只尝试一次）
        ### 节流：locale.status 5 分钟内刚写过就跳过，避免每轮巡检 6 次 docker exec。
        if [ -f "$APP_DIR/scripts/fix_locale.sh" ]; then
            _ls_mtime=$(stat -c %Y "$VAR_DIR/locale.status" 2>/dev/null || echo 0)
            if [ $(( $(date +%s) - _ls_mtime )) -gt 300 ]; then
                bash "$APP_DIR/scripts/fix_locale.sh" >/dev/null 2>&1 || true
            fi
        fi
        ### 2026-12-17：屏幕常亮巡检。之前 keep_awake.sh 从未被调用，息屏后采集不出帧，
        ### 面板表现为「已连接 + fps 0 + 全黑」。每 5 分钟幂等兜底一次，设置超时/常亮并唤醒。
        if [ -f "$APP_DIR/scripts/keep_awake.sh" ]; then
            _kw_stamp="$VAR_DIR/.keep_awake_stamp"
            _kw_last=$(cat "$_kw_stamp" 2>/dev/null || echo 0)
            case "$_kw_last" in ''|*[!0-9]*) _kw_last=0 ;; esac
            _kw_now=$(date +%s)
            if [ $(( _kw_now - _kw_last )) -ge 300 ]; then
                echo "$_kw_now" > "$_kw_stamp" 2>/dev/null || true
                TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                    timeout 25 bash "$APP_DIR/scripts/keep_awake.sh" >>"$LOG" 2>&1 || true
            fi
        fi
        ### 3.9.1：桌面图标占位自愈 —— 用户装完应用后 APK 权限可能又落成 0700，
        ### 导致图标退化为「包名+AOSP 小人」。脚本自带 5 分钟节流，权限正常时零开销。
        if [ -x "$APP_DIR/scripts/fix_app_icons.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/fix_app_icons.sh" >>"$LOG" 2>&1 || true
        fi

        ### 3.9.1：身份伪装兜底 —— 仅在覆盖文件缺失时后台补齐，避免启动链路阻塞。
        ### （放在开机成功之后：此时镜像必然已在本地，docker create 秒回，不会与镜像拉取争锁；
        ###   补齐后写回 compose 挂载，容器下次重建即生效。）
        if [ -x "$APP_DIR/scripts/apply_rebrand.sh" ] && [ ! -s "$VAR_DIR/props/system/build.prop" ]; then
            log "身份伪装覆盖文件缺失 → 后台补齐（容器下次重建后生效）"
            ( TRIM_PKGVAR="$VAR_DIR" TRIM_PKGAPPDIR="$APP_DIR" nohup bash "$APP_DIR/scripts/apply_rebrand.sh" >/dev/null 2>&1 & ) || true
        fi

        ### 3.9.1：agent 兜底 —— 守护/agent 缺失，或信令协议与 TLS 开关不符时，自动重部署。
        ### （fix_locale 重启框架、TLS 切换都会让 agent 掉线；30s 自愈循环不一定在跑。）
        if [ -f "$APP_DIR/scripts/agent_autodeploy.sh" ]; then
            if bash "$APP_DIR/scripts/agent_autodeploy.sh" --needs-redeploy >/dev/null 2>&1; then
                log "agent 需要重部署（缺失或协议与 TLS 不符）→ 后台执行"
                ### 3.9.4：改为后台执行。实测同步执行时整个部署要几十秒到数分钟（推 agent 二进制
                ### 进容器），会把整轮巡检阻塞，一旦外层带超时（如 timeout 包裹启动）部署会被
                ### 中途掐断，表现为「日志停在『开始部署agent』、宿主上没有守护循环」。
                ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/agent_autodeploy.sh" >>"$LOG" 2>&1 & ) || true
            fi
        fi

        ### 3.9.4：agent 常驻守护丢失自愈。
        ### 上面那条兜底只在「agent 需要重部署」时才动作（agent 正常运行就返回 1 不做事）。
        ### 实测把宿主上的守护循环清掉后，因为容器里的 agent 仍在正常跑，--needs-redeploy
        ### 一直返回 1，守护就再也不会被装回来 —— 下一轮 agent 崩溃便无人拉起。
        ### 这里补一条：容器在跑 + agent 进程在 + 宿主上没有守护循环 → 重装守护。
        ### 频率限制 10 分钟一次，避免异常场景下反复调用。
        if [ -f "$APP_DIR/scripts/agent_autodeploy.sh" ]; then
            _wd_alive=0
            ps -eo args 2>/dev/null | grep -F "agent_watchdog_loop.sh" | grep -F "yunxia" | grep -v grep >/dev/null 2>&1 && _wd_alive=1
            ps -eo args 2>/dev/null | grep -F "scripts/agent_autodeploy.sh" | grep -F "yunxia" | grep -E 'while|sleep [0-9]' | grep -v grep >/dev/null 2>&1 && _wd_alive=1
            if [ "$_wd_alive" = "0" ]; then
                _wd_stamp="$VAR_DIR/.agent_wd_restore"
                _wd_now=$(date +%s)
                _wd_last=$( [ -f "$_wd_stamp" ] && cat "$_wd_stamp" 2>/dev/null || echo 0 )
                case "$_wd_last" in ''|*[!0-9]*) _wd_last=0 ;; esac
                if [ $((_wd_now - _wd_last)) -ge 600 ]; then
                    if docker exec -u 0 "$C" sh -c 'ps -A 2>/dev/null' 2>/dev/null | grep -q cloudphone-agent; then
                        log "agent 守护循环缺失（容器内 agent 仍在运行）→ 后台重新安装守护"
                        ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/agent_autodeploy.sh" >>"$LOG" 2>&1 & ) || true
                        echo "$_wd_now" > "$_wd_stamp" 2>/dev/null || true
                    fi
                fi
            fi
        fi
        ### 3.9.6：agent 连接存活巡检 —— 进程在「但不工作」是最隐蔽的一种：
        ### websocket 断开后进程仍存活，服务端收不到设备注册，用户看到「没有设备」，
        ### 等 5-10 分钟也不会自愈（官方群反馈）。判断依据：agent.log 的最后写入时间，
        ### 超过 5 分钟没有任何输出说明它已经卡死/断线，直接重启让它重新注册。
        if docker exec -u 0 "$C" sh -c 'ps -A 2>/dev/null' 2>/dev/null | grep -q cloudphone-agent; then
            _ag_age=$(docker exec -u 0 "$C" sh -c 'stat -c %Y /data/local/tmp/agent.log 2>/dev/null || echo 0' 2>/dev/null | tr -d '\r')
            case "$_ag_age" in ''|*[!0-9]*) _ag_age=0 ;; esac
            _ag_now=$(date +%s)
            ### 3.9.9-r41：**只按日志静默判死会误杀**。agent 稳定空闲时（没人投屏）本来就不写
            ### agent.log，实测每 5 分钟就被踢一次、重新注册 —— 用户看到的就是「设备在线/
            ### 离线反复跳动」。这里补一条硬判据：容器 netns 里还有 ESTABLISHED 连接
            ### （agent 的 wss 长连接 / TURN 中继）就认为在线，不重启；连接真断了才踢。
            ### 3.9.9-r42：**上一版这条判据写错了** —— 用 `grep " 01$"` 匹配 /proc/net/tcp，
            ### 而该表状态列后面还有 timeout/inode 等字段，行尾永远不是 " 01"，
            ### 结果连接数恒为 0，等于没加这条判据，agent 照样每 5 分钟被踢。
            ### 现在改用容器内 ss（实测可用）；探测失败时**不判死**，宁可不动作。
            _ag_conn=$(docker exec -u 0 "$C" sh -c 'ss -tn state established 2>/dev/null | tail -n +2 | wc -l' 2>/dev/null | tr -dc '0-9')
            if [ -z "$_ag_conn" ]; then
                _ag_conn=$(docker exec -u 0 "$C" sh -c "awk 'NR>1 && \$4==\"01\"' /proc/net/tcp /proc/net/tcp6 2>/dev/null | wc -l" 2>/dev/null | tr -dc '0-9')
            fi
            ### 空值 = 两条探测都没成功 → 视为「不确定」，不触发重启
            case "$_ag_conn" in ''|*[!0-9]*) _ag_conn=1 ;; esac
            if [ "$_ag_age" -gt 0 ] && [ $((_ag_now - _ag_age)) -ge 300 ] && [ "$_ag_conn" -eq 0 ]; then
                log "agent 进程在但日志 5 分钟无输出且无存活连接（疑似断线）→ 重启 agent 重新注册设备"
                docker exec -u 0 "$C" sh -c 'pkill -f cloudphone-agent' >/dev/null 2>&1 || true
                sleep 2
                ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/agent_autodeploy.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
            fi
        fi

        ### 3.9.9-r43：**视频采集通道卡死兜底**（2026-11-18 官方实测反馈的「一次都没连成功」）。
        ### 上游 agent 0.4.4 的「客户端断开 → 停 scrcpy-server → 客户端再来 start_preview」
        ### 这条路径有状态机问题：会一直回 preview-started-already-previewing /
        ### no-control-conn，容器里没有负责采集的 CoreService/app_process，
        ### 视频 UDS 反复 connection refused —— 表现就是黑屏、重试也收不到画面，
        ### 只有重启 agent 才能回到可用状态。
        ### 判据从严（3.9.9-r51 修正）：最近 200 行里 "Dial video UDS error" ≥ 8 条，
        ### **且窗口内一次成功记录都没有**（视频通道连上 / 首帧 / 触摸通道）。
        ### 2026-11-19 实锤误杀：用户刚结束一次会话，客户端断开后 scrcpy-server 正常收尾，
        ### agent 继续打印 UDS refused；旧判据（20 行内 ≥3 条）当场判「卡死」把 agent 杀了，
        ### 用户再连就是离线 —— 一晚反复好几次。窗口内有过成功记录 = 正常收尾，不动它。
        ### 冷却 30 分钟，避免重启风暴。
        _uds_stamp="$VAR_DIR/.agent_uds_restart"
        _uds_last=0
        [ -f "$_uds_stamp" ] && _uds_last=$(cat "$_uds_stamp" 2>/dev/null || echo 0)
        case "$_uds_last" in ''|*[!0-9]*) _uds_last=0 ;; esac
        if [ $(( $(date +%s) - _uds_last )) -ge 1800 ]; then
            _uts=$(docker exec -u 0 "$C" sh -c 'tail -n 200 /data/local/tmp/agent.log 2>/dev/null' 2>/dev/null)
            _ue=$(printf '%s\n' "$_uts" | grep -c "Dial video UDS error")
            case "$_ue" in ''|*[!0-9]*) _ue=0 ;; esac
            _uok=$(printf '%s\n' "$_uts" | grep -cE "Video channel connected|First video frame|Touch UDS channel connected")
            case "$_uok" in ''|*[!0-9]*) _uok=0 ;; esac
            if [ "$_ue" -ge 8 ] && [ "$_uok" -eq 0 ]; then
                log "视频采集通道卡死（最近 200 行 UDS refused ×${_ue} 且期间无成功记录，上游 preview 状态机）→ 重启 agent"
                echo "$(date +%s)" > "$_uds_stamp" 2>/dev/null || true
                docker exec -u 0 "$C" sh -c 'pkill -f cloudphone-agent' >/dev/null 2>&1 || true
                sleep 2
                ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/agent_autodeploy.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
            fi
        fi

        ### 3.9.2：信令端口存活巡检 —— 容器在跑但 webrtc 服务进程崩溃（8443 拒连）时，
        ### 自动重启 webrtc 容器。每次开机最多尝试一次（标记防循环）。
        ### 3.9.2 补：webrtc 容器整个停在 Exited（启用路径只创建 redroid 容器，见 cmd/main）
        ### 时也拉起 —— 实测「停用→启用」后 8443 一直不监听、画面打不开，就是这个场景。
        ### 3.9.9：端口取 ports.conf 的实际值（原来写死 8443，用户改了画面端口后这里
        ### 会一直误判「未监听」，进而白重启一次 webrtc）。
        _wp=${WEB_PORT:-18445}
        if [ -f "$VAR_DIR/ports.conf" ]; then
            _wpv=$(sed -n 's/^WEB_PORT=//p' "$VAR_DIR/ports.conf" 2>/dev/null | head -n1)
            case "$_wpv" in ''|*[!0-9]*) : ;; *) _wp="$_wpv" ;; esac
        fi
        if command -v ss >/dev/null 2>&1 && ! ss -tln 2>/dev/null | grep -q ":$_wp "; then
            ### 3.9.9：画面服务由容器改为宿主守护进程，状态改读 fncast.state
            ### （字段与 docker 一一对应：running / started / stopped / exit），
            ### 下方停用→启用时序、143 退出码等判据保持原样。
            _wr_running=$(sed -n 's/^running=//p' "$VAR_DIR/fncast.state" 2>/dev/null | head -n1)
            case "$_wr_running" in 1) _wr_running=true ;; *) _wr_running=false ;; esac
            _wm="$VAR_DIR/.webrtc_restarted_$(sed -n 's/^btime=//p' /proc/stat 2>/dev/null | head -1)"
            if [ "$_wr_running" = "true" ]; then
                if [ ! -f "$_wm" ]; then
                    ### 3.9.9：与 webrtc_watchdog 共用「端口持续不通」计时（.web_down_since）。
                    ### 用户点停用时画面服务先收 SIGTERM（此时 docker 状态仍是 running、
                    ### 端口已关），旧逻辑会立刻 restart 把它拉回来 —— 实测停用后 8443 又活、
                    ### 还多一次容器重建。现在要求端口持续不通满 90 秒才允许重启：
                    ### 正常停用在此之前就结束了（AOSP 一停，本段根本不会进入）。
                    _bdown="$VAR_DIR/.web_down_since"
                    _bnow=$(date +%s)
                    _bs=$(cat "$_bdown" 2>/dev/null || echo "")
                    case "$_bs" in
                        ''|*[!0-9]*)
                            echo "$_bnow" > "$_bdown" 2>/dev/null || true
                            log "信令端口 $_wp 未监听且 webrtc 在运行 → 记录时刻先观察（60s），不立即重启"
                            ;;
                        *)
                            if [ $(( _bnow - _bs )) -lt 90 ]; then
                                log "信令端口 $_wp 仍未监听 $(( _bnow - _bs ))s（观察窗口 90s）→ 继续观察"
                            else
                                log "信令端口 $_wp 持续未监听 $(( _bnow - _bs ))s 且画面服务在运行 → 重启画面服务（本次开机限一次）"
                                bash "$APP_DIR/scripts/fncast_daemon.sh" restart >/dev/null 2>&1 || true
                                mkdir -p "$VAR_DIR" && touch "$_wm" 2>/dev/null
                                rm -f "$_bdown" 2>/dev/null || true
                            fi
                            ;;
                    esac
                fi
            elif [ -n "$_wr_running" ] && [ ! -f "$_wm" ]; then
                ### 3.9.4：用户点「停用」时 compose 是先停 webrtc、再停 AOSP —— 此刻
                ### webrtc 已 Exited 而 AOSP 还 running，本规则会立刻把 webrtc 拉回来，
                ### 表现为「停用无效 / 容器反复重建」。因此加一道时间闸：webrtc 刚刚
                ### 退出（<180 秒）时一律不干预，交给停用流程走完；真正需要自救的场景
                ### （webrtc 长时间停着而 AOSP 一直正常运行）仍然会命中。
                _wr_fin=$(sed -n 's/^stopped=//p' "$VAR_DIR/fncast.state" 2>/dev/null | head -n1)
                case "$_wr_fin" in
                    ''|0|*[!0-9]*) _wr_fin="0001-01-01T00:00:00Z" ;;
                    *) _wr_fin=$(date -d "@$_wr_fin" -Iseconds 2>/dev/null) || _wr_fin="0001-01-01T00:00:00Z" ;;
                esac
                _wr_age=999999
                if [ -n "$_wr_fin" ] && [ "$_wr_fin" != "0001-01-01T00:00:00Z" ]; then
                    _wr_ts=$(date -d "$_wr_fin" +%s 2>/dev/null || echo 0)
                    [ "$_wr_ts" -gt 0 ] 2>/dev/null && _wr_age=$(( $(date +%s) - _wr_ts ))
                fi
                ### 3.9.9-r27：先看退出码。143 = SIGTERM = 被 docker stop / compose stop
                ### 停掉的，只可能是「用户点停用」或飞牛停用，绝不可能是自己崩溃
                ### （进程崩溃的退出码是 1/2/137/139 之类，不会有 143）。
                ### 2026-11-15 21:11 实测：用户 21:11:35 点停用，webrtc 退出 143，
                ### 靠原来的「180 秒时间闸」不够 —— 21:15:04（208 秒后）本规则把
                ### webrtc 又拉起来了，用户看到「停用了但画面服务自己回来了」。
                ### 因此这里改成：只要退出码是 143，无论过多久都不拉起。
                _wr_exit=$(sed -n 's/^exit=//p' "$VAR_DIR/fncast.state" 2>/dev/null | head -n1)
                ### 3.9.9-r49：**先看 redroid 容器有没有在 webrtc 停止之后重新启动**。
                ### 实测 2026-11-19 06:34（用户停用→启用后截图）：webrtc Exited(143)、AOSP Up，
                ### 8443 一直 000。原因是下面 r27 那条「143 就永不拉起」只看 webrtc 自己，
                ### 没看 AOSP —— 启用后 AOSP 明明在跑，webrtc 却因为上次停用的 143 永远不回来。
                ### 判据改成比较时间：AOSP 的 StartedAt 晚于 webrtc 的 FinishedAt，
                ### 就说明「停用之后用户又启用了」，必须拉起；
                ### 反之（AOSP 比 webrtc 早启动）是停用流程的中间态，继续不动。
                _a_run=$(docker inspect -f '{{.State.Running}}' yunxia-redroid 2>/dev/null | tr -d '\r\n')
                _a_st=$(docker inspect -f '{{.State.StartedAt}}' yunxia-redroid 2>/dev/null | tr -d '\r\n')
                _a_ts=0
                if [ -n "$_a_st" ] && [ "$_a_st" != "0001-01-01T00:00:00Z" ]; then
                    _a_ts=$(date -d "$_a_st" +%s 2>/dev/null || echo 0)
                fi
                _w_ts=0
                if [ -n "$_wr_fin" ] && [ "$_wr_fin" != "0001-01-01T00:00:00Z" ]; then
                    _w_ts=$(date -d "$_wr_fin" +%s 2>/dev/null || echo 0)
                fi
                case "$_a_ts" in ''|*[!0-9]*) _a_ts=0 ;; esac
                case "$_w_ts" in ''|*[!0-9]*) _w_ts=0 ;; esac
                if [ "$_a_run" != "true" ]; then
                    log "redroid 容器未运行（用户停用中）→ 不拉起画面服务"
                elif [ "$_a_ts" -gt 0 ] && [ "$_w_ts" -gt 0 ] && [ "$_a_ts" -gt "$_w_ts" ]; then
                    log "redroid 容器在画面服务停止之后重新启动（用户已重新启用）→ 拉起画面服务"
                    bash "$APP_DIR/scripts/fncast_daemon.sh" start >/dev/null 2>&1 || true
                    mkdir -p "$VAR_DIR" && touch "$_wm" 2>/dev/null
                elif [ "$_wr_exit" = "143" ]; then
                    log "webrtc 是收到停止信号退出的（exit 143，停用流程中且 AOSP 未重启）→ 不自动拉起"
                elif [ "$_wr_age" -lt 180 ]; then
                    log "webrtc 刚退出 ${_wr_age}s（疑似用户停用中）→ 本轮不自动拉起"
                else
                    log "画面服务已停止而 redroid 容器在运行 → 自动启动（本次开机限一次）"
                    bash "$APP_DIR/scripts/fncast_daemon.sh" start >/dev/null 2>&1 || true
                    mkdir -p "$VAR_DIR" && touch "$_wm" 2>/dev/null
                fi
            fi
        else
            ### 端口正常 → 清掉观察计时，下一轮异常重新从零开始计
            rm -f "$VAR_DIR/.web_down_since" 2>/dev/null || true
        fi

        ### 3.9.2 热修：安装会话残留导致 PackageManager 崩溃循环（每约 2 分钟重启一次）时自动清理。
        ### 只在 crash 缓冲里确实出现 findPathForUuid 特征 ≥3 次时动作，限频 30 分钟/容器。
        if [ -x "$APP_DIR/scripts/fix_pms_loop.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/fix_pms_loop.sh" >>"$LOG" 2>&1 || true
        fi

        ### 3.9.2：开机后生成「32 位应用」报告（纯只读，供用户/排查对照，安装向导里指向它）。
        ### 只在本次开机第一次巡检时执行，用 btime 做标记避免每分钟重跑。
        if [ -x "$APP_DIR/scripts/check_abi_apps.sh" ]; then
            _abi_mk="$VAR_DIR/.abi_report_$(sed -n 's/^btime=//p' /proc/stat 2>/dev/null | head -1)"
            if [ ! -f "$_abi_mk" ]; then
                CNAME="$C" TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/check_abi_apps.sh" --quiet >>"$LOG" 2>&1 || true
                mkdir -p "$VAR_DIR" 2>/dev/null && touch "$_abi_mk" 2>/dev/null || true
            fi
        fi

        ### 3.9.2 热修：keystore/locksettings 属主常驻巡检 —— 该守护原先只在安装流程
        ### （start_pull_bg.sh）被拉起，重启或重装后即丢失；实测此时 /data/system 被写成
        ### 宿主数字 UID（961:994）→ keystore2 崩 → LockSettingsService 断言失败 →
        ### system_server 反复重启，表现是「所有应用都点不开、无限正在启动手机」。
        ### 现改为每次开机成功都幂等补齐：先检测修复一次，再常驻（flock 保单实例）。
        if [ -x "$APP_DIR/scripts/fix_keystore.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/fix_keystore.sh" --once >>"$LOG" 2>&1 || true
            TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/fix_keystore.sh" >/dev/null 2>&1 &
        fi

        ### 3.9.3 权限修正配套：身份伪装兜底重放（在 harden_system 之前执行，让
        ### 「user/release-keys/debuggable=0」画像先一步就位，避免 harden_system 因
        ### userdebug 特征再做一次多余重启）。
        ### 背景（实测 2026-10-31 全新安装）：安装回调窗口内应用树权限未被应用
        ### 中心托管到位，tune_compose 对 compose 的 grep/sed 共 19 条
        ### Permission denied，apply_rebrand 的 props 重建与 compose 挂载注入
        ### 整体落空——容器呈现 redroid 原始 userdebug 画像（复核判据：伪装
        ### 属性组仅模板基线一条幸存）。
        ### 每轮健康巡检补查：props 不齐或 compose 无挂载行 → 重跑
        ### apply_rebrand.sh（其内部幂等：齐了直接返回）；仅当这次真的注入了
        ### 新挂载行才重建一次 redroid 容器（数据卷为 external 卷，重建不动
        ### 数据；与 harden_system 的既有重启语义一致）。
        if [ -f "$APP_DIR/scripts/apply_rebrand.sh" ]; then
            # 不能写 "grep -c ... || echo 0"：grep -c 没匹配时会输出一行 "0" 且退出码非 0，
            # 再走 || echo 0 就变成两行 "0\n0"，后面 [ ] 的整数比较会直接报错，
            # 结果是「身份伪装缺失也不补」。直接取 grep 的输出即可（它本来就打 0）。
            _rb_before=$(grep -c "/props.*build\.prop" "$COMPOSE" 2>/dev/null)
            _rb_before=${_rb_before:-0}
            if [ ! -s "$VAR_DIR/props/system/build.prop" ] || [ "${_rb_before:-0}" = "0" ]; then
                TRIM_PKGVAR="$VAR_DIR" TRIM_PKGAPPDIR="$APP_DIR" bash "$APP_DIR/scripts/apply_rebrand.sh" >>"$LOG" 2>&1 || true
                _rb_after=$(grep -c "/props.*build\.prop" "$COMPOSE" 2>/dev/null)
                _rb_after=${_rb_after:-0}
                if [ "${_rb_after:-0}" -gt "${_rb_before:-0}" ]; then
                    ( cd "$APP_DIR/docker" 2>/dev/null && docker compose -p yunxia up -d --force-recreate redroid ) >>"$LOG" 2>&1 || true
                    log "身份伪装缺失已补：props 重建 + compose 挂载注入 → 重建 redroid 容器（一次性，数据卷不动，约 1~3 分钟后开机）"
                fi
            fi
        fi

        ### 3.9.1 热修：容器"新手机"画像（去 调试特征）—— 每次 boot 巡检时检查，
        ### 需要处理时自动执行 harden_system.sh（内部幂等+限频：已处理则跳过不重启）。
        ### 4.0.3：安装阶段已执行过时跳过（同一容器 10 分钟内），避免刚装完重复检查。
        if [ -f "$APP_DIR/scripts/harden_system.sh" ] && [ "$_ip_busy" = "0" ] && [ "$_ip_recent" = "0" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/harden_system.sh" >>"$LOG" 2>&1 || true
        fi
        ### 3.9.9：受限档运行期复核（无 su / adbd 非系统身份 / ADB 仅本机）。
        ### 脚本内部按标记与档位自判，非该档直接退出；60 秒节流。
        if [ -f "$APP_DIR/scripts/runtime_guard.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/runtime_guard.sh" >>"$LOG" 2>&1 || true
        fi
        ### 3.9.9：硬件视频编码（默认开启，可在向导里关掉）。两种情形：
        ###   ① 向导选了启用但尚未生效 → 执行一次 enable（成功后清请求标记）
        ###   ② 已启用但容器重建导致注入丢失/属性被重置 → repair
        ### 脚本内部有前置检测与失败自动回退；未启用时直接退出，无副作用。
        ### 每个新容器 ID 最多尝试一次；失败立即保留软件编码，不再周期性重试，
        ### 避免媒体栈反复重启、黑屏以及旧事务回滚到新容器。
        _hw_cid="$(docker inspect -f '{{.Id}}' "$C" 2>/dev/null)"
        ### 4.0.3：安装阶段准备正在跑或刚完成 10 分钟内，硬编已由 install_prepare 处理，跳过。
        if [ "$_ip_busy" = "1" ] || [ "$_ip_recent" = "1" ]; then
            _hw_cid=""
        fi
        _hw_attempt_cid="$(cat "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null)"
        ### 2026-12-06（D30）：已被自动回退封锁时整块跳过，不再 enable/repair，
        ### 只在还残留启用请求时清掉并记一行，避免每轮巡检刷屏。
        if [ -f "$VAR_DIR/hwenc.blocked" ]; then
            if [ -f "$VAR_DIR/hwenc.requested" ]; then
                rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
                echo "[$(date '+%F %T')] 硬编已被自动关闭（$(head -n1 "$VAR_DIR/hwenc.blocked" 2>/dev/null)），忽略本次启用请求" >>"$LOG"
            fi
            _hw_cid=""
        fi
        if [ -n "$_hw_cid" ] && [ "$_hw_cid" != "$_hw_attempt_cid" ]; then
            _hw_state="$(cat "$VAR_DIR/hwenc.status" 2>/dev/null || echo none)"
            _hw_last="$(cat "$VAR_DIR/hwenc.last_run" 2>/dev/null || echo 0)"
            _hw_now="$(date +%s)"
            case "${_hw_last:-0}" in ''|*[!0-9]*) _hw_last=0 ;; esac
            if [ "$_hw_state" = "enabled" ]; then
                if [ $((_hw_now - _hw_last)) -ge 120 ]; then
                    TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                        bash "$APP_DIR/scripts/hwenc_ctl.sh" repair >>"$LOG" 2>&1 || true
                    echo "$_hw_now" > "$VAR_DIR/hwenc.last_run" 2>/dev/null || true
                    printf '%s\n' "$_hw_cid" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
                fi
            elif [ -f "$VAR_DIR/hwenc.requested" ]; then
                if [ $((_hw_now - _hw_last)) -ge 120 ]; then
                    ### 2026-12-06（D30）：启用前再判一次宿主能力（宿主可能换过显卡/驱动）。
                    ### 不可用就直接放弃并保持软件编码，不再把媒体栈拖进崩循环。
                    _hc_ok=1
                    _hc_out=""
                    if [ -f "$APP_DIR/scripts/hwenc_guard.sh" ]; then
                        _hc_out="$(TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" CNAME="$C" \
                            bash "$APP_DIR/scripts/hwenc_guard.sh" hostcheck 2>&1)"
                        _hc_rc=$?
                        [ "$_hc_rc" -eq 0 ] || _hc_ok=0
                    fi
                    if [ "$_hc_ok" != "1" ]; then
                        echo "[$(date '+%F %T')] 宿主无可用硬件编码器（$_hc_out），不启用硬编，保持软件编码" >>"$LOG"
                        rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
                    elif TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
                        bash "$APP_DIR/scripts/hwenc_ctl.sh" enable >>"$LOG" 2>&1; then
                        rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
                        echo "[$(date '+%F %T')] 硬件视频编码已启用" >>"$LOG"
                    else
                        echo "[$(date '+%F %T')] 硬件视频编码启用失败（详见 hwenc.log），保持软件编码" >>"$LOG"
                        rm -f "$VAR_DIR/hwenc.requested" 2>/dev/null || true
                    fi
                    echo "$_hw_now" > "$VAR_DIR/hwenc.last_run" 2>/dev/null || true
                    printf '%s\n' "$_hw_cid" > "$VAR_DIR/hwenc.attempt_container_id" 2>/dev/null || true
                fi
            fi
        fi

        ### 2026-12-06（D30）：硬编启用/请求期间出现 system_server 崩循环 → 自动关闭硬编回退软编，
        ### 必要时重启一次容器恢复。脚本自带 120 秒节流与 hwenc.blocked 封锁，不会重复触发。
        if [ -f "$APP_DIR/scripts/hwenc_guard.sh" ]; then
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" CNAME="$C" \
                bash "$APP_DIR/scripts/hwenc_guard.sh" patrol >>"$LOG" 2>&1 || true
        fi

        ### 2026-12-06：system_server 崩溃循环自愈。实测元凶是音频守护反复
        ### `ctl.restart media`（Codec2 本身无罪：A/B 验证只开 ccodec=1 不重启 media
        ### → 0 崩溃且 Opus 正常）。崩溃循环会让 input/activity/window/package 服务全部
        ### 消失 → 无画面、控制注入失败、文件中心/单应用/终端异常、网关回落状态页。
        ### 处置：落 codec2.blocked（音频守护不再重启 media）+ 回退 OMX + 必要时重启一次容器。
        if [ -f "$APP_DIR/scripts/system_guard.sh" ]; then
            TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" CNAME="$C" \
                bash "$APP_DIR/scripts/system_guard.sh" patrol >>"$LOG" 2>&1 || true
        fi

    ### 3.9.1 热修：禁用面板版本检查弹窗（更新由应用发版统一管理）
        if [ -f "$APP_DIR/scripts/disable_update_popup.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/disable_update_popup.sh" >>"$LOG" 2>&1 || true
        fi
        ### 3.9.9-r50：前端「等待推流」超时是写死的 10 秒（bundle 里 const w=1e4），
        ### 而静止画面下 agent 只在整分钟出帧，实测首帧 7~50 秒 → 必然误报「连接失败」。
        ### 这里补丁成 70 秒；容器重建后 overlay 会回退，所以每轮巡检都兜一次（脚本自身幂等）。
        if [ -f "$APP_DIR/scripts/fix_frontend_timeout.sh" ]; then
            TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/fix_frontend_timeout.sh" >>"$LOG" 2>&1 || true
        fi

        ### 3.9.2：桌面图标自动补齐 —— 面板/adb 安装的第三方应用不会自动上桌面
        ###（AOSP Launcher3 只进抽屉）；巡检检测到"有包未上桌面"才动数据库，
        ### 仅提交缺失图标，不中断当前桌面。
        if [ -f "$APP_DIR/scripts/app_desktop_sync.sh" ]; then
            CNAME="$C" TRIM_PKGVAR="$VAR_DIR" bash "$APP_DIR/scripts/app_desktop_sync.sh" 2>/dev/null || true
        fi

        ### 镜像版本只能在真实容器启动后确认，禁止把“拉取成功”当作版本正确。
        _expected_ver="$(cat "$VAR_DIR/android_version" 2>/dev/null | tr -d '\r\n\t ')"
        _actual_release="$(docker exec "$C" getprop ro.build.version.release 2>/dev/null | tr -d '\r\n\t ')"
        _actual_ver="${_actual_release%%.*}"
        case "$_expected_ver" in 11|12|13|14|15|16) ;;
            *) _expected_ver="" ;;
        esac
        if [ -n "$_expected_ver" ] && [ -n "$_actual_ver" ]; then
            if [ "$_actual_ver" = "$_expected_ver" ]; then
                _image_id="$(docker inspect -f '{{.Image}}' "$C" 2>/dev/null)"
                printf '%s\n' "$_image_id" > "$VAR_DIR/image_version_verified.${_expected_ver}" 2>/dev/null || true
                mkdir -p "$VAR_DIR/vol-data" 2>/dev/null || true
                printf '%s\n' "$_image_id" > "$VAR_DIR/vol-data/.image_version_verified.${_expected_ver}" 2>/dev/null || true
            else
                rm -f "$VAR_DIR/image_version_verified.${_expected_ver}" "$VAR_DIR/vol-data/.image_version_verified.${_expected_ver}" 2>/dev/null || true
                log "严重：所选 AOSP $_expected_ver，容器实际 AOSP ${_actual_release:-未知}；已停止错误容器"
                docker stop -t 10 "$C" >/dev/null 2>&1 || true
                continue
            fi
        fi

        ### 3.9.7：禁用 Google 设置向导。容器内没有 WiFi 硬件，它的 WifiService 请求会被
        ### 拒绝并抛 FATAL EXCEPTION 反复崩溃（实测两分钟内崩两次）。GMS 重装或容器重建
        ### 后包状态会被恢复成启用，所以每轮巡检都做一次幂等收敛。
        if timeout 12 docker exec "$C" sh -c 'pm list packages -e 2>/dev/null' 2>/dev/null | grep -q com.google.android.setupwizard; then
            timeout 10 docker exec "$C" sh -c 'pm disable-user --user 0 com.google.android.setupwizard' >/dev/null 2>&1 &&                 log "已禁用 Google 设置向导（容器无 WiFi 硬件，避免其反复崩溃）"
        fi

        ### 3.9.7：GMS 补装巡检。用户勾了 GMS 但安装流程可能没走 start_pull_bg 那条路
###        （镜像已存在直接起容器时不会触发），容器重建后 /system 又会回退。
###        判定：标记=yes + 容器 boot 完成 + 容器内确实没有 GMS + 当前没有安装进程
###        → 后台补装。install_gms.sh 内部有「已装则跳过」，不会重复装。
        if [ -f "$VAR_DIR/install_gms" ] && [ "$(cat "$VAR_DIR/install_gms" 2>/dev/null | tr -d '\r\n ')" = "yes" ]; then
            if [ "$(timeout 8 docker exec "$C" getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" = "1" ]; then
                if ! timeout 15 docker exec "$C" sh -c 'pm list packages 2>/dev/null' 2>/dev/null | grep -q com.google.android.gms; then
                    if ! ps -eo args 2>/dev/null | grep -F "scripts/install_gms.sh" | grep -v grep >/dev/null 2>&1; then
                        ### 2026-12-17：失败后冷却 30 分钟再自动重试，避免镜像源慢时每分钟重拉、
                        ### 把 Docker/磁盘拖满导致「等待检测设备很久」。
                        _gms_fail_at=$(cat "$VAR_DIR/install_gms_last_fail" 2>/dev/null || echo 0)
                        case "$_gms_fail_at" in ''|*[!0-9]*) _gms_fail_at=0 ;; esac
                        if [ $(( $(date +%s) - _gms_fail_at )) -ge 1800 ]; then
                            if [ -f "$APP_DIR/scripts/install_gms.sh" ]; then
                                log "检测到 GMS 标记但仍未安装 → 后台补装"
                                ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/install_gms.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
                            fi
                        fi
                    fi
                fi
            fi
        fi

        ### 3.9.2 补：ADB 保活 —— redroid 镜像的 adbd 不是开机自启的，只在安装/启用时
        ### 由 redroid_adb_forward.sh 的 ensure_adbd 拉起一次；容器一重启（升级、清理调试特征
        ### 画像、崩溃自愈都会重启）adbd 就没了，宿主转发器一直重连却连不上目标端口
        ### （实测 2026-10-30：容器 Up 8 小时、init.svc.adbd 为空、5555 未监听，
        ### adb_forward.log 每 23 秒重建一次转发器）。这里每轮巡检兜一次，开销极小。
        if [ "$(docker exec "$C" sh -c 'getprop init.svc.adbd' 2>/dev/null | tr -d '\r\n')" != "running" ]; then
            docker exec -u 0 "$C" sh -c 'setprop service.adb.tcp.port 5555; start adbd' >/dev/null 2>&1 || true
            log "adbd 未运行 → 已尝试拉起（ADB 直连 5555）"
        fi

        ### 3.9.9-r48：cgroups.json 必须每轮校验一次。
        ### 容器被重建（停用启用自愈、崩溃自愈、升级）后 overlay 是全新的，
        ### 之前注入的精简版会丢 → 内核又开始打 `cgroup: Unknown subsys name 'memory'`。
        ### 脚本自身幂等（内容一致直接退出、不重启），同一容器 10 分钟冷却。
        ### 按容器 boot id 去重：容器重建后 init 会重新拉起，标记失效即自动再清一次。
        ### 4.0.3：cgroups.json 已由安装阶段 install_prepare 对当前容器写入并记录完成标记，
        ### 同一容器不再重复后台拉起；容器重建（ID 变化）后由本巡检照常兜底。
        if [ -x "$APP_DIR/scripts/fix_cgroups_json.sh" ] && [ "$_ip_busy" = "0" ] && [ "$_ip_same" = "0" ]; then
            ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
              nohup bash "$APP_DIR/scripts/fix_cgroups_json.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
        fi
        ### 3.9.9-r49：把运行中的 agent 参数落成容器自启用的 conf，再校验容器开机自启。
        ### 参数直接从 /proc/<pid>/cmdline 取（不另外拼一遍），conf 有变化才写。
        if [ -x "$APP_DIR/scripts/agent_conf_save.sh" ]; then
            ( TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/agent_conf_save.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
        fi
        ### 3.9.9-r49：容器自身的开机自启也得每轮校验一次。
        ### 容器被重建后 overlay 是全新的，/vendor/etc/init 里那条 rc 会丢 —— 丢了以后
        ### 「NAS 重启 → 飞牛不调 status → 宿主没人部署 agent → 设备一直离线」就会复现。
        ### 脚本幂等（rc 已在且 init 已加载就直接退出、不重启），同一容器最多重启 2 次。
        if [ -x "$APP_DIR/scripts/agent_boot_inject.sh" ]; then
            ( TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" \
              nohup bash "$APP_DIR/scripts/agent_boot_inject.sh" >>"$LOG" 2>&1 & ) 2>/dev/null || true
        fi
        ### 3.9.9-r46：画面巡检守护（webrtc_watchdog）缺失时补起。
        ### 背景（2026-11-18 实测）：它此前只由 start_pull_bg / upgrade_callback 拉起，
        ### 而飞牛「停用→启用」只做 compose start，不调 start —— 停用一次后它就再也不回来。
        ### 历史上还是以 root 身份启动的（宿主进程表里留 root 常驻），现在脚本内已加
        ### setpriv 降权；看护本身跑在包用户身份，这里直接以当前身份起。
        ### 判活只比对 "scripts/<脚本名> supervise"：同一目录有 /vol1/@appcenter/yunxia
        ### 与 /var/apps/yunxia/target 两个等价路径，带全路径会漏判并每轮重复拉起。
        ### （ADB 转发守护的补起在下面的服务自检里已有，不在这里重复。）
        # 独立 webrtc_watchdog.sh 已移除；其必要巡检由本守护统一承担。

        ### 每次容器开机只执行一次轻量内存/日志校准。旧脚本 optimize_boot.sh 从来没有
        ### 任何入口调用（lmkd 阈值一直没生效），现已从包内删除，阈值改由这里直接设置。
        ### 这里不重启 framework 或 SurfaceFlinger，避免与首帧和控制通道争抢资源。
        _pressure_boot="$(docker inspect -f '{{.State.StartedAt}}' "$C" 2>/dev/null | tr -d '\r\n')"
        _pressure_mark="$VAR_DIR/pressure_tuned.boot"
        if [ -n "$_pressure_boot" ] && [ "$(cat "$_pressure_mark" 2>/dev/null)" != "$_pressure_boot" ]; then
            docker exec "$C" setprop sys.lmk.minfree_levels \
                '16384:0,24576:100,32768:200,49152:250,65536:900,98304:950' >/dev/null 2>&1 || true
            # 限制环形日志占用；只改内存缓冲区，不关闭 logcat，也不把日志写到宿主。
            docker exec "$C" logcat -G 2M >/dev/null 2>&1 || true
            printf '%s\n' "$_pressure_boot" > "$_pressure_mark" 2>/dev/null || true
            log "已按本容器校准 lmkd 阈值与 logd 缓冲区（一次性，无服务重启）"
        fi

        # 健康时不写诊断文件，避免覆盖上一次的故障证据；只在文件不存在时留一份基线
        if [ ! -f "$STATUS" ]; then
            collect_diag 0 "$(logcat_gpu_hits)" "健康：boot_completed=1" "无需处理"
        fi
        return 0
    fi
    _now=$(date +%s 2>/dev/null || echo 0)
    _first=$(cat "$STAMP" 2>/dev/null || echo "")
    case "$_first" in ''|*[!0-9]*) _first="$_now"; echo "$_first" > "$STAMP" 2>/dev/null || true ;; esac
    _stuck=$(( _now - _first ))
    _gpu=$(logcat_gpu_hits)
    if [ "$_stuck" -lt "$STUCK_SECS" ]; then
        ### 3.9.8：开机早期快速兜底。surfaceflinger 反复 restarting 是渲染栈起不来的
        ### 明确信号，不必等满 240s 阈值 + logcat 命中数；90 秒即回退软件渲染。
        ### （虚拟机 GPU 直通失败实测卡了 75 分钟，用户看到的就是「一直没设备」。）
        if [ "$_stuck" -ge 90 ]; then
            _sf=$(docker exec "$C" getprop init.svc.surfaceflinger 2>/dev/null | tr -d '\r\n')
            _rmode=$(sed -n 's/^MODE=//p' "$VAR_DIR/render-mode" 2>/dev/null | head -n1)
            if [ "$_sf" = "restarting" ] && [ "$_rmode" != "software" ] && [ ! -f "$MARK" ]; then
                log "开机 ${_stuck}s 且 surfaceflinger=restarting（渲染栈崩溃）→ 提前回退软件渲染并重建"
                date '+%F %T' > "$MARK" 2>/dev/null || true
                if [ -f "$APP_DIR/scripts/tune_compose.sh" ] && [ -f "$COMPOSE" ]; then
                    bash "$APP_DIR/scripts/tune_compose.sh" --force-software "$COMPOSE" >>"$LOG" 2>&1 || true
                fi
                ( cd "$(dirname "$COMPOSE")" 2>/dev/null && docker compose -p yunxia up -d --force-recreate redroid ) >>"$LOG" 2>&1 || true
                rm -f "$STAMP" 2>/dev/null || true
                log "已提前按软件渲染重建 redroid，等待重新开机"
                return 0
            fi
        fi
        log "boot 尚未完成（已 ${_stuck}s，阈值 ${STUCK_SECS}s），继续观察"
        collect_diag "$_stuck" "$_gpu" "开机中（未超阈值）" "继续观察；超过 ${STUCK_SECS}s 仍未开机将自动诊断"
        return 0
    fi
    log "boot 卡住 ${_stuck}s（boot_completed 为空）→ 采集诊断"
    collect_diag "$_stuck" "$_gpu" "开机卡住（已 ${_stuck}s）" \
        "见 $STATUS 与 $LOG；若为 GPU 直通失败，守护会自动回退软件渲染并重建容器"
    maybe_heal
}

### 3.9.3：停用自清（审核项）——实测 fnOS「停用」只停容器，从不调用 cmd/main stop
### （appcenter-cli stop 期间无 cmd/main 进程、main.log 也无记录），宿主侧守护无人处理，
### 停用后仍有 boot_guard / fix_keystore / audio_fix / adb_forward / agent 循环 / 网关在跑。
### 判据用「连续 5 分钟不是 running」而不是「几轮巡检」：用户点启用后容器从 created →
### running 可能需要几十秒到几分钟（镜像/重建慢时更久），按轮次判会在启动窗口里误杀刚拉起的
### 守护链。计时起点落盘，守护重启也不会重置；created/restarting 一律视为「正在启动」。
_SELF_PID=$$
DIS_SINCE="$VAR_DIR/.app_down_since"

### APP_DIR 默认 /var/apps/yunxia/target 是软链，但飞牛拉起守护时用的可能是真实路径
### /vol1/@appcenter/yunxia（实测两种并存，且并非总是成对出现）。凡是按路径匹配
### 进程的地方都必须两种都认，否则会「假报缺失」或「漏杀」。
_APP_REAL="$(readlink -f "$APP_DIR" 2>/dev/null || true)"
[ -n "$_APP_REAL" ] || _APP_REAL="$APP_DIR"
_app_alive(){
    ps -eo args 2>/dev/null | grep -E "($APP_DIR|$_APP_REAL)/$1" | grep -v grep >/dev/null 2>&1
}

_container_up(){
    ### 返回 0 = 在运行或正在启动；1 = 已停止/不存在
    if docker inspect "$C" >/dev/null 2>&1; then
        _st=$(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null | tr -d '\r\n')
        case "$_st" in
            running|restarting|created|paused) return 0 ;;
        esac
        ### 容器在、状态读不出来（docker 抖动）→ 按在运行处理，避免误判停用
        [ -z "$_st" ] && return 0
        return 1
    fi
    ### inspect 失败要区分两种完全不同的情况（这里曾判错，导致容器根本没被创建）：
    ###   · docker 本身正常、只是容器不存在 → 视为「未运行」，交给 ensure_containers 创建
    ###   · docker 守护不可用 → 不确定，按在运行处理，别把守护链清掉
    if docker info >/dev/null 2>&1; then
        return 1
    fi
    return 0
}

### 容器是否存在（与「存在但已停」区分开，两者语义完全不同）：
###   · 不存在 = 从没创建成功 → 应用中心「启用」只会 compose start，必然报 12005
###   · 存在但已停 = 用户主动停用 → 保持停用，不拉起
_has_container(){
    docker inspect "$C" >/dev/null 2>&1
}

### 3.9.3：飞牛的「启用」只执行 compose start（实测失败日志：
### exit status 1: service "redroid" has no container to start，应用中心报 12005 →
### 前端只显示「docker不可用 / compose或者container异常」）。也就是说**容器不存在时，
### 用户怎么点启用都不可能成功**，必须由我们自己把容器创建出来。
### 首次安装时镜像还在后台下载、或下载中断，install_callback 的 up 就会失败，
### 这时容器不存在、应用中心永远启用不了 —— 群里「从内测到现在没打开过」就是这条。
### 处理：容器不存在且用户没停用（.want_running 存在）时，每 3 分钟尝试一次 compose up。
WANT_RUNNING="$VAR_DIR/.want_running"
_up_try_ts=0
ensure_containers(){
    [ -f "$WANT_RUNNING" ] || return 0
    _has_container && return 0
    _now=$(date +%s)
    [ $(( _now - _up_try_ts )) -lt 180 ] && return 0
    _up_try_ts=$_now
    ### 镜像没就绪时不要空跑（compose 会同步拉 2GB，把 up 卡住）：有拉取进程在跑就等它。
    if [ -f "$VAR_DIR/pull.pid" ] && kill -0 "$(cat "$VAR_DIR/pull.pid" 2>/dev/null)" 2>/dev/null; then
        log "容器尚未创建，镜像仍在下拉中 → 等待下拉完成"
        return 0
    fi
    log "容器不存在（启用只会 compose start，永远起不来）→ 主动创建：docker compose up -d"
    _out="$( cd "$APP_DIR/docker" 2>/dev/null && docker compose -p yunxia up -d 2>&1 )"
    echo "$_out" | tail -5 >> "$VAR_DIR/docker_up_retry.log" 2>/dev/null
    if _has_container; then
        log "容器已创建 → 应用中心的「启用」现在可以正常工作了"
    else
        log "容器创建仍失败，5 分钟后重试（详情见 $VAR_DIR/docker_up_retry.log）"
        echo "[$(date '+%F %T')] up 失败：$(echo "$_out" | tail -3 | tr '\n' ' ')" >> "$VAR_DIR/docker_up_retry.log" 2>/dev/null
    fi
}

deactivate_cleanup(){
    log "主容器连续 ${_down_secs:-300}s 未运行 → 判定为应用已停用：停画面服务、清理其余守护（本看护保留，等启用后自动复原）"
    docker stop "$C_WEB" >/dev/null 2>&1 || true
    ### 只清本应用自己的进程：必须带应用路径前缀，否则同机其它应用（如 opencode 的
    ### gateway_amd64）会被同名匹配误杀。APP_DIR 与真实路径两种前缀都要覆盖
    ### （实测同一台机器上两者并存：网关/agent 循环跑在真实路径下）。
    ### 保留自己：启用时飞牛不保证调用 cmd/main start（实测多次只做 compose up），
    ### 若本看护也退出，就没有任何东西把网关/音频/ADB 拉回来 → 门户 502、ADB 断。
    for _pre in "$APP_DIR" "$_APP_REAL" "/var/apps/yunxia/target"; do
        [ -n "$_pre" ] || continue
        for _rel in "scripts/fix_keystore.sh" "server/audio_fix.py" \
                    "scripts/redroid_adb_forward.sh" "scripts/agent_autodeploy.sh" \
                    "scripts/webrtc_watchdog.sh" \
                    "server/gateway_amd64" "server/gateway_arm64"; do
            ps -eo pid,args 2>/dev/null | grep -F "$_pre/$_rel" | grep -v grep | awk '{print $1}' | while read -r _p; do
                [ "$_p" = "$_SELF_PID" ] && continue
                kill -9 "$_p" 2>/dev/null || true
            done
        done
    done
    ### agent_autodeploy 的常驻循环是 `bash -c while :; do ... scripts/agent_autodeploy.sh ...`，
    ### 命令行里脚本名出现在 bash -c 的字符串中，上面的按前缀匹配可能对不上（实测漏杀），
    ### 这里再按「脚本名 + 应用路径」双重条件兜底清一次。
    ### 3.9.4：把 /var/apps/yunxia/target 软链接别名也纳入，避免同一循环以两种路径
    ### 并存时漏杀（实测停用后仍留了一份 高权限循环）。
    ps -eo pid,args 2>/dev/null | grep -F "scripts/agent_autodeploy.sh" \
        | grep -E "($APP_DIR|$_APP_REAL|/var/apps/yunxia/target)" | grep -v grep | awk '{print $1}' | while read -r _p; do
        [ "$_p" = "$_SELF_PID" ] && continue
        kill -9 "$_p" 2>/dev/null || true
    done
    rm -f "$PIDFILE" 2>/dev/null || true
    ### 注意：不 exit。停在休眠态，每轮只做一次 docker inspect；容器回来后由
    ### ensure_helpers 把网关/音频/ADB/agent 全部还原。
    _dormant=1
}

### 启用后复原：容器在跑就把缺失的辅助守护补回来（每 5 分钟最多执行一次）
### 依赖上面已定义的 _APP_REAL / _app_alive（两种路径前缀都认）。
_ensure_ts=0
_gw_restart_ts=0
ensure_helpers(){
    ### 3.9.9：确保投屏核心进程能启动 —— app_process 副本 + 最小能力 + bind mount。
    ### 上游 agent 会把自己降权到 shell(2000)，而 redroid 的 app_process 在非 系统身份下
    ### 会 abort（chown/chmod dalvik-cache 无权限），细节见 scripts/app_process_caps.sh。
    ### 这里每轮做一次幂等检查（已挂载时只有一次 docker exec，开销很小）。
    if [ -f "$APP_DIR/scripts/app_process_caps.sh" ] && ! pkg_files_fresh; then
        TRIM_PKGVAR="$VAR_DIR" TRIM_APPDEST="$APP_DIR" \
            bash "$APP_DIR/scripts/app_process_caps.sh" --runtime >/dev/null 2>&1 || true
    fi
    ### 3.9.9：系统导航条修复 —— 镜像的导航栏 overlay 全部未启用，导航条按错误
    ### 默认高度绘制且 inset 不一致，会盖住应用底部控件（实测暂停键点不了）。
    ### 脚本内部幂等：已修复时只有一次 docker exec 检查；AOSP 未启动完成直接退出。
    if [ -f "$APP_DIR/scripts/fix_navbar.sh" ]; then
        TRIM_PKGVAR="$VAR_DIR" TRIM_APPDEST="$APP_DIR" \
            bash "$APP_DIR/scripts/fix_navbar.sh" --runtime >/dev/null 2>&1 || true
    fi
    ### 3.9.4：画面服务容器缺失时补建（放在 5 分钟限频之前 —— docker inspect 开销很小，
    ### 这一步决定面板能否打开，值得每轮都确认）。
    ### 实测（2026-11-01 停用→启用）：飞牛的「启用」只执行 compose start，只能启动**已存在**
    ### 的容器；画面服务容器缺失时它不会补建，而 _has_container 只看 redroid 容器 —— AOSP 还在
    ### 就不会触发 ensure_containers → 8443 一直无响应、应用中心点开是白屏。
    ### 【3.9.4 修正】补建必须以「应用处于运行态」为前提：用户点停用时，画面容器先退出、
    ### redroid 容器还在优雅停止中，此时若无条件补建，会把刚停掉的容器重新拉起来 ——
    ### 实测表现为「停用不彻底 + 容器反复重建」。这里用 redroid 容器是否 running 作为判据。
    ### 3.9.9：升级/重装窗口内不补建（这里的 compose up 正是升级撞车的直接来源，
    ### 见 pkg_files_fresh 注释）。窗口外行为不变。
    ### 3.9.9：画面服务已改为宿主机内置投屏进程，没有容器可补建。
    ### 这里改成「进程保活」：AOSP 在跑而投屏进程不在就拉起（幂等，已在跑直接返回）。
    ### 保留「AOSP 在跑」这个前提，避免用户点停用时把服务又拉回来。
    if docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | grep -q true; then
        if ! bash "$APP_DIR/scripts/fncast_daemon.sh" status 2>/dev/null | grep -q running; then
            log "画面服务进程不在 → 拉起内置投屏进程"
            bash "$APP_DIR/scripts/fncast_daemon.sh" start >>"$VAR_DIR/fncast-launch.log" 2>&1 || true
        fi
    fi
    ### 3.9.7：网关巡检每轮都做（原被 300 秒节流挡住，网关一挂最长 5 分钟
    ### 无人拉起，飞牛统一网关反代到死 socket 就吐裸「Bad Gateway」）。
    ### 同时按架构选二进制（ARM 原来无条件用 amd64）+ 增加死 socket 检测。
    _gw_arch="$(uname -m 2>/dev/null)"
    case "$_gw_arch" in
        aarch64|arm64) _gw_bin="$APP_DIR/server/gateway_arm64" ;;
        *)             _gw_bin="$APP_DIR/server/gateway_amd64" ;;
    esac
    _gw_sock="$APP_DIR/app.sock"
    _gw_bad=0
    if ! _app_alive "server/$(basename "$_gw_bin") supervise"; then
        _gw_bad=1
        log "网关守护缺失 → 重新拉起（$(basename "$_gw_bin")）"
    elif [ ! -S "$_gw_sock" ]; then
        ### 3.9.9：socket 文件本身不见了，也必须算「坏」。旧写法把连通性检测挂在
        ### 「文件存在」分支里，文件不存在时 _gw_bad 始终保持 0，于是永远不修，
        ### 飞牛统一网关只能一直回 Bad Gateway（实测某台机器挂了两小时无人拉起）。
        _gw_bad=1
        log "app.sock 不存在（入口丢失，网关进程在但入口没了）→ 重建网关入口"
    else
        python3 - "$_gw_sock" <<'PY' 2>/dev/null || _gw_bad=1
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(1)
try:
    s.connect(sys.argv[1]); s.close()
except Exception:
    sys.exit(1)
PY
        if [ "$_gw_bad" = "1" ]; then
            log "app.sock 死 socket → 清理并重启网关"
        else
            ### 3.9.9-r24：能 connect 不等于能干活。实测存在「socket 通、网关内部卡死」
            ### 的情况：飞牛反代照样回 502 Bad Gateway，但进程在、socket 也在，
            ### 旧检查永远不会修。这里补一次真实 HTTP 请求 —— 只要拿不到任何状态码
            ### （curl 的 000）就判坏。返回 401/404 之类都算活着，不做业务判断。
            _gw_code=$(curl -s -o /dev/null -m 4 -w '%{http_code}' \
                --unix-socket "$_gw_sock" http://localhost/api/status 2>/dev/null)
            case "${_gw_code:-000}" in
                000|"")
                    _gw_bad=1
                    log "app.sock 能连但不回 HTTP（网关内部卡死）→ 重启网关"
                    ;;
            esac
        fi
    fi
    if [ "$_gw_bad" = "1" ] && [ -x "$_gw_bin" ]; then
        _gw_now=$(date +%s)
        if [ $(( _gw_now - _gw_restart_ts )) -ge 30 ]; then
            _gw_restart_ts=$_gw_now
            rm -f "$_gw_sock" 2>/dev/null || true
            ### 3.9.9-r28：本守护可能是 root（systemd 托管），而网关是用户可见的前端，
            ### 必须降权到包用户启动 —— 官方口径「前台进程不要 root」。
            ( cd / && export TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" TRIM_RUN_USERNAME="$PKG_USER"
              as_pkg "$_gw_bin" start ) >/dev/null 2>&1 &
        fi
    fi
    _now=$(date +%s)
    [ $(( _now - _ensure_ts )) -lt 300 ] && return 0
    _ensure_ts=$_now
    ### 网关单实例校验（3.9.9）：同一台机器出现两个网关守护时，双方会不断
    ### os.Remove(app.sock) + 重绑抢同一个入口，表现是页面间歇 502 Bad Gateway、
    ### 投屏画面却一直正常（媒体走 WebRTC 不经过该 socket），极易误判成飞牛的问题。
    ### 内部实测（2026-11-14）本机就并存了 3869 与 961 两个守护。这里收敛为单实例。
    _gwn=$(ps -eo args 2>/dev/null | grep -F "$APP_DIR/server/gateway" \
        | grep -E 'gateway(_amd64|_arm64) (supervise|serve)' | grep -v grep | wc -l)
    if [ "${_gwn:-0}" -gt 1 ] && [ -x "$_gw_bin" ]; then
        log "检测到 ${_gwn} 个网关守护并存（互抢 app.sock）→ 收敛为单实例"
        ( cd / && TRIM_APPDEST="$APP_DIR" TRIM_PKGVAR="$VAR_DIR" "$_gw_bin" start >/dev/null 2>&1 & ) || true
    fi
    ### 音频守护
    if [ -x "$APP_DIR/server/audio_fix.py" ] && ! _app_alive "server/audio_fix.py watchdog"; then
        log "音频守护缺失 → 重新拉起"
        TRIM_PKGVAR="$VAR_DIR" nohup python3 "$APP_DIR/server/audio_fix.py" start >/dev/null 2>&1 &
    fi
    ### ADB 转发
    if [ -x "$APP_DIR/scripts/redroid_adb_forward.sh" ] && ! _app_alive "scripts/redroid_adb_forward.sh supervise"; then
        log "ADB 转发守护缺失 → 重新拉起"
        TRIM_PKGVAR="$VAR_DIR" nohup bash "$APP_DIR/scripts/redroid_adb_forward.sh" install >/dev/null 2>&1 &
    fi
}

### ---------------------------------------------------------------------------
### 3.9.9-r24：健康快照 —— 让故障自己留证，用户不需要敲任何命令
### 群友报障时最缺的就是「出问题那一刻的状态」：日志会被下一次重启清掉，
### 只能靠用户回忆「它自己退出了」。这里每轮巡检把关键状态写成一个纯文本快照，
### 网关状态页会读它并展示，用户截一张图就等于把完整现场发过来了。
### 只做只读采集，不改任何状态；任何一步失败都不影响巡检本身。
### ---------------------------------------------------------------------------
write_health() {
    local _hf="$VAR_DIR/health.txt"
    {
        echo "yunxia 健康快照  $(date '+%F %T')"
        echo "------------------------------------------------------------"
        echo "容器 AOSP    : $(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null || echo none)"
        echo "容器 画面    : $(docker inspect -f '{{.State.Status}}' "$C_WEB" 2>/dev/null || echo none)"
        echo "AOSP boot   : $(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')"
        echo "网关进程    : $(ps -eo pid,args 2>/dev/null | grep -F "$APP_DIR/server/gateway" | grep -E 'gateway(_amd64|_arm64) (supervise|serve)' | grep -v grep | awk '{print $1}' | head -1)"
        echo "网关入口    : $([ -S "$APP_DIR/app.sock" ] && echo 'app.sock 存在' || echo 'app.sock 缺失')"
        echo "画面端口    : $(ss -lnt 2>/dev/null | grep -cE ':(${WEB_PORT:-18445})\b') 个监听"
        echo "agent 进程  : $(docker exec -u 0 "$C" sh -c 'pidof cloudphone-agent' 2>/dev/null | tr -d '\r\n')"
        echo "投屏核心    : $(docker exec -u 0 "$C" sh -c 'stat -c "mode=%a uid=%u" /data/local/tmp/app_process 2>/dev/null' 2>/dev/null | tr -d '\r\n')"
        echo "媒体注入    : $(docker exec -u 0 "$C" sh -c 'cat /vendor/etc/media_codecs.xml 2>/dev/null' 2>/dev/null | grep -c "c2.hardware") 条 c2.hardware（0=走软件编码，正常）"
        echo "硬件编码    : $(cat "$VAR_DIR/hwenc.status" 2>/dev/null)$([ -f "$VAR_DIR/hwenc.deferred" ] && echo '（暂缓：当前分辨率超上限）')"
        echo "------------------------------------------------------------"
        echo "最近巡检日志（末尾 20 行）："
        tail -20 "$LOG" 2>/dev/null | sed 's/^/  /'
    } > "$_hf" 2>/dev/null || true
}


### 用户停用时把前端网关也停掉（否则飞牛反代仍能打开面板，等于没停）。
### 用 pid 精确匹配，不用 pkill -f —— 命令行里带同样字符串的 shell 会被误杀。
kill_gateway(){
    for _p in $(ps -eo pid,args 2>/dev/null | grep -F "$APP_DIR/server/gateway_" \
            | grep -E 'gateway_(amd64|arm64) (supervise|serve)' | grep -v grep | awk '{print $1}'); do
        kill "$_p" 2>/dev/null || true
    done
    for _p in $(ps -eo pid,args 2>/dev/null | grep -F "$APP_DIR/server/gateway_" \
            | grep -E 'gateway_(amd64|arm64) (supervise|serve)' | grep -v grep | awk '{print $1}'); do
        kill -9 "$_p" 2>/dev/null || true
    done
    rm -f "$APP_DIR/app.sock" 2>/dev/null || true
}

supervise_loop(){
    ### 3.9.9-r41：这一行原来把赋值写在了 log 的同一行
    ###   log "……"    _down_max="${BG_DOWN_SECS:-300}"
    ### bash 把它当成 log 的第二个参数（日志尾巴上那个 _down_max=300 就是证据），
    ### 变量本身从未赋值；后面 [ "$_down_secs" -ge "$_down_max" ] 于是恒报
    ### "integer expression expected"，容器长期停着时该走下休眠清理的分支永远不生效。
    _down_max="${BG_DOWN_SECS:-300}"
    log "开机守护启动（pid=$$，每 ${INTERVAL}s 巡检，卡住阈值 ${STUCK_SECS}s，停止休眠阈值 ${_down_max}s）"
    _dormant=0
    while :; do
        ### 3.9.9：局域网地址漂移自愈（实测 2026-11-14，群友多网卡机器）。
        ### 有线+无线双网卡时，换网/DHCP 变址后 compose 里的 PUBLIC_IP 仍是旧网段地址：
        ### 客户端能连 3478（监听 0.0.0.0），但拿到的中继地址不可达 →
        ### agent.log 表现为「连上 30 秒后 ICE failed」，turnserver 报 allocation timeout。
        ### 判据从严：仅当 ① 模式为 lan ② 旧值是私有地址 ③ 该地址已不在本机任何网卡上
        ### 才判定为残留并重放；每小时最多一次，避免反复重建容器打断投屏。
        _ipf="$VAR_DIR/.ipdrift_fix"
        _ipl=0
        [ -f "$_ipf" ] && _ipl=$(cat "$_ipf" 2>/dev/null || echo 0)
        case "${_ipl:-0}" in ''|*[!0-9]*) _ipl=0 ;; esac
        if [ $(( $(date +%s) - _ipl )) -ge 3600 ]; then
            _mode_now="$(sed -n 's/^MODE=//p' "$VAR_DIR/net.conf" 2>/dev/null | head -n1)"
            _pub_ip="$(sed -n 's/^[[:space:]]*-[[:space:]]*PUBLIC_IP=//p' "$APP_DIR/docker/docker-compose.yaml" 2>/dev/null | head -n1 | tr -d ' \r')"
            _cur_ip="$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')"
            [ -z "$_cur_ip" ] && _cur_ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
            if [ "$_mode_now" = "lan" ] && [ -n "$_pub_ip" ] && [ -n "$_cur_ip" ] && [ "$_pub_ip" != "$_cur_ip" ]; then
                case "$_pub_ip" in
                    10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*)
                        if ! ip -o -4 addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -qx "$_pub_ip"; then
                            log "局域网地址漂移：compose 的 PUBLIC_IP=$_pub_ip 已不在本机网卡上，当前为 $_cur_ip → 按当前地址重放 lan 模式"
                            echo "$(date +%s)" > "$_ipf" 2>/dev/null || true
                            TRIM_PKGVAR="$VAR_DIR" TRIM_APPDEST="$APP_DIR" bash "$APP_DIR/scripts/net_mode.sh" lan >>"$LOG" 2>&1 || true
                        fi
                        ;;
                esac
            fi
        fi

        ### 3.9.8：每轮清掉 compose 重建残留的临时容器（<12位hex>_yunxia-*）。
        ### 这类容器停在 Created，不占端口，但会让用户看到「多个同名前缀容器」；
        ### 一旦被拉起就会抢 8443 与 agent 连接（官方与群友都截过图反馈）。
        ### 放在循环最前面：无论孤儿由哪条路径（安装/启用/守护自愈）产生，一分钟内必被清掉。
        for _orph in $(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -E '^[0-9a-f]{12}_yunxia-' || true); do
            ### 3.9.9-r44：**刚创建不到 120 秒的不动**。compose 重建容器时会把旧容器
            ### 临时改名成 <12位hex>_yunxia-xxx 再删，看护如果抢先 rm，compose 就会报
            ###   Error response from daemon: No such container: <hash>_yunxia-redroid
            ### 重建直接中断、只能重来（2026-11-18 复现两次，官方用户也可能撞上）。
            ### 真残留是「重建结束后仍停在 Created」的，等 120 秒再清完全来得及。
            _ots=$(docker inspect -f '{{.Created}}' "$_orph" 2>/dev/null)
            _oage=0
            if [ -n "$_ots" ]; then
                _osec=$(date -d "$_ots" +%s 2>/dev/null || echo 0)
                case "$_osec" in ''|*[!0-9]*) _osec=0 ;; esac
                [ "$_osec" -gt 0 ] && _oage=$(( $(date +%s) - _osec ))
            fi
            [ "$_oage" -lt 120 ] && continue
            docker rm -f "$_orph" >/dev/null 2>&1 && log "清理 compose 临时容器：$_orph（已存在 ${_oage}s）"
        done
        _up=0
        if _container_up; then
            ### 3.9.9-r28：容器在跑 = 用户已启用，停用标记必须清掉
            [ -f "$USER_STOP" ] && { clear_user_stop; log "容器已运行 → 清除停用标记"; }
            _up=1
            rm -f "$DIS_SINCE" 2>/dev/null || true
            if [ "$_dormant" = "1" ]; then
                log "容器已恢复运行 → 解除休眠，补回辅助守护"
                _dormant=0
                _ensure_ts=0
            fi
            ensure_helpers
        else
            ### 3.9.9-r28：先判「是不是用户主动停用」。
            ### 容器存在且已退出，退出码 0/143/137（137 = docker stop 超时后的强杀）→
            ### 只可能是被停掉的，崩溃不会是这个模式。命中就写标记并彻底休眠：
            ### 不拉容器、不起网关、不补建画面容器 —— 让「停用」真的停住。
            ### 同一次开机内一直保持；重启后 boot_id 变化，标记自动失效并恢复自愈。
            _as=$(docker inspect -f '{{.State.Status}}|{{.State.ExitCode}}' "$C" 2>/dev/null | tr -d '\r\n')
            case "$_as" in
                exited\|0|exited\|143|exited\|137|dead\|*|created\|*)
                    if ! user_stopped; then
                        mark_user_stop
                        log "容器已停止（${_as:-未知}）→ 判定为用户停用，写入停用标记，本次开机不再拉起"
                    fi
                    ;;
            esac
            if user_stopped; then
                kill_gateway
                sleep "$INTERVAL"
                continue
            fi
            if ! _has_container; then
                ### 容器根本不存在（首次安装镜像未就绪 / 早期 up 失败）→ 不能算用户停用，
                ### 主动把容器建出来，否则应用中心的「启用」永远是 12005。
                ensure_containers
            fi
            _now=$(date +%s)
            _since=$(cat "$DIS_SINCE" 2>/dev/null)
            case "$_since" in
                ''|*[!0-9]*) echo "$_now" > "$DIS_SINCE" 2>/dev/null || true ;;
                *)
                    _down_secs=$(( _now - _since ))
                    if [ "$_down_secs" -ge "$_down_max" ] && [ "$_dormant" = "0" ] && _has_container; then
                        deactivate_cleanup
                    fi
                    ;;
            esac
        fi
        # 休眠态（应用已停用）不做巡检；容器明确停止时也不做——此时 boot_completed、
        # harden_system、adbd 之类的检查必然失败，只会往日志里刷「OCI runtime exec failed」
        # 这类噪音，对排查没有帮助。等容器回来（created/restarting/running）再恢复巡检。
        if [ "$_dormant" != "1" ] && [ "$_up" = "1" ]; then once || true; fi
        write_health || true
        rotate_logs || true
        sleep "$INTERVAL"
    done
}

case "${1:-}" in
    once) once ;;
    start)
        # 清理旧实例（按命令行精确匹配，不误伤自身）
        for _p in $(ps -eo pid,args 2>/dev/null | grep -F "boot_guard.sh" | grep -E 'supervise|start' | grep -v grep | awk '{print $1}'); do
            [ "$_p" = "$$" ] && continue
            kill -9 "$_p" 2>/dev/null || true
        done
        ### 3.9.2：pid 文件不可写（历史 系统属主）时退化到 /tmp，不要因为写不进 pid
        ### 就打印 Permission denied 并让整个启动看似失败。
        if [ ! -w "$(dirname "$PIDFILE")" ] 2>/dev/null || { [ -e "$PIDFILE" ] && [ ! -w "$PIDFILE" ]; }; then
            PIDFILE="/tmp/yunxia_boot_guard.$(id -u).pid"
        fi
        if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; then
            ### 3.9.9-r40：只 kill -0 不够 —— pid 被复用 / 进程已成僵尸时同样返回真，
            ### 会让 start 误判「已在运行」而直接退出，结果一个巡检进程都没有。
            ### 这里再确认一次「该 pid 的命令行确实是本脚本的 supervise」。
            _oldpid=$(cat "$PIDFILE" 2>/dev/null)
            if tr '\0' ' ' < "/proc/$_oldpid/cmdline" 2>/dev/null | grep -q "boot_guard.sh supervise"; then
                echo "boot_guard: 已在运行（pid $_oldpid）"; exit 0
            fi
        fi
        ensure_log_writable
        nohup bash "$0" supervise >>"$LOG" 2>&1 &
        _bgpid=$!
        echo "$_bgpid" > "$PIDFILE" 2>/dev/null || true
        ### 3.9.9-r40：确认真起来了再报成功。历史上这里只打印「已启动」，
        ### 而 supervise 早已因重定向失败当场退出，用户与日志都看不出异常。
        sleep 1
        if tr '\0' ' ' < "/proc/$_bgpid/cmdline" 2>/dev/null | grep -q "boot_guard.sh supervise"; then
            echo "boot_guard: 已启动（pid $_bgpid）"
        else
            echo "boot_guard: 启动失败（巡检进程未存活，日志 $LOG）"
            exit 1
        fi
        ;;
    stop)
        if [ -f "$PIDFILE" ]; then kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true; fi
        for _p in $(ps -eo pid,args 2>/dev/null | grep -F "boot_guard.sh" | grep supervise | grep -v grep | awk '{print $1}'); do
            kill -9 "$_p" 2>/dev/null || true
        done
        rm -f "$PIDFILE" 2>/dev/null || true
        echo "boot_guard: 已停止"
        ;;
    status)
        _pid=""
        [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null && _pid=$(cat "$PIDFILE")
        echo "boot_guard: ${_pid:+running (pid $_pid)}${_pid:-not running}"
        echo "容器 $C: $(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null || echo 未知) / boot_completed=$(docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')"
        echo "GPU 回退标记: $([ -f "$MARK" ] && echo 已回退 || echo 未回退)"
        echo "诊断文件: $STATUS $([ -f "$STATUS" ] && echo "($(date -r "$STATUS" '+%F %T' 2>/dev/null))")"
        echo "--- 日志尾部 ---"; tail -8 "$LOG" 2>/dev/null || echo "(无)"
        ;;
    supervise)
        ### 3.9.9-r41：身份自纠 —— 任何路径起的看护都收敛到包用户。
        ### 2026-11-17 实测：飞牛轮询 cmd/main status 的身份是 root，status 是唯一能补起
        ### 看护的入口，于是 boot_guard 成了宿主 root 常驻（pid/log/lock 全变 root 所有）；
        ### 下一次以包用户运行的流程又写不进这些文件 → 看护再次静默失效，循环往复。
        ### 审核口径只允许「后端按需 root」，这里既然包用户就能干（docker 组），
        ### 就在拿锁之前直接 exec 降权，宿主不再留 root 常驻。
        ### BG_NO_DEMOTE=1 可关闭（排障用）。
        if [ "$(id -u 2>/dev/null)" = "0" ] && [ "${BG_NO_DEMOTE:-0}" != "1" ] \
           && id "$PKG_USER" >/dev/null 2>&1; then
            _ru="${RUNUSER_BIN:-}"
            if [ -z "$_ru" ]; then
                for _r in /usr/sbin/runuser /sbin/runuser /usr/bin/runuser /bin/runuser; do
                    [ -x "$_r" ] && { _ru="$_r"; break; }
                done
            fi
            if [ -n "$_ru" ]; then
                ### 3.9.9-r45：**优先用 setpriv，不用 runuser**。
                ### runuser 是 fork + waitpid 的实现：降权后的 bash 是它的子进程，而它自己
                ### 以 root 常驻在宿主进程表里 —— 审核一眼就能看到
                ###   root  runuser -u docker-yunxia -- bash .../boot_guard.sh supervise
                ### 这就是「宿主留 root 常驻」，实测一台机上同时有 3 个这样的父进程。
                ### setpriv 是直接 exec，不产生常驻父进程，进程表里只有包用户的巡检进程。
                _uid=$(id -u "$PKG_USER" 2>/dev/null)
                _gid=$(id -g "$PKG_USER" 2>/dev/null)
                if [ -n "$_uid" ] && [ -n "$_gid" ] && command -v setpriv >/dev/null 2>&1; then
                    exec setpriv --reuid="$_uid" --regid="$_gid" --init-groups -- bash "$0" supervise
                fi
                exec "$_ru" -u "$PKG_USER" -- bash "$0" supervise
            fi
        fi
        ### 3.9.2：真正的单实例锁。PID 文件在并发启动时会被互相覆盖，
        ### 实测升级后会同时跑起两个守护，各自触发 harden_system 重启容器。
        if command -v flock >/dev/null 2>&1; then
            ### 3.9.2 修正：锁文件若因属主/权限打不开（例如历史 高权限进程留下的），
            ### fd 8 根本没建立，`flock -n 8` 必然失败 → 误判"已有实例"直接退出，
            ### 表现为守护怎么都起不来（实测：boot_guard.pid/lock 属主是系统账号）。
            ### 现在锁打不开就退化为"不锁"，并写日志；绝不能因此拒绝启动。
            if exec 8>"$VAR_DIR/boot_guard.lock" 2>/dev/null; then
                if ! flock -n 8 2>/dev/null; then
                    ### 3.9.2 补：僵尸锁 —— 本守护拉起的常驻子进程（fix_keystore.sh 等）
                    ### 会继承 fd 8，父进程退出/被杀后锁仍被它们持有，新实例永远起不来
                    ### （实测 2026-10-30：父进程已不在，lsof 显示 fix_keystore.sh 与 sleep 持有
                    ### boot_guard.lock，日志一直刷「已有实例在运行」，守护实际是停的）。
                    ### 判据：除自己与父进程外，没有第二个「本脚本 supervise」进程。
                    ### 不用 ps|grep 粗筛 —— su/setsid 等启动器的命令行里也带这段字符串，
                    ### 会把启动器当成第二个实例（实测就是这么误判的）。改用 /proc 比对参数：
                    ### argv[1] == 本脚本路径 且 argv[2] == supervise 才算。
                    _bgm=0
                    for _pd in /proc/[0-9]*; do
                        _pid=${_pd#/proc/}
                        [ "$_pid" = "$$" ] && continue
                        [ "$_pid" = "$PPID" ] && continue
                        _a2=$(tr '\0' '\n' < "$_pd/cmdline" 2>/dev/null | sed -n '2p')
                        _a3=$(tr '\0' '\n' < "$_pd/cmdline" 2>/dev/null | sed -n '3p')
                        if [ "$_a2" = "$APP_DIR/scripts/boot_guard.sh" ] && [ "$_a3" = "supervise" ]; then
                            _bgm=$((_bgm + 1))
                        fi
                    done
                    if [ "${_bgm:-0}" -gt 0 ]; then
                        echo "boot_guard: 已有实例在运行（flock 占用），退出"; exit 0
                    fi
                    exec 8>&-
                    _alt="${TMPDIR:-/tmp}/yunxia_boot_guard_$(id -u).lock"
                    if exec 8>"$_alt" 2>/dev/null && flock -n 8 2>/dev/null; then
                        echo "boot_guard: 检测到僵尸锁（持有者已非巡检进程），已切换备用锁 $_alt 继续运行"
                    else
                        echo "boot_guard: 备用锁不可用，本次不启用单实例锁"
                    fi
                fi
            else
                echo "boot_guard: 锁文件不可写（$VAR_DIR/boot_guard.lock），本次不启用单实例锁"
            fi
        fi
        supervise_loop
        ;;
    *) echo "用法：$0 {start|stop|status|once|supervise}"; exit 1 ;;
esac
exit 0
