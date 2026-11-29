#!/bin/bash
set -e

# ==============================================================================
# CloudPhone All-in-One 容器入口启动脚本（androidemu 定制版）
# 基于原 entrypoint.sh，添加 listening-ip=0.0.0.0 确保 TURN 监听所有接口
# ==============================================================================

# 1. 读取并配置默认环境变量
PUBLIC_IP=${PUBLIC_IP:-"127.0.0.1"}
if [ "$PUBLIC_IP" = "127.0.0.1" ] || echo "$PUBLIC_IP" | grep -qE '^172\.(1[6-9]|2[0-9]|3[01])\.'; then
    _detected_ip=""
    for _ip in $(hostname -I 2>/dev/null); do
        case "$_ip" in
            172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) [ -z "$_detected_ip" ] && _detected_ip="$_ip" ;;  # 容器自身 IP 仅作兜底
            192.168.*|10.*) _detected_ip="$_ip"; break ;;
            *) [ -z "$_detected_ip" ] && _detected_ip="$_ip" ;;
        esac
    done
    if [ -n "$_detected_ip" ]; then
        PUBLIC_IP="$_detected_ip"
        echo "WARNING: PUBLIC_IP 未由 net_mode 配置，回退为容器 IP: $PUBLIC_IP"
        echo "         （bridge 模式下浏览器侧 TURN 将不可达；请用 net_mode.sh lan 写入宿主局域网 IP）"
    fi
fi
TURN_USER=${TURN_USER:-"cloudphone_user"}
TURN_PASSWORD=${TURN_PASSWORD:-"cloudphone_secure_password"}
SIGNALING_PORT=${SIGNALING_PORT:-8443}
USE_TLS=${USE_TLS:-true}
DEFAULT_SETTINGS=${DEFAULT_SETTINGS:-'{"maxBitrate":4,"minBitrate":1,"fps":30,"size":1920,"bitrate":4}'}

EXTERNAL_SIGNALING_PORT=${EXTERNAL_SIGNALING_PORT:-${SIGNALING_PORT}}
EXTERNAL_TURN_PORT=${EXTERNAL_TURN_PORT:-3478}

COTURN_MIN_PORT=${COTURN_MIN_PORT:-50000}
COTURN_MAX_PORT=${COTURN_MAX_PORT:-50029}

echo "========================================================"
echo "    Starting CloudPhone All-in-One Services (AIO)"
echo "    androidemu custom entrypoint (TURN listen 0.0.0.0)"
echo "========================================================"
echo "Public IP:          $PUBLIC_IP"
echo "Signaling Port:     $SIGNALING_PORT (Mapped Externally as: $EXTERNAL_SIGNALING_PORT)"
echo "TURN Port:          3478 (Mapped Externally as: $EXTERNAL_TURN_PORT)"
echo "TURN Username:      $TURN_USER"
echo "TURN UDP Ports:     $COTURN_MIN_PORT -> $COTURN_MAX_PORT"
echo "TLS Enabled:        $USE_TLS"
echo "========================================================"

# 2. 动态生成 coturn 配置文件（包含 listening-ip=0.0.0.0）
mkdir -p /etc/coturn
cat <<EOF > /etc/coturn/turnserver.conf
# 自动生成的 AIO TurnServer 配置文件 (androidemu custom)
listening-port=3478
listening-ip=0.0.0.0
fingerprint
lt-cred-mech
user=${TURN_USER}:${TURN_PASSWORD}
realm=cloudphone
external-ip=${PUBLIC_IP}
min-port=${COTURN_MIN_PORT}
max-port=${COTURN_MAX_PORT}
stale-nonce=600
no-multicast-peers
no-loopback-peers
no-cli
simple-log
syslog
verbose
# 3.8.3：TURN 性能与稳定性优化
bps-capacity=0
user-quota=0
total-quota=0
max-allocate-lifetime=3600
channel-lifetime=600
permission-lifetime=300
EOF

# 3. 创建普通用户并设置权限（3.4.8：内部服务降权运行）
APP_UID=${APP_UID:-1000}
APP_GID=${APP_GID:-1000}
if ! id appuser >/dev/null 2>&1; then
    addgroup -g "$APP_GID" appuser 2>/dev/null || true
    adduser -u "$APP_UID" -G appuser -s /bin/sh -D appuser 2>/dev/null || true
