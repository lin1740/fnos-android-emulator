#!/bin/bash
### install_gms.sh — 在标准版redroid容器中安装GMS（谷歌服务框架+Play商店）
### install_gms.sh — Install GMS (Google Mobile Services + Play Store) into standard redroid container
###
### 触发条件 / Trigger: $VAR_DIR/install_gms 文件存在且内容为 yes（由安装向导设置 / set by installation wizard）
### 安装完成后自动删除该标记文件，避免重复安装 / Marker is removed after installation to prevent re-install
###
### 流程 / Flow: 检测架构 → 拉取对应GMS镜像 → 创建临时容器提取文件 → 等待容器boot_completed → 复制到/system各分区 → 设置权限 → 重启容器 → 清理
###        Detect arch → Pull GMS image → Extract files from temp container → Wait boot_completed → Copy to partitions → Set permissions → Restart → Cleanup

set -u

APP_DIR="${TRIM_APPDEST:-/var/apps/yunxia/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG="${VAR_DIR}/gms_install.log"
MARKER="${VAR_DIR}/install_gms"
C="${CNAME:-yunxia-redroid}"
GMS_TMP="/tmp/yunxia_gms"

### GMS镜像地址配置 / GMS image configuration
### 推送到GHCR后替换为实际地址 / Replace with actual GHCR address after pushing
GMS_IMAGE_BASE="${GMS_IMAGE_BASE:-ghcr.io/lin1740/androidemu-gms}"
### 3.9.7：下面多处 `$GMS_DOCKERHUB_IMAGE` 引用，但脚本开了 set -u 且从未定义该变量，
### 实测直接报「unbound variable」退出，GMS 永远装不上。给空默认值，
### 外部若显式提供仍会追加到候选源列表。
GMS_DOCKERHUB_IMAGE="${GMS_DOCKERHUB_IMAGE:-}"

log() { echo "[$(date '+%F %T')] gms_install: $*" >> "$LOG" 2>/dev/null || true; }

### 检查标记文件 / Check marker
if [ ! -f "$MARKER" ]; then
    exit 0
fi
if [ "$(cat "$MARKER" 2>/dev/null | tr -d '\r\n ')" != "yes" ]; then
    exit 0
fi

### 同一时刻只允许一个安装器工作，避免 boot_guard、安装回调和手动重试互相覆盖。
LOCK_FILE="${VAR_DIR}/install_gms.lock"
exec 9>"$LOCK_FILE" || exit 1
if ! flock -n 9 2>/dev/null; then
    log "已有 GMS 安装任务运行，本次退出"
    exit 0
fi

### 3.9.7：已装就跳过。容器重建后 /system 会回退到镜像原始状态，标记仍在，
### 由 boot_guard 巡检重新触发本脚本；这里先看容器里到底有没有 GMS，避免重复装。
if timeout 10 docker exec "${C:-yunxia-redroid}" sh -c 'pm list packages 2>/dev/null | grep -q com.google.android.gms' >/dev/null 2>&1; then
    log "容器内已存在 GMS，跳过安装 / GMS already present, skipping"
    rm -f "$MARKER" "${VAR_DIR}/install_gms_fails" "${VAR_DIR}/install_gms_retry_blocked" "${VAR_DIR}/install_gms_last_fail" 2>/dev/null || true
    exit 0
fi

### 2026-12-17：先等待容器完成开机，再拉取 GMS 载体镜像。
### 此前容器一启动就立即 docker pull，和开机、音频、投屏抢 Docker 与磁盘 IO；
### 在慢机上 docker exec 会被拖到超时，界面/设备检测长时间卡住。
### 等待超时不算安装失败，交给 boot_guard 后续巡检重新触发。
PRE_BOOT_OK=0
for _pi in $(seq 1 120); do
    if [ "$(timeout 8 docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | tr -d '\r\n')" = "true" ]; then
        if [ "$(timeout 8 docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" = "1" ]; then
            PRE_BOOT_OK=1
            break
        fi
    fi
    sleep 2
done
if [ "$PRE_BOOT_OK" -ne 1 ]; then
    log "容器尚未完成开机，暂不拉取/安装 GMS（不计失败，稍后由看护重试）"
    exit 0
fi

### 4.0.3：安装阶段一次性准备（harden_system / 硬编启用）如果还在跑，先等它结束。
### 否则 GMS 与硬编/media 重启同时抢 CPU 和 Docker，且硬编启用期间 system_server
### 崩循环会被 GMS 覆盖文件放大；最多等 150 秒，超时后仍继续（不阻断 GMS）。
if [ -f "$APP_DIR/scripts/install_prepare.sh" ]; then
    for _iw in $(seq 1 75); do
        if ! ps -eo args 2>/dev/null | grep -F "scripts/install_prepare.sh" | grep -v grep >/dev/null 2>&1; then
            break
        fi
        [ "$_iw" -eq 1 ] && log "安装阶段一次性准备仍在进行，等待其结束后再安装 GMS"
        sleep 2
    done
fi

### 【4.0.3 / 2026-12-18】安装前内存与磁盘预检。
### 现场：ARM 机器只有 3.6GB 内存、开机后可用不足 900MB，GMS 解包要往容器 /system 写
### 上百 MB，同时 system_server 正在重启，很容易触发 OOM —— 用户看到的是
### 「装完 GMS 就白屏 / 容器重启」，还得再等一轮开机。
### 口径：先等最多 60 秒让开机后的内存回落；可用内存仍 < 450MB 或数据盘剩余 < 1500MB
### 就暂缓一次（只写冷却时间，30 分钟后由 boot_guard 重试），不计失败、不消耗重试额度。
_mem_avail_mb() { awk '/MemAvailable/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null; }
_disk_free_mb() { df -Pm "$VAR_DIR" 2>/dev/null | awk 'NR==2{printf "%d", $4}'; }
for _mw in $(seq 1 12); do
    _av="$(_mem_avail_mb)"; case "$_av" in ''|*[!0-9]*) _av=0 ;; esac
    [ "$_av" -ge 450 ] && break
    [ "$_mw" -eq 1 ] && log "预检：可用内存偏低（${_av}MB），等系统回收后再装"
    sleep 5
