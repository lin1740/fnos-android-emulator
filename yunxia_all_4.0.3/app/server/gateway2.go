package main

// 请求处理 / WebSocket / 守护生命周期（对齐 gateway.py 行为）

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/net/websocket"
)

func bytesContains(b, sub []byte) bool { return bytes.Contains(b, sub) }

// ---------------------------------------------------------------- 读写工具

// readHeadLines 读取请求/响应头（含首行），最多 max 行
func readHeadLines(br *bufio.Reader, max int) ([]string, error) {
	var out []string
	for i := 0; i < max; i++ {
		line, err := br.ReadString('\n')
		if err != nil {
			if len(out) > 0 {
				return out, nil
			}
			return out, err
		}
		line = strings.TrimRight(line, "\r\n")
		if line == "" {
			break
		}
		out = append(out, line)
	}
	return out, nil
}

func headerMap(lines []string) map[string]string {
	m := map[string]string{}
	for _, h := range lines[1:] {
		i := strings.Index(h, ":")
		if i < 0 {
			continue
		}
		m[strings.ToLower(strings.TrimSpace(h[:i]))] = strings.TrimSpace(h[i+1:])
	}
	return m
}

var hopHeaders = map[string]bool{
	"connection": true, "keep-alive": true, "proxy-connection": true, "transfer-encoding": true,
}

// stripHop 去掉 hop-by-hop 与 x-trim-* 头，返回原始头行
func stripHop(lines []string) []string {
	out := []string{}
	for _, h := range lines {
		i := strings.Index(h, ":")
		if i < 0 {
			continue
		}
		k := strings.ToLower(strings.TrimSpace(h[:i]))
		if hopHeaders[k] || strings.HasPrefix(k, "x-trim-") {
			continue
		}
		out = append(out, h)
	}
	return out
}

func readChunked(br *bufio.Reader) []byte {
	var out bytes.Buffer
	for {
		line, err := br.ReadString('\n')
		if err != nil || strings.TrimSpace(line) == "" {
			if err != nil {
				break
			}
			continue
		}
		s := strings.TrimSpace(line)
		n, err := strconv.ParseInt(strings.Split(s, ";")[0], 16, 64)
		if err != nil {
			break
		}
		if n == 0 {
			br.ReadString('\n')
			break
		}
		io.CopyN(&out, br, n)
		br.Read(make([]byte, 2))
	}
	return out.Bytes()
}

func readCLBytes(br *bufio.Reader, cl int64) []byte {
	if cl <= 0 {
		return nil
	}
	buf := make([]byte, cl)
	io.ReadFull(br, buf)
	return buf
}

func sendErr(conn net.Conn, code int, text string) {
	body := []byte(text + "\n")
	reason := httpReason(code)
	hdr := fmt.Sprintf("HTTP/1.1 %d %s\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n",
		code, reason, len(body))
	conn.Write(append([]byte(hdr), body...))
}

// sendUpstreamJSON：上游暂时不可用时给 API/静态资源的结构化响应。
// 3.9.7：不再把 "Bad Gateway: xxx" 当纯文本抛给前端 —— 前端会把这串文本
// 弹成全局错误提示（群友实测）。改成 JSON，前端可自行判断是否重试。
// 状态码仍为 502，不改变任何前端已有的错误处理分支。
func sendUpstreamJSON(conn net.Conn, detail string) {
	b := []byte(`{"error":"upstream_not_ready","detail":"` + detail + `"}`)
	hdr := fmt.Sprintf("HTTP/1.1 502 Bad Gateway\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n", len(b))
	conn.Write(append([]byte(hdr), b...))
}

func httpReason(code int) string {
	switch code {
	case 400:
		return "Bad Request"
	case 404:
		return "Not Found"
	case 502:
		return "Bad Gateway"
	case 503:
		return "Service Unavailable"
	}
	return "Error"
}

// ---------------------------------------------------------------- 会话注入头

var corsLines = []string{
	"Access-Control-Allow-Origin: *",
	"Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS, PATCH",
	"Access-Control-Allow-Headers: Authorization, Content-Type, X-Requested-With",
}

// ---------------------------------------------------------------- WebSocket