fi
# 配置文件和数据目录授权给 appuser
chown -R appuser:appuser /etc/coturn /app/data 2>/dev/null || true
chmod 755 /etc/coturn /app/data 2>/dev/null || true
echo "Services will run as appuser (uid=$APP_UID, gid=$APP_GID)"

# 4. 启动 coturn 服务进程（降权到 appuser）
# turnserver 用 -c 指定配置文件，不依赖环境变量，su 降权即可
echo "Starting coturn daemon (listening on 0.0.0.0, as appuser)..."
nice -n -10 su appuser -c "turnserver -c /etc/coturn/turnserver.conf" &
COTURN_PID=$!

# 4. 配置并透传环境变量给 webrtc-signaling 服务
export PORT=${SIGNALING_PORT}
export HOST=0.0.0.0
export ASSETS=${ASSETS:-"/app/assets"}
export USE_TLS=${USE_TLS}
export TLS_CERT=/app/certs/server.crt
export TLS_KEY=/app/certs/server.key
export DEFAULT_SETTINGS=${DEFAULT_SETTINGS}
if [ -n "${CLOUDPHONE_DEVICE_SECRET:-}" ]; then
    export CLOUDPHONE_DEVICE_SECRET
fi

### 3.9.9：多网卡适配。PUBLIC_IPS 为逗号分隔的宿主局域网地址（net_mode.sh 写入），
### 每个都生成一组 TURN/STUN。浏览器会逐个尝试，落在同网段的那个必然可达 ——
### 相当于「自动选与客户端同网段」，但不需要服务端猜客户端在哪。
### PUBLIC_IPS 为空/未设时，行为与旧版完全一致（只用 PUBLIC_IP）。
_AE_IPS="${PUBLIC_IPS:-$PUBLIC_IP}"
_AE_ICE=""
_AE_OLDIFS="$IFS"; IFS=','
for _ae_ip in $_AE_IPS; do
    _ae_ip=$(printf '%s' "$_ae_ip" | tr -d ' \r\n')
    [ -z "$_ae_ip" ] && continue
    [ -n "$_AE_ICE" ] && _AE_ICE="${_AE_ICE},"
    _AE_ICE="${_AE_ICE}turn:${TURN_USER}:${TURN_PASSWORD}@${_ae_ip}:${EXTERNAL_TURN_PORT}?transport=udp"
    _AE_ICE="${_AE_ICE},turn:${TURN_USER}:${TURN_PASSWORD}@${_ae_ip}:${EXTERNAL_TURN_PORT}?transport=tcp"
    _AE_ICE="${_AE_ICE},stun:${_ae_ip}:${EXTERNAL_TURN_PORT}"
done
IFS="$_AE_OLDIFS"
[ -z "$_AE_ICE" ] && _AE_ICE="turn:${TURN_USER}:${TURN_PASSWORD}@${PUBLIC_IP}:${EXTERNAL_TURN_PORT}?transport=udp,stun:${PUBLIC_IP}:${EXTERNAL_TURN_PORT}"
export ICE_SERVERS="${_AE_ICE},turn:${TURN_USER}:${TURN_PASSWORD}@webrtc:${EXTERNAL_TURN_PORT}?transport=udp,turn:${TURN_USER}:${TURN_PASSWORD}@webrtc:${EXTERNAL_TURN_PORT}?transport=tcp,stun:webrtc:${EXTERNAL_TURN_PORT}"
echo "ICE 通告地址：${_AE_IPS}（共 $(printf '%s' "$_AE_IPS" | awk -F, '{print NF}') 个）"

if [ ! -e "${ASSETS}/agent" ]; then
    echo "assets/agent directory not found. Restoring built-in agent binaries..."
    mkdir -p "${ASSETS}"
    ln -s /app/agent_binaries "${ASSETS}/agent" 2>/dev/null || cp -r /app/agent_binaries "${ASSETS}/agent"
fi

INDEX_HTML="${ASSETS}/index.html"