done
_av="$(_mem_avail_mb)"; case "$_av" in ''|*[!0-9]*) _av=0 ;; esac
_df="$(_disk_free_mb)"; case "$_df" in ''|*[!0-9]*) _df=999999 ;; esac
if [ "$_av" -lt 450 ]; then
    log "预检未通过：可用内存 ${_av}MB < 450MB，暂缓安装 GMS（不计失败，30 分钟后自动重试）"
    date +%s > "${VAR_DIR}/install_gms_last_fail" 2>/dev/null || true
    exit 0
fi
if [ "$_df" -lt 1500 ]; then
    log "预检未通过：数据盘剩余 ${_df}MB < 1500MB，暂缓安装 GMS（不计失败，30 分钟后自动重试）"
    date +%s > "${VAR_DIR}/install_gms_last_fail" 2>/dev/null || true
    exit 0
fi
[ "$_av" -lt 800 ] && log "预检提示：可用内存仅 ${_av}MB，安装期间可能变慢，继续安装"
log "预检通过：可用内存 ${_av}MB，数据盘剩余 ${_df}MB"

log "检测到GMS安装请求，开始安装... / GMS install request detected, starting..."

### 3.9.4：GMS 安装失败的统一收尾 —— 记失败次数并决定是否重试。
### 原逻辑任何一步失败都直接删标记退出，用户选了 GMS 却永远装不上且无提示。
### 现改为：失败后保留标记，下次容器启动自动重试；连续 3 次失败才放弃
###（避免镜像一直拉不下来时每次开机都空耗）。计数文件随成功一并清理。
gms_fail_exit() {
    _gf="${VAR_DIR}/install_gms_fails"
    _gn=$(( $(cat "$_gf" 2>/dev/null || echo 0) + 1 ))
    echo "$_gn" > "$_gf" 2>/dev/null || true
    date +%s > "${VAR_DIR}/install_gms_last_fail" 2>/dev/null || true
    if [ "$_gn" -ge 3 ]; then
        log "GMS 安装已连续失败 $_gn 次，停止自动重试；保留失败证据，避免开机循环安装"
        date +%s > "${VAR_DIR}/install_gms_retry_blocked" 2>/dev/null || true
        rm -f "$MARKER"
    else
        log "GMS 安装失败（第 $_gn/3 次），保留标记，下次容器启动将自动重试"
    fi
    exit 1
}


### 1. 检测系统架构 / Detect system architecture
ARCH=$(uname -m)
case "$ARCH" in
    x86_64|amd64)
        GMS_ARCH="x86_64"
        ;;
    aarch64|arm64|armv8*)
        GMS_ARCH="arm64"
        ;;
    *)
        log "错误：不支持的架构 $ARCH / Error: unsupported architecture $ARCH"
        gms_fail_exit
        ;;
esac
log "当前架构 / Current arch: $ARCH，使用 / using $GMS_ARCH 版本GMS镜像 / GMS image"

### 4.0.0：AOSP 11～16、x86_64/arm64 全部统一使用 <版本>-<架构> tag。
### AOSP 12 仍可回退 3.9.x 的无版本旧 tag，避免旧缓存失效。
### 3.9.4 修复：set -u 下直接引用未定义的 ANDROID_VER 会在「unbound variable」上崩掉
### 整个脚本（由 cmd/main 拉起时环境恰好带该变量才没暴露；手动/systemd 独立运行必崩）。
if [ -z "${ANDROID_VER:-}" ] && [ -f "$SCRIPT_DIR/rtconf.sh" ]; then
    # shellcheck disable=SC1091
    . "$SCRIPT_DIR/rtconf.sh"
    rtconf_load >/dev/null 2>&1 || true
fi

if [ -f "${VAR_DIR}/install_gms_retry_blocked" ]; then
    log "GMS 自动重试已封锁；需由新的安装向导请求清除失败状态"
    exit 1
fi
ANDROID_VER="${ANDROID_VER:-${YUNXIA_ANDROID_VER:-12}}"
case "$ANDROID_VER" in
    11|12|13|14|15|16) ;;
    *)
        log "错误：运行时 AOSP 版本无效（$ANDROID_VER），拒绝选择 GMS 镜像"
        exit 1
        ;;
esac
GMS_LOCKED_VER="$(cat "${VAR_DIR}/install_gms_version" 2>/dev/null | tr -d '\r\n\t ')"
### 旧版本升级没有独立锁文件时，以已持久化的 AOSP 版本补锁；新安装必须始终一致。
if [ -z "$GMS_LOCKED_VER" ]; then
    GMS_LOCKED_VER="$ANDROID_VER"
    echo "$GMS_LOCKED_VER" > "${VAR_DIR}/install_gms_version" 2>/dev/null || true
fi
if [ "$GMS_LOCKED_VER" != "$ANDROID_VER" ]; then
    log "错误：GMS 版本锁为 AOSP $GMS_LOCKED_VER，但当前系统为 AOSP $ANDROID_VER；拒绝跨版本安装"
    exit 1
fi
GMS_TAG="${ANDROID_VER}-${GMS_ARCH}"
GMS_TAG_FALLBACK=""
[ "$ANDROID_VER" = "12" ] && GMS_TAG_FALLBACK="$GMS_ARCH"
log "GMS 载体 tag：${GMS_TAG}（AOSP $ANDROID_VER / $GMS_ARCH）"

### 2. 准备GMS文件（优先从镜像提取，其次用本地tar.gz兜底）
### Prepare GMS files (prefer image extraction, fallback to local tar.gz)
GMS_IMAGE="${GMS_IMAGE_BASE}:${GMS_TAG}"
GMS_TMP_CONTAINER="yunxia_gms_temp"

rm -rf "$GMS_TMP"
mkdir -p "$GMS_TMP"
chmod 777 "$GMS_TMP" 2>/dev/null || true