// 升级响应和首个视频帧可能在一次 Read 内到达。两端均继续使用原 reader。
// 客户端输入独立转发；只有服务端帧之间才允许插入保活，不能把 ping 写入视频载荷。
func relayWSFrames(dst io.Writer, src *bufio.Reader, writeMu *sync.Mutex) error {
	var head [10]byte
	buf := make([]byte, 32*1024)
	for {
		if _, err := io.ReadFull(src, head[:2]); err != nil {
			return err
		}
		if head[1]&128 != 0 {
			return fmt.Errorf("上游 WebSocket 帧不应带掩码")
		}
		size, n := int64(head[1]), 2
		switch size {
		case 126:
			if _, err := io.ReadFull(src, head[2:4]); err != nil {
				return err
			}
			size, n = int64(binary.BigEndian.Uint16(head[2:4])), 4
		case 127:
			if _, err := io.ReadFull(src, head[2:10]); err != nil {
				return err
			}
			size, n = int64(binary.BigEndian.Uint64(head[2:10])), 10
		}
		if size < 0 {
			return fmt.Errorf("无效帧长度")
		}
		writeMu.Lock()
		_, err := dst.Write(head[:n])
		if err == nil && size > 0 {
			var written int64
			written, err = io.CopyBuffer(dst, io.LimitReader(src, size), buf)
			if written != size && err == nil {
				err = io.ErrUnexpectedEOF
			}
		}
		writeMu.Unlock()
		if err != nil {
			return err
		}
	}
}

func handleWS(conn net.Conn, br *bufio.Reader, method, path string, reqLines []string) {
	u, err := dialUpstream()
	if err != nil {
		// 3.9.7：先重试一次（上游容器可能正在起来），仍失败再给结构化响应
		u, err = dialUpstream()
		if err != nil {
			sendUpstreamJSON(conn, "signaling_unreachable")
			conn.Close()
			return
		}
	}
	bare := strings.SplitN(path, "?", 2)[0]
	logf("WS 升级: %s", bare)
	tok := ensureSession()
	wsPath := path
	if tok != "" {
		wsPath = subToken(path, tok)
	}
	out := []string{fmt.Sprintf("%s %s HTTP/1.1", method, wsPath)}
	for _, h := range reqLines[1:] {
		i := strings.Index(h, ":")
		if i < 0 {
			continue
		}
		k := strings.ToLower(strings.TrimSpace(h[:i]))
		if strings.HasPrefix(k, "x-trim-") || k == "keep-alive" || k == "proxy-connection" || k == "transfer-encoding" {
			continue
		}
		out = append(out, h)
	}
	u.Write([]byte(strings.Join(out, "\r\n") + "\r\n\r\n"))
	ubr := bufio.NewReader(u)
	code, respLines, rerr := readRespHead(ubr)
	if code != 101 && tok != "" && strings.HasPrefix(strings.Split(path, "?")[0], "/connect_client") {
		logf("WS 被拒（上游 %d），改用服务端会话重试：%s", code, bare)
		u.Close()
		clearSession()
		if u2, e2 := dialUpstream(); e2 == nil {
			u = u2
			ubr = bufio.NewReader(u)
			tok2 := ensureSession()
			np := path
			if tok2 != "" {
				np = subToken(path, tok2)
			}
			hdrs := []string{fmt.Sprintf("%s %s HTTP/1.1", method, np)}
			for _, h := range reqLines[1:] {
				i := strings.Index(h, ":")
				if i < 0 {
					continue
				}
				k := strings.ToLower(strings.TrimSpace(h[:i]))
				if strings.HasPrefix(k, "x-trim-") || k == "keep-alive" || k == "proxy-connection" || k == "transfer-encoding" {
					continue
				}
				hdrs = append(hdrs, h)
			}
			u.Write([]byte(strings.Join(hdrs, "\r\n") + "\r\n\r\n"))
			code, respLines, rerr = readRespHead(ubr)
		} else {
			logf("WS 重试异常：%v", e2)
			respLines = nil
			code = 0
		}
		logf("WS 重试结果：上游 %d", code)
	}
	_ = rerr
	if len(respLines) > 0 {
		conn.Write([]byte(strings.Join(respLines, "\r\n") + "\r\n\r\n"))
	}
	if code != 101 {
		logf("WS 未升级（上游 %d）：%s", code, bare)
		u.Close()
		conn.Close()
		return
	}
	t0 := time.Now()
	var writeMu sync.Mutex
	done := make(chan struct{})
	var endOnce sync.Once
	finish := func() {
		endOnce.Do(func() {
			close(done)
			// 3.9.9：以前两个方向都不关连接，WS 结束后客户端侧一直停在 CLOSE_WAIT，
			// 长时间使用会累积到耗尽网关的文件描述符，Accept 随之反复失败。
			conn.Close()
			u.Close()
		})
	}
	if WS_PING > 0 {
		go func() {
			t := time.NewTicker(time.Duration(WS_PING) * time.Second)
			defer t.Stop()
			for {
				select {
				case <-done:
					return
				case <-t.C:
					if writeMu.TryLock() {
						_, err := conn.Write([]byte{0x89, 0})
						writeMu.Unlock()
						if err != nil {
							finish()
							return
						}
					}
				}
			}
		}()
	}
	go func() {
		_, _ = io.Copy(u, br)
		finish()
	}()
	_ = relayWSFrames(conn, ubr, &writeMu)
	finish()
	logf("WS 结束: %s（持续 %.1f 秒）", bare, time.Since(t0).Seconds())
}