### 3.9.9-r61：默认界面语言。
### 前端逻辑是 localStorage 的 cloudphone_locale 优先，其次 navigator.language（zh 开头才走
### 中文，否则 en-US）。英文系统的浏览器首次进来就是整片英文界面（实测 2026-11-20）。
### 这里在 SPA 脚本之前写一次默认值：只在用户从未选择过语言时生效，选过的尊重用户选择。
if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-locale-default" "$INDEX_HTML" 2>/dev/null; then
    sed -i 's|<head>|<head><script id="androidemu-locale-default">try{if(!localStorage.getItem("cloudphone_locale")){localStorage.setItem("cloudphone_locale","zh-CN")}}catch(e){}</script>|' "$INDEX_HTML" 2>/dev/null \
        && echo "已注入默认语言（中文，用户手动切换过的保持不变）" || true
fi

if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-device-detect" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-device-detect">
(function(){
  try {
    var ua = navigator.userAgent || "";
    var device = "pc";
    if (/Mobile|Android|iPhone|iPod|Windows Phone/i.test(ua)) {
      if (/iPad|Tablet|PlayBook|Silk|Android(?!.*Mobile)/i.test(ua)) {
        device = "tablet";
      } else {
        device = "phone";
      }
    } else if (/iPad|Tablet|PlayBook|Silk/i.test(ua)) {
      device = "tablet";
    }
    /* 图片信标上报，避免 HTTPS 页面的混合内容限制 */
    var img = new Image();
    img.src = "http://127.0.0.1:18443/?device=" + device + "&t=" + Date.now();
  } catch(e) {}
})();
</script>
INJECT_EOF
    echo "已注入设备检测 JS 到 ${INDEX_HTML}"
fi

### 3.9.9-r58：注入的 ICE 凭据必须与 coturn 实际口令一致。
###   实测 2026-11-20（重装后）：3.9.4 起 TURN 口令改为安装时随机生成（26 位），
###   但这段注入仍写死 cloudphone_secure_password + 端口 3478 —— 浏览器/桌面客户端
###   的 RTCPeerConnection 被强制换成这组错口令 → TURN 认证 401 → 中继不通，
###   表现就是「同网偶尔能看、跨网或电脑版握手失败」。这里改成运行时真实值。
_AE_TURN_PW_JS="$TURN_PASSWORD"
case "$_AE_TURN_PW_JS" in
    ''|*[!A-Za-z0-9_]*) _AE_TURN_PW_JS="cloudphone_secure_password" ;;
esac
_AE_TURN_USER_JS="${TURN_USER:-cloudphone_user}"
_AE_TURN_PORT_JS="${EXTERNAL_TURN_PORT:-3478}"
if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-ice-config" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << INJECT_EOF
<script id="androidemu-ice-config">
(function(){
  var host = window.location.hostname;
  var iceServers = [
    {urls: "turn:" + host + ":${_AE_TURN_PORT_JS}?transport=udp", username: "${_AE_TURN_USER_JS}", credential: "${_AE_TURN_PW_JS}"},
    {urls: "turn:" + host + ":${_AE_TURN_PORT_JS}?transport=tcp", username: "${_AE_TURN_USER_JS}", credential: "${_AE_TURN_PW_JS}"},
    {urls: "stun:" + host + ":${_AE_TURN_PORT_JS}"}
  ];
  var OrigPC = window.RTCPeerConnection || window.webkitRTCPeerConnection || window.mozRTCPeerConnection;
  if(OrigPC){
    window.RTCPeerConnection = function(config, constraints){
      config = config || {};
      config.iceServers = iceServers;
      var pc = new OrigPC(config, constraints);
      /* 3.9.9-r64：断线自愈。实测 2026-11-20 21:37：连接保持 2 分 23 秒后
         iceConnectionState 变 disconnected（浏览器切标签页/短时丢包都会触发），
         前端不会自己重连，用户只能手动点「重试」，感受就是「连不持久」。
         这里在状态停在 disconnected/failed 时调 restartIce() 重新收集候选，
         标准 API，不重建 PeerConnection、不打断已建立的媒体轨道。 */
      try {
        pc.addEventListener("iceconnectionstatechange", function(){
          var st = pc.iceConnectionState;
          if (st === "disconnected" || st === "failed") {
            setTimeout(function(){
              var s2 = pc.iceConnectionState;
              if (s2 === "disconnected" || s2 === "failed") {
                try { if (pc.restartIce) pc.restartIce(); } catch(e) {}
              }
            }, 5000);
          }
        });
      } catch(e) {}
      return pc;
    };
    window.RTCPeerConnection.prototype = OrigPC.prototype;
    console.log("[androidemu] ICE servers injected:", iceServers);
  }
})();
</script>
INJECT_EOF
    echo "已注入 ICE/TURN 配置 JS 到 ${INDEX_HTML}"