# 方法A：从GMS镜像提取 / Method A: Extract from GMS image
GMS_FROM_IMAGE=0
GMS_EXTRACT_REASON=""
### 2026-12-17：本地已有匹配版本/架构的 GMS 包时优先使用，不再先联网逐个源拉取
###（镜像源慢时每个源 240s，用户会长时间看到「等待设备」；本地包本来就已有兜底逻辑）。
find_local_gms_tar() {
    for F in "$VAR_DIR/gms_files_${ANDROID_VER}_${GMS_ARCH}.tar.gz" "$VAR_DIR/gms_files_${ANDROID_VER}-${GMS_ARCH}.tar.gz" "$SCRIPT_DIR/gms_files_${ANDROID_VER}_${GMS_ARCH}.tar.gz" "$SCRIPT_DIR/gms_files_${ANDROID_VER}-${GMS_ARCH}.tar.gz"; do
        if [ -f "$F" ]; then
            SIZE=$(stat -c%s "$F" 2>/dev/null || echo 0)
            if [ "$SIZE" -gt 10000000 ]; then echo "$F"; return 0; fi
        fi
    done
    # 旧的无版本包只允许 AOSP 12 使用，绝不拿 12 的 GMS 冒充 11/13～16。
    if [ "$ANDROID_VER" = "12" ]; then
        for F in "$VAR_DIR/gms_files_${GMS_ARCH}.tar.gz" "$VAR_DIR/gms_files.tar.gz" "$SCRIPT_DIR/gms_files_${GMS_ARCH}.tar.gz" "$SCRIPT_DIR/gms_files.tar.gz"; do
            [ -f "$F" ] || continue
            SIZE=$(stat -c%s "$F" 2>/dev/null || echo 0)
            if [ "$SIZE" -gt 10000000 ]; then echo "$F"; return 0; fi
        done
    fi
    return 1
}
GMS_TAR=""
GMS_LOCAL_READY=0
if _found_tar="$(find_local_gms_tar)"; then
    GMS_TAR="$_found_tar"
    GMS_LOCAL_READY=1
    log "发现本地GMS包，跳过联网拉取镜像 / Found local GMS package, skipping image pull: $GMS_TAR"
fi
if [ "$GMS_LOCAL_READY" -eq 0 ] && command -v docker >/dev/null 2>&1; then
    ### 2026-12-07：本地已有同版本载体、但 tag 丢了（docker 里显示 <none>）时直接补 tag 复用。
    ### 现场实例：AOSP 11 的载体镜像还在（label = yunxia-gms-11 tree），
    ### RepoTags 为空，脚本认不出来又去拉 GitHub，一拉就是几小时。
    if ! docker image inspect "$GMS_IMAGE" >/dev/null 2>&1; then
        ### 按载体镜像自带的 label 找（实测 docker images --format '{{.Label}}' 在 docker 28 上不支持，
        ### 用 --filter label=… 才可靠）
        _local_gms_id="$(docker images -q --filter "label=org.opencontainers.image.title=yunxia-gms-${ANDROID_VER} tree" 2>/dev/null | head -1)"
        if [ -n "$_local_gms_id" ]; then
            docker tag "$_local_gms_id" "$GMS_IMAGE" 2>/dev/null || true
            log "复用本地已有的 AOSP ${ANDROID_VER} GMS 载体（原镜像 ${_local_gms_id}，已补回标签），不再联网拉取"
        fi
    fi
    if docker image inspect "$GMS_IMAGE" >/dev/null 2>&1; then
        log "GMS镜像已就绪（本地已有或刚补回标签），跳过拉取 / GMS image ready, skipping pull"
    else
        ### 2026-12-07 第二次换源：用户要求「加速源在前、官方最后」。
        ### 以下是 NAS 上 docker manifest inspect 实测的结果：
        ###   ghcr.milu.moe    OK，且 blob 有真实吞吐（68KB/s 量级）→ 排第一
        ###   ghcr.1ms.run     OK
        ###   ghcr.chenby.cn   OK
        ###   ghcr.1panel.top / ghcr.amingg.com  /v2/ 返回 401/429（服务在但限流），往后放
        ###   m.daocloud.io、docker.m.daocloud.io  明确回「这镜像不在白名单」
        ###   ghcr.nju.edu.cn 502；docker.hlmirror.com unauthorized；dockerpull.org、dockerproxy.cn 不通
        ### 官方 ghcr.io 永远留在最后一档：前面全挂时直连虽然慢，但至少不会 404。
        ### 每个源都套 timeout，旧版没有超时，现场卡死过 50 分钟。
        GMS_PULL_TIMEOUT="${GMS_PULL_TIMEOUT:-1800}"
        GMS_PULL_STALL="${GMS_PULL_STALL:-45}"
        GMS_PULL_TRY="${GMS_PULL_TRY:-100}"
        GMS_PROXY_HOSTS="${GMS_PROXY_HOSTS:-ghcr.milu.moe ghcr.1ms.run ghcr.chenby.cn ghcr.1panel.top ghcr.amingg.com}"
        if [ -n "$GMS_TAG_FALLBACK" ]; then
            ### AOSP 12 载体只有纯架构标签（x86_64 / arm64），先试它，
            ### 不再先去撞三个必然 404 的 12-x86_64。
            GMS_TAG_TRY="$GMS_TAG_FALLBACK"
        else
            GMS_TAG_TRY="$GMS_TAG"
        fi
        GMS_SOURCES=""
        for _h in $GMS_PROXY_HOSTS; do
            GMS_SOURCES="$GMS_SOURCES ${_h}/lin1740/androidemu-gms:${GMS_TAG_TRY}"
        done
        GMS_SOURCES="$GMS_SOURCES ${GMS_IMAGE_BASE}:${GMS_TAG_TRY} ${GMS_IMAGE}"
        [ -n "$GMS_DOCKERHUB_IMAGE" ] && GMS_SOURCES="$GMS_SOURCES $GMS_DOCKERHUB_IMAGE"
        ### 2026-12-18：源列表与顺序保持不变，不再 8 路并发拉取（同一大层互相争抢带宽，
        ### 首次安装实测全失败）。改为逐个源单路拉取：每个源最多试 GMS_PULL_TRY（默认 100）秒，
        ### 拉不完就换下一个源（实测快的源可在 40 秒左右完成）；连续 45 秒没有新增下载字节提前换源。
        ### 全部源都没能在试拉时间内拉完时，再从「下载进度最多」的源做一次完整拉取（上限 1800 秒）。
        _gms_pull_kill() {
            _gk_pid="$1"
            kill -TERM -- "-$_gk_pid" "$_gk_pid" 2>/dev/null || true
            sleep 1
            kill -KILL -- "-$_gk_pid" "$_gk_pid" 2>/dev/null || true
            wait "$_gk_pid" 2>/dev/null || true
        }
        _gms_progress_bytes() {
            _gb_log="$1"
            [ -s "$_gb_log" ] || { echo 0; return; }
            _gb_val="$(tr '\r' '\n' < "$_gb_log" 2>/dev/null | grep -a 'Downloading' | tail -n 1 | grep -aoE '[0-9]+(\.[0-9]+)?(kB|MB|GB|B)' | head -n 1)"
            [ -n "$_gb_val" ] || { echo 0; return; }
            awk -v v="$_gb_val" 'BEGIN{u=v; sub(/[0-9.]+/,"",u); n=v; sub(/[A-Za-z]+$/,"",n); m=1; if(u=="kB")m=1024; else if(u=="MB")m=1048576; else if(u=="GB")m=1073741824; printf "%.0f", n*m}'
        }
        _gms_pull_start() {
            _gs_src="$1"
            _gs_log="$2"
            : > "$_gs_log" 2>/dev/null || true
            if command -v script >/dev/null 2>&1; then
                if command -v setsid >/dev/null 2>&1; then
                    setsid env SHELL=/bin/sh timeout "$GMS_PULL_TIMEOUT" script -qec "docker pull $_gs_src" /dev/null >> "$_gs_log" 2>&1 &
                else
                    env SHELL=/bin/sh timeout "$GMS_PULL_TIMEOUT" script -qec "docker pull $_gs_src" /dev/null >> "$_gs_log" 2>&1 &
                fi
            elif command -v timeout >/dev/null 2>&1; then
                timeout "$GMS_PULL_TIMEOUT" docker pull "$_gs_src" >> "$_gs_log" 2>&1 &
            else
                docker pull "$_gs_src" >> "$_gs_log" 2>&1 &
            fi
            _GS_PID=$!
        }
        _GMS_LAST_BYTES=0
        _gms_pull_run() {
            _gr_src="$1"
            _gr_wait="$2"
            _gr_log="$VAR_DIR/.gms_pull_progress.$$"
            _gms_pull_start "$_gr_src" "$_gr_log"
            _gr_pid="$_GS_PID"
            _gr_elapsed=0
            _gr_last=-1
            _gr_stall=0
            while kill -0 "$_gr_pid" 2>/dev/null; do
                sleep 2
                _gr_elapsed=$((_gr_elapsed + 2))
                _gr_now="$(_gms_progress_bytes "$_gr_log")"
                if [ "$_gr_now" -le "$_gr_last" ]; then
                    _gr_stall=$((_gr_stall + 2))
                else
                    _gr_last="$_gr_now"
                    _gr_stall=0
                fi
                if [ "$_gr_stall" -ge "$GMS_PULL_STALL" ]; then
                    log "镜像源 ${GMS_PULL_STALL} 秒无下载进度，切换下一个源: $_gr_src"
                    _gms_pull_kill "$_gr_pid"
                    break
                fi
                if [ "$_gr_elapsed" -ge "$_gr_wait" ]; then
                    _gr_now="$(_gms_progress_bytes "$_gr_log")"
                    log "镜像源 ${_gr_wait} 秒内未拉完（已下载约 $((_gr_now / 1024)) KB），切换下一个源: $_gr_src"
                    _gms_pull_kill "$_gr_pid"
                    break
                fi
            done
            wait "$_gr_pid" 2>/dev/null || true
            _GMS_LAST_BYTES="$(_gms_progress_bytes "$_gr_log")"
            tr '\r' '\n' < "$_gr_log" 2>/dev/null | grep -aE 'Downloading|Pull complete|Digest|Status|Error|error' | tail -n 4 >> "$LOG" 2>/dev/null || true
            rm -f "$_gr_log" 2>/dev/null || true
        }
        _gms_won=""
        _gms_candidates=""
        _gms_index=0
        for _gms_src in $GMS_SOURCES; do
            if ! timeout 15 docker manifest inspect "$_gms_src" >/dev/null 2>&1; then
                log "镜像源清单不可用，跳过: $_gms_src"
                continue
            fi
            if docker image inspect "$_gms_src" >/dev/null 2>&1; then
                _gms_won="$_gms_src"
                break
            fi
            log "拉取GMS镜像 / Pulling GMS image: $_gms_src ..."
            _gms_pull_run "$_gms_src" "$GMS_PULL_TRY"
            if docker image inspect "$_gms_src" >/dev/null 2>&1; then
                _gms_won="$_gms_src"
                break
            fi
            _gms_index=$((_gms_index + 1))
            _gms_candidates="${_gms_candidates}${_GMS_LAST_BYTES} ${_gms_index} ${_gms_src}
