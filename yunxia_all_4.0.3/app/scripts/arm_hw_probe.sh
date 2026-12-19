#!/bin/bash
# Cross-architecture H.264 hardware encoder capability probe (ARM64/x86_64).
# Do not decide by SoC/vendor name: enumerate codecs exposed by AOSP, then
# require a real short encode before allowing fncastavd to select one.
set +e

VAR_DIR="${TRIM_PKGVAR:-/vol1/@appdata/yunxia}"
APP_DIR="${TRIM_APPDEST:-${TRIM_PKGAPPDIR:-/vol1/@appcenter/yunxia}}"
CONTAINER="${FNCAST_CONTAINER:-yunxia-redroid}"
STATE="$VAR_DIR/media_hw_probe.state"
LOG="$VAR_DIR/media_hw_probe.log"
DECODER_CANDIDATES=""

mkdir -p "$VAR_DIR" 2>/dev/null

write_state() {
    _status="$1" _encoder="$2" _reason="$3"
    _tmp="$STATE.tmp.$$"
    {
        echo "status=$_status"
        echo "encoder=$_encoder"
        echo "reason=$_reason"
        echo "decoder_candidates=$DECODER_CANDIDATES"
        echo "checked_at=$(date +%s)"
        echo "arch=$(uname -m)"
    } > "$_tmp" 2>/dev/null && mv -f "$_tmp" "$STATE"
    chmod 644 "$STATE" 2>/dev/null
}

case "$(uname -m)" in
    aarch64|arm64|x86_64|amd64) ;;
    *) write_state unsupported "" "当前宿主架构不受支持"; exit 0 ;;
esac

command -v docker >/dev/null 2>&1 || { write_state unavailable "" "docker 不可用"; exit 0; }
docker exec "$CONTAINER" sh -c '[ "$(getprop sys.boot_completed)" = 1 ]' >/dev/null 2>&1 \
    || { write_state pending "" "AOSP 尚未启动完成"; exit 0; }

# Cache a successful result for this container boot. A failed probe is retried
# after reboot/upgrade because vendor codec exposure can change with the image.
_boot_id="$(docker inspect -f '{{.State.StartedAt}}' "$CONTAINER" 2>/dev/null)"
if [ -s "$STATE" ] && grep -q '^status=verified$' "$STATE" 2>/dev/null \
   && grep -Fqx "container_boot=$_boot_id" "$STATE" 2>/dev/null; then
    sed -n 's/^encoder=//p' "$STATE" | head -n1
    exit 0
fi

_jar="$APP_DIR/agent_binaries/scrcpy-server"
[ -f "$_jar" ] || { write_state unavailable "" "缺少 scrcpy-server"; exit 0; }
docker cp "$_jar" "$CONTAINER:/data/local/tmp/arm-hw-probe.jar" >/dev/null 2>&1 \
    || { write_state unavailable "" "无法部署编码器探针"; exit 0; }

# 2026-12-09：AOSP 14 的 app_process 需要 BOOTCLASSPATH / DEX2OATBOOTCLASSPATH，
# 缺了会 SIGABRT（list_encoders 探测每轮都 abort，永远列不出编码器）。
# 以 root 读 zygote 的真实环境，再以 shell(2000) 身份带上前缀执行。
# 2026-12-17：容器内不再跑 grep（Android 15 toybox grep 遇到长行会 SIGSEGV），
# 改为取回 zygote environ 后在宿主侧筛选。
_bp="$(docker exec -u 0 "$CONTAINER" sh -c 'p=$(pidof zygote64); [ -n "$p" ] || p=$(pidof zygote); [ -n "$p" ] && strings /proc/$p/environ 2>/dev/null' 2>/dev/null | tr -d '\r' | grep '^BOOTCLASSPATH=' | head -n1 | cut -d= -f2-)"
_dp="$(docker exec -u 0 "$CONTAINER" sh -c 'p=$(pidof zygote64); [ -n "$p" ] || p=$(pidof zygote); [ -n "$p" ] && strings /proc/$p/environ 2>/dev/null' 2>/dev/null | tr -d '\r' | grep '^DEX2OATBOOTCLASSPATH=' | head -n1 | cut -d= -f2-)"
_listed="$(docker exec -u 2000 "$CONTAINER" sh -c \
    "BOOTCLASSPATH=$_bp DEX2OATBOOTCLASSPATH=$_dp CLASSPATH=/data/local/tmp/arm-hw-probe.jar app_process / com.genymobile.scrcpy.Server 5.1 list_encoders=true 2>&1" 2>/dev/null)"
printf '%s\n' "$(date '+%F %T') codec list:" "$_listed" >> "$LOG" 2>/dev/null

# Decoder discovery is deliberately non-invasive: AOSP applications already select
# a vendor decoder through MediaCodec. We record what the running image really exposes,
# but never inject a decoder name that has no backing service.
DECODER_CANDIDATES="$(docker exec "$CONTAINER" sh -c 'dumpsys media.player 2>/dev/null' 2>/dev/null \
    | grep -iE 'decoder|video/(avc|hevc|x-vnd.on2.vp9|av01)' \
    | grep -oE '(c2|OMX)\.[A-Za-z0-9_.-]+' \
    | grep -viE '(android|google|software|sw\.|ffmpeg)' | awk '!seen[$0]++' | paste -sd, -)"

# Software codecs are intentionally excluded. Names alone are only candidates;
# screenrecord below must configure the exact codec and produce a non-empty MP4.
_candidates="$(printf '%s\n' "$_listed" | grep -oE '(c2|OMX)\.[A-Za-z0-9_.-]+' \
    | grep -viE '(android|google|software|sw\.|ffmpeg)' | awk '!seen[$0]++')"
[ -n "$_candidates" ] || { write_state software "" "未发现厂商 H.264 编码器"; exit 0; }

for _enc in $_candidates; do
    _probe="/data/local/tmp/media-hw-$$.mp4"
    docker exec -u 2000 "$CONTAINER" sh -c \
        "rm -f '$_probe'; timeout 8 screenrecord --codec-name '$_enc' --size 320x640 --bit-rate 1000000 --time-limit 2 '$_probe' >/dev/null 2>&1; test -s '$_probe' && test \$(wc -c < '$_probe') -gt 4096" \
        >/dev/null 2>&1
    _ok=$?
    docker exec -u 2000 "$CONTAINER" rm -f "$_probe" >/dev/null 2>&1
    if [ "$_ok" = 0 ]; then
        _tmp="$STATE.tmp.$$"
        {
            echo "status=verified"
            echo "encoder=$_enc"
            echo "reason=厂商编码器已通过实际 H.264 出帧测试"
            echo "decoder_candidates=$DECODER_CANDIDATES"
            echo "checked_at=$(date +%s)"
            echo "arch=$(uname -m)"
            echo "container_boot=$_boot_id"
        } > "$_tmp" && mv -f "$_tmp" "$STATE"
        chmod 644 "$STATE" 2>/dev/null
        echo "$_enc"
        exit 0
    fi
done

write_state software "" "候选硬件编码器均未通过实际出帧测试，保持软件编码"
exit 0