fi

if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-hide-wan-tip" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-hide-wan-tip">
(function(){
  var hiddenSet = {};
  function hideWanTip(){
    var els = document.querySelectorAll('body *');
    for(var i=0;i<els.length;i++){
      var el = els[i];
      if(el.children.length===0 && el.textContent && el.textContent.trim().indexOf('外网访问')===0){
        var p = el;
        for(var j=0;j<6 && p.parentElement;j++){
          p = p.parentElement;
          var s = getComputedStyle(p);
          if((s.position==='fixed'||s.position==='absolute') && p.textContent.indexOf('外网访问')!==-1){
            var key = p.textContent.substring(0,30);
            if(!hiddenSet[key]){
              hiddenSet[key] = true;
              /* 先显示3秒，再淡出自动关闭 */
              p.style.transition = 'opacity 0.5s ease';
              setTimeout(function(){
                p.style.opacity = '0';
                setTimeout(function(){ p.style.display='none'; }, 500);
              }, 3000);
            }
            break;
          }
        }
      }
    }
  }
  hideWanTip();
  if(window.MutationObserver){
    new MutationObserver(hideWanTip).observe(document.body,{childList:true,subtree:true});
  } else {
    setInterval(hideWanTip, 1000);
  }
})();
</script>
INJECT_EOF
    echo "已注入隐藏外网提示框 JS 到 ${INDEX_HTML}"
fi

if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-ui-parity" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-ui-parity">
(function(){
  try{
    var css = "@media(max-width:768px){body,html{overflow-x:hidden!important;-webkit-overflow-scrolling:touch!important;height:auto!important;min-height:100%!important;}"
      + "@media(max-width:768px){#app,#root,.app,.app-container,.layout,.main,.page,.content{min-height:100vh!important;height:auto!important;}}"
      + "@media(max-width:768px){img,video,canvas{max-width:100vw!important;}}"
      + "div[style*='position:fixed'][style*='bottom'],div[class*='bottom-panel'],div[class*='terminal-panel'],div[class*='tool-panel'],div[class*='drawer']{max-width:100vw!important;overflow-x:auto!important;overflow-y:hidden!important;}"
      + "div[class*='window'],div[class*='modal'],div[class*='dialog']{max-width:100vw!important;left:0!important;right:auto!important;}"
      + "button[class*='close'],button[aria-label*='close'],button[title*='关闭']{position:sticky!important;left:0!important;z-index:9999!important;}"
      + ".web-fullscreen .share-header,.web-fullscreen .conn-meta,.web-fullscreen .top-bar,.web-fullscreen .header{display:none!important;}"
      + ".web-fullscreen .share-main,.web-fullscreen .main{height:100vh!important;margin:0!important;padding:0!important;}"
      + ".web-fullscreen .share-page-container,.web-fullscreen .page-container{background:#000!important;margin:0!important;padding:0!important;}"
      + ".web-fullscreen .share-aside,.web-fullscreen .share-sidebar,.web-fullscreen .side-control,.web-fullscreen .control-bar,.web-fullscreen .action-bar,.web-fullscreen .tool-bar,.web-fullscreen .right-panel,.web-fullscreen .left-panel,.web-fullscreen .panel{display:none!important;}"
      + ".web-fullscreen .video-container,.web-fullscreen .screen-container,.web-fullscreen .player-container,.web-fullscreen .video-wrap,.web-fullscreen .screen-wrap,.web-fullscreen .player-wrap,.web-fullscreen .display-container{width:100vw!important;height:100vh!important;margin:0!important;padding:0!important;max-width:100vw!important;max-height:100vh!important;}"
      + ".web-fullscreen .share-content,.web-fullscreen .main-content,.web-fullscreen .content-wrap,.web-fullscreen .content{width:100vw!important;height:100vh!important;margin:0!important;padding:0!important;}"
      + ".web-fullscreen{margin:0!important;padding:0!important;overflow:hidden!important;background:#000!important;}"
      + "@media(min-width:768px){.web-fullscreen video,.web-fullscreen canvas,.web-fullscreen img{object-fit:contain!important;width:100%!important;height:100%!important;max-width:100vw!important;max-height:100vh!important;}}"
      + "@media(max-width:767px){.web-fullscreen video,.web-fullscreen canvas,.web-fullscreen img{object-fit:cover!important;width:100vw!important;height:100vh!important;}}"
      + ".gw-fs-active ._gw_hidden{display:none!important;}"
      + ".gw-fs-active body{margin:0!important;padding:0!important;overflow:hidden!important;}";
    var st = document.createElement("style");
    st.id = "androidemu-ui-parity-style";
    st.textContent = css;
    (document.head||document.documentElement).appendChild(st);
    var hidden=[];
    function isMedia(e){return e.tagName&&(e.tagName==="VIDEO"||e.tagName==="CANVAS"||e.tagName==="IMG");}
    function hasMedia(e){if(isMedia(e))return true;for(var i=0;i<e.children.length;i++){if(hasMedia(e.children[i]))return true;}return false;}
    function enterFs(){hidden=[];var all=document.querySelectorAll("body *");for(var i=0;i<all.length;i++){var el=all[i];var cs=getComputedStyle(el);if((cs.position==="fixed"||cs.position==="sticky")&&!hasMedia(el)){el.classList.add("_gw_hidden");hidden.push(el);}}document.documentElement.classList.add("gw-fs-active");}
    function exitFs(){for(var i=0;i<hidden.length;i++){hidden[i].classList.remove("_gw_hidden");}hidden=[];document.documentElement.classList.remove("gw-fs-active");}
    document.addEventListener("fullscreenchange",function(){if(document.fullscreenElement){enterFs();}else{exitFs();}});
    document.addEventListener("webkitfullscreenchange",function(){if(document.webkitFullscreenElement){enterFs();}else{exitFs();}});
  }catch(e){}
})();
</script>
INJECT_EOF
    echo "已注入 UI 一致性样式/全屏处理 JS 到 ${INDEX_HTML}"