"
            log "镜像源未完成，继续下一个源 / source failed or timeout, trying next"
        done
        if [ -z "$_gms_won" ] && [ -n "$_gms_candidates" ]; then
            while read -r _gm_bytes _gm_index _gms_src; do
                [ -n "$_gms_src" ] || continue
                log "所有源试拉均未完成，按已下载进度选择进度最多的源继续完整拉取: $_gms_src ..."
                _gms_pull_run "$_gms_src" "$GMS_PULL_TIMEOUT"
                if docker image inspect "$_gms_src" >/dev/null 2>&1; then
                    _gms_won="$_gms_src"
                    break
                fi
                log "镜像源完整拉取失败或超时，继续下一个源 / source failed, trying next"
            done < <(printf '%s' "$_gms_candidates" | sort -k1,1nr -k2,2n)
        fi
        if [ -n "$_gms_won" ]; then
            SRC="$_gms_won"
            [ "$SRC" != "$GMS_IMAGE" ] && docker tag "$SRC" "$GMS_IMAGE" 2>/dev/null || true
            log "镜像拉取成功 / Image pulled successfully（来源/source: $SRC）"
        else
            log "警告：所有镜像源均拉取失败，尝试本地包兜底 / Warning: all image sources failed, trying local package fallback"
            GMS_EXTRACT_REASON="所有镜像源均拉取失败"
        fi
    fi
    # 镜像存在则创建临时容器并提取文件 / If image exists, create temp container and extract files
    if docker image inspect "$GMS_IMAGE" >/dev/null 2>&1; then
        docker rm -f "$GMS_TMP_CONTAINER" >/dev/null 2>&1 || true
        ### 3.9.4 修复：GMS 载体镜像为纯数据镜像（无 ENTRYPOINT/CMD），裸 create 报
        ### 「no command specified」导致提取从未成功、GMS 装不上且镜像永远留在本地。
        ### create 时不校验命令可执行性，补哑命令 true 即可建容器，export 照常导出。
        if docker create --name "$GMS_TMP_CONTAINER" "$GMS_IMAGE" >/dev/null 2>&1 \
           || docker create --name "$GMS_TMP_CONTAINER" "$GMS_IMAGE" true >/dev/null 2>&1; then
            log "正在从镜像提取GMS文件 / Extracting GMS files from image..."
            # 2026-12-06（D19）：改成「先导出成文件、再按顶层布局解包」。
            #   旧写法 `docker export | tar -x ... gms/` 有三个实测问题：
            #     ① 管道里 tar 一旦提前退出，docker export 被 SIGPIPE 打断，
            #        14 的载体 478MB 只跑了 18 秒就报「提取失败」；
            #     ② 载体顶层是 ./gms/ 或直接 system/ 时，固定匹配 gms/ 会解出 0 个文件，
            #        13 就是「提取成功但 0 个文件」；
            #     ③ 失败原因全被压成一句「镜像拉取失败且未找到本地GMS包」，误导排查。
            GMS_EXPORT_TAR="$GMS_TMP/.gms_export.tar"
            EXPORT_OK=0
            EXPORT_ERR=""
            rm -f "$GMS_EXPORT_TAR" 2>/dev/null || true
            if command -v timeout >/dev/null 2>&1; then
                if timeout 900 docker export -o "$GMS_EXPORT_TAR" "$GMS_TMP_CONTAINER" >>"$LOG" 2>&1; then
                    EXPORT_OK=1
                else
                    EXPORT_ERR="docker export 失败或超时（上限 900 秒）"
                fi
            else
                if docker export -o "$GMS_EXPORT_TAR" "$GMS_TMP_CONTAINER" >>"$LOG" 2>&1; then
                    EXPORT_OK=1
                else
                    EXPORT_ERR="docker export 失败（宿主无 timeout 命令，未设上限）"
                fi
            fi

            if [ "$EXPORT_OK" -eq 1 ] && [ -s "$GMS_EXPORT_TAR" ]; then
                TOP_ENTRIES=$(tar -tf "$GMS_EXPORT_TAR" 2>/dev/null | sed 's#^\./##' | cut -d/ -f1 | sort -u | head -20 | tr '\n' ' ')
                log "载体顶层条目 / Image top-level entries: ${TOP_ENTRIES:-（空）}"
                # 依次探测 gms/ → system/ → 整包，三种顶层布局都支持
                if tar -tf "$GMS_EXPORT_TAR" 2>/dev/null | grep -qE '^\./?gms/'; then
                    tar -xf "$GMS_EXPORT_TAR" -C "$GMS_TMP" --wildcards './gms/*' 'gms/*' 2>>"$LOG" \
                        || tar -xf "$GMS_EXPORT_TAR" -C "$GMS_TMP" --wildcards 'gms/*' 2>>"$LOG"
                elif tar -tf "$GMS_EXPORT_TAR" 2>/dev/null | grep -qE '^\./?system/'; then
                    tar -xf "$GMS_EXPORT_TAR" -C "$GMS_TMP" --wildcards './system/*' 'system/*' 2>>"$LOG" \
                        || tar -xf "$GMS_EXPORT_TAR" -C "$GMS_TMP" --wildcards 'system/*' 2>>"$LOG"
                else
                    tar -xf "$GMS_EXPORT_TAR" -C "$GMS_TMP" 2>>"$LOG"
                fi
                # export 出来的文件可能在 gms/ 子目录下，移动到顶层
                if [ -d "$GMS_TMP/gms" ]; then
                    mv "$GMS_TMP/gms/"* "$GMS_TMP/" 2>/dev/null || true
                    rmdir "$GMS_TMP/gms" 2>/dev/null || true
                fi
                rm -f "$GMS_EXPORT_TAR" 2>/dev/null || true
                GMS_FROM_IMAGE=1
                log "从镜像提取成功 / Extracted from image successfully"
            else
                log "docker export 提取失败：${EXPORT_ERR:-未知原因}；尝试 docker cp 单个文件方式 / trying docker cp single file..."
                rm -f "$GMS_EXPORT_TAR" 2>/dev/null || true
                # 兜底：尝试docker cp单个tar.gz文件（如果镜像里有的话）
                if docker cp "$GMS_TMP_CONTAINER:/gms_files.tar.gz" "$GMS_TMP/gms_files.tar.gz" >>"$LOG" 2>&1; then
                    tar -xzf "$GMS_TMP/gms_files.tar.gz" -C "$GMS_TMP" >>"$LOG" 2>&1
                    rm -f "$GMS_TMP/gms_files.tar.gz"
                    GMS_FROM_IMAGE=1
                    log "从镜像提取成功（tar.gz方式） / Extracted from image successfully (tar.gz method)"
                else
                    GMS_EXTRACT_REASON="${EXPORT_ERR:-docker export 失败}；且镜像内没有 /gms_files.tar.gz 兜底文件"
                fi
            fi
            docker rm -f "$GMS_TMP_CONTAINER" >/dev/null 2>&1 || true
        else
            GMS_EXTRACT_REASON="无法用载体镜像创建临时容器（docker create 失败）"
        fi
    else
        log "警告：所有镜像源均拉取失败，尝试本地包兜底 / Warning: all image sources failed, trying local package fallback"
        GMS_EXTRACT_REASON="所有镜像源均拉取失败"
    fi
