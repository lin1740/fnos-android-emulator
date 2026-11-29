#!/bin/sh
### 音频采集进程常驻启动（scrcpy-server 的 REMOTE_SUBMIX 通道）
###
### 为什么用脚本而不是在 Go 里 exec：
###   Go 里 exec.Command("adb","shell",...) 总是不稳（stdin EOF 让 adb 提前退出、
###   进程活不下来），而在 bash 里同样命令能稳定读到 392 帧真实 Opus。
###   把启动放进脚本、用 setsid 脱离，行为就和手工验证完全一致。
###
### 采集前提：必须有音频在播放。REMOTE_SUBMIX 是「播放镜像」，
### 没有播放时它就是零数据，这是 Android 的设计，不是故障。

VAR_DIR="${TRIM_PKGVAR:-/vol1/@appdata/androidemu}"
CONTAINER="${FNCAST_CONTAINER:-androidemu-android}"
JAR=/data/local/tmp/sc.jar
LOG="$VAR_DIR/audio_submix.log"
PIDF="$VAR_DIR/audio_submix.pid"

log() { echo "[$(date '+%F %T')] $*" >> "$LOG" 2>/dev/null; }

# 防止重复启动
if [ -f "$PIDF" ]; then
    _old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$_old" ] && kill -0 "$_old" 2>/dev/null; then
        log "音频采集已在运行 (pid=$_old)"
        exit 0
    fi
fi

# 容器与 adb 就绪
if ! docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true; then
    log "容器未运行，跳过"
    exit 0
fi
IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$CONTAINER" 2>/dev/null)
[ -z "$IP" ] && { log "取不到容器 IP"; exit 0; }

# jar 就位
if ! docker exec -u 0 "$CONTAINER" sh -c "test -s $JAR" 2>/dev/null; then
    SRC="${TRIM_APPDEST:-/vol1/@appcenter/androidemu}/agent_binaries/scrcpy-server"
    [ -f "$SRC" ] || { log "缺少采集器 $SRC"; exit 0; }
    docker cp "$SRC" "$CONTAINER:$JAR" >/dev/null 2>&1 || { log "推 jar 失败"; exit 0; }
    docker exec -u 0 "$CONTAINER" sh -c "chown system:radio $JAR; chmod 644 $JAR" >/dev/null 2>&1
fi

# adb 连接
adb connect "$IP:5555" >/dev/null 2>&1

# 清残留（先 TERM 让 AudioRecord 释放，否则下次会 Aborted）
# 必须用 [c] 方括号：外层 sh -c 的 cmdline 含 com.genymobile.scrcpy，
# 不加方括号 pkill -f 会把 sh 自己杀掉，scrcpy 反而没被清理
docker exec -u 0 "$CONTAINER" sh -c "pkill -TERM -f '[c]om.genymobile.scrcpy' 2>/dev/null" >/dev/null 2>&1
sleep 1
# 同样必须用 [c] 方括号，否则 sh -c 自己会被 pkill -f 杀掉
docker exec -u 0 "$CONTAINER" sh -c "pkill -f [c]om.genymobile.scrcpy 2>/dev/null" >/dev/null 2>&1
adb forward --remove-all >/dev/null 2>&1

# 用 setsid 常驻：adb shell 前台阻塞会一直保持，进程才不会被回收。
# 临时脚本必须放在包用户可执行的位置（/tmp 在飞牛上 noexec 或者属主不对，
# 实测报 "Permission denied"，采集起不来）。
RUN_SH="$VAR_DIR/.scrcpy_audio_run.sh"
cat > "$RUN_SH" <<EOF
#!/bin/sh
exec adb -s $IP:5555 shell "CLASSPATH=$JAR app_process / com.genymobile.scrcpy.Server 2.4 log_level=error video=false audio=true audio_source=output audio_codec=opus audio_bit_rate=64000 tunnel_forward=true control=false"
EOF
chmod 755 "$RUN_SH"

# nohup + setsid 双保险：脚本自己会退出，只靠 setsid 子进程仍可能收到 SIGHUP
setsid nohup sh "$RUN_SH" > /dev/null 2>&1 < /dev/null &
NEWPID=$!
echo "$NEWPID" > "$PIDF"
log "音频采集已启动 (pid=$NEWPID, container=$IP)"

# 等 socket 出来
i=0
while [ $i -lt 20 ]; do
    sleep 0.5
    if docker exec -u 0 "$CONTAINER" sh -c "grep -q scrcpy /proc/net/unix" 2>/dev/null; then
        log "socket 已就绪（约 ${i} 个 0.5 秒后）"
        exit 0
    fi
    i=$((i+1))
done
log "socket 未在 10 秒内就绪"
exit 0
