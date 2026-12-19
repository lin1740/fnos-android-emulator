#!/bin/sh
### 3.9.9-r63 自适应性能探测（2026-11-26）
###
### 目的：不再把某一台机器的调参结果（576x1280 或 576x1088）硬编码给所有用户。
### 做法：在容器里实测两种分辨率下 screenrecord 的真实帧率，选帧率明显更高的那个。
###
### 设计原则：
###   · 不猜硬件型号 —— 同样 CPU 不同 BIOS/驱动表现差别很大，实测最可靠
###   · 探测失败/超时一律回退 576x1280（当前稳定默认值），绝不阻断安装
###   · 结果缓存 30 天，避免每次启动都探测；用户可在向导里手动指定分辨率覆盖
###   · 全程写日志，出问题可查

VAR_DIR="${TRIM_PKGVAR:-/vol1/@appdata/yunxia}"
CONTAINER="${FNCAST_CONTAINER:-yunxia-redroid}"
OUT="$VAR_DIR/perf_profile.conf"
LOG="$VAR_DIR/perf_probe.log"
SENTINEL="$VAR_DIR/.res_manual"

mkdir -p "$VAR_DIR" 2>/dev/null || exit 0

log() { echo "[$(date '+%F %T')] $*" >> "$LOG" 2>/dev/null; }

# 这项维护测试会真实改变分辨率、打开设置并注入手势，严禁后台运行。
[ "${1:-}" = "--interactive" ] && [ -t 0 ] || exit 0
### 用户手动指定过分辨率就不自动改，尊重用户
if [ -f "$SENTINEL" ]; then
    log "检测到 .res_manual，用户手动指定了分辨率，跳过探测"
    exit 0
fi

### 30 天内探测过就直接用缓存
if [ -f "$OUT" ]; then
    _mt=$(stat -c %Y "$OUT" 2>/dev/null || echo 0)
    _now=$(date +%s)
    if [ $(( _now - _mt )) -lt 2592000 ]; then
        log "已有 30 天内的探测结果：$(tr '\n' ' ' < "$OUT" 2>/dev/null)"
        exit 0
    fi
fi

### 容器没跑就没法测
if ! docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true; then
    log "容器 $CONTAINER 未运行，跳过探测（下次启动再试）"
    exit 0
fi

### 探一次指定分辨率的帧率，结果写 stdout（只输出数字）
probe_one() {
    _w="$1"; _h="$2"; _dur=3
    _y1=$(( _h - 200 )); _y2=180
    _f="/data/local/tmp/perfprobe_${_h}.h264"

    ### 关键：必须把容器真实分辨率也切过去。
    ### 只给 screenrecord 传 --size 而容器仍是 1280，等于多一次缩放，
    ### 测出来的 1088 帧率偏低（27fps），和真实场景（41fps）对不上。
    docker exec -u 0 "$CONTAINER" wm size "${_w}x${_h}" >/dev/null 2>&1
    sleep 2

    ### 切分辨率后让 UI 完全稳定（实测需要 3 秒，否则前几秒只有 1~2fps）
    docker exec -u 0 "$CONTAINER" sh -c \
        "input keyevent 3; sleep 0.4; am start -a android.settings.SETTINGS >/dev/null 2>&1" \
        >/dev/null 2>&1
    sleep 3

    ### 滑动和采集必须同时开始、同时结束：
    ### 先启动滑动(后台)，立刻开始 3 秒采集，正好覆盖整个滑动窗口。
    ### 不能单独做"预热采集"——那会把滑动时间吃掉，正式采集时画面早停了。
    docker exec -u 0 "$CONTAINER" sh -c \
        "input swipe 288 $_y1 288 $_y2 1500; input swipe 288 $_y2 288 $_y1 1500" \
        >/dev/null 2>&1 &
    _sp=$!

    ### 关键：必须走 stdout 管道，和真实采集链路（docker exec screenrecord -）一致。
    ### 写文件测出来 1280/1088 差不多（31 vs 34fps），但真实管道链路差很多。
    docker exec -u 0 "$CONTAINER" screenrecord \
        --output-format=h264 --time-limit "$_dur" \
        --size "${_w}x${_h}" --bit-rate 2000000 - \
        > "$VAR_DIR/.probe_${_h}.h264" 2>/dev/null
    wait $_sp 2>/dev/null

    ### 用 python3 数 VCL NAL（type 1/5），不依赖 ffprobe（飞牛不一定装）
    python3 - "$VAR_DIR/.probe_${_h}.h264" "$_dur" <<'PY' 2>/dev/null
import sys
try:
    d = open(sys.argv[1], 'rb').read()
    dur = int(sys.argv[2])
    n = 0
    i = 0
    while True:
        j = d.find(b'\x00\x00\x00\x01', i)
        if j < 0:
            break
        if j + 4 < len(d) and (d[j + 4] & 0x1f) in (1, 5):
            n += 1
        i = j + 4
    print(n // dur if dur > 0 else 0)
except Exception:
    print(0)
PY
    rm -f "$VAR_DIR/.probe_${_h}.h264" 2>/dev/null
}

log "开始自适应探测：576x1280 vs 576x1088"

F1280=$(probe_one 576 1280)
F1088=$(probe_one 576 1088)
log "实测结果：1280 = ${F1280}fps, 1088 = ${F1088}fps"

### 默认 1280（标准 20:9 手机比例，兼容性最好）
BW=576; BH=1280

### 1088 只比 1280 矮 15%，但软编链路上帧率常常高一截；
### 只要它本身够流畅(>=25fps)且比 1280 快 4fps 以上就选它。
### 太保守（+8fps/25%）会把 1280≈23、1088≈41 这种情况误判成"差不多"。
if [ "$F1088" -ge 25 ] 2>/dev/null && \
   [ $(( F1088 - F1280 )) -ge 4 ] 2>/dev/null; then
    BW=576; BH=1088
    log "1088 明显更快，采用 576x1088"
else
    log "1088 未显著优于 1280（或探测失败），保持 576x1280"
fi

### 写结果（原子替换，避免服务读到半截）
{
    echo "# 由 perf_probe.sh 自动生成，请勿手改"
    echo "# 要手动指定分辨率：改 resolution.conf 并建 .res_manual 标记"
    echo "PROBE_WIDTH=$BW"
    echo "PROBE_HEIGHT=$BH"
    echo "PROBE_FPS_1280=$F1280"
    echo "PROBE_FPS_1088=$F1088"
    echo "PROBE_TIME=$(date '+%F %T')"
} > "$OUT.tmp" 2>/dev/null
mv -f "$OUT.tmp" "$OUT" 2>/dev/null
chown docker-yunxia:docker "$OUT" 2>/dev/null
chmod 644 "$OUT" 2>/dev/null

log "探测完成：${BW}x${BH}"
exit 0