fi

# 方法B：本地tar.gz兜底 / Method B: Local tar.gz fallback
if [ "$GMS_FROM_IMAGE" -eq 0 ]; then
    log "尝试本地GMS包 / Trying local GMS package..."
    [ -z "$GMS_TAR" ] && GMS_TAR="$(find_local_gms_tar || true)"

    if [ -n "$GMS_TAR" ]; then
        SIZE=$(stat -c%s "$GMS_TAR" 2>/dev/null || echo 0)
        log "找到本地GMS包 / Found local GMS package: $GMS_TAR（$((SIZE/1024/1024))MB）"
        log "正在解压本地GMS包 / Extracting local GMS package..."
        if ! tar -xzf "$GMS_TAR" -C "$GMS_TMP" 2>>"$LOG"; then
            log "错误：解压失败 / Error: extraction failed"
            gms_fail_exit
        fi
    else
        log "错误：未能获得 GMS 文件 —— 镜像提取失败且未找到本地 GMS 包"
        log "  提取失败原因 / Extraction failure reason: ${GMS_EXTRACT_REASON:-未知}"
        log "  说明：这不是「镜像不存在」，请按上面的原因排查（导出超时 / 载体为空 / 容器创建失败）"
        log "请检查网络连接，或手动准备GMS包放到 / Please check network, or manually prepare GMS package at: $VAR_DIR/"
        if [ "$GMS_ARCH" = "x86_64" ]; then
            log "x86_64 版 GMS 需从「与目标 AOSP 版本匹配」的 MindTheGapps 载体镜像提取（例如社区提供的 redroid+gapps 镜像）"
            log "参考命令 / Reference: docker create --name gms_extract <redroid+gapps 镜像> && docker cp gms_extract:/system ./gms && docker rm gms_extract && tar -czf gms_files_x86_64.tar.gz gms/"
        else
            log "arm64版本GMS下载地址 / arm64 GMS download: https://github.com/MindTheGapps/12.1.0-arm64/releases"
        fi
        gms_fail_exit
    fi
