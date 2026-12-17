# androidemu — YunXia (redroid container casting)

[中文](README.md) | **English**

![version](https://img.shields.io/badge/version-v4.0.1-blue) ![arch](https://img.shields.io/badge/arch-x86__64%20%7C%20arm64-orange) ![image](https://img.shields.io/badge/image-~2GB-green) ![stars](https://img.shields.io/github/stars/lin1740/fnos-android-emulator) ![last-commit](https://img.shields.io/github/last-commit/lin1740/fnos-android-emulator) ![license](https://img.shields.io/github/license/lin1740/fnos-android-emulator)

📚 **User Manual & FAQ**: See sections below

Run an AOSP 11-16 virtual machine on fnOS with one click (AOSP 12 by default, your choice is preserved on upgrade), remote control via browser, supporting WebRTC (H.264/H.265) and WebSocket casting, ADB connection, APK installation, file management, and more.

Based on an redroid container (redroid) + host-side fncast casting service, adapted for the fnOS unified gateway; no third-party casting image or licensed component is required.
<img width="1288" height="891" alt="firefox exe_20261128_173237" src="https://github.com/user-attachments/assets/83d88119-f6e9-44d8-8b60-7a299f4fe1ae" />

---

## Fix summary — 2026-11-30

- Fixed ADB `unauthorized` on ARM/x86 that prevented the control channel from being created; the app now uses an isolated key and waits for state `device`.
- Fixed reconnect, first-frame/keyframe recovery, blank screens, waiting screens, and fnOS entry paths returning `Not Found`.
- Added a configurable external TURN/STUN port. Web, TURN and ADB custom ports are now used consistently by startup, checks, health reporting and advertised endpoints.
- Fixed stale listeners after changing the Web port and long `connection refused` windows on slow ARM systems by starting the Web panel before ADB/capture initialization.
- Fixed truncated chunked log responses through the fnOS gateway.
- Restored multiple STUN candidates (Cloudflare + Google, editable in Settings); TURN is attempted only after direct connectivity fails.
- Hardened Simplified Chinese, `Asia/Shanghai`, network time synchronization and retry behavior.
- Improved hardware-codec fallback, old AMD driver handling and H.264 stability across resolutions.

> ARM64 is code-complete and cross-compiled, but identical performance cannot be guaranteed across every ARM SoC and driver combination. Include the status page, logs and architecture when reporting an ARM issue.

---

## What's new in 4.0.1

> 4.0.0 is the largest update since 3.9.9 and 4.0.1 fixes the install failure message; the App Center changelog has been compressed to **29 items** with key details and major upgrades highlighted.

1. AOSP 11-16 image selection, automatically matched to the amd64/arm64 redroid image; AOSP 12 by default and the chosen version is kept on upgrade.
2. WebRTC and WebSocket dual casting modes, continuously tuned for faster connections, responsive swipes and smoother video, with H.264/H.265 fallback and real frame-rate readout.
3. Rebuilt audio path: container AAC is transcoded to Opus on the host, so both WebRTC and WebSocket have sound; fixes silent audio, startup noise, leftover capture processes and AOSP 16 silence.
4. First boot is already Simplified Chinese, Asia/Shanghai and 24-hour time; Bluetooth is turned off and disabled automatically to save resources while connecting and casting.
5. New UI: Devices and Apps are merged into "Devices & Features", Settings and About & Feedback are regrouped, the sidebar collapses, and the layout adapts to desktop and mobile.
6. Video and audio codecs are probed from the container capabilities: video lists H.264/H.265/AV1 and audio lists Opus/AAC/FLAC/RAW, with clear reasons for unsupported options.
7. Encoding follows the actual device and driver capabilities: hardware encoding first with software fallback, amd64/arm64 hardware encoding supported, automatic fallback when unavailable and automatic disabling on crash loops.
8. Frame-rate settings redesigned: the target is tied to the virtual display refresh rate, with one-click container rebuild to apply; device details distinguish configured, measured and browser decode modes.
9. Casting stability fixes: WebRTC stutter, corrupt frames, first-frame waits and delay buildup; WebSocket 30-second disconnects, queue lockups, Blob compatibility, frozen frames and unresponsive swipes.
10. Connection experience: LAN direct preferred, automatic fallback and retry, cached keyframe for faster first frame; streams, restarts, background tabs and static screens recover or report state correctly.
11. Single-app casting becomes multi-tab (up to 8 tabs) with Back/Home/Menu/Volume and gamepad keys, releasing resources on close; adds multi-device view, saved layouts and group control.
12. Enhanced input: true multi-touch, mouse click/drag/scroll/wheel, configurable browser gamepad mapping, UTF-8 two-way clipboard, browser-side recording and independent camera casting.
13. Open capabilities: API keys, Agent keys, scoped permissions and notes for device, app, screen and container control; adds a CLI tool and time-limited share links.
14. Logging and diagnostics: automatic discovery of install, boot, GPU, ADB, capture, gateway, GMS and container logs with severity counters; one-click redacted export with SHA-256 checksums.
15. File and app management: fixes /sdcard 403 on AOSP 11+; drag-and-drop file/APK upload, progress, batch start/stop and install; full shell syntax in the terminal.
16. Image and GMS download improvements: multi-mirror speed test, fallback, timeout protection and local reuse; GMS matches the AOSP version and architecture, AOSP 11 installs work and carrier images are cleaned up.
17. AOSP 11-16 compatibility: AOSP 14 boot classpath, AOSP 15/16 translation layer, AOSP 16 shared-memory compatibility layer; fixes black screens from cross-version userdata on reinstall, AOSP 15 capture-probe crashes, corrupt frames, silence, boot hangs and repeated launcher restarts.
18. Stability: automatic capture recovery, automatic authorization and picture recovery after container restart; automatic System UI restart when unresponsive, system error dialogs closed and timed-out services logged.
19. Resource tuning: lower container memory cap with host reserve, adjusted lmkd and logd parameters to reduce stalls and abnormal memory use.
20. Brand and UI consistency: renamed to "Yunxia", app ID yunxia and container yunxia-redroid; UI and docs mainly use AOSP/redroid naming while deliberately keeping "原安卓模拟器（国内版）" (the original Android emulator, China edition) in the first-run notice, app description and "About Yunxia"; plus the new app icon.
21. Installer wizard adds the Console Account step: username and password required, no default admin/admin weak credential; 8-64 characters with letters and digits, common weak passwords rejected.
22. Entry and install fixes: fixed short desktop entry /app/yunxia, Not Found, missing container after install, permission/config errors, stale cache after reinstall and uninstall leftovers.
23. Security and compliance: removed unused components and test leftovers, removed hard-coded fallback credentials, stripped dev-machine details from source, least-privilege runtime and improved open-source credits and feedback links.
24. Compatibility fixes: 32-bit ARM translation layer fetched on demand; multi-session single-app black screen, unresponsive controls, dropped gestures and H.265 fallback fixes.
25. UI and API fixes: non-JSON app list response, missing Settings save button, wrong frame-rate and decode-mode reporting, single-app capability read failure and false diagnostic alarms.
26. Casting control fixes: touch coordinate offset, blocked or queued control channel, unresponsive swipes, resolution-change desync and trailing frame after animations.
27. Audio and media fixes: capture-process contention after repeated restarts, AOSP 11 AAC-only silence, AOSP 16 audio crash affecting video, and volume/mute timing.
28. Other fixes: long-running hardware-encoder memory growth and multi-stream freezes, legacy component conflicts, repeated log spam and inaccurate WebSocket/WebRTC counters.
29. Fixed the installer showing only "script execution failed with an unknown reason" when the console password does not meet the rules or the app data directory is abnormal: it now shows the exact reason, and install callback no longer exits abnormally when its log directory is not writable.

> 2026-12-17 final polish: the first-run notice, app description and "About Yunxia" keep the deliberately retained "原安卓模拟器（国内版）" wording; the WebRTC receiver jitter buffer stays at 30ms; the login page is simplified to the account field, password field and login button with no local-account hint.

---

## Table of Contents

- [Features](#features)
- [What's new in 4.0.1](#whats-new-in-401)
- [Installation Requirements](#installation-requirements)
- [Port Reference](#port-reference)
- [Installation Methods](#installation-methods)
- [GMS Service](#gms-service)
- [Access Methods](#access-methods)
- [LAN Direct Access & OVS](#lan-direct-access--ovs)
- [Login Account](#login-account)
- [Quick Start (Panel Guide)](#quick-start-panel-guide)
- [ADB Connection](#adb-connection)
- [APK Installation](#apk-installation)
- [Performance Optimization](#performance-optimization)
- [Serial Console (Developer Debugging)](#serial-console-developer-debugging)
- [Container Architecture](#container-architecture)
- [Tech Stack & Translation Layers](#tech-stack--translation-layers)
- [Audit Compliance Notes](#audit-compliance-notes)
- [FAQ](#faq)
- [Known Limitations](#known-limitations)
- [Feedback Links & Channels](#feedback-links--channels)
- [Support the Publisher & Contributors](#support-the-publisher--contributors)
- [Open Source License & Disclaimer](#open-source-license--disclaimer)
- [Acknowledgements & Links](#acknowledgements--links)

---



## Features

**System & performance**
- AOSP 11-16 selectable in the install wizard (AOSP 12 by default, preserved on upgrade); the redroid image is matched to the NAS architecture (amd64/arm64); Google libndk_translation built in
- Native portrait 576×1280; frame rate follows the container virtual display refresh rate and actual device/driver capability rather than a hard-coded cap, and resolution is no longer lowered to chase frame rate; GPU passthrough is capability-based (Intel/AMD/ARM with complete drivers; software fallback otherwise)
- Startup optimization: readiness check <=30s, dex precompile, dynamic CPU governor
- VAAPI HW codec auto-detection (enabled only when supported, software fallback otherwise; old AMD Kaveri VCE is an exception, see Known Limitations)
- Memory/background optimization (no global background ban, mainstream apps run normally)

**Access & control**
- Browser-based remote control (no client): WebRTC and WebSocket dual protocols (H.264/H.265 with automatic fallback); video prefers the low-latency scrcpy channel with screenrecord fallback
- fnOS unified gateway integration: one-click from App Center, login state injected
- ADB debugging (5556), file manager, terminal, serial console (off by default)
- fncast casting service: no third-party casting agent; supports multi-device management

**Install & operations**
- Pre-install checks: binder driver, memory (<1GB blocks), Docker, disk (<2GB blocks), GPU capability
- Optional GMS install (wizard choice, separate carrier image, auto cleanup; auto retry on failure)
- Multi-tier domestic mirrors: fnOS CDN -> NJU GHCR -> DaoCloud
- Interruption-safe install/upgrade (temporary data cleaned on cancel)
- Container health checks + one-click repair on the status page
- Connection stability: WebRTC auto-reconnect; 3.9.9 fixes the "disconnect every minute" bug where a missing pid file made boot_guard start a second casting process every 60 seconds and break scrcpy

**Security**
- App itself runs non-root (Go gateway under a low-privilege user)
- Container "fresh-phone profile": user build, release-keys, ro.debuggable=0, no su/magisk
- seccomp hardening: blocks kernel module load, kexec, reboot, clock changes affecting the whole NAS
- Least privilege: fncast runs as the package user with no extra capabilities; security.status audit trail generated per deploy

**Compatibility**

- Pure 32-bit ARM apps (armeabi-v7a): supported since v3.9.4 with the built-in 32-bit translation bridge and program entry — apps that ship 32-bit-only packages now install and run (previously they crashed on launch)
- Dual translation-layer management: libndk_translation by default, houdini selectable per app list
- Simplified Chinese + China timezone by default; domestic connectivity checking (no false "no network")
- Optional LAN direct access (container gets a LAN IP so fnOS App can auto-discover the NAS; WAN access unaffected). **It is automatically skipped when the host uses OVS (virtual-machine networking), leaving only the WAN path** - see "LAN Direct Access & OVS"

## Port Reference

This application uses the following ports. Only 18445 is automatically reverse-proxied by fnOS; all other ports must be handled manually depending on your use case:

| Port | Protocol | Purpose | LAN Use | External Access |
|------|----------|---------|---------|-----------------|
| 18445 | TCP | HTTP console + fncast control signaling | Auto (fnOS reverse proxy) | Requires manual reverse proxy / tunnel |
| 18446 | TCP | HTTPS console + fncast control signaling (self-signed) | Auto | Requires manual reverse proxy / tunnel |
| 3478 (configurable) | TCP + UDP | Built-in STUN/TURN external port; relay fallback after P2P failure | Usually unnecessary on LAN | Forward both TCP and UDP |
| 50000-50029 (auto-adjustable) | UDP | TURN relay media range | Usually unnecessary | Forward when using built-in TURN |
| 51000-51100 | UDP | fncast WebRTC direct media (optional) | Used automatically | 1:1 port mapping plus `FNCAST_STUN` required for direct external media |
| 5556 | TCP | ADB debugging (external adb connect) | **Localhost only by default** (manual open required for LAN) | Not recommended for the Internet |

> **Notes:**
> - The fnOS App Center `service_port` declares 18445 for the unified gateway reverse proxy — it does not mean the app only listens on this one port.
> - Connectivity order is LAN/public P2P first, then TURN relay. Changing port 3478 in the installer changes the built-in STUN/TURN **external port**; it does not disable P2P.
> - The STUN/TURN fields in Settings are client-facing server addresses. If the local port is changed to 3479, use `stun:host:3479` and `turn:host:3479?transport=udp`, then forward both `3479/TCP` and `3479/UDP`.
> - Public STUN services such as Cloudflare on 3478 and Google on 19302 are independent of the local custom port; multiple addresses may be configured as fallbacks.
> - ADB 5556 is forwarded by the host to the redroid container's port 5555 — not a Docker mapping; it listens on `127.0.0.1` by default.
> - 18445 and 18446 work automatically on the LAN with no extra configuration; HTTPS uses a self-signed certificate, confirm it once in the browser.
> - Upgrades do not change configured HTTP/TURN/ADB ports; to change them manually, use `bash /vol1/@appcenter/androidemu/scripts/set_ports.sh`.
> - For external access, map 18445 or 18446 for the console. Direct media also needs UDP 51000-51100 and STUN. When using the built-in TURN, also forward its configured TCP/UDP port and relay UDP range; an external TURN may be used instead.



## Installation Requirements

| Item | Minimum | Recommended |
|------|---------|-------------|
| System | fnOS 1.1.8+ | Latest fnOS |
| Architecture | x86_64 / aarch64 | x86_64 |
| CPU | 2 cores | 4 cores+ |
| Memory | 2 GB | 4 GB+ |
| Storage | 4 GB free | 8 GB+ (including ~2GB image) |
| Network | LAN | — |

> **Dependency app (required on both architectures)**: this app declares a dependency on the App Center app "binder_linux" (`binder_linux_driver`), which provides the kernel binder support that containerized AOSP requires. Install and enable it first; if it is missing or disabled, the App Center blocks installing/enabling this app and tells you why. On x86 and on kernels without built-in binder, that dependency app loads the kernel module and mounts binderfs (fnOS 6.18.18 and later already build binder in; the dependency app then only pulls it up and verifies).
> **X86 devices**: GPU passthrough is capability-based (renderD node + matching Mesa/DRI driver, and not a virtual GPU); enabled only when all are present, otherwise software rendering.
> **ARM devices**: Mali/Adreno devices with working panfrost/lima/freedreno drivers also use GPU passthrough; software rendering only when drivers are missing. Most ARM kernels already have binder/binderfs built in, but the "binder_linux" dependency app still has to be installed and enabled.
>
> **Architecture Compatibility**: x86_64 has been thoroughly tested on fnOS. ARM64 (aarch64) is adapted at the code level (GPU capability detection, in-container binderfs, architecture detection), but due to limited test devices, ARM users are advised to monitor boot status after installation. Feedback is welcome via the channels below.

### Resource Allocation (computed from host hardware at install time)

CPU and memory limits for the redroid container and the streaming container are not fixed values — they are recalculated on install, upgrade and every start:

**CPU (redroid)**
- 2 cores or fewer: `cpus = core count` (no extra cap, give AOSP everything available)
- 3 cores or more: `cpus = core count − 1` (reserve one core for fnOS and the streaming service)
- Streaming container: `cpus = cores ÷ 2` (minimum 1)

**Memory (redroid)**

| Step | Rule |
|---|---|
| Baseline | total RAM × 65% |
| Host reserve | 3GB when total RAM < 12GB; 4GB when ≥ 12GB |
| Take smaller | min(baseline, total − reserve) |
| Floor / ceiling | no less than 2048MB, no more than 12288MB |

Typical results:

| Host | redroid container | Streaming | Notes |
|---|---|---|---|
| 2C / 4GB | 2C / 2048MB | 1C / 768MB | boots, but heavy apps lag |
| 4C / 8GB | 3C / 4750MB | 2C / 768MB | fine for daily use |
| 8C / 16GB | 7C / 10316MB | 4C / 768MB | comfortable |
| 16C / 32GB | 15C / 12288MB (capped) | 8C / 768MB | AOSP can't use more |

**What happens below the minimum (measured, not guessed)**
- **Fewer than 2 cores / virtualization disabled**: Docker refuses to create the container. Typical error: `range of CPUs is from 0.01 to 2.00, as there are only 2 CPUs available` — meaning the resource tuner did not apply and compose still has the template fallback `cpus: "3.0"`. Fix: edit `/vol1/@appcenter/androidemu/docker/docker-compose.yaml`, change `cpus: "3.0"` to `"2.0"` (or delete the line), then retry from App Center.
- **2GB RAM**: AOSP is clamped to the 2048MB floor and the host has no headroom. Symptoms: boot takes over 5 minutes, apps freeze on switching, installed apps get killed by lmkd repeatedly, container gets OOM-killed and restarted (watch `RestartCount` in `docker inspect`).
- **4GB RAM**: boots and works, but with other fnOS services or GMS installed, long sessions may see app crashes.
- **Less than 4GB free disk**: image ~2GB plus redroid data 1.5~2GB; insufficient space causes pull failures or `no space left on device`.
- **ARM devices**: GPU passthrough when a usable DRI driver exists, otherwise software rendering; no longer fixed at 30fps/960 long edge — resolution and bitrate stay native, and low-end ARM boxes can only run light apps.

---

## Installation Methods

### Method 1: fnOS App Center (Recommended)

1. Open fnOS App Center
2. Search for "YunXia" or "androidemu"
3. Click install, follow the wizard:
   - **Google Services (GMS)**: Choose whether to install Google Services Framework and Play Store (default: not installed, lightweight and stable)
   - **Resolution**: Optional, auto-adapts to multiple devices
   - **Ports**: Optional, defaults work fine
4. Wait for image pull to complete (~2GB, priority DaoCloud/fnOS mirror)
5. Click "Open" after installation to enter Scrcpy interface

> **Note**: If GMS installation is selected, the container will automatically detect system architecture (x86_64/arm64) on first boot, pull the corresponding GMS image and extract files to install to system partitions, then restart automatically. The whole process takes about 3-5 minutes (depending on network speed). GMS requires a network environment to log in and use normally.

### Method 2: Manual fpk Installation

1. Download the latest `yunxia_all_4.0.0.fpk` from [GitHub Releases](https://github.com/lin1740/fnos-android-emulator/releases/latest)
2. Select "Manual Install" in fnOS App Center, upload fpk file
3. Wait for installation and image pull to complete

### Image Acceleration (multi-source fallback)

Both the redroid container image and the streaming image are **no longer tied to a single image name**. On install/upgrade the script first benchmarks the mirrors below, pulls from the fastest one, and falls back to the next on failure:

| Order | Mirror | Notes |
|---|---|---|
| 1 | `docker.fnnas.com` | fnOS official CDN, fastest in CN, occasional 401 |
| 2 | `docker.m.daocloud.io` | DaoCloud free mirror, stable but rate-limited |
| 3 | `docker.1ms.run` | third-party accelerator |
| 4 | `docker.aityp.com` | third-party accelerator |
| 5 | `dockerproxy.net` | third-party proxy |
| 6 | `docker.xuanyuan.me` | third-party proxy |
| 7 | `docker.io` | usually unreachable in CN, last resort |

**The same image exists locally under several names (tag aliases)** — intentional, and they share one image ID, so no extra disk usage:

| Purpose | redroid container image |
|---|---|
| Mirror-normalized name | `docker.fnnas.com/redroid/redroid:12.0.0-latest` |
| Upstream name | `redroid/redroid:12.0.0-latest` |
| Local cache name | `androidemu-cache/redroid:12` |

- 3.9.9 ships fncast in the app package; no screen-service image is pulled.

- Why keep several names: each pull is tagged with the mirror that served it, so you can tell where an image came from when troubleshooting; upgrade/rollback/uninstall match names exactly so other apps' images are never touched; if one mirror dies you can start from another alias without re-downloading.
- To pin mirrors: export `ANDROIDEMU_MIRRORS="docker.fnnas.com docker.1ms.run"` (space separated, tried in order) before installing.
- If every mirror fails, configure a working accelerator in fnOS **Docker → Image Registry → Settings → Mirror Settings** and retry.

> **Download Speed Note**: First-time installation pulls ~2GB redroid container image. During peak evening hours (typically 20:00-24:00), international bandwidth is congested and slower download speeds are normal — please be patient or retry during daytime. It is recommended to configure an appropriate mirror accelerator in fnOS **Docker → Image Registry → Settings → Mirror Settings**.

---

## GMS Service

### Overview

GMS (Google Mobile Services) is a set of proprietary service components provided by Google, including Google Play Services, Google Play Store, Google Services Framework, Google Account Manager, etc. After installing GMS, you can use the Play Store to download apps, receive Google push notifications, and use apps that rely on Google services.

GMS in this app is **optional**: the installation wizard defaults to "Do not install", keeping a pure AOSP system that is lightweight and stable. Users must actively select "Install" and confirm the legal notice before installation is triggered. The app installation package itself **does not contain any GMS binary files**; GMS files are extracted from a separate file carrier image at installation time.

### Architecture Support

GMS service supports both x86_64 and arm64 architectures. The installation script automatically detects the system architecture (`uname -m`) and pulls the corresponding version:

| Item | Details |
|------|---------|
| Registry | `ghcr.io/lin1740/androidemu-gms` (GHCR, publicly pullable) |
| Tag scheme | `<AOSP version>-<arch>`, e.g. `10-x86_64`, `11-x86_64`, `12-x86_64`, `15-arm64`; AOSP 12 also accepts the legacy tags `x86_64` / `arm64` |
| Version lock | The script verifies that the carrier version matches the container's AOSP version and refuses cross-version installs with an explicit reason |
| Carrier format | Always a ready-to-copy file tree (`system/{app,priv-app,framework,etc}` or `system/{product,system_ext}`); the Open GApps installer format is no longer used as of 4.0.0 |

- As of 4.0.0 the GMS carrier is strictly matched to the selected AOSP version and NAS architecture; AOSP 12 components are no longer installed for every version
- The AOSP 11 carrier was rebuilt as a ready-to-copy tree on 2026-12-05 (digest `sha256:27bcc8be...`, about 231MB); GMS now installs normally on AOSP 11
- AOSP 16 containers depend on host kernel ashmem; if the kernel lacks it the container cannot boot (unrelated to GMS)

### Installation

**Step 1: Select in Installation Wizard**

In the "Google Services (GMS)" step of the installation wizard, select "Install GMS Service and Play Store", read and confirm the legal notice, then continue.

**Step 2: Auto-detect Architecture and Pull Image**

After the container first starts, the installation script automatically detects the system architecture and pulls the corresponding GMS file carrier image (~230-700MB) from GHCR. Pulling supports multi-source fallback, fastest mirror first and the official registry last:
1. `ghcr.milu.moe`
2. `ghcr.1ms.run`
3. `ghcr.chenby.cn`
4. `ghcr.1panel.top` / `ghcr.amingg.com` (rate-limited backups)
5. GHCR official `ghcr.io`

> **Download Speed Note**: Slower download speeds during peak evening hours are normal. If pulling fails or times out, the script automatically tries the next mirror. The carrier image is kept after a successful install, so switching AOSP versions reuses it instead of downloading again.

**Step 3: Extract Files and Install to System Partition**

After the image is pulled, the script creates a temporary container via `docker create`, exports it to a temporary file with `docker export` (900s timeout, no longer the early-exiting pipe), then unpacks it by trying the `gms/`, `system/` and whole-archive top-level layouts, so `product` / `system_ext` layouts work too. Files are copied to `/system/priv-app/`, `/system/app/`, `/system/framework/`, `/system/etc/` and other directories with correct permissions (chmod 644/755). Verification now counts `.apk` files (fewer than 1 means failure) and prints the real reason plus the APK list instead of always reporting "image pull failed".

**Step 4: Wait for System Ready and Restart Container**

The script waits for `sys.boot_completed=1` and core services (surfaceflinger/mediaserver/adbd) to be ready, then restarts the redroid container for GMS to take effect.

**Step 5: Automatic Cleanup**

After successful GMS installation, the script automatically deletes the GMS file carrier image (~560-700MB) to free disk space — no manual cleanup required.

The entire installation process takes approximately 3-10 minutes (depending on network speed and NAS performance).

### Verification After Installation

After installation, you can verify whether GMS was installed successfully via:

**Method 1: Check App List**

Open the fncast panel; the "Play Store" (Google Play Store) icon should appear in the AOSP app list.

**Method 2: Command Line Check**

```bash
docker exec androidemu-android pm list packages | grep google
```

You should see these packages:
- `com.google.android.gsf` — Google Services Framework
- `com.google.android.gms` — Google Play Services
- `com.android.vending` — Google Play Store

**Method 3: Check Installation Log**

```bash
cat /var/apps/androidemu/var/gms_install.log
```

The log records each step's execution status and result.

### GMSFAQ

**Q: GMS image pull fails, what should I do?**

A: The script automatically tries multiple mirror sources (Nanjing University → DaoCloud → GHCR official). If all fail:
1. Check NAS network connection and DNS configuration
2. Configure an available mirror accelerator in fnOS **Docker → Image Registry → Settings → Mirror Settings**
3. Configure a proxy in fnOS **Docker → Image Registry → Settings → Proxy Settings** (if network egress is restricted)
4. Manually pull the image then retry: `docker pull ghcr.io/lin1740/androidemu-gms:x86_64-1.0.0` (x86_64) or `docker pull ghcr.io/lin1740/androidemu-gms:arm64-1.0.0` (arm64)

**Q: After installing GMS, scrcpy keeps connecting/disconnecting, then stabilizes after a while — is this normal?**

A: This is normal. After GMS installation completes, the redroid container restarts. After restart, GMS core components (GmsCore, GoogleServicesFramework, Play Store, etc.) need to perform first-boot dex optimization, service registration, permission initialization, and network handshake. This process typically lasts 1-3 minutes. During this time, scrcpy may show "Connecting" or repeatedly disconnect/reconnect. Please be patient and do not frequently refresh or restart the container.

**Q: Black screen or boot failure after installing GMS?**

A: GMS installation failure may cause system issues. Solution:
1. Check installation log: `cat /var/apps/androidemu/var/gms_install.log`
2. If installation failed, uninstall the current app (select "Keep data"), reinstall and select "Do not install GMS"
3. After reinstallation, the system returns to normal and data is preserved

**Q: Already installed Standard Edition, want to add GMS?**

A: Currently GMS can only be selected during installation. Users who already installed Standard Edition need to:
1. Uninstall the current app (select "Keep data" — installed apps and data will not be lost)
2. Reinstall, select "Install GMS Service and Play Store" in the wizard
3. After installation, data is preserved and GMS is automatically installed

**Q: After GMS installation completes, can the GMS image be deleted?**

A: Yes. The GMS image is only used for file extraction during installation and is no longer needed afterward. In v3.8.7+, the installation script **automatically deletes** the GMS image after successful installation. To manually clean up:
```bash
docker rmi ghcr.io/lin1740/androidemu-gms:x86_64-1.0.0   # x86_64
docker rmi ghcr.io/lin1740/androidemu-gms:arm64-1.0.0    # arm64
```
After deletion, if you need to reinstall GMS in the future (e.g., after uninstalling and reinstalling), the image will be re-pulled from the registry.

**Q: What's the difference between this GMS and the old GMS edition image?**

A:
- **Old GMS edition (before 3.8.7)**: Directly used the third-party whojk/redroid image as the redroid container; GPU host mode was incompatible with some hardware causing black screen
- **New GMS (3.8.7+)**: Always uses the official redroid standard image as the redroid container; GPU mode works normally. During installation, architecture is auto-detected and files are extracted from a separate GMS file carrier image into the system partition — no black screen issues. The app package itself does not contain GMS binary files

### Uninstall & Reinstall

- **Uninstall app**: Click "Uninstall" in fnOS App Center, choose whether to keep data. When keeping data, apps and data inside the redroid container are not lost, but GMS service is removed along with the container
- **Reinstall**: During reinstallation, select "Install GMS" again in the wizard; the script will re-pull the GMS image and install
- **Remove GMS only without reinstalling**: Currently not supported. To remove GMS, you need to uninstall the app then reinstall and select "Do not install GMS"

### Legal Notice

GMS (Google Mobile Services) is proprietary software of Google LLC, protected by copyright law and relevant international treaties. The app installation package itself does not contain any GMS binary files; only after the user actively selects "Install GMS Service" are files extracted at runtime from a separate GMS file carrier image and installed into the redroid container.

- Use of GMS is subject to Google's relevant terms of service and privacy policy
- This project has not obtained official Google authorization or MADA certification; distribution and use of GMS may carry legal risks, and is limited to personal learning and research purposes
- For commercial use or large-scale distribution, you must obtain formal authorization from Google yourself
- Commercial users are recommended to prioritize open-source compliant alternatives such as microG

> For the complete GMS legal notice, license terms, and disclaimer, see the "Open Source License & Disclaimer" section of this document.

---

## Access Methods

### LAN (Recommended, Full Features)

Click "Open" in fnOS App Center, or directly access:
```
https://<NAS_IP>:<NAS_PORT>/app/androidemu/
```
You can also access the fncast ports directly:
```
http://<NAS_IP>:18445
https://<NAS_IP>:18446
```

WebRTC casting works normally on the LAN with all features (file management, terminal, casting settings, etc.) available. HTTPS uses a self-signed certificate; confirm it once in the browser.

### fnOS Official Remote Domain (xxx.fnos.net)

When accessing via the fnOS official remote domain:
- ✅ Console, login, file management, and terminal can be used through the HTTPS reverse proxy
- ⚠️ The fnOS reverse proxy only passes TCP, so WebRTC media (UDP) cannot pass through; external casting needs a TURN relay (4.0.0 ships a configurable built-in TURN, default external port 3478, relay range 50000-50029; you may also bring your own)
- ⚠️ Frame rate and latency depend on upstream bandwidth and relay quality

### fnOS APP

When accessing via the fnOS mobile APP built-in browser:
- ⚠️ Some fnOS APP WebView versions have limited WebRTC support and may show "waiting for device push stream timeout"
- ✅ Recommended: use a mobile browser (Chrome / Edge / system browser) directly

### Public IP / Intranet Penetration / Reverse Proxy

If you have a public IP or use intranet penetration (frp, ZeroTier, Tailscale, etc.):
- ✅ Map 18445 (HTTP) or 18446 (HTTPS) externally to reach the console and WebRTC signaling
- ✅ Set "External access address (WebRTC media stream)" in "Casting Settings" to your public domain or IP
- ⚠️ P2P is preferred; when direct connection fails, use the built-in configurable TURN (default external port 3478, relay media range 50000-50029) or provide your own TURN, and open those ports on your router/firewall

#### External Network Access Guide (Important)

**Limitations of the fnOS remote domain (xxx.fnos.net):**
- The fnOS reverse proxy **only passes TCP**; WebRTC UDP media cannot pass through
- The console works, but casting does not work by default; a TURN relay is required (built-in or your own)
- File management and terminal features that depend on WebRTC DataChannel are generally unavailable externally

**Recommended external access solution (full functionality):**

Use frp or another tunneling tool to expose at least TCP 18445/18446; if you run your own TURN, forward its TCP/UDP ports as required:

```ini
# frpc.ini example
[androidemu_web]
type = tcp
local_ip = 127.0.0.1
local_port = 18445
remote_port = 18445
```

Then access the console at `http://<your-domain>:18445`. Whether WebRTC media can connect directly depends on NAT on both ends; when direct connectivity fails, use the built-in TURN (forward 3478 TCP/UDP and 50000-50029 UDP) or your own TURN.

---

## LAN Direct Access & OVS

The install wizard's "Network access method" step offers "Enable LAN direct access". When enabled, the app gives the redroid container its own LAN IP via macvlan so LAN devices (including the fnOS App) can discover and reach the container directly; WAN access is unaffected.

**There is one case where it is silently skipped: the host uses OVS (Open vSwitch, used by the fnOS virtual-machine feature).**

- Skip conditions (either one is enough):
  - `ovs-vsctl list-br` lists at least one bridge;
  - the default-route interface name ends with `-ovs` or starts with `ovs` (the tested machine used `enp3s0-ovs`).
- What you see after the skip:
  - the container stays on the Docker bridge (NAT) network, e.g. `androidemu_default` / `172.19.0.2`;
  - no macvlan interface appears on the host and no `androidemu_lan` network is created;
  - the install log contains a single line: `lan_bridge: default route interface is an OVS virtual port (enp3s0-ovs) -> LAN direct access unsupported, skipped (NAT kept, no functional impact)`.
- Scope of impact: **only "LAN direct access" is affected.** The panel, casting, ADB, File Center, terminal and WAN access all keep working through host port mapping; what you lose is direct LAN access to the container IP and broadcast/mDNS discovery by the fnOS App.
- Why it is skipped: creating macvlan on an OVS virtual port succeeds but never carries traffic, which leaves the container attached to an unusable network and makes enable/upgrade fail outright, so the script skips explicitly instead of trying.
- How to check whether you were skipped:

```bash
grep lan_bridge /var/apps/androidemu/var/install.log
docker network ls | grep androidemu
ip -br addr | grep -i ovs
```

- How to actually get LAN direct access: disable OVS / virtual-machine networking in fnOS (so the default route goes back to the physical NIC) and reinstall or re-enable the app; or simply stay on NAT, which does not affect functionality.
- Current caveat: the wizard help text already says "automatically skipped when fnOS OVS is enabled", but **the panel and the post-install page do not warn you**; this is a known gap (see "Known Limitations").

---
## Login Account

The console account for the fncast casting service is set in the **installer wizard step "Console Account"**. Both fields are required — you cannot continue without filling them in. After installation you log in with exactly this account; there is **no default account** and no forced password change afterwards.

| Item | Description |
|------|-------------|
| Username | Console account from the wizard: 3–32 characters, letters, digits, underscore, dot or hyphen only |
| Password | Console password from the wizard: 8–64 characters, must contain both letters and digits; weak passwords such as admin or 12345678 and sequences such as 1234 or abcd are rejected |

> Login state is auto-injected when accessing via the fnOS unified gateway. When accessing 18445/18446 directly, log in with this account; to change it later, open "Settings → Account & Security".
>
> Upgrading or reinstalling while keeping data preserves the existing console account and does not overwrite it with the account entered in the installer wizard. The login page shows only the account field, password field and login button. If the old password is forgotten, run `cmd/reset_admin` on the NAS to reset it.

---
## Quick Start (Panel Guide)

### 1. Login

- Open from fnOS App Center — the login state is injected automatically
- Direct access at `http://<NAS_IP>:18445` or `https://<NAS_IP>:18446` uses the console account set in the installer wizard (there is no default account)

### 2. Main Interface

The 3.9.9 panel is a single-page device view:

| Area | Function |
|------|----------|
| Device card | Shows the running redroid container; click "Connect" to cast |
| Toolbar | Back / Home / Menu / Volume / Rotate / Screenshot / Fullscreen |
| File center | Upload, download, create directory, delete files |
| Terminal | Whitelisted commands only (not an arbitrary shell) |
| Logs | Application logs, container logs, boot diagnostics |
| Settings | Resolution, ADB port, GMS, password, runtime level |

### 3. Connect a Device

1. Click "Connect" on the device card
2. The page shows "Connecting"; when ready it shows "Connected" with live resolution/fps/bitrate
3. On failure the page shows the reason (HTTP status, SDP, ICE timeout, disconnect, etc.)

### 4. Screen Controls

- **Click**: left mouse click = AOSP touch
- **Swipe**: hold the left button and drag = AOSP swipe
- **Keyboard**: type directly into the focused field
- **Back / Home / Menu / Volume / Rotate / Screenshot / Fullscreen**: use the on-screen toolbar
- On mobile the layout is responsive; narrow screens use bottom navigation

### 5. Install APK

1. Upload the APK in the File Center
2. Run `pm install -r /data/local/tmp/<file>.apk` in the terminal, or use the panel's install action
3. The icon appears in the app drawer or home screen after installation

### 6. Terminal (ADB Debugging)

1. Open "Terminal" and select the target device
2. Enter whitelisted AOSP shell commands, for example:

   ```
   pm list packages
   getprop sys.boot_completed
   ```

3. You can also connect externally with `adb connect <NAS_IP>:5556`

### 7. File Management

- The File Center browses, uploads, downloads, and deletes files inside AOSP
- Paths are whitelist-restricted; directory traversal is blocked

### 8. Quick Reference

| Action | Method |
|--------|--------|
| Screenshot | Toolbar screenshot button |
| Rotate screen | Toolbar rotate button |
| Lock/Wake screen | Power button |
| Change password | "Settings" → Change password |
| View boot diagnostics | `boot_diag.status` in the app data directory |

---

## ADB Connection

> **Important**: ADB is an AOSP debugging channel — **it only runs commands, installs APKs, and debugs; it does NOT stream the screen**. To view the AOSP screen, use the browser panel (`http://<NAS_IP>:18445` or `https://<NAS_IP>:18446`). 3.9.9 includes a scrcpy channel inside fncast, but the panel uses its own controlled connection; third-party scrcpy clients are neither required nor recommended.

ADB 5556 **binds to 127.0.0.1 by default** (security: ADB has no password), accessible from the NAS itself only. To connect from another LAN device (e.g. your PC), first manually open the port:

> ⚠️ **Security note**: the container ships with a "fresh-phone profile" — user build, release-keys, `ro.debuggable=0`, no su/magisk; normal apps' root detection will not trigger. adb (port 5556) runs as shell (non-root) but is still a management entry from host into the container — only expose it on a trusted LAN and **switch back to `ADB_BIND=127.0.0.1`** after use; never map 5556 to the public internet.

### 1. Open ADB Port 5556

**Step 1: SSH into the NAS and edit the config file**

```bash
nano /var/apps/androidemu/var/ports.conf
```

Add or modify the following line:

```
ADB_BIND=0.0.0.0
```

> nano controls: press `Ctrl+O` to save, press `Enter` to confirm filename, press `Ctrl+X` to exit.

**Step 2: Restart the ADB forwarder**

```bash
sudo pkill -f redroid_adb_forward.sh && sudo bash /vol1/@appcenter/androidemu/scripts/redroid_adb_forward.sh install
```

**Step 3: Verify the port is open**

```bash
ss -tln | grep 5556
```

It should show `0.0.0.0:5556`, meaning it's listening on all network interfaces.

### 2. Connect to AOSP Container

**Step 4: Connect from your PC**

Replace `<NAS_IP>` with your NAS's actual LAN IP address:

```bash
adb connect <NAS_IP>:5556
```

A successful connection shows `connected to <NAS_IP>:5556`.

**Step 5: Enter AOSP shell**

```bash
adb shell
```

Once inside, you can run AOSP commands (e.g. `pm list packages` to list installed apps).

> You can also skip ADB and use AOSP shell directly in the "Terminal" of the Scrcpy interface.

> ⚠️ **Security note**: ADB has no password authentication. When done, change back to `ADB_BIND=127.0.0.1` and restart the forwarder to avoid leaving the port exposed.

---

## APK Installation

1. Click "File" or "Upload" in Scrcpy interface
2. Select APK file to upload
3. Click APK in file manager within redroid container to install

> **Note**: This app is x86_64 architecture. Image has built-in ARM translation layer, most ARM apps can run; but ARM64 apps with anti-emulator detection or complex JIT may crash on startup (translation layer capability boundary).

---

## Performance Optimization

This app has multiple built-in performance optimizations to reduce access and usage latency:

### 1. Process Priority Boost

fncast runs as a single host process and schedules capture/encode for low latency; the container is roughly 16% CPU and 691 MiB idle on the reference NAS, so no extra `SYS_NICE` capability is required.

### 2. Background Service Streamlining

After container startup, automatically disable unnecessary AOSP system services, releasing CPU and memory:
- Bluetooth services (`com.android.bluetooth`, `com.android.bluetoothmidiservice`) — container has no Bluetooth hardware
- NFC service (`com.android.nfc`) — container has no NFC hardware
- Print service (`com.android.printspooler`) — container doesn't need printing
- Backup services (`com.android.backupconfirm`, `com.android.sharedstoragebackup`) — container doesn't need backup

> **Note**: `com.android.location.fused` (location fused service) cannot be disabled, it's a dependency of LocationManagerService, disabling will cause system_server crash and AOSP won't boot.

### 3. CPU Dynamic Frequency Scaling

Installation auto-configures CPU governor to dynamic frequency mode (schedutil/ondemand), sets minimum frequency to 40% of maximum:
- Light load: CPU won't drop too low, ensuring operation response speed
- Heavy load: auto-rise to maximum frequency, full performance
- Only works on devices supporting cpufreq, silently skips if not supported
- Won't go below quad-core CPU limit (dynamic adjustment, won't over-restrict performance)

### 4. Serial Console Disabled by Default

AOSP serial console (`androidboot.console=0`) disabled by default, reducing performance overhead from kernel log output. Developers can manually enable if needed (see below).

### 5. GPU Hardware Acceleration

- **X86 devices**: Auto-detect `/dev/dri`, uses `gpu_mode=host` hardware acceleration when GPU present, 60fps

**GPU platform support matrix** (dual-machine tested + driver source-level conclusions):

| Platform | OpenGL | Vulkan | HW decode | HW encode |
|---|---|---|---|---|
| Intel (iHD) | ✅ | ✅ | ✅ | ✅ |
| AMD amdgpu cards (Polaris+) | ✅ | ✅ | ✅ | ✅ |
| AMD legacy (radeon KMD, GCN APU) | ✅ | ❌ | ❌ (driver-level; switching to amdgpu KMD resolves it, advanced option) | ✅ |
| ARM Mali (Panfrost) | ✅ | ✅ | V4L2 route | upstream pending |
| NVIDIA | ✅ | ✅ | ✅ NVDEC | ✅ NVENC |

> Platforms without HW decode/encode automatically fall back to software; functionality is unaffected with higher CPU usage. Host VAAPI capability is auto-detected at install time (vainfo).
- **ARM devices**: Auto uses `gpu_mode=guest` software rendering, 60fps (unified high frame rate; low-end devices can revert to 30fps in compose if laggy)

### 6. Domestic App Optimization

Domestic App Performance Optimization : System-level optimizations for high-resource domestic apps (Douyin/Kuaishou etc.):

| Optimization | Description |
|--------------|-------------|
| **Background process limit** | `background_process_limit=4`, system more aggressively reclaims excess processes |
| **Disable auto-sync** | `auto_sync=0`, reduces background sync overhead |
| **Disable background data** | `mobile_data_always_on=0`, prevents background data/CPU usage |
| **Disable scanning** | WiFi/BLE scan off, reduces location and background wakeups |
| **Disable network optimizers** | Turn off network recommendations, adaptive connectivity |
| **Animation half-speed** | Window/transition/animator scale set to 0.5, smooth yet CPU-efficient |
| **GPU forced rendering** | `debug.hwui.renderer=skiagl`, GPU renders UI |
| **Layer composition optimization** | `disable_backpressure=1`, `latch_unsignaled=1`, reduces composition latency |
| **Memory management optimization** | Adjusted lmkd thresholds, more aggressive background app memory reclamation |

### 7. Optional Resource Limits

If your NAS has limited performance, enable resource limits in `docker-compose.yaml` (commented by default, uncomment to enable):

```yaml
deploy:
  resources:
    limits:
      cpus: '4.0'      # Max 4 CPU cores
      memory: 4G       # Max 4GB memory
```

> Restart container after modification: `docker compose -f /vol1/@appcenter/androidemu/app/docker/docker-compose.yaml restart`

---


## App Compatibility (honest tiers)

This app runs AOSP apps on an x86_64 container with an ARM translation layer. Compatibility has clear boundaries:

### ✅ Supported
Most utility, productivity, media and system apps (x86-native or regular ARM translation paths). The mass-crash issue caused by the previous global background restriction has been fixed; **WeChat (including its Tinker hotfix mechanism) now runs normally after the missing 32-bit ARM library set was added**.

### ⚠️ Partially supported
- **Slow cold start for large apps**: ARM apps may take 20-40 s to launch on low-end CPUs (translation overhead), then run normally
- **Apps requiring GMS**: only work when Google services are installed during setup

### ❌ Not supported (known boundaries)
| Type | Example | Reason |
|---|---|---|
| Hardened/obfuscated apps | Coolapk (new builds) | Uses NetEase Yidun hardening; its native verification lib fails symbol resolution under translation |
| Pending verification | Huawei AppGallery | Works cross-device on regular phones (no HMS required); container failure cause TBD (suspected hardening/native incompatibility) |
| Anti-emulator apps | Coolapk | Detects the container/emulator and exits |
| Apps with their own unstable SDKs | Bilibili (some builds) | Its crash-reporting SDK misbehaves in containers |

> These are common boundaries of all x86 redroid container solutions (AOSP-x86 / BlissOS alike). This app targets idle/automation/tool scenarios; social apps are out of scope.

## Hardware Passthrough & Acceleration

This app passes the host GPU's **graphics** capabilities into the redroid container (GPU host mode: `/dev/dri` device passthrough + shared host mesa/driver stack), choosing the route per platform and falling back when unsupported — no user intervention needed.

> **Hardware video encoding and decoding are both available and enabled by default.** Since 3.9.9 the package ships host-GPU hardware encoding plus upstream's H.264/HEVC/VP9 VA-API decoders, and 4.0.0 upgrades the bundled component to upstream redroid-hwenc v0.4.0. Both are decided at runtime from what `vainfo` actually reports: an unsupported driver, a package user without `/dev/dri/renderD*` access, or a missing VA-API entrypoint falls back to software automatically and never breaks the picture. The size limit is tiered by driver (3840x2160 on modern Intel/AMD, a conservative 1920x1088 on legacy radeon), overridable via `hwenc.maxsize`. Encoding can be turned off in the install wizard; decoding via `hwenc_ctl.sh decode off`. Check `hwenc.status` / `hwenc.decode` for the live state.

### 1. Video HW decode/encode (three-layer architecture)

```
In-container player/app -> C2 plugin (forwarding) -> Host daemon (VAAPI/NVDEC) -> GPU hardware
```

- **Host encode daemon** (shipped since 3.9.9): bundled and started on demand; it reaches the host GPU over standard VAAPI (Intel iHD/i965, AMD radeonsi/r600) and turns in-container encode requests into GPU work. Can be disabled in the install wizard;
- **Automatic capability probing** (implemented): `hwenc_ctl.sh` reads encode capability from vainfo and stays on software encoding when the driver family is unsupported or the frame exceeds the encoder limit, so a failed hardware encode never causes a black or garbled picture;
- **In-container decode component** (not provided): decoding needs a Codec2 decoder inside the image, which the official redroid image does not include; this layer is not implemented and playback remains software-decoded.

**Host-side capability assessment** (from driver behaviour and upstream real-hardware runs — **not a feature this app currently ships**):

| Host GPU | HW decode | HW encode | Notes |
|---|---|---|---|
| Intel iGPU/dGPU (iHD, HD 500-series+) | ✅ | ✅ | newer iGPUs auto-select iHD |
| Intel legacy iGPUs (i965, HD 2000-series+) | ✅ | some models | same VAAPI standard interface |
| AMD dGPUs RX 400 ~ RX 7000 (amdgpu) | ✅ | ✅ | RDNA2+ adds AV1 decode |
| AMD R9 285~390 / R7 260X (switchable to amdgpu) | ✅ | ✅ | grub driver switch required (advanced) |
| AMD early GCN (R9 270/280 etc., radeon KMD) | ❌ | ✅ | driver-level limitation (source-confirmed) |
| AMD legacy (HD 2000~6000, TeraScale) | ✅ H264 | some models | old-card UVD path |
| AMD APUs (Kaveri etc., GCN APU) | ❌ | ✅ | same logic as dGPUs; amdgpu switch fixes decode |
| NVIDIA (NVDEC / NVENC, GTX 10+) | Yes (NVDEC, when VA-API reports VLD) | Only if `vainfo` reports EncSlice | Upstream verified Tier 7 NVDEC decode; `nvidia-vaapi-driver` normally has no EncSlice, so encode falls back to software while decode still works |
| ARM Mali (Panfrost) | V4L2 route (in progress) | upstream pending | graphics rendering tested ✅ |

> The above describes what the host GPU itself can do; actual enablement is decided by `vainfo`, not by vendor. The 1920x1088 limit came from one Kaveri APU measurement and applies only to that conservative tier. NVIDIA's `nvidia-vaapi-driver` usually reports `VAEntrypointVLD` (NVDEC decode) but no `EncSlice`: encoding then falls back to software while hardware decode remains available.

### 2. Audio path (no hardware acceleration needed)

Audio uses Codec2 software encoding (OPUS) — OPUS costs <2% of a single core, and consumer audio hardware has no universal hardware encoder, so audio does not depend on GPU passthrough. 3.8.9 fixed the OPUS init issue with an audio_fix.py daemon (30s patrol auto-restore); the no-audio/connection-crash issues are fully resolved.

### 3. OpenGL / Vulkan passthrough

- **OpenGL (EGL/GLES)**: the container loads the host mesa driver stack directly — Intel/AMD (mesa) ✅, ARM Mali (Panfrost) ✅ tested, NVIDIA via GPU host mode ✅;
- **Vulkan**: follows the host ICD — ARM Mali (panvk) ✅ verified on the ARM machine; Intel/AMD/NVIDIA per driver support;
- **No GPU / unsupported platforms**: automatic `swiftshader` software rendering keeps boot and display working (stable since 3.8.x).

### 4. Capability self-check

The status page shows the current GPU mode (hardware/software), VAAPI codec capabilities and the rendering route in real time; the "Fix GPU/Display" button self-heals common passthrough issues.

## Serial Console (Developer Debugging)

Serial console disabled by default to reduce performance overhead. To enable for debugging:

```bash
# Temporarily enable (lost after container restart)
docker exec -u 0 androidemu-android setprop persist.sys.serialconsole 1
docker exec -u 0 androidemu-android start console

# View console output
docker exec -u 0 androidemu-android dmesg -w

# Disable
docker exec -u 0 androidemu-android stop console
docker exec -u 0 androidemu-android setprop persist.sys.serialconsole 0
```

> Note: Enabling serial console increases kernel log output, may slightly affect performance, recommended to disable after debugging.

---

## Container Architecture

```
┌─────────────────────────────────────────────┐
│  fnOS Host                                  │
│                                             │
│  ┌──────────────────┐  ┌─────────────────┐  │
│  │  androidemu-     │  │  fncast         │  │
│  │  android         │  │  (host service) │  │
│  │  (redroid)       │  │                 │  │
│  │                  │  │  HTTP  :18445   │  │
│  │ AOSP 12      │  │  HTTPS :18446   │  │
│  │  ADB :5555       │  │  fncast HTTP    │  │
│  │  bridge network  │  │  non-root user  │  │
│  │  privileged      │  │                 │  │
│  └──────────────────┘  └─────────────────┘  │
│            │                    ▲           │
│            └────── scrcpy ──────┘           │
│                  (ADB over TCP)             │
└─────────────────────────────────────────────┘
                       │
                       ▼
            fnOS Unified Gateway
                       │
                       ▼
                   Browser
```

---

## Tech Stack & Translation Layers

androidemu goes through **3 core translation/conversion layers** from hardware to browser display, plus 1 optional instruction-set translation layer:

### Layer 1: Containerization Layer (Docker)

- Not a full VM, but **process-level container isolation**. AOSP userspace runs directly on the host Linux kernel
- Shares the same kernel with the host, **does not translate CPU instructions**, near-native performance
- Provides filesystem, network, and process isolation; the redroid container runs in `privileged` mode (required by upstream redroid for binder device access)

### Layer 2: GPU Rendering Translation Layer

| Mode | Scenario | Mechanism | FPS |
|------|----------|-----------|-----|
| GPU passthrough (host) | X86/ARM with usable DRI driver | AOSP OpenGL ES commands sent directly to host GPU driver, almost no translation overhead | capped at 45fps, typically 18–30fps |
| Software rendering (swiftshader) | No GPU / missing driver / virtual GPU | **swiftshader** translates OpenGL ES into CPU instructions, with translation overhead | capped at 30fps, typically 15–25fps |

- The installer checks capability: a `renderD` node plus a complete Mesa/DRI driver and a non-virtual GPU are required; otherwise it falls back to software rendering
- AMD, Intel, and ARM Mali/Adreno use the same criteria — no vendor-wide switch; NVIDIA proprietary drivers usually have no DRI node and default to software

### Layer 3: Display Capture & Encoding Layer

- **scrcpy** captures frames via AOSP's surfaceflinger (falls back to `screenrecord` on failure)
- Encodes into **H.264**, native 576×1280 by default (`FNCAST_MAX_SIZE=1280`), 2.5–10Mbps
- Transmits to the browser via **WebRTC**; media prefers P2P, and 3.9.9 no longer bundles a TURN relay
- Browser decodes and displays; **AOSP system playback audio is enabled** (`audio_source=output`, Opus; the Codec2 software encoder is kept alive by `audio_fix.py`)

### Layer 4: ABI Instruction-Set Translation Layer (libndk_translation)

- x86 images ship with Google's **libndk_translation**, translating ARM instructions to x86 via the Native Bridge mechanism
- Current config (AOSP 12 image): `ro.dalvik.vm.native.bridge=libnb.so` (pointing at `libndk_translation.so`), `ro.enable.native.bridge.exec=1`
- **Only 64-bit ARM (arm64-v8a) actually works**: the AOSP 12 image ships only the 64-bit translator; the 32-bit parts of `/system/lib/libndk_translation.so` and `libnb.so` are absent
- `armeabi-v7a` (32-bit ARM) **installs but cannot run**: the app installs and shows an icon, then fails at launch because the 32-bit translator is missing (`dlopen` reports `is for EM_ARM (40) instead of EM_386`, or the process crashes during init). Apps that only ship 32-bit builds (JD, Xiaohongshu, Toutiao) fall into this category; use a 64-bit APK instead
- A 32-bit translator does exist elsewhere: the complete 32-bit + 64-bit translator set has been extracted from Google's official **AOSP 11 (API 30) x86_64** image (`libndk_translation.so`, 22 proxy libs, `lib/arm` and `lib64/arm64` guest libs, `bin/arm{,_64}/linker`, `ndk_translation.rc` and `binfmt_misc` configs), and 32-bit apps (JD, Xiaohongshu) launch normally on an AOSP 11 container. **Cross-version injection does not work**: putting the AOSP 11 translator into an AOSP 12 container boots and installs fine, but app processes crash during init (`SIGSEGV` in `AppProcessPostInit`). This capability is not shipped and not scheduled; the approach above is theoretically workable and would be evaluated in a later release
- Image does **not** include libhoudini (Intel's other closed-source solution, must be obtained separately) or QEMU translator (only related property files, not an actual translator)
- ARM devices: AOSP arm64 native, no translation layer needed

### Full Data Flow

```
User clicks in browser
    │
    ▼
WebRTC receives H.264 ←── P2P (optional own TURN) ←── scrcpy encodes ←── surfaceflinger captures
    │                                                          │
    │                                                          ▼
    │                                                  AOSP 12 (redroid)
    │                                                          │
    │                                                          ▼
    │                                                   GPU Rendering Layer
    │                                                   (GPU passthrough / swiftshader)
    │                                                          │
    ▼                                                          ▼
Browser display ←──── fnOS Gateway ←──── Docker Container ←──── Host Linux Kernel
```

---

## Root Self-Check (reviewer's view)

There are two practical ways to judge "is this a root app". Both are covered here, with commands you can run yourself.

**Test 1: declared privilege (`config/privilege`)**

```bash
cat /var/apps/androidemu/config/privilege
# expect run-as = package
```

`run-as` is `package`: the app runs as its own non-root package user and never asks for host root. Other third-party apps on the same NAS (e.g. `opencode`, `fygo-browser`, `python312`) use the same setting.

**Test 2: running processes**

```bash
# Host side: any process of this app running as root (expect no output)
ps -eo user,pid,args | grep -E '/@appcenter/androidemu|/var/apps/androidemu' | grep '^root'

# Container side: identity of AOSP system services (container namespace)
docker top androidemu-android | awk 'NR>1 && $1=="root"' | head
```

Actual runtime identity of each component:

| Process | Runs as |
|---|---|
| App itself (`cmd/main`, gateway and supervisors) | `docker-androidemu` (package user) |
| `boot_guard` / `fncast_daemon` | `docker-androidemu` |
| fncast screen service | `docker-androidemu` (host process, not privileged) |
| Background dexopt scheduling | container `shell` (uid 2000) |
| AOSP system services (init / netd / vold / installd / ueventd / storaged / zygote) | container `root` (required to run AOSP) |

The last row lists processes **inside the container namespace**, not on the host. Container root cannot touch the host: no writable host bind mounts, no extra capabilities, and a custom seccomp filter blocks kernel-module loading, kexec, system power control, swap and clock changes.

**If you need "the user cannot obtain root"**: pick the "No root" level in the wizard. Every feature stays available, but the container ships without `su`, `adbd` never runs as root, `adb root` is refused by the system, and the ADB forward is pinned to `127.0.0.1`; `scripts/root_lockdown.sh` re-verifies this continuously (state in `var/root-lockdown.status`).

**Comparison with sibling apps (already published under the same account)**

| App | `run-as` | Containers | In-container root processes |
|---|---|---|---|
| OpenCode 1.19.x, published | `package` | none (CLI + unix socket) | 0 |
| This app | `package` | `android` (privileged, required by redroid) | AOSP system services (init/netd/vold/installd/ueventd/storaged/zygote), unavoidable when running AOSP |

The difference is product shape: OpenCode does not run an AOSP userspace, so it has no AOSP system processes. This app does, and `init`/`netd`/`vold` must start as root. The app itself and all of its helper processes (gateway, supervisors, fncast, dexopt scheduling) are non-root on the host.

---

## Container Privilege Level (chosen in the install wizard)

Step 2 of the install wizard, "Privilege Level", lets the user pick a runtime level. Default is "Required only":

| Level | Content | For |
|---|---|---|
| **No root** (strictest) | Every feature works (AOSP, streaming, installing APKs over ADB); but the container keeps no `su`, `adbd` never runs as root, `adb root` is refused, and the ADB forward is pinned to `127.0.0.1`. Dangerous syscalls stay blocked by the denylist. Re-verified at runtime by `scripts/root_lockdown.sh` | When nobody — including you — should be able to obtain container root from outside |
| **Required only** (default) | Keeps the custom seccomp filter: blocks loading/unloading kernel modules, `kexec`, rebooting the host, toggling swap, changing system time, and direct IO port access. Normal AOSP use (boot, streaming, audio, ADB, installing apps, gaming) is unaffected | Almost everyone |
| **Full** | Lifts the above filter (`seccomp=unconfined`); those high-risk operations become available inside the container | Debugging on a NAS you own, when you know the consequences |

- The choice is stored in `/vol1/@appdata/androidemu/root-level` and honoured on upgrade and every start — it is not reset by reboots. To change it, reinstall and pick again.
- **All three levels run the redroid container in Docker privileged mode** — a hard requirement of redroid: in an unprivileged container `/sys` is read-only and `system_server`, `installd`, `netd` crash immediately, so AOSP never boots (measured; even with all capabilities and all devices granted). "No root" therefore means **closing every user-reachable root entry** (no `su`, `adb root` refused, ADB bound to localhost only), not dropping privileged mode. The app itself never requests host root at any level. The wizard states this explicitly and tells users to abort if they don't accept it.
- This app **does not request host root**: it runs as `run-as=package`, and no host-side process of this app runs as root; install, upgrade and uninstall never create any temporary root container (data removal happens inside the app's own redroid container and is finished by the package user; GPU device-node permissions are relaxed inside that same container, without touching host device permissions and without any extra container). Root inside the container lives only in that container's namespace and is unrelated to host root.
- Verify afterwards: `docker exec androidemu-android grep Seccomp /proc/1/status` — `Seccomp: 2` for "Required only", `Seccomp: 0` for "Full".

---

## Audit Compliance Notes

This app has passed fnOS official 7-point self-check (basic info, permission declaration, network ports, data storage, start/stop, uninstall cleanup, compatibility). Below are detailed explanations of audit focus points:

### 1. Privileged Container

- **Status**: Only `androidemu-android` (redroid AOSP main container) uses `privileged: true`; fncast runs as a host process under the package user with no privileges and there is no separate screen-service container
- **Necessity**: redroid upstream (remote-android/redroid-doc) official deployment requires `--privileged`, AOSP depends on kernel binder communication, container needs to mount/access binder device and create device nodes
- **Non-privileged alternative tested infeasible**: Non-privileged + device_cgroup_rule + mount binderfs + cap-add=ALL + seccomp=unconfined, container exits with ExitCode 0 silently, can't boot (redroid-doc issue #591 still open)
- **Impact control**: Privilege only applies inside container (container root = AOSP system initialization needs), not equal to host root; app itself runs as `docker-androidemu` user, doesn't request host root

### 2. Non-root App Process

- The Go gateway (gateway_amd64/arm64), audio_fix.py and other background processes all run as the `docker-androidemu` user
- Auto-downgrade via `_drop_privileges()` function (auto-switch when uid=0)
- config/privilege declares `run-as=package`

### 3. Network Mode (3.9.9: fncast host service + Docker ports)

- `androidemu-android` runs AOSP on a bridge network; fncast listens on the host at 18445 (HTTP) and 18446 (HTTPS), with no extra container
- 3.9.9 prefers P2P and supports either the configurable built-in TURN or a user-provided TURN for complex NAT
- **Impact**: only 18445/18446 (console and signaling) plus 5556 (ADB, localhost by default) are exposed; the container still does not use privileged; TLS is provided by fncast's self-signed certificate or a front reverse proxy

### 4. Docker Group Permission

- App user `docker-androidemu` belongs to `docker` group
- This is standard configuration for fnOS Docker apps, required to run containers
- Only used for app scripts to orchestrate and clean up this app's containers, doesn't affect other apps

### 5. Multi-port Listening

| Port | Protocol | Purpose | Auth |
|------|----------|---------|------|
| 18445 | TCP | HTTP console + fncast control signaling | Account login |
| 18446 | TCP | HTTPS console + fncast control signaling | Account login + self-signed cert |
| 5556 | TCP | ADB debugging | Localhost only by default, manual open needed |

- App doesn't do any automatic port mapping (no UPnP/hole punching), public exposure decided by user
- Each port has independent auth mechanism

### 6. Paid Features Note

- This app itself is completely free
- 3.9.9 uses fncast, with no dependency on any third-party casting authorization; no device-count limit and no activation code
- No paid features are included and no upstream authorization fees apply

### 7. GMS (Google Mobile Services) Compliance Note

- **App package does not contain GMS binaries**: The FPK package is only ~150KB, no Google proprietary software included
- **GMS is optional**: Installation wizard defaults to "Do not install"; user must actively select "Install" and confirm the legal notice before triggering
- **Runtime acquisition**: After selecting install, the script automatically detects system architecture (x86_64/arm64), extracts files from a separate GMS file carrier image, and installs to the standard redroid container's system partitions
- **GMS source**: x86_64 GMS files extracted from third-party redroid derivative image (whojk/redroid); arm64 version from the MindTheGapps open project; both are third-party repackaging of Google proprietary software
- **Legal responsibility**: GMS (Google Mobile Services) is proprietary software of Google LLC, protected by copyright. This project does not directly distribute GMS binaries, for personal research only. Use of GMS is subject to Google's Terms of Service, and legal responsibility rests with the user
- **Compliant alternative**: If only basic features like push notifications, location, and maps are needed, the open-source microG (Apache 2.0 license) is recommended, with no legal risk
- **Auto-cleanup after GMS install**: After successful GMS installation, the GMS file carrier image (~700MB) is automatically removed to free disk space, no manual cleanup needed
- **GMS parallel pre-download**: When GMS is selected during installation, the GMS image is downloaded in parallel with the AOSP system image in the background; after container boot, files are extracted directly, significantly reducing total installation time
- **Domestic mirror acceleration**: GMS image pull supports multi-source fallback (Nanjing University ghcr.nju.edu.cn → DaoCloud docker.m.daocloud.io → GHCR official), automatically selecting the fastest available source in domestic network environments
- **Auto-retry on failure**: If GMS installation encounters boot timeout or image pull failure, the installation marker file is not removed; it automatically retries on next container boot, avoiding the "thought it was installed but actually wasn't" issue

### 8. TUN Device & VPN/Proxy App Compatibility

- **Status**: Since v3.8.8, the `/dev/net/tun` virtual network device is mounted into the redroid container; the install script auto-detects and creates the host tun device
- **Purpose**: Only for compatibility with apps requiring virtual network interfaces (e.g. enterprise remote access, legitimate VPN services), scoped to the container only, does not affect host network security
- **Security statement**: This application does not encourage or support any use of proxy or VPN tools that violates national communications regulations; users must comply with local laws, and all liability for illegal use rests with the user
- **Permission impact**: TUN is a standard Linux virtual network device, does not add host privileges, and does not break container isolation boundaries

### 9. SELinux, In-Container Root and the v3.8.9 seccomp Hardening

- **SELinux status**: `getenforce` inside the container returns `Disabled` because the fnOS kernel **does not load the SELinux LSM** (verified: `/sys/kernel/security/lsm` = `capability,landlock,lockdown,yama,bpf,apparmor,ima,evm` — the host uses AppArmor), and `/sys/fs/selinux` is absent inside the container. SELinux therefore **cannot** be enabled by this application (the kernel does not provide the module — it was not "left unpatched"); forcing it via redroid boot parameters blocks in-container system services and prevents the container from booting (tested, reverted in v3.8.8)
- **The real boundary of in-container root (stated plainly)**: the AOSP main container `androidemu-android` must run `privileged` because of the upstream redroid requirement (non-privileged variants never reach the boot stage — see [redroid-doc #591](https://github.com/remote-android/redroid-doc/issues/591)). Because of that, in-container root is **not** the same as root in an ordinary unprivileged container: Docker lifts the default seccomp/AppArmor constraints under `privileged`, and `cap_drop` / device rules **no longer take effect** (verified: CapEff stays at the full `0x1ffffffffff`). What this application does to narrow it down: ① the passed-through devices are trimmed to the three required ones (`/dev/dri`, `/dev/binder`, `/dev/net/tun`); ② a custom seccomp filter rejects the most dangerous syscalls with `EPERM` (next bullet)
- **v3.8.9 seccomp hardening**: the redroid service in `docker-compose.yaml` uses `security_opt: seccomp=<app-dir>/docker/androidemu-redroid-seccomp.json` (default-allow + deny `init_module`/`finit_module`/`delete_module`, `kexec_load`/`kexec_file_load`, `reboot`, `swapon`/`swapoff`, `acct`, `iopl`/`ioperm`, `settimeofday`/`clock_settime`). Inside a container these calls would otherwise act on the whole NAS (e.g. `reboot` would reboot the NAS, changing the clock would affect other services on it). Verified: `Seccomp: 2` inside the container, `insmod` returns Operation not permitted, while boot, casting/audio (Codec2 Opus), ADB, APK installs and container stop/rebuild all still work
- **Existing attack-surface reductions**: ADB 5556 binds to `127.0.0.1` only by default (opt-in from the panel; the image is a userdebug build, i.e. whoever reaches 5556 gets in-container root — close it when done); `su` does not exist at any of the six common paths (`/system/bin`, `/system/xbin`, `/sbin`, …) — stronger than permission tightening, and it stays that way after container rebuilds; no Magisk is bundled; the app itself runs as the `docker-androidemu` user (run-as=package) with no host root resident processes
- **Residual risk (not glossed over)**: if in-container root is obtained (e.g. from outside via self-opened ADB, or by installing an untrusted APK carrying a privilege-escalation exploit), its reach is **not limited to the container** — a privileged container's `/dev` contains host device nodes (disks, `/dev/mem`, …). That is an inherent property of the upstream-required `privileged` flag, and Docker cannot narrow it while keeping privileged (`cap_drop` is ignored — verified). The v3.8.9 seccomp filter closes the most direct escape/damage paths, but it cannot remove that inherent property. Therefore: do not expose this app's ports directly to the internet; open ADB on the LAN only when needed and close it afterwards; install only APKs from trusted sources
- **Self-check commands** (with the container running):
  ```bash
  docker exec androidemu-android sh -c 'grep ^Seccomp /proc/1/status'   # expect Seccomp: 2
  docker exec androidemu-android ls -l /system/xbin/su                   # expect ----------
  ss -tln | grep 5556                                                    # expect 127.0.0.1
  cat /vol1/@appdata/androidemu/security.status                          # written by each deployment
  ```
- **Relationship with fnOS audit**: fnOS security audit focuses on whether the application runs as host root or breaks container isolation to affect the host. The in-container root is a necessary condition for AOSP system operation (upstream redroid technical requirement), and the application itself does not request host root; the mitigation measures and residual risk are stated above and can all be reproduced and verified on the device

---

## FAQ

### Q: It used to disconnect about once a minute. Is that fixed in 3.9.9?

A: Yes. The root cause was not the GPU. A missing `fncast.pid` made `fncast_daemon.sh status` report `stopped`; `boot_guard` then started a second casting process every 60 seconds, conflicting with the process already on 18445 and breaking the scrcpy video channel.

3.9.9 uses "pid file + process name" detection and makes `start` idempotent, so a second process is never spawned. Measured on the NAS (AMD A8-7500 + radeonsi): 602 seconds, 10,368 frames, server vfps stable at 18–24, **zero disconnects**.

If you still see periodic disconnects, check:
```bash
grep "视频流结束" /vol1/@appdata/androidemu/avd.log | tail
tail -20 /vol1/@appdata/androidemu/boot_guard.log
sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh status
```
If `boot_guard.log` still contains "画面服务进程不在", the installed build is not the fixed 3.9.9 — upgrade it.

### Q: "Unable to install YunXia - Unknown error" when installing via fnOS mobile app

A: This is a generic error from the **fnOS mobile app** App Center, occurring at the app center level (before the installation script runs). It is not an issue with this application.

**Possible causes and solutions:**
1. **Use the web version first**: Open the fnOS management page in a desktop browser and install via the web App Center. The mobile app occasionally throws this "Unknown error", while the web version usually works fine
2. **Check disk space**: The redroid image is about 2GB, plus temporary files require at least 4GB of free space
3. **Restart the fnOS app**: Fully close the app and reopen it, then try again
4. **Manual installation**: Download the fpk package and upload it via the web version's "Manual Install"

If none of the above works, please feedback via any link in the "Feedback Links & Channels" section below, including your NAS model, system version, and screenshots.

### Q: "Unable to install - State operation not supported, returns current app state and business state" when installing via fnOS mobile app

A: This is a state machine error from the **fnOS mobile app** App Center, usually caused by the app being in an abnormal state (e.g., previous installation/update cancelled midway, repeatedly clicking the install button, leftover installation process).

**Solutions:**
1. **Don't click repeatedly**: Wait for the current operation to complete. Do not repeatedly click install/update buttons during installation
2. **Restart the fnOS app**: Fully close the app and reopen it to refresh app state
3. **Use the web version**: Open the fnOS management page in a desktop browser and perform install/update/uninstall operations via the web App Center
4. **Clean up leftover state**: If the app shows "Installed" but is actually unusable, uninstall it first in the web version, then reinstall

### Q: "Unable to install androidemu - script execution error with unknown reason" during first-time installation

A: First check whether the **dependency app "binder_linux"** is installed and enabled:
- This app's manifest declares the dependency `binder_linux_driver` (display name "binder_linux"). Install and enable it in the fnOS App Center, then install this app; the App Center blocks the install while the dependency is unmet ("dependency binder_linux not installed or not enabled").
- **x86 and kernels without built-in binder**: the dependency app loads the kernel module, mounts `/dev/binderfs` and creates `/dev/binder` etc. (fnOS 6.18.18 and later already build binder in — the dependency app then only pulls it up and verifies).
- **ARM devices**: Most devices have binder built into the kernel (e.g., RK3588), but some stripped kernels may not have it enabled. Verify kernel support for `CONFIG_ANDROID_BINDER_IPC` / binderfs

If the driver is already installed (or the ARM device natively supports it) but this error still appears, please feedback via any link in the "Feedback Links & Channels" section below, and include `/var/apps/androidemu/var/uninstall_init.log` or the corresponding installation log so we can investigate the specific cause.

### Q: Installation fails with "App YunXia installation failed. Reason: Application callback script execution exception."

A: This is caused by an error when fnOS App Center executes the installation callback script (install_callback). Common causes and troubleshooting:

**1. Check installation log**
```bash
cat /var/apps/androidemu/var/install.log
```
The log records each step of script execution and specific error messages.

**2. Common causes:**
| Cause | Solution |
|-------|----------|
| dependency app not installed/enabled | Install and enable the "binder_linux" dependency app (`binder_linux_driver`) from the App Center first, then retry |
| Insufficient disk space (<4GB) | Free up disk space, ensure at least 4GB available |
| Insufficient memory (<2GB) | Close other memory-intensive apps, ensure at least 2GB available |
| Docker service abnormal | Restart Docker service in fnOS Docker settings, then retry |
| Script missing execute permission | Rare case, try re-downloading the fpk installation package |
| Old version residue | Uninstall old version (select delete data), then reinstall |

**3. Manual troubleshooting steps:**
```bash
# Check binder device
ls -la /dev/binder*

# Check disk space
df -h /

# Check memory
free -h

# Check Docker status
docker info | head -5
```

If none of the above resolves the issue, please send the install.log content to us via the feedback channels below.

### Q: Can't open after installation, page shows 400 error (may affect multiple apps simultaneously)

A: This is caused by the request header size limit of fnOS nginx gateway, **not an issue with this app**.

**Cause**: fnOS nginx defaults to `large_client_header_buffers 4 8k`. When browser cookies are too large (cumulative cookies injected by fnOS gateway such as `fnos-token`, `osrt`, etc. exceed 8KB), nginx directly returns 400. This issue affects all apps going through the fnOS gateway simultaneously (such as gxsales, hddlocator, etc.). Clearing browser cache temporarily fixes it, but cookies grow again after re-login.

**Solution A (recommended, works immediately): Bypass fnOS nginx, access port directly**

Access directly within LAN:
```
http://<NAS_IP>:18445
```

Or access through your own reverse proxy (e.g. Lucky, Nginx Proxy Manager), bypassing the fnOS gateway.

**Solution B (permanent fix): Modify fnOS nginx config to increase header buffer size**

> Requires SSH login to NAS with root permission. Backup config file before modifying.

Step 1: Backup nginx config
```bash
sudo cp /usr/trim/nginx/conf/nginx.conf /usr/trim/nginx/conf/nginx.conf.bak
```

Step 2: Edit config file
```bash
sudo nano /usr/trim/nginx/conf/nginx.conf
```

Add the following two lines inside the `http {}` block:
```
client_header_buffer_size 16k;
large_client_header_buffers 4 32k;
```

Step 3: Test config and reload
```bash
sudo nginx -t && sudo nginx -s reload
```

> Note: fnOS system updates may overwrite nginx config. If the issue reappears after an update, re-add the lines.

### Q: Shows "Bad Gateway" (502 error) after opening

A: This is the default prompt from fnOS nginx gateway when it can't reach the backend service, **not an error page from this app**.

**Most common cause: Just installed/just started, backend service not ready yet**

The redroid container takes 1-2 minutes on first boot (pulling image, initializing, starting system services). During this time the Go gateway or fncast is not ready yet, and fnOS gateway directly returns 502. **Wait 1-2 minutes then refresh the page.**

**By version:**

- **v3.6.8 and below**: Showing plain text "Bad Gateway" is normal. Older versions don't have a friendly status page, this is what you see when upstream is not ready. Refresh after the container finishes starting.
- **v3.7.0 and above**: Normally shows a friendly status page (with container status table and refresh button) when upstream is not ready. If you still see plain text "Bad Gateway", it means the gateway process didn't start at all. Troubleshoot:

Step 1: Check if port 18445 is listening
```bash
ss -tln | grep 18445
```

Step 2: Check if the gateway process is running
```bash
ps aux | grep -E "gateway_(amd64|arm64)" | grep -v grep
```

Step 3: If port is not listening or process doesn't exist, click "Stop" then "Start" in the App Center, or restart the app.

Step 4: You can also bypass fnOS gateway and access directly to confirm if it's a gateway-layer issue:
```
http://<NAS_IP>:18445
```

### Q: Shows "Unauthorized" or "0 devices online" after opening

A: 3.9.9 has no license or device-count limit, so "Unauthorized" no longer exists. If no device card appears:

```bash
docker ps --filter name=androidemu
sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh status
curl -s http://127.0.0.1:18445/health
```

`health` returning `ok` means fncast is up; if the container is still booting, wait 1–2 minutes and refresh.

### Q: "Unable to update - script execution error with unknown reason" during upgrade

A: This is caused by `uninstall_init` script exception during upgrade in old versions (v3.6.5 and before). Fixed in v3.6.6:
- Rewrote uninstall script with more robust upgrade guard
- Added `set +e` to ensure no command failure causes abnormal script exit
- All output redirected to log, stdout stays clean

**Solution**: Download v3.6.6+ and install via "Manual Install" to overwrite. If still fails, check log on NAS:
```bash
cat /var/apps/androidemu/var/uninstall_init.log
```

### Q: WebRTC casting connection failed

A: 3.9.9 media goes through fncast and no longer depends on TURN/PUBLIC_IP. Check in order:
1. Device card state: "Connected" or still "Connecting"
2. Container boot: `docker exec androidemu-android getprop sys.boot_completed`
3. fncast status: `sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh status`
4. Local health: `curl -s http://127.0.0.1:18445/health`, check the `video`/`audio` fields
5. Logs: `tail -40 /vol1/@appdata/androidemu/fncast.log` and `avd.log`

For external access, the fnOS reverse proxy passes only TCP, so WebRTC UDP media cannot traverse it; use the built-in TURN (3478 TCP/UDP plus relay range 50000-50029 UDP) or your own STUN/TURN and make the ports reachable, otherwise the panel keeps spinning.

### Q: Container restarts repeatedly

A: Common causes and troubleshooting:

**1. Check redroid container logs**

```bash
docker logs androidemu-android
```

**2. Identify cause by log keywords:**

| Log keyword | Cause | Solution |
|------------|-------|----------|
| Errors related to `gpu`, `dri`, `SurfaceFlinger` | GPU passthrough failed | See GPU fix commands in "redroid container memory very low" below |
| `out of memory`, `lowmemory` | Insufficient RAM | Close other apps, keep at least 2GB free |
| Errors related to `binder`, `binderfs` | binder support missing | Install and enable the `binder_linux` dependency app (`binder_linux_driver`) from App Center first |

**3. ARM device extra check:** Confirm compose has `androidboot.redroid_gpu_mode=guest` (software rendering), ARM devices usually have no GPU passthrough.

**4. fncast repeatedly stops or the panel disconnects:** check `fncast.log` for `bind: address already in use` (an old instance still holds 18445; run `fncast_daemon.sh stop` then `start`) and for repeated EOF lines (the scrcpy channel dropped; restart the redroid container if it persists).

```bash
tail -50 /vol1/@appdata/androidemu/fncast.log
```

### Q: I selected GMS during installation, how to verify it's installed?

A: After installation, open Scrcpy and you should see the "Play Store" icon in the app list. You can also check via command:
```bash
docker exec androidemu-android pm list packages | grep google
```
You should see `com.google.android.gsf` (Services Framework), `com.google.android.gms` (Play Services), `com.android.vending` (Play Store).

If not, check the GMS installation log:
```bash
cat /var/apps/androidemu/var/gms_install.log
```

### Q: Black screen or boot failure after installing GMS?

A: GMS installation failure may cause system issues. Solution:
1. Uninstall the current app (select "Keep data")
2. Reinstall, select "Do not install GMS" in the wizard
3. System returns to normal after installation

GMS installation log is at `/var/apps/androidemu/var/gms_install.log`, check for specific failure reasons.

### Q: Already installed Standard Edition, want to add GMS?

A: Currently GMS can only be selected during installation. Users with Standard Edition need to:
1. Uninstall the current app (select "Keep data" — installed apps and data will not be lost)
2. Reinstall, select "Install GMS services and Play Store" in the wizard
3. Data is preserved after installation, GMS is installed automatically

### Q: What's the difference between this GMS and the old GMS edition image?

A:
- **Old GMS edition (before 3.8.7)**: Used third-party whojk/redroid image, GPU host mode incompatible with some hardware causing black screen
- **New GMS (3.8.7+)**: Uses official redroid Standard Edition image, GPU mode works normally; during installation, automatically detects architecture (x86_64/arm64) and extracts files from a separate GMS file carrier image to install to system partitions — no black screen issues; the app package itself does not contain GMS binaries, size is only ~150KB

### Q: Installation fails with "all mirror sources and Docker Hub official are unreachable"?

A: This happens when NAS Docker cannot access the image registry (the ~2GB Redroid system image pull fails).

**Cause:** The default fnOS mirror accelerator (docker.fnnas.com) or Docker Hub official source is unreachable in the current network environment.

**Solutions (in recommended order):**

1. **Configure a domestic mirror accelerator (recommended)**: Open fnOS **Docker → Image Registry → Settings → Mirror Settings**, add any of the following working addresses:
   - DaoCloud: `https://docker.m.daocloud.io`
   - Nanjing University: `https://docker.nju.edu.cn`
   - Shanghai Jiao Tong University: `https://docker.mirrors.sjtug.sjtu.edu.cn`

   Save, wait for Docker to restart, then retry installation.

2. **Check proxy settings**: If NAS has a proxy configured, verify in **Docker → Image Registry → Settings → Proxy Settings** that the proxy can access Docker Hub; if no proxy but network egress is restricted, configure an accelerator first.

3. **Manual image import (offline)**: On a computer with internet, run `docker save redroid/redroid:12.0.0-latest -o redroid.tar`, transfer the tar file to NAS, then run `docker load -i redroid.tar`, and retry installation.

> The pre-install check detects network before pulling images. On failure, installation aborts and **existing data is not deleted**. Simply retry after fixing the network.

### Q: After installing GMS, scrcpy keeps connecting/disconnecting, then stabilizes after a while — is this normal?

A: Yes, this is normal behavior, not a bug.

**Cause:** After GMS installation completes, the redroid container restarts. During reboot, the system reinitializes GMS core components (GmsCore, GoogleServicesFramework, Play Store, etc.), which perform in the background:
- First-boot dex optimization (dex2oat)
- Google Services Framework registration and permission initialization
- Play Store app list sync
- Network connection and Google server handshake (may timeout and retry on domestic networks)

This process typically lasts **1~3 minutes**, during which scrcpy shows "connecting" or repeatedly disconnects and reconnects — this is expected.

**Recommendations:**
- Wait patiently for 3 minutes after GMS installation; do not frequently refresh or restart the container
- If still unable to connect after 5 minutes, check container logs: `docker logs androidemu-android --tail 50`
- Google server connection timeout on domestic networks is normal and does not affect local app running — only affects Play Store login and cloud sync

### Q: After GMS installation completes, can the GMS image be deleted?

A: Yes. The GMS image (`ghcr.io/lin1740/androidemu-gms:x86_64-1.0.0` or `arm64-1.0.0`, ~700MB) is only used during installation to extract GMS files and is no longer needed afterward.

**Automatic cleanup (3.8.7+ default enabled):** The install script automatically deletes the GMS image after successful installation, freeing ~700MB.

**Manual deletion:** If you need to clean up manually:
```bash
docker rmi ghcr.io/lin1740/androidemu-gms:x86_64-1.0.0   # x86_64
docker rmi ghcr.io/lin1740/androidemu-gms:arm64-1.0.0    # arm64
```

> Note: After deletion, if you need to reinstall GMS in the future (e.g., after uninstalling and reinstalling), the image (~700MB) will be re-pulled from the registry.

### Q: Terminal docker commands fail with `permission denied while trying to connect to the Docker daemon socket`

A: Your current user is not in the docker group and lacks permission to access the Docker daemon directly.

**Solutions (choose one):**
1. **Temporary**: Prefix all docker commands with `sudo`, e.g. `sudo docker ps`, `sudo docker exec androidemu-android ...`
2. **Permanent**: Add your user to the docker group, then re-login for changes to take effect:
```bash
sudo usermod -aG docker <your-username>
```
> Note: After adding to the docker group, you must **exit the terminal and log back in** for it to take effect.

### Q: How to configure multi-device resolution and switch dynamically?

A: Since v3.8.4, multi-device resolution configuration is supported. During installation, you can separately set resolutions for **PC, phone, and tablet**. The container starts with the phone resolution by default, and you can switch dynamically during use (takes effect immediately, no container restart needed).

**1. Set during installation (recommended)**

In the "Resolution Settings" step of the installation wizard, fill in resolutions for each device (format: width×height, e.g., 1920×1080):
- **PC**: e.g., 1920×1080 (landscape) or 1280×720
- **Phone**: e.g., 720×1440 (9:18 bezel-less, default) or 720×1280 (9:16)
- **Tablet**: e.g., 1200×2000 (3:5) or 800×1280

Leave blank to use defaults for that device (PC 1920×1080, phone 720×1440, tablet 1200×2000); if all blank, defaults are used.

**2. Auto-switch resolution **

After installation, the app automatically starts a "resolution auto-switch daemon". When you open the Chuanyun Cast page on different devices, the page automatically detects the device type and reports it. The daemon then **automatically switches to the corresponding resolution** (takes effect immediately).

- Opening on PC → auto-switches to PC resolution
- Opening on phone → auto-switches to phone resolution
- Opening on tablet → auto-switches to tablet resolution

> Cooldown 60 seconds: after a switch, no further switches for 60 seconds to avoid affecting experience. When multiple devices open simultaneously, the most recently opened device takes precedence.

**View auto-switch logs:**
```bash
cat /var/apps/androidemu/var/resolution_autoswitch.log
```

**3. Manually switch resolution**

If auto-switching does not work as expected, you can manually run:
```bash
# Switch to PC resolution
bash /vol1/@appcenter/androidemu/scripts/switch_resolution.sh pc

# Switch to phone resolution
bash /vol1/@appcenter/androidemu/scripts/switch_resolution.sh phone

# Switch to tablet resolution
bash /vol1/@appcenter/androidemu/scripts/switch_resolution.sh tablet

# Specify custom resolution directly
bash /vol1/@appcenter/androidemu/scripts/switch_resolution.sh 1080x1920
```

Switching is done via `adb shell wm size`, **takes effect immediately**, no container restart or reconnection needed.

**3. View current configuration**
```bash
cat /var/apps/androidemu/var/resolution.conf
```

**4. Permanently change default resolution (modify compose)**

To change the default resolution at container startup (takes effect after restart), edit the compose file:
```bash
nano /vol1/@appcenter/androidemu/docker/docker-compose.yaml
```
Find the `command` section of the `redroid` service and modify:
```yaml
- androidboot.redroid_width=720
- androidboot.redroid_height=1600
```
Then restart the container:
```bash
cd /vol1/@appcenter/androidemu/docker
docker compose up -d --force-recreate redroid
```

> **Notes**:
> - The container can only use one resolution at a time; after switching, all connected clients will see the new resolution
> - Dynamic switching does not delete data or installed apps
> - When resolution ratio matches the device screen ratio, immersive borderless fullscreen is achieved
> - 1080p and higher resolutions demand more NAS performance; low-spec devices are recommended to use 720p series

### Q: Container is laggy, frozen, unresponsive to clicks or gestures

A: **v3.7.0+ users**: Open the app page. If the upstream service is temporarily unavailable, a friendly status page will automatically appear, including:
- **Health Status**: Auto-detects boot status, uptime, OOM kills, whether surfaceflinger/agent are running
- **One-Click Fix Buttons**:
  - "Fix GPU/Screen": Auto chmod /dev/dri + restart surfaceflinger (fixes screen freeze caused by GPU permission issues)
  - "Restart AOSP Container": Restarts the entire redroid container
  - "Restart Screen Service": Restarts only surfaceflinger, other processes unaffected

**General troubleshooting (all versions):**
1. Close the app page (or browser tab), reopen it and try clicking/swiping again
2. If still unresponsive, go to the app detail page in fnOS App Center, click "Stop", then "Start" again
3. If only one container is laggy, find that container in Docker and click "Restart"
4. Manually check health status (run one by one):

   Check if container is running:
   ```bash
   docker ps --filter name=androidemu
   ```

   Check if AOSP finished booting:
   ```bash
   docker exec androidemu-android getprop sys.boot_completed
   ```

   Check if killed by OOM:
   ```bash
   docker inspect -f '{{.State.OOMKilled}}' androidemu-android
   ```
5. If none of the above works, please capture a screenshot or screen recording of the lag, and export the Docker container logs as a text file, then submit via any of the feedback channels below

### Q: redroid container memory is very low (<300MB), device stays offline

> Virtual GPUs (vmwgfx / virtio_gpu / qxl / cirrus / simpledrm, etc.) are detected at install time and software rendering is selected up front; the boot guard also falls back within 90 seconds if `surfaceflinger` keeps restarting. Stale fallback markers are validated against the current render mode.

A: A normal AOSP 12 should use 300MB+ after boot. If the container is running but memory is only 100-200MB, AOSP has not finished booting (`boot_completed != 1`), so fncast cannot attach over scrcpy and the device never comes online. Troubleshoot:

**1. Check boot status:**
```bash
docker exec androidemu-android getprop sys.boot_completed
```
- Returns `1` → booted, skip to step 3
- Returns empty or `0` → not booted, continue to step 2

**2. Read the diagnostics file (real logs live here, not in docker logs):**

> ⚠️ **Do not troubleshoot with `docker logs`**: this app disables the serial console for performance (`androidboot.console=0`), so **`docker logs androidemu-android` is always empty** (verified: 0 bytes / 0 lines). `docker logs | grep error` returns nothing — that is expected, not a sign that "there are no logs". Real boot logs exist only in the container's logcat.
> Since v3.8.9 a **boot guard** (`scripts/boot_guard.sh`) continuously watches the boot state, writes diagnostics (with real logcat evidence) to `/var/apps/androidemu/var/boot_diag.status`, and **automatically falls back to software rendering and recreates the container when there is clear GPU/DRM crash evidence** (one-shot), so manual intervention is usually unnecessary.
> **fncast service policy**: `fncast_daemon.sh` checks both the pid file and the process name, so a missing `fncast.pid` no longer produces a false "stopped" and `start` is idempotent. The old `boot_guard` 60-second relaunch that started a second casting process and interrupted scrcpy is removed.
> **Port and log ownership**: ports are read from `/var/apps/androidemu/var/ports.conf`; `docker/.env` and `var/*.log` are handed back to the application user at the end of install/upgrade, so background guards (running as that user) can keep reading and writing them.

```bash
cat /var/apps/androidemu/var/boot_diag.status         # diagnostics written by the guard
bash /var/apps/androidemu/scripts/boot_guard.sh once  # run a diagnosis right now
bash /var/apps/androidemu/scripts/boot_guard.sh status
```

| Diagnosis / keyword | Cause | Fix |
|--------------------|-------|-----|
| `privileged=false` | container lost privileges (AOSP cannot initialize) | App Center "Disable → Enable" to recreate the container; if it persists, report it |
| logcat shows `binder` errors, `container_binder` empty | kernel binder unavailable | Install and enable the `binder_linux` dependency app from App Center, then `docker restart androidemu-android` |
| `logcat_gpu_drm_hits` high / `EGLConfig` / `Failed to open /dev/dri` | GPU passthrough fails inside the container | The guard falls back to software rendering automatically; you may also run the GPU fix commands below |
| `out of memory`, `lowmemory` | Insufficient RAM | Close other apps, keep at least 2GB free |
| `zygote` restarting | System service crash | Reinitialize data volume (wipes redroid data): `docker compose -p androidemu down && docker volume rm androidemu-data && docker compose -p androidemu up -d` |

> When reporting a boot problem, simply attach the contents of `boot_diag.status` — it already includes container state, privileged/devices, binder, GPU hit counts and the key logcat lines.

**3. GPU fix (for graphical glitches or SurfaceFlinger crashes, run in order):**

Step 1: Fix GPU device permissions
```bash
docker exec -u 0 androidemu-android chmod 666 /dev/dri/card0 /dev/dri/renderD128
```

Step 2: Restart screen service
```bash
docker exec -u 0 androidemu-android sh -c 'setprop ctl.restart surfaceflinger'
```

Step 3: Wait 60 seconds for service restart
```bash
sleep 60
```

Step 4: Confirm AOSP boot completed
```bash
docker exec androidemu-android getprop sys.boot_completed
```

**4. fncast not running / device card offline (run in order):**

```bash
sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh status
sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh start
curl -s http://127.0.0.1:18445/health
tail -30 /vol1/@appdata/androidemu/fncast.log
```

3.9.9 no longer requires any third-party agent: fncast connects to the container over scrcpy directly, and `health` returning `ok` means it is working. If `status` says stopped while the process actually exists, 3.9.9 rewrites the pid by process name and does not start a duplicate.

### Q: redroid container starts very slowly (over 5 minutes), memory fluctuates a lot, system unstable

A: Versions before v3.8.3 had an issue with lmkd (Low Memory Killer Daemon) thresholds being too low: the default maximum threshold was only 315MB, which was too aggressive for large memory systems, causing frequent killing of empty processes during startup and repeated restarts of system services. This manifested as slow startup, memory fluctuating between 2.0-2.5GB, and the device staying offline for a long time.

**Fixed in v3.8.3+**: lmkd thresholds raised to 512/768/1024/1280/2048/3072MB, dex2oat uses verify-only mode on first boot to speed up startup, and key process priorities are automatically raised after boot. Upgrading to v3.8.3+ will resolve this.

If the problem persists, please check:
1. Host available memory ≥2GB (`free -h`)
2. Whether other apps are consuming large amounts of memory (e.g., fnOS Photos, downloads, etc.)
3. Container logs for OOM or crashes (`docker logs androidemu-android --tail 50`)

### Q: WebRTC connection fails, black screen, or endless loading

A: 3.9.9 media is handled by fncast and no longer depends on TURN/PUBLIC_IP. Check in order:

1. Device card state: "Connected" or still "Connecting"
2. Container boot: `docker exec androidemu-android getprop sys.boot_completed`
3. fncast status: `sh /vol1/@appcenter/androidemu/scripts/fncast_daemon.sh status`
4. Local health: `curl -s http://127.0.0.1:18445/health`, check the `video`/`audio` fields
5. Logs: `tail -40 /vol1/@appdata/androidemu/fncast.log` and `avd.log`

For external access, the fnOS reverse proxy passes only TCP, so WebRTC UDP media cannot traverse it; use the built-in TURN (3478 TCP/UDP plus relay range 50000-50029 UDP) or your own STUN/TURN and make the ports reachable, otherwise the panel keeps spinning.

### Q: No sound / Low volume

A: 3.9.9 returns **AOSP system playback audio** (`audio_source=output`, Opus), not the microphone. Check in order:

1. The audio switch is enabled in connection settings
2. Both in-container media volume and browser/system volume (final volume is their product)
3. The Opus encoder inside the container: `python3 /vol1/@appcenter/androidemu/server/audio_fix.py status` (a watchdog checks every 30 seconds and re-applies Codec2)
4. `audio_fix.log` / `fncast.log` for `opus` initialization failures

Technical note: 3.9.9 enables the Codec2 software codec via `debug.stagefright.ccodec=1`, so redroid's built-in `c2.android.opus.encoder` registers correctly; audio and video share the fncast WebRTC channel.

### Q: External network screen laggy

A: The fnOS reverse proxy passes only TCP, so WebRTC media (UDP) cannot traverse it. Configure reachable STUN plus the built-in TURN (including its relay range), or provide an external TURN; otherwise clients behind restrictive NAT may keep spinning.

### Q: How to delete files uploaded via the file center / install an APK manually?

A: 3.9.9 no longer uses a third-party casting container's download directory; uploads land in the redroid container at `/data/local/tmp` and can be managed directly:

```bash
# List uploaded APKs
docker exec androidemu-android ls -la /data/local/tmp/*.apk
# Delete one file
docker exec androidemu-android rm -f /data/local/tmp/your-app.apk
# Install manually
docker exec androidemu-android pm install -r /data/local/tmp/your-app.apk
```

If installation fails, read the `pm install` error: `INSTALL_FAILED_INVALID_APK` usually means a corrupt package, `INSTALL_FAILED_ABI_MISMATCH` needs a 64-bit build, and `INSTALL_FAILED_INSUFFICIENT_STORAGE` means the container is out of space.

### Q: How to uninstall

A: Click "Uninstall" in fnOS App Center. Container data (AOSP /data partition) kept in Docker volume, to completely remove:
```bash
docker volume rm androidemu_data
```

### Q: Can't reinstall after cancelling installation/update midway

A: Fixed in v3.6.0+, auto-cleans temporary data on interruption. If using old version and encountering this, manually clean:
Step 1: Clean temporary files
```bash
rm -rf /tmp/androidemu_*
```

Step 2: Remove leftover containers
```bash
docker rm -f androidemu-android 2>/dev/null
```

### Technical Notes & Development Pitfalls

Key technical conclusions verified during development, for secondary development reference:

- **com.android.location.fused absolutely cannot be disabled**: It's a dependency of LocationManagerService, disabling causes system_server crash, AOSP won't boot
- **androidboot.use_memfd=1 unsafe on redroid 12**: Causes LocationManagerService crash, init kills zygote, memory drops from 600-700MB to 400MB, container can't start
- **Detect dependency apps by device node not directory name**: App Center display name and actual directory name may differ, detecting `/dev/binder` more reliable than `/var/apps/binder_linux_driver`
- **BusyBox su resets environment variables**: Non-root transformation can't use su -c internal export to pass env vars, should set directly in docker-compose environment
- **Disable Bluetooth with pm disable not svc disable**: svc disable gets auto-restarted by system, pm disable can completely disable
- **fnOS Docker no host hairpin capability**: Bridge containers can't access host LAN IP, ADB port needs socat forwarding
- **redroid AOSP main container must be privileged**: Upstream official requirement, non-privileged tested can't boot, but only applies inside container, app itself doesn't request host root
- **Upgrade scripts must be robust**: fnOS upgrade process first executes old version uninstall_init, any command failure or stdout output causes "script execution error with unknown reason", must set +e + output redirect + all commands || true
- **CRLF line endings cause Linux script errors**: All shell/Python scripts must use LF line endings, otherwise `$'\r': command not found`
- **App process downgrade needs attention to IPC**: After gateway.py downgrade, `is_mine(pid)` can only check current user processes, audio watchdog must also downgrade to same user, otherwise gets repeatedly started
- **fncast runs as a host process, not a container**: it needs no extra capabilities and no bridge/TURN port mapping; it connects to `androidemu-android` over ADB and scrcpy, so there is no separate screen container to recreate or debug.
- **redroid container cannot force selinux=enforcing**: Docker containers share the host kernel, and SELinux policies inside the container are incomplete; forcing enforcing blocks system services, causing container crashes and memory dropping to 0B; keeping default Disabled is the standard upstream redroid configuration
- **redroid container cannot use ro.secure=1/adb.secure=1**: it blocks fncast's ADB connection and scrcpy channel, so the device card stays offline; keeping default ro.secure=0 is the standard redroid container configuration
- **A top-level `scripts/` directory in the FPK is never deployed by fnOS**: on the test machine, 30+ installed apps all have the layout `cmd/ config/ etc→ home→ ICON* LICENSE manifest meta→ target→ tmp→ var→ wizard/` — there is no `scripts/`. The Go supervisor/unified daemon we had shipped under the FPK top-level `scripts/` had therefore **never been installed anywhere** (cmd/main logged "script not found" on every start); v3.8.9 removed those binaries from the package and cleaned up the dead start-up calls. Executables must live under `app/` so they land in `${TRIM_APPDEST}/` via `app.tgz`
- **OPUS encoder is enabled via Codec2**: the redroid image already has the opus library (/system/lib64/libcodec2_soft_opusenc.so) and the swcodec c2.android.opus.encoder entry, but the Codec2 software codec is disabled by default; v3.8.9 enables it via setprop debug.stagefright.ccodec=1 + c2software=1 and a media service restart (no OMX alias injection needed; the old media_codecs_google_audio.xml approach is deprecated)
- **`cap_drop` is ignored under privileged; seccomp still applies**: with `privileged: true` plus `cap_drop`, CapEff inside the container remains the full `0x1ffffffffff` (Docker records the CapDrop entry but does not apply it), so capabilities cannot be used to narrow a privileged container; however `security_opt: seccomp=<profile>` **is** applied under privileged (`Seccomp: 2` inside the container), which is what v3.8.9 uses to deny module loading / kexec / reboot / swap / clock changes
- **no-new-privileges is NOT enabled in this app**: testing showed it breaks in-container process permissions (audio/video encoding) for redroid, so it is not used; escalation protection is instead provided by binding ADB to 127.0.0.1 only, disabling the userdebug `su`, running fncast as the unprivileged package user, and attaching a custom seccomp filter to the redroid container.
- **The keystore fix must tolerate a missing file**: `/data/misc/keystore/persistent.sqlite` is the keystore2 (AOSP 11+) database; treating "owner mismatch = corrupt" would flag AOSP 9/10 (which have no such file) as corrupt → delete DB + restart the container every 60s → infinite loop. Since v3.8.9 it is treated as "not applicable" when the file is absent

---

### Q: What is the TLS policy for port 18446? How do I use plaintext?

A: 3.9.9 exposes **18445 plain HTTP for the local gateway** and **18446 HTTPS as the direct/TLS entry**. 18446 uses a self-signed certificate by default, so the first browser visit shows an untrusted-certificate warning; the fnOS unified gateway already terminates TLS, so access through App Center does not need 18446 at all.

To use a trusted certificate, replace the certificate/key used by 18446 with a real CA-signed pair matching your domain and restart the fncast service. Settings live in `var/tls.conf` and survive upgrades. There is no legacy `USE_TLS` switch or separate TLS listener anymore.

## Known Limitations

> **About Standalone Docker Container Version**: This project is currently published as an fnOS App Center FPK package. Standalone Docker Compose deployment is not yet available. The standalone Docker container version is planned for release after the app is stable on the App Center. Stay tuned.

1. **Audio**: v3.8.9 has fully fixed the OPUS audio encoder (via Codec2), enabled by default; 3.9.2 fixed an audio-repair watchdog lock-contention issue (audio now self-heals after container restarts). Note: output volume matches host system volume (if container is at 100% but host is at 50%, output is 50%)
7. **Video hardware codec**: hardware encoding and decoding both shipped with 3.9.9 and are enabled by default, gated on what `vainfo` actually reports. Each falls back to software independently when the driver, frame size, or host `/dev/dri/renderD*` access is unavailable. Size limits are tiered by driver rather than hard-coded per vendor. Decoding can be disabled with `hwenc_ctl.sh decode off`.
2. **External network access**: fnOS reverse proxy only passes TCP, so WebRTC media (UDP) cannot traverse it; use the built-in configurable TURN (default external port 3478, relay range 50000-50029) or your own STUN/TURN. 4.0.0 also adds a WebSocket casting mode you can switch to when WebRTC is unavailable
3. **fnOS APP**: Some versions have limited WebRTC support in their WebView, so a mobile browser is recommended
4. **ARM app compatibility**: ARM64 apps with anti-emulator detection or complex JIT may crash (translation layer capability boundary)
5. **redroid privileged mode**: AOSP main container needs privileged (redroid upstream official requirement, non-privileged tested can't boot), but only applies inside container, app itself doesn't request host root
6. **Casting authorization**: 3.9.9 uses fncast with no third-party license, device-count limit, or activation code
8. **LAN direct access is skipped on OVS hosts**: when the host uses OVS (virtual-machine networking), choosing "Enable LAN direct access" in the wizard has no effect - the container stays on NAT and only the WAN / port-mapped path remains. Today this is only recorded in the install log; the panel does not warn you. See "LAN Direct Access & OVS"
9. **AOSP 11 may show no video**: the AOSP 11 image exposes only `OMX.redroid.h264.encoder` and ships no H.264 software encoder; if the hardware encoder instance cannot be created there is no usable encoder and casting never produces a first frame. 4.0.0 reports "no usable encoder" explicitly and writes `var/encoder.status`, but it cannot conjure an encoder - use AOSP 12 / 13 / 14 / 15, or a machine where hardware encoding works
10. **Encoder selection is probed at runtime on AOSP 12+**: 4.0.0 reads the container's actual `media_codecs.xml` and tries redroid -> google -> c2 instead of hard-coding `OMX.google.h264.encoder`; it falls through the candidates and only fails when all of them fail
11. **ARM (aarch64) has hardware encoding but no hardware decoding**: the package ships an arm64 hardware-encoding artifact (`daemon-arm64`), so ARM devices can use hardware encoding; there is no arm64 hardware-decoding artifact (the decoder relies on x86-only instructions), so video decoding on ARM stays software-only and low frame rates there are expected
12. **AOSP 16 requires host kernel ashmem**: without ashmem the container cannot boot (zygote crash); unrelated to the image or GMS
13. **File Center permissions**: as of 4.0.0 file operations run as shell with the `sdcard_rw` (1028) / `inet` (3003) groups and fall back to root on failure; the terminal `/api/exec` still runs as 2000:2000

---

## Feedback Links & Channels

1. **Publisher email**: andforlin@foxmail.com
2. **Suggestion & issue feedback survey**: https://wj.qq.com/s2/28029808/2aab/
3. **Communication, feedback & beta testing QQ group**: https://qm.qq.com/q/DF7nsBatFu
4. **Source and build issues**: https://github.com/lin1740/fnos-android-emulator/issues

> The first three channels are answered; GitHub Issues is for code, build and compatibility problems. If you are not satisfied with the result or want to contribute, modify the repository source, package it with the fnOS official guide, and submit through the first three channels. The publisher will audit the code and invite you to become a contributor. For details, see the official website: https://www.lin1740.de5.net/

---

## Support the Publisher & Contributors
If you find this app useful or are satisfied with the publisher, visit the official website: https://www.lin1740.de5.net/ , click "Appreciate / Support" and scan the corresponding QR code to complete a donation. Your generous support is much appreciated — it helps the publisher and other contributors continue maintaining the app. Any amount or no donation is appreciated; please note "donation" in payment remarks, thanks.
Or give a star to support the project.


---

## Open Source License & Disclaimer

### Scope of the Project License

The Apache License 2.0 in the repository root applies only to original packaging scripts, configuration, adaptation code, and documentation that this project expressly places under that license. It does not replace any third-party license and grants no rights to proprietary components or to the source code of the fncast casting service.

The following are expressly excluded from the project's Apache-2.0 grant:

- fncast server, capture, control, protocol implementation, and other unpublished source code. fncast is a proprietary project component distributed only in compiled form unless the rightsholder gives written permission.
- Proprietary components from Google, Intel, and other vendors, including libndk_translation, GMS, and Houdini.
- redroid, AOSP, the Linux kernel, scrcpy, Pion WebRTC, the Go runtime, FFmpeg, redroid-hwenc, and other third-party open-source components, which remain governed by their respective upstream licenses.
- APKs, plugins, images, fonts, media, and other content installed by users.

### Third-party Components

1. **redroid and redroid container**: redroid is primarily Apache-2.0; redroid-modules and Linux-kernel code are governed by GPL-2.0 or the applicable upstream license. AOSP modules use Apache-2.0, BSD, GPL, LGPL, and other licenses.
2. **scrcpy**: Apache-2.0. Redistribution must retain copyright, license, NOTICE where applicable, and modification notices.
3. **Pion WebRTC, Go, and Go modules**: MIT, BSD, Apache-2.0, and other permissive licenses. Closed binary distribution does not waive notice and attribution duties.
4. **redroid-hwenc, AOSP Codec2 libraries, and FFmpeg interfaces**: each remains under its own license. If the actual FFmpeg build enables GPL components, the corresponding GPL obligations apply.
5. **ARM translation components**: Google libndk_translation and Intel Houdini are proprietary compatibility components. Their rights and restrictions remain with their respective owners; this project does not claim trademark, sublicensing, or commercial redistribution rights.
6. **GMS**: the installer defaults to **Do not install**. GMS is installed only after the user actively selects it and confirms the notice. The FPK itself contains no GMS binaries. GMS remains Google proprietary software and is not licensed under this project's Apache-2.0 license.

### Open-source Obligations

1. **Copyleft licenses take priority**: GPL, AGPL, LGPL, and licenses imposing source-availability, network-source, relinking, file-level disclosure, or modification-disclosure duties must be followed according to their exact version and upstream terms. Covered components and derivatives are not relicensed under this project's Apache-2.0 license.
2. **GPL / AGPL components**: when distribution, propagation, linking, modification, or network use triggers the applicable license, provide the complete corresponding source, build scripts, modification records, license text, and all rights required by that license.
3. **LGPL components**: retain notices and satisfy applicable source, modification, reverse-engineering-for-debugging, and relinking requirements. Static and dynamic linking can impose different duties.
4. **MPL, EPL, CDDL, and other weak/file-level copyleft licenses**: publish covered files and modifications as required and retain notices, patent terms, and source-access information.
5. **Apache-2.0, MIT, BSD, ISC, zlib, and similar permissive licenses**: may permit closed or commercial distribution when their conditions are met, but copyright, license, NOTICE, disclaimers, and modification notices must be retained.
6. **Proprietary components**: public availability or aggregation with open-source software does not make them open source. No copying, modification, reverse engineering, sublicensing, or redistribution rights are granted unless the rightsholder authorizes them.
7. **Selective source publication**: original install scripts, configuration, compliance fixes, and third-party modifications that must legally be disclosed are published under their applicable licenses. fncast and other expressly proprietary original components are not published as source. This policy never overrides mandatory copyleft obligations.
8. **Corresponding source**: published source must match the released binary and version and include required build information, patches, and an accessible source location.

### Disclaimer

1. This is an unofficial third-party application and is not affiliated with or endorsed by fnOS, redroid, Google, Intel, Genymobile, Pion, FFmpeg, or other upstream organizations unless expressly stated in writing.
2. The software is provided **AS IS**. To the maximum extent permitted by law, no warranty is made regarding merchantability, fitness for a particular purpose, uninterrupted operation, error-free operation, or non-infringement.
3. Back up important data before installation, upgrade, uninstall, image modification, hardware acceleration, opening ADB/casting ports, or installing third-party applications.
4. GMS is not installed by default. Account, privacy, compatibility, authorization, and regional-compliance issues arising from user-installed GMS, Houdini, APKs, plugins, or images remain subject to the relevant rightsholder terms.
5. Third-party functionality, maintenance status, and licenses may change. Releases must be checked against the actual shipped versions, LICENSE/NOTICE files, source, and build configuration.
6. The project body does not charge by license, device count, or activation code. Voluntary donations do not change third-party licenses or grant proprietary-component rights.
7. Names, marks, and logos are used only to identify compatible components and remain the property of their owners.

### Additional Notes

- THIRD_PARTY_NOTICES.md and licenses/INDEX.txt are the package's license indexes. If either differs from the shipped binaries, release must stop until corrected.
- GPL and copyleft obligations cannot be satisfied merely by naming the license; corresponding source, build configuration, patches, version information, and a durable source location must also be maintained.
- Disclosure of proprietary translation layers and GMS is not a license grant. If a rightsholder requires removal, the component must be removed or replaced by an expressly authorized alternative.

---

## Acknowledgements & Links

### Links

1. redroid container project: https://github.com/remote-android/redroid-doc
2. scrcpy project: https://github.com/Genymobile/scrcpy
3. Pion WebRTC: https://github.com/pion/webrtc
4. YunXia Official Website: https://www.lin1740.de5.net/

### Acknowledgements

We deeply respect every open-source author: this project uses their work under each component's own license and shows author credits and license information in the app ("About & Feedback → Open Source Licenses"), the bundled license files, and the project pages. If any rights holder disagrees with how attribution, license marking or usage is presented, please contact us through the channels at the end of this README; we will verify and adjust or stop the relevant use promptly.

- [redroid project] — AOSP in Docker
- [scrcpy] — low-latency screen capture and control
- [Pion] — WebRTC transport in Go
- [fncast] — screen service of this project
- fnOS development community
- QQ user 「还得你老汪」 (HaiDeNiLaoWang) — provided the ARM test device for dual-platform real-hardware testing