fi

if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-no-paste" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-no-paste">
(function(){
  try{
    var css = "html,body{-webkit-touch-callout:none!important;}"
      + "*:not(input):not(textarea){-webkit-user-select:none!important;user-select:none!important;}"
      + "input,textarea{-webkit-user-select:text!important;user-select:text!important;-webkit-touch-callout:none!important;}";
    var st=document.createElement("style");
    st.id="androidemu-no-paste-style";
    st.textContent=css;
    (document.head||document.documentElement).appendChild(st);
    var isField=function(t){return t&&(t.tagName==="INPUT"||t.tagName==="TEXTAREA"||t.isContentEditable);};
    document.addEventListener("contextmenu",function(e){e.preventDefault();return false;},true);
    document.addEventListener("selectstart",function(e){if(isField(e.target))return;e.preventDefault();return false;},true);
    document.addEventListener("dblclick",function(e){if(isField(e.target))return;var s=window.getSelection&&window.getSelection();if(s)s.removeAllRanges();},true);
  }catch(e){}
})();
</script>
INJECT_EOF
    echo "已注入禁用粘贴气泡/右键菜单脚本到 ${INDEX_HTML}"
fi

### 3.9.9-r68：页面版本提示。
### 浏览器不会主动重载页面，用户开着旧标签页时，我们在 index.html 里改的注入（ICE 凭据、
### 断线自愈、默认语言）全都不会生效，表现就是「连接失败但看不出为什么」。
### 这里每 60 秒比对一次 /api/version 的 build_time，变了就在右下角提示刷新（不自动刷，
### 免得打断正在进行的操作）。纯提示，不改变任何业务行为。
if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-version-watch" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-version-watch">
(function(){
  var seen = null;
  function tip(msg){
    var d = document.getElementById("ae-ver-tip");
    if (!d) {
      d = document.createElement("div");
      d.id = "ae-ver-tip";
      d.style.cssText = "position:fixed;right:16px;bottom:16px;z-index:2147483647;background:#c0392b;color:#fff;padding:8px 12px;border-radius:6px;font:12px/1.5 system-ui,sans-serif;cursor:pointer;box-shadow:0 2px 8px rgba(0,0,0,.3)";
      document.body.appendChild(d);
    }
    d.textContent = msg;
    d.onclick = function(){ location.reload(); };
  }
  function check(){
    fetch("./api/version", {cache:"no-store"}).then(function(r){ return r.ok ? r.json() : null; }).then(function(j){
      if (!j) return;
      var b = j.build_time || "";
      if (!b) return;
      if (seen === null) { seen = b; return; }
      if (b !== seen) { tip("页面资源已更新，点此刷新"); }
    }).catch(function(){});
  }
  check();
  setInterval(check, 60000);
})();
</script>
INJECT_EOF
    echo "已注入页面版本提示（服务端更新后页面右下角会提示刷新）"