fi

# 验证提取的文件 / Verify extracted files
# 2026-12-06（D19）：改成按 .apk 计数。只数「文件总数」会把 product/system_ext 布局
# 或解包路径不对的情况漏过去（13 实测：报「提取成功」但 0 个文件）。
FILE_COUNT=$(find "$GMS_TMP" -type f 2>/dev/null | wc -l)
APK_COUNT=$(find "$GMS_TMP" -type f -name '*.apk' 2>/dev/null | wc -l)
log "GMS文件准备完成 / GMS files ready: $FILE_COUNT 个文件 / files，其中 $APK_COUNT 个 APK"
if [ "$APK_COUNT" -lt 1 ]; then
    log "错误：载体中未找到任何 .apk（提取失败或载体格式不符） / Error: no .apk found in extracted tree"
    log "  实际目录结构见日志末尾的 ls 输出；提取失败原因：${GMS_EXTRACT_REASON:-无（提取流程本身成功）}"
    gms_fail_exit
fi
if [ "$FILE_COUNT" -lt 5 ]; then
    log "错误：GMS文件过少，可能提取失败 / Error: too few GMS files, extraction may have failed"
    gms_fail_exit
fi

log "APK 清单（前 20 个）/ APK list (first 20):"
find "$GMS_TMP" -type f -name '*.apk' 2>/dev/null | head -20 | while read -r _f; do
    log "  $_f"
done

log "目录结构 / Directory structure:"
ls -la "$GMS_TMP/" >> "$LOG" 2>&1

### 3. 等待容器运行并boot_completed / Wait for container running and boot_completed
log "等待容器启动 / Waiting for container to start..."
BOOT_OK=0
for _i in $(seq 1 120); do
    if [ "$(timeout 8 docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | tr -d '\r\n')" = "true" ]; then
        if [ "$(timeout 8 docker exec -u 0 "$C" sh -c 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r\n')" = "1" ]; then
            log "容器已boot_completed / Container boot_completed"
            BOOT_OK=1
            break
        fi
    fi
    sleep 2
done

if [ "$BOOT_OK" -eq 0 ]; then
    log "错误：等待容器boot_completed超时（240秒），GMS安装中止 / Error: boot_completed timeout (240s), GMS install aborted"
    log "容器状态 / Container status: $(docker inspect -f '{{.State.Status}}' "$C" 2>/dev/null || echo 'unknown')"
    log "请检查容器是否正常启动 / Please check if container started normally"
    # 不删除标记文件，下次容器启动后会重试
    exit 1
fi

### 最后一道保护：容器真实系统版本也必须与向导选择一致，避免旧容器或残留 compose
### 导致把另一 AOSP 版本的 GMS 写入当前 system 分区。
CONTAINER_RELEASE="$(timeout 8 docker exec -u 0 "$C" sh -c 'getprop ro.build.version.release' 2>/dev/null | tr -d '\r\n\t ')"
CONTAINER_MAJOR="${CONTAINER_RELEASE%%.*}"
if [ "$CONTAINER_MAJOR" != "$ANDROID_VER" ]; then
    log "错误：容器实际为 AOSP ${CONTAINER_RELEASE:-未知}，向导/GMS 版本锁为 AOSP $ANDROID_VER；已停止安装"
    exit 1
fi

### 4. 复制GMS文件到容器的各分区 / Copy GMS files to container partitions
log "正在复制GMS文件到容器 / Copying GMS files to container..."

# 兼容两种目录结构：直接在根目录 或 在 system/ 子目录下
# Support both layouts: files at the archive top level or under system/ subdirectory
if [ -d "$GMS_TMP/system" ]; then
    SRC_BASE="$GMS_TMP/system"
else
    SRC_BASE="$GMS_TMP"
fi

SYSTEM_EXT_PRIV="/system/system_ext/priv-app"
SYSTEM_EXT_ETC="/system/system_ext/etc/permissions"
docker exec -u 0 "$C" sh -c "mkdir -p /system/product/priv-app /system/product/app /system/product/etc/permissions /system/product/etc/default-permissions /system/product/etc/sysconfig /system/product/etc/security/fsverity /system/product/overlay /system/product/framework /system/product/lib /system/product/lib64 '$SYSTEM_EXT_PRIV' '$SYSTEM_EXT_ETC'" >>"$LOG" 2>&1 || {
    log "错误：无法创建 GMS 目标目录"
    gms_fail_exit
}

