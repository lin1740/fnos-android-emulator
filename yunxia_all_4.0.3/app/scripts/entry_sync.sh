#!/bin/bash
### entry_sync.sh — 飞牛统一网关入口自愈（2026-12-13 新增）
###
### 现象：应用装好后，飞牛桌面图标点开是一行 Not Found / 空页面，
###       但容器和画面服务都在跑，直连 18445 完全正常。
###
### 根因（NAS 实测确认）：
###   飞牛在安装收尾阶段按 app/ui/config 的 gatewayPrefix 写 entry 表，
###   官方文档要求前缀必须是 "/app/{appname}"（可加子路径）。本应用 appname 是
###   yunxia（反向域名，带点号），而对外入口用短前缀 /app/yunxia，
###   两者对不上 → 飞牛把 gateway_prefix / gateway_socket 两列都留空 →
###   门户 nginx 没有这个前缀的路由 → 打开就是 Not Found。
###   实测：手工把这两列补上（/app/yunxia + <app>/target/app.sock）后，
###        门户立刻能转发到 app.sock（我们的网关日志随即出现该请求），说明
###        运行时并不校验 appname，只有安装期的登记环节会判掉。
###
### 做法：安装/升级收尾后，以 postgres 身份把这两列补成正确值（幂等）。
###   ① 只在 entry 里已经有本应用这一行时才写，不凭空插行；
###   ② entry 行还没写出来就退避重试（最多 ~90 秒），避开安装收尾的竞态；
###   ③ 任何一步失败都只记日志，绝不阻断安装。
### 触发：install_callback / upgrade_callback 尾部各调一次。
set -u

### 飞牛的安装回调 PATH 常缺 /usr/sbin（runuser/su 在那里）。
case ":${PATH:-}:" in
    *:/usr/sbin:*) ;;
    *) export PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}:/usr/sbin:/sbin" ;;
esac

APP_NAME="yunxia"
GW_PREFIX="/app/yunxia"
GW_SOCK="/var/apps/${APP_NAME}/target/app.sock"

VAR_DIR="${TRIM_PKGVAR:-/var/apps/${APP_NAME}/var}"
mkdir -p "$VAR_DIR" 2>/dev/null || VAR_DIR=/tmp
LOG="$VAR_DIR/entry_sync.log"
log(){ echo "[$(date '+%F %T')] entry_sync: $*" >> "$LOG" 2>/dev/null; }

### psql 客户端不一定在 PATH 里（飞牛自带的是 postgres 包内的那份）。
PSQL="$(command -v psql 2>/dev/null || true)"
if [ -z "$PSQL" ]; then
    for c in /usr/bin/psql /usr/local/bin/psql /usr/lib/postgresql/*/bin/psql; do
        [ -x "$c" ] && { PSQL="$c"; break; }
    done
fi
if [ -z "$PSQL" ]; then
    log "未找到 psql 客户端，跳过入口自愈（不影响应用运行）"
    exit 0
fi

### 统一走一个带超时的查询封装：飞牛上没有 tty 时 su/runuser 会卡在口令提示，
### 必须用 timeout 兜住，绝不能让安装收尾的后台任务挂死。
_q(){ # $1=SQL，输出查询结果
    if [ "$(id -u)" = "0" ]; then
        timeout 8 sudo -n -u postgres -- "$PSQL" -d trim_sac -t -A -c "$1" 2>/dev/null && return 0
        timeout 8 runuser -u postgres -- "$PSQL" -d trim_sac -t -A -c "$1" 2>/dev/null && return 0
        return 1
    fi
    timeout 8 "$PSQL" -d trim_sac -t -A -c "$1" 2>/dev/null
}

SQL_SEL="select coalesce(gateway_prefix,'')||'|'||coalesce(gateway_socket,'') from entry where app_name='${APP_NAME}'"
SQL_UPD="update entry set gateway_prefix='${GW_PREFIX}', gateway_socket='${GW_SOCK}' where app_name='${APP_NAME}'"

i=0
while [ "$i" -lt 6 ]; do
    cur="$(_q "$SQL_SEL" | head -1 | tr -d '\r')"
    case "$cur" in
        "")
            # 没有这一行：说明应用中心还没把 entry 写出来，等下一轮
            log "entry 表暂无 ${APP_NAME} 记录（第 $((i+1)) 次），10 秒后重试"
            ;;
        "${GW_PREFIX}|${GW_SOCK}")
            log "入口已正确（${GW_PREFIX} -> ${GW_SOCK}），无需处理"
            exit 0
            ;;
        *)
            out="$(_q "$SQL_UPD" | tr -d '\r')"
            case "$out" in
                UPDATE\ 1*)
                    log "已补写入口：${GW_PREFIX} -> ${GW_SOCK}（原值 ${cur}）"
                    exit 0
                    ;;
                *)
                    log "补写入口失败（原值 ${cur}，返回 ${out}）"
                    ;;
            esac
            ;;
    esac
    sleep 10
    i=$((i + 1))
done

log "入口自愈未完成（重试 6 次）；如需手工处理：update entry set gateway_prefix='${GW_PREFIX}', gateway_socket='${GW_SOCK}' where app_name='${APP_NAME}'"
exit 0