fi

### 3.9.9-r75（2026-11-23）：小白分步操作指引（纯前端提示，不改任何业务逻辑）。
### 背景：审核员反馈"以小白身份打开，一次都没跑通"，要"给个标准步骤：第一步点什么、
### 第二步点什么"。且最担心"点错地方引导就消失，回头怪我们"。
### 方案：左下角常驻三步面板（上一步/下一步/退出指引）。关键——
###   ① 只在面板内部三个按钮上绑点击，绝不监听 document 点击；
###   ② 点页面任何地方都不会关闭引导，只有醒目的红色「退出指引」能关；
###   ③ localStorage 记住退出状态，关一次以后不再出现。
### 幂等靠标记判断，不拦截、不遮挡正常连接操作。
if [ -f "$INDEX_HTML" ] && ! grep -q "androidemu-step-guide" "$INDEX_HTML" 2>/dev/null; then
    cat >> "$INDEX_HTML" << 'INJECT_EOF'
<script id="androidemu-step-guide">
(function(){
  var KEY = "androidemu_step_guide_seen";
  try { if (localStorage.getItem(KEY) === "1") return; } catch(e) {}

  var steps = [
    {t:"第 1 步 / 共 3 步 · 找到模拟器",
     b:"页面中间的<b>设备列表</b>里会自动出现一个设备，它就是模拟器，<b>不用手动创建</b>。列表空就等 10 秒刷新。"},
    {t:"第 2 步 / 共 3 步 · 连接",
     b:"<b>点那个设备卡片 → 点「连接」</b>。等 1～3 秒出画面，出来后鼠标键盘都能操作安卓。"},
    {t:"第 3 步 / 共 3 步 · 完成",
     b:"看到安卓桌面就是成功了。左下角「快速开始」是可选功能（连物理手机用），<b>用模拟器不用管它</b>。"}
  ];
  var idx = 0;

  function build(){
    if (document.getElementById("ae-step-guide")) return;
    if (!document.body) { setTimeout(build, 300); return; }
    var d = document.createElement("div");
    d.id = "ae-step-guide";
    d.style.cssText = "position:fixed;left:16px;bottom:16px;z-index:2147483646;width:300px;max-width:calc(100vw - 32px);background:rgba(16,20,28,.96);color:#e8edf5;border:1px solid rgba(120,160,220,.4);border-radius:10px;box-shadow:0 6px 24px rgba(0,0,0,.4);font:13px/1.6 system-ui,-apple-system,sans-serif;overflow:hidden;";
    d.innerHTML =
      '<div style="padding:10px 14px;background:rgba(47,111,237,.18);font-weight:600;font-size:13px;color:#8fc7ff;display:flex;align-items:center;justify-content:space-between">'
        + '<span id="ae-step-title"></span>'
        + '<span id="ae-step-num" style="font-weight:400;font-size:11px;color:#9fb4cc"></span>'
      + '</div>'
      + '<div id="ae-step-body" style="padding:12px 14px"></div>'
      + '<div style="padding:0 14px 12px;display:flex;gap:8px;align-items:center">'
        + '<button id="ae-step-prev" style="flex:0 0 auto;background:#33405a;color:#dbe6f5;border:0;border-radius:6px;padding:6px 12px;font-size:12px;cursor:pointer">上一步</button>'
        + '<button id="ae-step-next" style="flex:0 0 auto;background:#2f6fed;color:#fff;border:0;border-radius:6px;padding:6px 12px;font-size:12px;cursor:pointer">下一步</button>'
        + '<button id="ae-step-exit" style="margin-left:auto;background:transparent;color:#ff9b9b;border:1px solid rgba(255,155,155,.5);border-radius:6px;padding:6px 10px;font-size:12px;cursor:pointer">退出指引</button>'
      + '</div>'
      + '<div style="padding:0 14px 10px;font-size:11px;color:#8190a4">点页面其它地方不会关闭本指引，只有「退出指引」会关闭。</div>';
    document.body.appendChild(d);
    document.getElementById("ae-step-prev").onclick = function(e){ e.stopPropagation(); go(idx-1); };
    document.getElementById("ae-step-next").onclick = function(e){ e.stopPropagation(); if(idx<steps.length-1) go(idx+1); else close(); };
    document.getElementById("ae-step-exit").onclick = function(e){ e.stopPropagation(); close(); };
    d.onclick = function(e){ e.stopPropagation(); };
    go(0);
  }

  function go(i){
    idx = Math.max(0, Math.min(steps.length-1, i));
    var t = document.getElementById("ae-step-title");
    var b = document.getElementById("ae-step-body");
    var n = document.getElementById("ae-step-num");
    var prev = document.getElementById("ae-step-prev");
    var next = document.getElementById("ae-step-next");
    if(!t||!b||!n||!prev||!next) return;
    t.textContent = steps[idx].t;
    b.innerHTML = steps[idx].b;
    n.textContent = (idx+1) + " / " + steps.length;
    prev.style.visibility = idx===0 ? "hidden" : "visible";
    next.textContent = idx===steps.length-1 ? "完成" : "下一步";
  }

  function close(){
    try { localStorage.setItem(KEY, "1"); } catch(e) {}
    var d = document.getElementById("ae-step-guide");
    if (d && d.parentNode) d.parentNode.removeChild(d);
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", build);
  else build();
})();
</script>
INJECT_EOF
    echo "已注入小白分步操作指引（三步，红色退出按钮，点页面其它地方不关闭）"
fi

### 3.9.9-r67（2026-11-22）：前端 JS 补丁前移到容器启动阶段（B 方案，根治）。
### 背景：原 disable_update_popup.sh / fix_frontend_timeout.sh 在巡检中 sed 改
### assets/*.js 后立刻 docker restart webrtc —— 重装后首次巡检必然撞上一次，
### 直接掐断正在进行的投屏连接（实测 11-22 11:54 重装 → 12:00 巡检重启，
### 用户看到的"偶尔断一下"就是它）。现在容器启动时就把补丁做好，巡检脚本
### grep 到已补丁会直接退出，永不再重建/重启运行中的容器。
### 补丁字符串与巡检脚本严格一致（DEAD URL / 7e4），避免巡检误判为未补丁。
if [ -d "${ASSETS}/assets" ]; then
    _AE_ORIG='https://license.webrtc-phone.com/api/version/latest'
    _AE_DEAD='https://127.0.0.1:1/api/version/latest'
    for _AE_JS in "${ASSETS}"/assets/index-*.js; do
        [ -f "$_AE_JS" ] || continue
        if grep -q "$_AE_ORIG" "$_AE_JS" 2>/dev/null; then
            sed -i "s#${_AE_ORIG}#${_AE_DEAD}#g" "$_AE_JS" 2>/dev/null \
                && echo "已禁用版本检查弹窗（启动期）: $(basename "$_AE_JS")"
        fi
        if grep -q 'const w=1e4;' "$_AE_JS" 2>/dev/null; then
            sed -i 's/const w=1e4;/const w=7e4;/g' "$_AE_JS" 2>/dev/null \
                && echo "已将推流等待超时 10s→70s（启动期）: $(basename "$_AE_JS")"
        fi
    done
    unset _AE_ORIG _AE_DEAD _AE_JS
fi

# 6. 启动 webrtc-signaling 信令服务进程（降权到 appuser）
echo "Starting webrtc-signaling server (as appuser, env inherited from export)..."
nice -n -10 su appuser -c "/app/webrtc-signaling" &
SIGNALING_PID=$!

sleep 1
echo ""
echo "========================================================"
echo "          🎉 CloudPhone 容器服务已成功启动！"
echo "========================================================"
echo " TURN listening on 0.0.0.0:3478 (all interfaces)"
echo "========================================================"
echo ""

# 7. 定义信号捕获与优雅退出逻辑
cleanup_processes() {
    echo "Stopping all services gracefully..."
    kill -TERM "$COTURN_PID" "$SIGNALING_PID" 2>/dev/null || true
    wait "$COTURN_PID" 2>/dev/null || true
    wait "$SIGNALING_PID" 2>/dev/null || true
    echo "Services stopped successfully."
}

trap cleanup_processes SIGINT SIGTERM

# 8. 等待任一关键进程退出
wait -n

echo "One of the services terminated unexpectedly!"
cleanup_processes
exit 1