# 旧式/通用 GMS 载体布局：system/{app,priv-app,etc,framework,lib*}。
# 与 product/system_ext 布局并存，不能只支持其中一种。
for _pair in \
    "app:/system/app" \
    "priv-app:/system/priv-app" \
    "etc/permissions:/system/etc/permissions" \
    "etc/sysconfig:/system/etc/sysconfig" \
    "framework:/system/framework" \
    "lib:/system/lib" \
    "lib64:/system/lib64"; do
    _rel="${_pair%%:*}"
    _dst="${_pair#*:}"
    [ -d "$SRC_BASE/$_rel" ] || continue
    docker exec -u 0 "$C" mkdir -p "$_dst" >>"$LOG" 2>&1 || gms_fail_exit
    for _item in "$SRC_BASE/$_rel"/*; do
        [ -e "$_item" ] || continue
        log "  安装 / Installing system/$_rel/$(basename "$_item")"
        if ! docker cp "$_item" "$C:${_dst}/" >>"$LOG" 2>&1; then
            log "错误：复制 system/$_rel/$(basename "$_item") 失败"
            gms_fail_exit
        fi
    done
done

# product/priv-app - 核心GMS组件（GmsCore、Phonesky等）/ Core GMS components
if [ -d "$SRC_BASE/product/priv-app" ]; then
    for d in "$SRC_BASE"/product/priv-app/*/; do
        [ -d "$d" ] || continue
        dirname=$(basename "$d")
        log "  安装 / Installing product/priv-app/$dirname"
        docker cp "$d" "$C:/system/product/priv-app/" 2>>"$LOG"
    done
fi

# product/app - Google同步适配器 / Google sync adapters
if [ -d "$SRC_BASE/product/app" ]; then
    for d in "$SRC_BASE"/product/app/*/; do
        [ -d "$d" ] || continue
        dirname=$(basename "$d")
        log "  安装 / Installing product/app/$dirname"
        docker cp "$d" "$C:/system/product/app/" 2>>"$LOG"
    done
fi

# system_ext/priv-app - Google服务框架 / Google Services Framework
if [ -d "$SRC_BASE/system_ext/priv-app" ]; then
    for d in "$SRC_BASE"/system_ext/priv-app/*/; do
        [ -d "$d" ] || continue
        dirname=$(basename "$d")
        log "  安装 / Installing system_ext/priv-app/$dirname"
        docker cp "$d" "$C:${SYSTEM_EXT_PRIV}/" 2>>"$LOG"
    done
fi

# product/etc/permissions
if [ -d "$SRC_BASE/product/etc/permissions" ]; then
    for f in "$SRC_BASE"/product/etc/permissions/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/etc/permissions/" 2>>"$LOG"
    done
    log "  安装 / Installing product/etc/permissions"
fi

# product/etc/default-permissions
if [ -d "$SRC_BASE/product/etc/default-permissions" ]; then
    for f in "$SRC_BASE"/product/etc/default-permissions/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/etc/default-permissions/" 2>>"$LOG"
    done
    log "  安装 / Installing product/etc/default-permissions"
fi

# product/etc/sysconfig
if [ -d "$SRC_BASE/product/etc/sysconfig" ]; then
    for f in "$SRC_BASE"/product/etc/sysconfig/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/etc/sysconfig/" 2>>"$LOG"
    done
    log "  安装 / Installing product/etc/sysconfig"
fi

# product/etc/security/fsverity
if [ -d "$SRC_BASE/product/etc/security/fsverity" ]; then
    for f in "$SRC_BASE"/product/etc/security/fsverity/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/etc/security/fsverity/" 2>>"$LOG"
    done
    log "  安装 / Installing product/etc/security/fsverity"
fi

# product/overlay
if [ -d "$SRC_BASE/product/overlay" ]; then
    for f in "$SRC_BASE"/product/overlay/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/overlay/" 2>>"$LOG"
    done
    log "  安装 / Installing product/overlay"
fi

# product/framework
if [ -d "$SRC_BASE/product/framework" ]; then
    for f in "$SRC_BASE"/product/framework/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/framework/" 2>>"$LOG"
    done
    log "  安装 / Installing product/framework"
fi

# product/lib 和 lib64 / product/lib and lib64
if [ -d "$SRC_BASE/product/lib" ]; then
    for f in "$SRC_BASE"/product/lib/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/lib/" 2>>"$LOG"
    done
    log "  安装 / Installing product/lib"
fi
if [ -d "$SRC_BASE/product/lib64" ]; then
    for f in "$SRC_BASE"/product/lib64/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:/system/product/lib64/" 2>>"$LOG"
    done
    log "  安装 / Installing product/lib64"
fi

