#!/bin/bash
### start_pull_bg.sh — 后台拉取镜像并在就绪后自动启动容器（不阻塞调用方）。
###
### 快速安装版三入口统一复用：
###   1) install_callback  安装完成后调用 → 安装秒完成，后台自动拉镜像并自动启动容器，
###      无需用户手动启用；
###   2) cmd/main start    用户点「启用」时调用 → 立即返回，不阻塞、不卡界面；
###   3) 面板 index.cgi    打开面板/点「一键拉取」时调用 → 展示实时进度条。
###
### 拉取去重：若已有后台拉取进程在跑，直接返回，避免重复拉取。
### 2026-12-17：容器已在运行就跳过拉取/重建；不再在后台重复预下载 GMS 镜像
### （GMS 拉取统一交给 install_gms.sh，避免两个 pull 占满 Docker 守护导致界面卡死）。

APP_DIR="${TRIM_APPDEST:-/var/apps/yunxia/target}"
VAR_DIR="${TRIM_PKGVAR:-/var/apps/yunxia/var}"
mkdir -p "$VAR_DIR"
PULL_LOG="${VAR_DIR}/pull.log"
PULL_PID="${VAR_DIR}/pull.pid"
PROGRESS_LOG="${VAR_DIR}/pull-progress.log"

### 已在拉取则直接返回（防止安装/启用/面板重复触发）
if [ -f "$PULL_PID" ] && kill -0 "$(cat "$PULL_PID" 2>/dev/null)" 2>/dev/null; then
    exit 0
fi

rm -f "$PROGRESS_LOG"
rm -f "${VAR_DIR}/eta.state"