// ---------------------------------------------------------------- 附加接口

func outOf(cmd *exec.Cmd) (string, int) {
	b, err := cmd.Output()
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			return string(b), ee.ExitCode()
		}
		return string(b), -1
	}
	return string(b), 0
}

func checkTCPPort(port int) bool {
	c, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", port), 2*time.Second)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

func checkUDPPort(port int) bool {
	out, code := outOf(exec.Command(bin("ss"), "-lun"))
	if code != 0 {
		return false
	}
	return strings.Contains(out, fmt.Sprintf(":%d ", port)) || strings.Contains(out, fmt.Sprintf(":%d\n", port))
}

func dockerContainers() map[string]string {
	out, code := outOf(exec.Command(bin("docker"), "ps", "-a", "--filter", "name=yunxia", "--format", "{{.Names}}|{{.Status}}"))
	m := map[string]string{}
	if code != 0 {
		return m
	}
	for _, line := range strings.Split(strings.TrimSpace(out), "\n") {
		if i := strings.Index(line, "|"); i > 0 {
			m[line[:i]] = line[i+1:]
		}
	}
	return m
}

// dockerOK 判断「网关这一侧到底能不能用 docker」。
// 与 dockerContainers() 的区别：容器数为 0 有两种完全不同的原因 ——
//
//	① 真的还没建容器（首次安装拉镜像中）→ 该提示「正在安装中」；
//	② 网关进程拿不到 docker 命令/守护（PATH 缺 /usr/bin、docker 未起）→ 提示「正在安装中」
//	   会误导用户白等，必须单独区分。（3.9.9 实测：容器在跑却一直显示安装中即此因）
func dockerOK() bool {
	dockerChkMu.Lock()
	defer dockerChkMu.Unlock()
	if time.Since(dockerChkAt) < 5*time.Second {
		return dockerChkVal
	}
	out, code := outOf(exec.Command(bin("docker"), "version", "--format", "{{.Server.Version}}"))
	dockerChkVal = code == 0 && strings.TrimSpace(out) != ""
	dockerChkAt = time.Now()
	return dockerChkVal
}

var (
	dockerChkMu  sync.Mutex
	dockerChkAt  time.Time
	dockerChkVal bool
)

// 【2026-12-18】画面服务自愈。
// 现场（群友截图）：网关活着、容器 Up 38 分钟、AOSP boot 完成，但 18445 没人应答，
// 页面只剩一张「画面服务未响应」的红脸 + 一句「请刷新页面或停用后重新启用」。
// 以前要用户自己点「重启投屏服务」，实际没人会点，只会到群里问。
// 这里在渲染状态页前主动补一刀：先探 18445，确实没人监听才拉起守护；
// 45 秒内只做一次，避免用户疯狂刷新把重启打成风暴。
var (
	autoRepairMu   sync.Mutex
	autoRepairLast time.Time
)

func upstreamReachable() bool {
	c, err := net.DialTimeout("tcp", fmt.Sprintf("%s:%d", UPSTREAM_HOST, UPSTREAM_PORT), 800*time.Millisecond)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// fncastServiceAlive 判断内置投屏进程是否存在。
// 状态页用它区分「还没起来（安装/重启后首次打开）」和「起来后挂了」：
// 前者是正常启动过程，应该显示中性的「正在启动」，不该甩红脸吓用户。
func fncastServiceAlive() bool {
	out, err := exec.Command(bin("pgrep"), "-f", "server/fncast_").Output()
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok && ee.ExitCode() == 127 {
			return true // 没有 pgrep 时不要误判成「没启动」
		}
		return false
	}
	return strings.TrimSpace(string(out)) != ""
}

// daemonRunUptime 返回投屏守护（fncast_daemon.sh __run）已运行的秒数；
// 没在跑或读不到时返回 -1。
func daemonRunUptime() int {
	out, err := exec.Command(bin("pgrep"), "-f", "fncast_daemon.sh __run").Output()
	if err != nil {
		return -1
	}
	for _, f := range strings.Fields(string(out)) {
		if _, e := strconv.Atoi(f); e != nil {
			continue
		}
		o2, err := exec.Command(bin("ps"), "-o", "etimes=", "-p", f).Output()
		if err != nil {
			continue
		}
		if n, e := strconv.Atoi(strings.TrimSpace(string(o2))); e == nil {
			return n
		}
	}
	return -1
}

func autoRepairUpstream() {
	autoRepairMu.Lock()
	// 【2026-12-19 修】冷却 45s → 90s：重启后要给守护完整的一轮启动时间，
	// 状态页只要还有自动刷新，45 秒一轮会不断把重启打在启动过程里。
	if time.Since(autoRepairLast) < 90*time.Second {
		autoRepairMu.Unlock()
		return
	}
	autoRepairLast = time.Now()
	autoRepairMu.Unlock()
	// 只有端口真没人监听才动手；瞬时 EOF/半开连接不重启，免得打断正在恢复的会话。
	if upstreamReachable() {
		return
	}
	go func() {
		run := func(args string) {
			exec.Command(bin("bash"), "-c",
				"TRIM_PKGVAR='"+VAR_DIR+"' TRIM_APPDEST='"+APP_DEST+"' TRIM_PKGDEST='"+APP_DEST+
					"' bash '"+APP_DEST+"/scripts/fncast_daemon.sh' "+args).Run()
		}
		logf("画面服务自愈：%s:%d 无应答 → 先拉起投屏守护", UPSTREAM_HOST, UPSTREAM_PORT)
		run("start")
		for i := 0; i < 10; i++ {
			time.Sleep(time.Second)
			if upstreamReachable() {
				logf("画面服务自愈：已恢复（%ds）", i+1)
				return
			}
		}
		// 【2026-12-19 修】do_run 启动阶段要先做 adb 授权自愈、硬件编码探测、scrcpy 就绪
		// 等待（最长约 90 秒），这期间 18445 必然没人监听。以前固定 6 秒看不到端口就
		// restart，恰好把正在初始化的守护连同启动过程一起掐断；页面自动刷新再触发下一轮
		// → 永远停在「投屏服务正在启动 / 画面服务无响应」。守护还年轻就只等不重启。
		if up := daemonRunUptime(); up >= 0 && up < 100 {
			logf("画面服务自愈：投屏守护已运行 %ds，仍在初始化，本轮不重启", up)
			return
		}
		logf("画面服务自愈：10 秒内仍未恢复 → 重启投屏守护")
		run("restart")
	}()
}

func statusPageHTML(errMsg string) []byte {
	containers := dockerContainers()
	boot := false
	if st, ok := containers["yunxia-redroid"]; ok && strings.Contains(st, "Up") {
		out, code := outOf(exec.Command(bin("docker"), "exec", "yunxia-redroid", "getprop", "sys.boot_completed"))
		boot = code == 0 && strings.TrimSpace(out) == "1"
	}
	var stage, title, desc string
	switch {
	case len(containers) == 0 && !dockerOK():
		stage, title, desc = "docker_unavailable", "暂时读不到容器状态", "网关暂时无法访问 Docker 服务。请点下方「刷新」重试；若一直这样，请在应用中心「停用」后再「启用」。"
	case len(containers) == 0:
		stage, title, desc = "installing", "正在安装中", "应用正在后台拉取 redroid 镜像（约 2GB）并启动容器，请耐心等待 1-5 分钟后刷新页面。"
	case containers["yunxia-redroid"] == "":
		stage, title, desc = "no_container", "redroid 容器未创建", "redroid 容器尚未创建，可能安装未完成或被手动删除。请尝试在应用中心停用后重新启用。"
	case strings.Contains(containers["yunxia-redroid"], "Exited"):
		stage, title, desc = "container_exited", "redroid 容器已停止", "redroid 容器已退出，系统会在 1 分钟内自动重新拉起。页面会自己刷新，不用手动点任何按钮。"
	case !boot:
		stage, title, desc = "booting", "AOSP 系统正在启动", "容器已运行，但 AOSP 系统尚未完成启动。首次启动可能需要 1-3 分钟，请刷新页面重试。"
	default:
		if fncastServiceAlive() {
			stage, title, desc = "upstream_down", "画面服务未响应", "AOSP 系统已启动，但内置投屏服务暂时无响应，正在自动重启，约 10 秒后本页会自动刷新。"
		} else {
			stage, title, desc = "starting_service", "投屏服务正在启动", "正在拉起内置投屏服务，页面会自动刷新，通常 10 秒内进入登录页。"
		}
	}
	if stage == "upstream_down" || stage == "starting_service" {
		autoRepairUpstream()
	}
	rows := ""
	for name, st := range containers {
		rows += "<tr><td>" + name + "</td><td>" + st + "</td></tr>"
	}
	if rows == "" {
		if dockerOK() {
			rows = "<tr><td colspan='2'>暂无容器（首次安装正在拉取镜像）</td></tr>"
		} else {
			rows = "<tr><td colspan='2'>未能读取容器列表（Docker 服务暂不可用）</td></tr>"
		}
	}
	errHtml := ""
	if errMsg != "" {
		// 3.9.5：安装/启动阶段不把原始技术错误（如 dial tcp 127.0.0.1:8443:
		// connection refused）直接抛给用户 —— 那只是「容器还没起来」的正常中间
		// 状态，红色技术报错会让用户误以为安装失败、产生大量无效反馈。
		switch stage {
		case "installing", "no_container", "booting", "docker_unavailable":
			errHtml = "<div class='notice'>提示：AOSP 系统正在准备中，页面会自动刷新。" +
				"首次安装需要拉取约 2GB 系统镜像，通常 1-5 分钟，无需任何操作。</div>"
		case "upstream_down":
			// 3.9.9：容器在跑、AOSP 也起来了，只是投屏端口没应答。原来这里把裸错误
			// （实测用户看到的就是一行「EOF」）用红框甩出来，既看不懂也不知道做什么。
			// 改为可操作提示，技术细节缩到小字里备查。
			errHtml = "<div class='notice'>投屏服务暂时没有应答。常见原因：刚刚重启、服务还在初始化；" +
				"或投屏进程卡住。已自动尝试拉起，可先等 10 秒（页面会自动刷新），仍不恢复就点下方「重启投屏服务」。</div>" +
				"<p style='font-size:12px;color:#999;margin:6px 0'>技术信息：" + htmlEscape(errMsg) + "</p>"
		case "starting_service":
			errHtml = "<div class='notice'>首次打开、更新或重启设备后需要几秒钟把投屏服务拉起来，" +
				"页面会自动刷新，无需操作。若超过 1 分钟仍停在这里，点下方「重启投屏服务」。</div>"
		default:
			errHtml = "<div class='error'>" + htmlEscape(errMsg) + "</div>"
		}
	}
	// 上游地址直接摆出来：端口被自定义过、或与 compose 映射不一致时，
	// 用户/维护者一眼就能看出网关连的是哪个端口，不用猜。
	upstream := fmt.Sprintf("%s:%d（配置 %s）", UPSTREAM_HOST, UPSTREAM_PORT, protoName(USE_TLS))
	// 异常阶段自动刷新，省掉「刷新页面」这一步；正常进面板后不再刷（不能打断会话）。
	auto := "0"
	switch stage {
	case "installing", "no_container", "booting", "docker_unavailable", "upstream_down", "starting_service":
		auto = "1"
	}
	html := strings.NewReplacer(
		"{{STAGE}}", stage, "{{TITLE}}", title, "{{DESC}}", desc,
		"{{ERR}}", errHtml, "{{ROWS}}", rows,
		"{{UPSTREAM}}", upstream, "{{AUTO}}", auto).Replace(statusTemplate)
	return []byte(html)
}

// htmlEscape 只处理状态页会用到的几个字符，避免技术信息里的尖括号破坏结构。
func htmlEscape(s string) string {
	return strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;").Replace(s)
}

// upstreamWebOK：投屏端口是否真的有服务在应答。
// 「容器 Up + surfaceflinger 在跑」不等于 8443 能应答 —— 实测出现过健康状态显示
// 「运行正常」、页面同时报「画面服务未响应 + EOF」，用户完全无从下手。
// 判定口径：TLS 握手成功，或明文请求拿到合法 HTTP 响应（复用协议探测的结果）。
var (
	webOKMu  sync.Mutex
	webOKAt  time.Time
	webOKVal bool
)

func upstreamWebOK() bool {
	webOKMu.Lock()
	defer webOKMu.Unlock()
	if time.Since(webOKAt) < 5*time.Second {
		return webOKVal
	}
	v := probeUpstreamTLS()
	webOKVal = v == 1 || v == 0
	webOKAt = time.Now()
	return webOKVal
}

func checkContainerHealth() map[string]interface{} {
	h := map[string]interface{}{
		"status": "unknown", "boot_completed": false, "uptime_seconds": 0,
		"oom_killed": false, "surfaceflinger_running": false,
		"agent_running": false, "detail": "",
	}
	out, code := outOf(exec.Command(bin("docker"), "ps", "--filter", "name=yunxia-redroid", "--format", "{{.Status}}|{{.RunningFor}}"))
	if code != 0 || strings.TrimSpace(out) == "" {
		// 3.9.9：区分「容器确实没起来」与「网关这一侧读不到 docker」。
		// 后者若报「redroid 容器未运行」，用户会以为容器挂了，实际容器跑得好好的。
		if !dockerOK() {
			h["status"] = "unknown"
			h["detail"] = "网关暂时无法访问 Docker 服务，容器状态未知"
			return h
		}
		h["status"] = "not_running"
		h["detail"] = "redroid 容器未运行"
		return h
	}
	line := strings.TrimSpace(out)
	if i := strings.Index(line, "|"); i > 0 {
		h["container_status"] = line[:i]
	} else {
		h["container_status"] = line
	}
	out, code = outOf(exec.Command(bin("docker"), "exec", "yunxia-redroid", "getprop", "sys.boot_completed"))
	bootCompleted := code == 0 && strings.TrimSpace(out) == "1"
	h["boot_completed"] = bootCompleted
	out, code = outOf(exec.Command(bin("docker"), "inspect", "-f", "{{.State.StartedAt}}", "yunxia-redroid"))
	uptime := int64(0)
	if code == 0 {
		if t, err := time.Parse(time.RFC3339, strings.TrimSpace(out)); err == nil {
			uptime = int64(time.Since(t).Seconds())
		}
	}
	h["uptime_seconds"] = uptime
	out, code = outOf(exec.Command(bin("docker"), "inspect", "-f", "{{.State.OOMKilled}}", "yunxia-redroid"))
	oom := code == 0 && strings.TrimSpace(out) == "true"
	h["oom_killed"] = oom
	out, code = outOf(exec.Command(bin("docker"), "exec", "yunxia-redroid", "ps", "-A"))
	sf := false
	agent := false
	if code == 0 {
		sf = strings.Contains(out, "surfaceflinger")
		low := strings.ToLower(out)
		agent = strings.Contains(low, "agent") || strings.Contains(low, "scrcpy")
	}
	h["surfaceflinger_running"] = sf
	h["agent_running"] = agent
	// 3.9.9：投屏端口真实探活。只在 AOSP 已启动时做，避免启动阶段白等两次 3 秒超时。
	webOK := false
	if bootCompleted {
		webOK = upstreamWebOK()
	}
	h["web_ok"] = webOK
	switch {
	case oom:
		h["status"] = "oom_killed"
		h["detail"] = "容器因内存不足被系统杀死（OOM），请增加可用内存或关闭其他应用"
	case !bootCompleted && uptime > 300:
		h["status"] = "boot_timeout"
		h["detail"] = "AOSP 系统启动超过5分钟仍未完成，可能是binder/GPU/内存问题"
	case bootCompleted && !sf:
		h["status"] = "surfaceflinger_dead"
		h["detail"] = "AOSP 已启动但surfaceflinger未运行，画面服务异常"
	case bootCompleted && !webOK:
		h["status"] = "webrtc_down"
		h["detail"] = fmt.Sprintf("AOSP 已启动，但投屏端口 %d 没有应答（投屏容器可能在重启或已卡住）", UPSTREAM_PORT)
	case bootCompleted:
		h["status"] = "healthy"
		h["detail"] = "AOSP 系统运行正常"
	default:
		h["status"] = "booting"
		h["detail"] = "AOSP 系统正在启动中"
	}
	return h
}

func apiStatus() []byte {
	containers := dockerContainers()
	boot := false
	if _, ok := containers["yunxia-redroid"]; ok {
		out, code := outOf(exec.Command(bin("docker"), "exec", "yunxia-redroid", "getprop", "sys.boot_completed"))
		boot = code == 0 && strings.TrimSpace(out) == "1"
	}
	ports := map[string]interface{}{
		fmt.Sprintf("%d_tcp", UPSTREAM_PORT): map[string]interface{}{"name": "Web界面/信令", "listening": checkTCPPort(UPSTREAM_PORT)},
		fmt.Sprintf("%d_tcp", TURN_PORT):     map[string]interface{}{"name": "TURN中继(TCP)", "listening": checkTCPPort(TURN_PORT)},
		fmt.Sprintf("%d_udp", TURN_PORT):     map[string]interface{}{"name": "TURN中继(UDP)", "listening": checkUDPPort(TURN_PORT)},
		fmt.Sprintf("%d_tcp", ADB_PORT):      map[string]interface{}{"name": "ADB调试", "listening": checkTCPPort(ADB_PORT)},
	}
	health := checkContainerHealth()
	b, _ := json.Marshal(map[string]interface{}{
		"containers": containers, "boot_completed": boot,
		"version": VERSION, "prefix": PREFIX, "ports": ports, "health": health,
	})
	return b
}

func apiHealthFix(action string) []byte {
	result := map[string]interface{}{"ok": false, "action": action, "message": ""}
	setMsg := func(ok bool, msg string) {
		result["ok"] = ok
		result["message"] = msg
	}
	switch action {
	case "restart_container":
		cmd := exec.Command(bin("docker"), "restart", "yunxia-redroid")
		err := cmd.Run()
		if err == nil {
			setMsg(true, "容器重启命令已发送，等待1-2分钟后刷新页面")
		} else {
			setMsg(false, err.Error())
		}
	case "fix_gpu":
		// 不假定节点永远是 renderD128/card0；逐个处理实际挂进容器的 DRM 节点。
		exec.Command(bin("docker"), "exec", "-u", "0", "yunxia-redroid", "sh", "-c", "for n in /dev/dri/renderD* /dev/dri/card*; do [ -e \"$n\" ] && chmod 0666 \"$n\"; done").Run()
		exec.Command(bin("docker"), "exec", "-u", "0", "yunxia-redroid", "setprop", "ctl.restart", "surfaceflinger").Run()
		setMsg(true, "GPU修复已执行（/dev/dri放权 + 重启surfaceflinger），等待30秒后刷新页面")
	case "restart_surfaceflinger":
		err := exec.Command(bin("docker"), "exec", "-u", "0", "yunxia-redroid", "setprop", "ctl.restart", "surfaceflinger").Run()
		if err == nil {
			setMsg(true, "surfaceflinger重启命令已发送")
		} else {
			setMsg(false, err.Error())
		}
	case "restart_webrtc":
		// 3.9.9：画面服务已改为宿主机内置投屏进程（fncast_daemon.sh），不再是容器。
		// 这里重启该进程；端口无应答时用户点「重启投屏服务」即可，无需等看护。
		err := exec.Command(bin("bash"), "-c",
			"TRIM_PKGVAR='"+VAR_DIR+"' TRIM_APPDEST='"+APP_DEST+"' TRIM_PKGDEST='"+APP_DEST+
				"' bash '"+APP_DEST+"/scripts/fncast_daemon.sh' restart").Run()
		if err == nil {
			setMsg(true, "投屏服务正在重启，约 5 秒后请刷新页面")
		} else {
			setMsg(false, err.Error())
		}
	default:
		result["message"] = "未知操作，支持: restart_container, restart_webrtc, fix_gpu, restart_surfaceflinger"
	}
	b, _ := json.Marshal(result)
	return b
}

// handleWebSocketAudio 在独立连接上推送 Opus 包（每帧一个完整包，20ms）。
// 2026-12-07：局域网直连走 WebSocket 时也有声音 —— 视频走 /stream.h264，
// 音频走 /stream.audio，前端用 WebCodecs AudioDecoder + AudioContext 播放。
// 以前音频只在 WebRTC 音轨上，WS 通道天生静音，用户只能为了声音去开 WebRTC。
func handleWebSocketAudio(ws *websocket.Conn) {
	ws.PayloadType = websocket.BinaryFrame
	// 2026-12-07：帧首字节标明编码，前端按需选路。
	//   0x01 + Opus 包        —— 浏览器有 WebCodecs AudioDecoder（Chrome / Edge）
	//   0x02 + s16le 裸 PCM   —— 没有 WebCodecs（Firefox）时用 AudioContext 直接播
	// 选哪条由前端通过 ?fmt=pcm 指定；默认 Opus，保持旧行为。
	mode := ""
	if r := ws.Request(); r != nil {
		mode = r.URL.Query().Get("fmt")
	}
	if mode == "pcm" {
		sub := subscribePCM()
		defer unsubscribePCM(sub)
		for {
			select {
			case pkt := <-sub.ch:
				msg := make([]byte, 1+len(pkt))
				msg[0] = 0x02
				copy(msg[1:], pkt)
				if err := websocket.Message.Send(ws, msg); err != nil {
					return
				}
			case <-sub.done:
				return
			}
		}
	}
	sub := subscribeOpus()
	defer unsubscribeOpus(sub)
	for {
		select {
		case pkt := <-sub.ch:
			msg := make([]byte, 1+len(pkt))
			msg[0] = 0x01
			copy(msg[1:], pkt)
			if err := websocket.Message.Send(ws, msg); err != nil {
				return
			}
		case <-sub.done:
			return
		}
	}
}

// handleWebSocketH264 发送低开销 H.264 Annex-B 裸帧。
// 二进制消息格式：1 字节 flags（bit0=关键帧）+ 8 字节大端 PTS(us) + H.264 数据。
//
// 2026-12-06：canControl 为真时同时在同一条连接上收控制指令（文本帧 JSON）。
// 以前这个通道只发帧不收控制，浏览器只能逐条 POST /api/control，
// 每个 pointermove 一次 HTTP、串行排队，几十条压上来就是「手已松开、画面还在追」。
func handleWebSocketH264(ws *websocket.Conn, canControl bool) {
	ws.PayloadType = websocket.BinaryFrame
	ch := addWSVideoViewer()
	defer removeWSVideoViewer(ch)
	closed := make(chan struct{})
	go func() {
		defer close(closed)
		readWSControl(ws, canControl)
	}()
	for {
		var frame wsVideoFrame
		select {
		case <-closed:
			return
		case frame = <-ch:
		}
		msg := make([]byte, 9+len(frame.data))
		if frame.keyframe {
			msg[0] = 1
		}
		binary.BigEndian.PutUint64(msg[1:9], frame.ptsUs)
		copy(msg[9:], frame.data)
		_ = ws.SetWriteDeadline(time.Now().Add(5 * time.Second))
		if err := websocket.Message.Send(ws, msg); err != nil {
			return
		}
		wsSentFrames.Add(1)
		if n := wsSentFrames.Load(); n == 1 || n%300 == 0 {
			log.Printf("WS 视频已写出第 %d 帧（本连接累计，关键帧=%t）", n, frame.keyframe)
		}
	}
}

// readWSControl 从 WebSocket 读取控制指令，交给与 HTTP/DataChannel 同一套
// 白名单解析和串行队列（handleControl）。连接断开即返回。
func readWSControl(ws *websocket.Conn, canControl bool) {
	target := ws.Request().URL.Query().Get("target")
	for {
		var data []byte
		if err := websocket.Message.Receive(ws, &data); err != nil {
			return
		}
		if !canControl || len(data) == 0 || len(data) > 384*1024 {
			continue
		}
		if target != "" && activeTarget() != target {
			return
		}
		handleControl(data)
	}
}

// syncUpstreamPortFromDocker 以投屏容器的实际端口映射为准修正上游端口。
//
// 背景（实测 2026-11-13，群友机器）：画面服务映射为「宿主 8440 → 容器 8443」，而
// ports.conf 里仍写着 8443；宿主 8443 上是飞牛自己的 Web 桌面 —— 网关按配置连 8443
// 就连到飞牛桌面去了：TLS 握手成功，但 HTTP 层被拒/断开，最终表现为「画面服务未响应
// + EOF」。用户点容器上的 8443 链接会直接跳到飞牛桌面，正好印证端口被别的服务占着。
//
// 处理：只要容器在跑，就以 docker 的实际映射为准；读不到映射（容器没起）才用配置值。
func syncUpstreamPortFromDocker() {
	out, code := outOf(exec.Command(bin("docker"), "port", "yunxia-webrtc", "8443"))
	if code != 0 || strings.TrimSpace(out) == "" {
		return
	}
	best := 0
	for _, line := range strings.Split(strings.TrimSpace(out), "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		i := strings.LastIndex(line, ":")
		if i < 0 {
			continue
		}
		p, err := strconv.Atoi(line[i+1:])
		if err != nil || p <= 0 || p > 65535 {
			continue
		}
		// 优先取 IPv4 那条（0.0.0.0:PORT），否则取先读到的
		if best == 0 || strings.HasPrefix(line, "0.0.0.0:") {
			best = p
		}
	}
	if best > 0 && best != UPSTREAM_PORT {
		logf("上游端口修正：ports.conf=%d，容器实际映射=%d → 按实际端口连接（避免连到宿主上其它 HTTPS 服务）", UPSTREAM_PORT, best)
		UPSTREAM_PORT = best
	}
}