# system_ext/etc/permissions
if [ -d "$SRC_BASE/system_ext/etc/permissions" ]; then
    for f in "$SRC_BASE"/system_ext/etc/permissions/*; do
        [ -f "$f" ] || continue
        docker cp "$f" "$C:${SYSTEM_EXT_ETC}/" 2>>"$LOG"
    done
    log "  安装 / Installing system_ext/etc/permissions"
fi

### 2026-12-17：不安装 Google 设置向导。容器没有 WiFi 硬件，SetupWizard 开机请求
### WifiService 会被拒绝并反复抛 FATAL EXCEPTION；以前等开机后再 pm disable 已经太晚，
### 慢机上会表现为刚装完 GMS 系统反复重启/卡在检测设备。这里在重启前直接移除，
### 同时清理以前残留的 SetupWizard。
timeout 15 docker exec -u 0 "$C" sh -c 'rm -rf /system/system_ext/priv-app/SetupWizard /system/product/priv-app/SetupWizard /system/priv-app/SetupWizard' >>"$LOG" 2>&1 || true
log "已移除 Google 设置向导（避免无 WiFi 硬件时开机崩溃循环）"

### docker cp 不保证目标父目录存在；逐项复制后必须确认核心 APK 已真正进入容器。
if ! docker exec -u 0 "$C" sh -c '
  find /system/product/priv-app /system/product/app /system/system_ext/priv-app /system/priv-app \
    -type f -name "*.apk" 2>/dev/null | grep -Eq "(GmsCore|PrebuiltGmsCore|GoogleServicesFramework|Phonesky|Vending)"
' >/dev/null 2>&1; then
    log "错误：复制后未在容器中找到 GMS 核心 APK，拒绝报告成功"
    gms_fail_exit
fi
log "文件复制完成且核心 APK 校验通过 / File copy completed and verified"

### 5. 设置文件权限 / Set file permissions
log "正在设置权限 / Setting permissions..."
docker exec -u 0 "$C" sh -c '
# 设置目录权限 / Set directory permissions
find /system/product/priv-app -type d -exec chmod 755 {} \; 2>/dev/null
find /system/product/app -type d -exec chmod 755 {} \; 2>/dev/null
find /system/system_ext/priv-app -type d -exec chmod 755 {} \; 2>/dev/null

# 设置APK权限 / Set APK permissions
find /system/product/priv-app -name "*.apk" -exec chmod 644 {} \; 2>/dev/null
find /system/product/app -name "*.apk" -exec chmod 644 {} \; 2>/dev/null
find /system/system_ext/priv-app -name "*.apk" -exec chmod 644 {} \; 2>/dev/null
find /system/product/overlay -name "*.apk" -exec chmod 644 {} \; 2>/dev/null

# 设置配置文件权限 / Set config file permissions
find /system/product/etc -type f -exec chmod 644 {} \; 2>/dev/null
find /system/product/framework -type f -exec chmod 644 {} \; 2>/dev/null
find /system/product/lib -type f -exec chmod 644 {} \; 2>/dev/null
find /system/product/lib64 -type f -exec chmod 644 {} \; 2>/dev/null
find /system/system_ext/etc -type f -exec chmod 644 {} \; 2>/dev/null

echo "权限设置完成 / Permissions set"
' >> "$LOG" 2>&1

### 6. 软重启 AOSP 系统让GMS生效（不重启容器，速度更快）/ Soft-restart AOSP to activate GMS (faster than container restart)
log "正在重启 AOSP 系统 / Restarting AOSP system..."
# 先尝试软重启（stop/start），比docker restart快很多
timeout 30 docker exec -u 0 "$C" sh -c 'stop; sleep 2; start' 2>/dev/null || true
# 软重启后等待系统boot完成（首次加载 GMS 包较慢，给 300 秒；期间每次探测都有超时）
BOOT=0
for i in $(seq 1 150); do
    BOOT=$(timeout 8 docker exec "$C" getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')
    if [ "$BOOT" = "1" ]; then
        log "AOSP 系统已重启完成 / AOSP system restarted successfully"
        break
    fi
    sleep 2
done
# 如果软重启失败，兜底用docker restart，并再次等待 boot_completed 完成
if [ "$BOOT" != "1" ]; then
    log "软重启未完成，使用容器重启兜底 / Soft restart incomplete, falling back to container restart"
    docker restart -t 10 "$C" 2>/dev/null || true
    for _bi in $(seq 1 150); do
        BOOT=$(timeout 8 docker exec "$C" getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')
        if [ "$BOOT" = "1" ]; then
            log "容器重启后 boot_completed=1"
            break
        fi
        sleep 2
    done
    [ "$BOOT" = "1" ] || sleep 10
fi

### PackageManager 必须实际识别三个核心包；只复制文件不算成功。
GMS_READY=0
for _i in $(seq 1 100); do
    if timeout 20 docker exec "$C" sh -c '
      pm list packages 2>/dev/null | grep -q "package:com.google.android.gms" &&
      pm list packages 2>/dev/null | grep -q "package:com.google.android.gsf" &&
      pm list packages 2>/dev/null | grep -Eq "package:(com.android.vending|com.google.android.finsky)"
    ' >/dev/null 2>&1; then
        GMS_READY=1
        break
    fi
    sleep 2
done
if [ "$GMS_READY" -ne 1 ]; then
    log "错误：PackageManager 未识别完整 GMS 核心包，拒绝报告成功"
    gms_fail_exit
fi

### 7. 删除标记文件，避免重复安装 / Remove marker to prevent re-install
### 3.9.7：**不删标记**。以前装完就删，容器一旦重建（升级/重装/换镜像）/system 回退
### 到原始状态，GMS 消失且标记已无 → 永远不会再装，用户看到「装了 GMS 但没有 Play 商店」。
### 现在保留标记，由 boot_guard 每轮巡检「标记=yes 且 容器内无 GMS」时自动补装；
### 脚本开头的「已装则跳过」保证不会重复装。
printf '%s\n' "$(docker inspect -f '{{.Id}}' "$C" 2>/dev/null)" > "$VAR_DIR/gms_install_done.${ANDROID_VER}.${GMS_ARCH}" 2>/dev/null || true
rm -f "$MARKER" "$VAR_DIR/install_gms_fails" "$VAR_DIR/install_gms_retry_blocked" "$VAR_DIR/install_gms_last_fail" 2>/dev/null || true

### 3.9.7：GMS 装完立即禁用 Google 设置向导 —— 容器无 WiFi 硬件，它的 WifiService
### 请求会被拒绝并抛 FATAL EXCEPTION（实测反复崩溃），桌面使用不受影响但日志很脏。
timeout 10 docker exec "${C:-yunxia-redroid}" sh -c 'pm disable-user --user 0 com.google.android.setupwizard' >/dev/null 2>&1 || true

### 8. 清理临时文件 / Cleanup temp files
rm -rf "$GMS_TMP"
docker rm -f "$GMS_TMP_CONTAINER" >/dev/null 2>&1 || true

### 9. 安装成功后删除 GMS 载体镜像，释放空间 / Remove the GMS carrier after success
###
### 口径：默认删除（产品既定行为，装完不留大镜像占空间）。
### 需要「换 AOSP 版本时不再重新下载」的用户，可在安装前设 GMS_KEEP_CARRIER=1 保留载体，
### 代价是长期占用 230~700MB。
if [ "$GMS_FROM_IMAGE" -eq 1 ]; then
    if [ "${GMS_KEEP_CARRIER:-0}" = "1" ]; then
        log "按 GMS_KEEP_CARRIER=1 保留载体镜像（约 230~700MB）/ Keeping GMS carrier image by request"
    else
        log "正在清理GMS镜像以释放空间 / Removing GMS image to free space..."
        # 彻底删除相关 GMS 载体镜像（兼容 yunxia-gms 与 androidemu-gms 命名，避免占空间）
        docker images --format '{{.Repository}}:{{.Tag}}' | grep -E 'yunxia-gms|androidemu-gms' | while read img; do
            docker rmi -f "$img" >/dev/null 2>&1 || true
        done
        log "GMS镜像已清理 / GMS image removed"
    fi
fi

log "GMS安装完成！AOSP 系统重启后谷歌服务将自动启动。 / GMS installation complete! Google services will start automatically after AOSP system restart."
log "首次启动谷歌服务初始化约需3-5分钟，期间画面连接可能短暂重连，属正常现象。 / First-time initialization takes about 3-5 minutes; the display connection may briefly reconnect."

exit 0

# 本应用基于开源项目 Redroid (https://github.com/remote-android/redroid-doc)，致谢上游开发者 / This app is built upon the open-source Redroid project; credits to its contributors.