nohup bash -c '
    . "'"$APP_DIR"'"/scripts/pull_image.sh
    export PROGRESS_LOG="'"$PROGRESS_LOG"'"

    ### 2026-12-17：容器已经在运行时绝不再拉镜像/重建，避免安装或状态轮询
    ### 误杀正在开机/投屏中的 redroid，造成 system_server 崩溃循环与黑屏花屏。
    _CSTAT="$(docker inspect -f "{{.State.Status}}" yunxia-redroid 2>/dev/null || true)"
    _SKIP_CREATE=0
    case "$_CSTAT" in
        running|restarting|paused)
            logline "容器已在运行（状态 $_CSTAT），跳过拉取与重建，避免打断当前系统与投屏"
            _SKIP_CREATE=1
            ;;
    esac

    START_OK=0
    ### 2026-12-17：ARM 转译库始终后台下载，不再阻塞服务就绪。
    ### 容器已由安装回调拉起时也照常补齐翻译库，但绝不等待下载完成，避免安装后多等约 60 秒。
    HOUDINI_DIR="'"$VAR_DIR"'"/armlibs
    HOUDINI_DL_PID=""
    if [ -z "$(ls "$HOUDINI_DIR"/lib/arm/*.so 2>/dev/null | head -1)" ] \
       && [ -z "$(ls "$HOUDINI_DIR"/lib/arm/arm/*.so 2>/dev/null | head -1)" ]; then
        ( timeout 900 bash "'"$APP_DIR"'"/scripts/download_houdini.sh "$HOUDINI_DIR" \
              > "'"$VAR_DIR"'"/houdini_dl.log 2>&1; : > "'"$VAR_DIR"'"/.houdini_dl_done ) &
        HOUDINI_DL_PID=$!
        logline "ARM 转译库缺失：已后台并行下载（不影响安装完成，最多 15 分钟）"
    fi

    if [ "$_SKIP_CREATE" = "0" ]; then
        ### 3.9.6：起容器前先清孤儿（<hash>_yunxia-*），否则会抢端口/抢 agent 连接
        docker ps -a --format "{{.Names}}" 2>/dev/null | grep -E "^[0-9a-f]{12}_yunxia-" | while read -r _orph; do
            docker rm -f "$_orph" >/dev/null 2>&1 && logline "清理孤儿容器：$_orph"
        done
        if ensure_redroid_image; then
            echo "[$(date +%F\ %T)] 镜像就绪，正在启动容器…"
            ### 3.9.9-r29：给后台 ARM 库下载最多 5 秒机会；到位就带上 ARM 挂载，
            ### 没到位也照常启动（之前等 60 秒会拖慢整机就绪约一分钟）。
            if [ -n "${HOUDINI_DL_PID:-}" ]; then
                for _hi in $(seq 1 5); do
                    [ -f "'"$VAR_DIR"'"/.houdini_dl_done ] && break
                    sleep 1
                done
                rm -f "'"$VAR_DIR"'"/.houdini_dl_done 2>/dev/null || true
            fi
            ### 按「现在到底有没有 ARM 库」重写 compose：有就挂载，没有就不挂，行为不变
            if [ -f "'"$APP_DIR"'"/scripts/tune_compose.sh ]; then
                AE_SKIP_ARM_FETCH=1 bash "'"$APP_DIR"'"/scripts/tune_compose.sh \
                    "'"$APP_DIR"'"/docker/docker-compose.yaml >> "'"$VAR_DIR"'"/tune.log 2>&1 || true
            fi
            ### 缓存标签：给 redroid 镜像打备份 tag。
            ### 飞牛升级时按 compose 官方名清理镜像，备份 tag 能存活；
            ### upgrade_init 用它秒级恢复官方 tag，升级不再重下 2GB。
            _cache_redroid="${CACHE_REDROID:-yunxia-cache/redroid:${ANDROID_VER:-12}}"
            docker tag "$CANON_REDROID" "$_cache_redroid" 2>/dev/null || true
            docker tag "$OFF_REDROID" "$_cache_redroid" 2>/dev/null || true
            # GPU 直通（3.9.8 修正）：容器内的 /dev/dri 是「创建那一刻」按宿主权限生成的副本，
            # 宿主节点本身不需要也不应该被改动。放权动作改到「容器起来之后」立刻做
            # （见下文 START_OK 分支），此时 surfaceflinger 还没打开设备。
            cd "'"$APP_DIR"'"/docker
            ### 启动容器，最多重试 3 次，每次失败都记录日志不静默吞掉
            for TRY in 1 2 3; do
                ### 2026-12-17：先复核容器状态。若安装回调或其它流程已把容器拉起，
                ### 直接跳过重建（此前这里无条件 docker rm -f 导致刚启动的容器被强杀）。
                _CSTAT_NOW="$(docker inspect -f "{{.State.Status}}" yunxia-redroid 2>/dev/null || true)"
                case "$_CSTAT_NOW" in
                    running|restarting|paused)
                        logline "启动前检测到容器已在运行（状态 $_CSTAT_NOW），跳过重建"
                        START_OK=1
                        break
                        ;;
                esac
                echo "[$(date +%F\ %T)] 第 ${TRY} 次尝试启动容器…"
                ### 3.9.9-r35：重试前先清掉上次失败留下的临时容器，并处理已停止的正式容器。
                ### 仅在明确读到容器处于停止态时才删除；docker 超时/读不到状态时绝不强杀，
                ### 防止 Docker 正忙（如拉取镜像）时误杀仍在运行的容器。
                docker ps -a --format "{{.Names}}" 2>/dev/null | grep -E "^[0-9a-f]{12}_yunxia-" | while read -r _orph3; do
                    docker rm -f "$_orph3" >/dev/null 2>&1 && logline "重试前清理临时容器：$_orph3"
                done
                case "$_CSTAT_NOW" in
                    created|exited|dead)
                        docker rm -f yunxia-redroid >/dev/null 2>&1 || true
                        ;;
                esac
                ### 3.9.4 修复：强制重建 —— 安装阶段可能已用旧版镜像建过容器（卸载"保留镜像"
                ### 留下旧 tag），镜像就绪后若只做普通 up，容器不会按新镜像重建，用户会一直
                ### 停留在旧版。--force-recreate 保证容器一定使用刚就绪的镜像内容
                ###（redroid 数据在外部卷，重建不影响数据）。
                ### 3.9.7：必须给足停止超时。redroid 容器正常停机要 40-50 秒，而
                ### compose 的 --force-recreate 默认只等 10 秒就 SIGKILL —— 实测
                ### 「停用→启用」后容器停在 Exited(137)、boot_completed 始终读不到，
                ### 表现为启用无效（两遍复现）。--timeout 60 让旧容器体面退出后再重建。
                ### 3.9.9-r35：上面已 rm -f，正常情况无需等停止；--timeout 8 只作保险，避免再出现 60 秒白等
                if docker compose -p yunxia up -d --timeout 8 2>&1; then
                    START_OK=1
                    echo "[$(date +%F\ %T)] 容器启动命令执行成功"
                    break
                else
                    ### fnOS/Docker 面板的「启用显卡支持」可能与本应用自己的 GPU 能力探测
                    ### 同时注入设备/运行时。若首次创建失败，立即收敛为本应用的软件渲染配置，
                    ### 避免两套 GPU 配置互相冲突后连续重试同一份坏配置。
                    if [ "$TRY" = "1" ] && [ -f "'"$APP_DIR"'"/scripts/tune_compose.sh ]; then
                        echo "[$(date +%F\ %T)] 首次启动失败，正在移除应用侧 GPU 直通并切换安全软件渲染后重试…"
                        AE_SKIP_ARM_FETCH=1 bash "'"$APP_DIR"'"/scripts/tune_compose.sh \
                            "'"$APP_DIR"'"/docker/docker-compose.yaml --force-software >> "'"$VAR_DIR"'"/tune.log 2>&1 || true
                        mkdir -p /docker 2>/dev/null || true
                        cp -f "'"$APP_DIR"'"/docker/docker-compose.yaml /docker/docker-compose.yaml 2>/dev/null || true
                        : > "'"$VAR_DIR"'"/gpu_platform_conflict.done 2>/dev/null || true
                    fi
                    echo "[$(date +%F\ %T)] 第 ${TRY} 次启动失败，5秒后重试…"
                    sleep 5
                fi
            done
            ### 3.9.8：--force-recreate 遇到 container_name 冲突时会先建一个 <hash>_yunxia-*
            ### 临时容器，重建收尾不干净就留在 Created。旧代码只在 up 之前清，up 过程中新产生的
            ### 没人管 —— 实测全新安装后出现 2 个孤儿（用户/群友看到「多个同名前缀容器」）。
            ### 这里 up 之后立刻再清一遍（本段在外层单引号里，只能用双引号，禁止再写单引号）。
            docker ps -a --format "{{.Names}}" 2>/dev/null | grep -E "^[0-9a-f]{12}_yunxia-" | while read -r _orph2; do
                docker rm -f "$_orph2" >/dev/null 2>&1 && logline "清理 compose 临时容器：$_orph2"
            done
            if [ "$START_OK" != "1" ]; then
                echo "[$(date +%F\ %T)] 容器启动失败（已重试3次），请检查 docker logs yunxia-redroid 查看具体错误"
                docker logs yunxia-redroid --tail 30 2>&1 || true
            fi
        else
            echo "[$(date +%F\ %T)] 免注册加速源与官方仓库均失败，请检查飞牛网络后重试。"
        fi
    else
        START_OK=1
    fi

    if [ "$START_OK" = "1" ]; then
        # 等待容器进入运行态（最多 60 秒）
        for _i in $(seq 1 60); do
            STATE=$(docker inspect -f "{{.State.Running}}" yunxia-redroid 2>/dev/null)
            [ "$STATE" = "true" ] && break
            sleep 1
        done
        # 3.9.8：容器刚 running 就放权（只改容器内的节点副本，宿主 /dev/dri 不动）
        if [ -f "'"$APP_DIR"'"/scripts/gpu_release.sh ]; then
            bash "'"$APP_DIR"'"/scripts/gpu_release.sh --wait 20 >/dev/null 2>&1 || true
        fi
        # 4.0.3：GPU 权限自愈（fix_gpu_perms）已统一收进 install_prepare.sh，
        # 随安装阶段一次性任务执行，不再在容器刚启动时另起一路后台脚本抢资源。
        # keystore 数据库修复（3.2.5）：检测到 keystore2 崩溃时自动删除损坏数据库并重建，
        # 避免"Phone is starting..."卡死、容器反复重启。
        nohup bash "'"$APP_DIR"'"/scripts/fix_keystore.sh >/dev/null 2>&1 &
        # 音频编码器修复（2.0.3）：镜像带 libcodec2_soft_opusenc.so 但未在 media_codecs.xml
        # 声明，导致开启音频时 audio/opus 创建失败、会话断连；此处幂等注册 Opus 编码器。
        nohup bash "'"$APP_DIR"'"/scripts/fix_audio_codec.sh >/dev/null 2>&1 &
        # 存储目录权限修复：保证面板文件中心能够访问常用媒体目录。
        nohup bash "'"$APP_DIR"'"/scripts/fix_storage_perm.sh >/dev/null 2>&1 &
        nohup bash "'"$APP_DIR"'"/scripts/redroid_adb_forward.sh install >/dev/null 2>&1 &
        nohup bash "'"$APP_DIR"'"/scripts/audio_watchdog.sh start >/dev/null 2>&1 &
        nohup bash "'"$APP_DIR"'"/scripts/boot_guard.sh start >/dev/null 2>&1 &
        nohup bash "'"$APP_DIR"'"/scripts/gw_socket.sh start >/dev/null 2>&1 &
        ### 4.0.3：安装阶段（仅安装回调拉起时）容器就绪后补跑一次性准备：
        ### 镜像首次拉取动辄几分钟，安装回调可能已返回；这里在容器启动后立刻接手
        ### cgroups / GPU 权限 / 系统精简 / 硬编启用，避免落到用户首次投屏时再抢资源。
        if [ "${YUNXIA_INSTALL_PHASE:-0}" = "1" ] && [ -f "'"$APP_DIR"'"/scripts/install_prepare.sh ]; then
            nohup env TRIM_APPDEST="'"$APP_DIR"'" TRIM_PKGVAR="'"$VAR_DIR"'" \
                TRIM_RUN_USERNAME="${TRIM_RUN_USERNAME:-docker-yunxia}" \
                CNAME=yunxia-redroid YUNXIA_INSTALL_HWENC="${YUNXIA_INSTALL_HWENC:-yes}" \
                bash "'"$APP_DIR"'"/scripts/install_prepare.sh --wait 120 >>"'"$VAR_DIR"'"/install_prepare.log 2>&1 &
        fi
        ### GMS 安装统一由 boot_guard 在容器 boot_completed 后触发（见 boot_guard.sh），
        ### 这里不再直接拉起，避免容器刚启动就拉取 GMS 镜像导致开机变慢。
        ### 3.9.9-r46：cgroups.json 必须写进容器 overlay 才被 init 读到
        ### （单文件 bind 会被 init 的 `mount --bind /system/etc /etc` 顶掉）。
        ### 脚本自身幂等 + 带 10 分钟冷却，内容已一致时不做任何重启。
        if [ -f "'"$APP_DIR"'"/scripts/fix_cgroups_json.sh ]; then
            nohup bash "'"$APP_DIR"'"/scripts/fix_cgroups_json.sh >/dev/null 2>&1 &
        fi
        echo "[$(date +%F\ %T)] 容器已启动，云匣可用。GPU 自动修复已在后台执行。"
    fi
' > "$PULL_LOG" 2>&1 &
echo $! > "$PULL_PID"

exit 0