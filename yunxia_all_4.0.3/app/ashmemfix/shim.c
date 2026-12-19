/*
 * ashmemfix — 让 AOSP 在「非 AOSP 内核」（飞牛 fnOS 6.18 主线内核）上正常启动。
 *
 * 背景（2026-12-11 实测定位，x86 AOSP 16 镜像 redroid/redroid:16.0.0-latest）：
 *   1. libcutils 的 __has_memfd_support() 用 ioctl(fd, ASHMEM_GET_SIZE) 判断内核是否有
 *      「memfd-ashmem 兼容补丁」。飞牛内核没有该补丁 → 判定不支持 memfd →
 *      回退打开 /dev/ashmem<boot_id>（内核早已移除 ashmem 驱动，节点不存在）→
 *      system_server: RuntimeException: Failed to create ashmem: No such file or directory
 *      → zygote 反复重启，sys.boot_completed 永远为空。
 *   2. 该镜像把 crashrecovery.boot_mitigation_start 定义为 int 型 sysprop，
 *      而 system_server 写入的是 long 时间戳，native_set 必失败 →
 *      CrashRecoveryModule.onStart 抛异常 → system_server 崩循环。
 *   3. sys.use_memfd 默认 false，必须为 true 才会尝试 memfd 路径。
 *
 * 做法：以 LD_PRELOAD 注入 zygote（其 fork 出的 system_server 一并继承），
 *   ① 构造时把 sys.use_memfd 置 1；
 *   ② 拦截 ioctl(ASHMEM_GET_SIZE)，用 lseek(SEEK_END) 返回 memfd 的实际大小，
 *      使 libcutils 判定「支持 memfd」，从此完全走 memfd，不再碰 /dev/ashmem；
 *   ③ 接管 crashrecovery.* 的属性写入并直接返回成功，避免 system_server 崩循环。
 *
 * 约束：必须是「不依赖任何 libc 的纯 syscall 共享库」——bionic 与 glibc 的 ABI 不兼容，
 *   但无 NEEDED 的裸 DSO 可以被 AOSP 的 linker 直接 LD_PRELOAD。
 *
 * 构建：
 *   x86_64 : gcc -shared -fPIC -nostdlib -fno-stack-protector -O2 -o libashmemfix_amd64.so shim.c
 *   i386   : gcc -m32 -shared -fPIC -nostdlib -fno-stack-protector -O2 -o libashmemfix_x86.so shim.c
 *   aarch64: aarch64-linux-gnu-gcc -shared -fPIC -nostdlib -fno-stack-protector -O2 \
 *              -o libashmemfix_arm64.so shim.c
 *
 * 注：16.0.0-latest 在 x86 上主 zygote 是 app_process32（ro.zygote=zygote64_32
 *   但 service zygote 取自 init.zygote32.rc），故 x86 需要同时提供 32 位版本，
 *   否则 32 位 zygote 不会加载 64 位 .so，LD_PRELOAD 静默失效。
 *
 * 自检：readelf -d 必须 NEEDED=0（否则 bionic 无法加载）。
 *
 * 2026-12-16 追加：AOSP 16 上 SurfaceFlinger、HWComposer、图形分配器、
 * HIDL 内存分配器、media.omx 等原生服务也不从 zygote fork，必须各自 LD_PRELOAD。
 * 系统命名空间服务加载原版 libashmemfix；vendor 服务加载 libashmemfix_vendor_*.so
 * （把 __system_property_set 符号改名，只保留 ioctl 拦截，避免服务启动异常）。
 */

typedef unsigned long ulong;

/* 弱引用：只调用不定义，运行时由 libc 解析，缺失也不影响加载 */
extern int *__errno(void) __attribute__((weak));
extern void *dlsym(void *, const char *) __attribute__((weak));
/* 注意：不要声明为 weak —— 弱定义会被 libc 的强符号盖掉，拦截就失效了 */
extern int __system_property_set(const char *, const char *);

#if defined(__x86_64__)
#define SYS_WRITE 1
#define SYS_CLOSE 3
#define SYS_LSEEK 8
#define SYS_IOCTL 16
#define SYS_OPENAT 257
static inline long sc(long n, long a, long b, long c, long d, long e, long f) {
    long r;
    register long r10 __asm__("r10") = d;
    register long r8 __asm__("r8") = e;
    register long r9 __asm__("r9") = f;
    __asm__ __volatile__("syscall"
                         : "=a"(r)
                         : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9)
                         : "rcx", "r11", "memory");
    return r;
}
#elif defined(__aarch64__)
#define SYS_WRITE 64
#define SYS_CLOSE 57
#define SYS_LSEEK 62
#define SYS_IOCTL 29
#define SYS_OPENAT 56
static inline long sc(long n, long a, long b, long c, long d, long e, long f) {
    register long x8 __asm__("x8") = n;
    register long x0 __asm__("x0") = a;
    register long x1 __asm__("x1") = b;
    register long x2 __asm__("x2") = c;
    register long x3 __asm__("x3") = d;
    register long x4 __asm__("x4") = e;
    register long x5 __asm__("x5") = f;
    __asm__ __volatile__("svc #0"
                         : "+r"(x0)
                         : "r"(x8), "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5)
                         : "memory");
    return x0;
}
#elif defined(__i386__)
/* 32 位 x86：2026-12-11 实测发现 16.0.0-latest 镜像是 ro.zygote=zygote64_32，
   但主 zygote（service 名 zygote）实际 exec 的是 app_process32，
   64 位 shim 不会被 32 位进程加载，必须另编一份 i386 版本放 /system/lib。 */
#define SYS_WRITE 4
#define SYS_CLOSE 6
#define SYS_LSEEK 19
#define SYS_IOCTL 54
#define SYS_OPENAT 295
static inline long sc(long n, long a, long b, long c, long d, long e, long f) {
    long r;
    (void)e; (void)f;
    __asm__ __volatile__("int $0x80"
                         : "=a"(r)
                         : "a"(n), "b"(a), "c"(b), "d"(c), "S"(d), "D"(e)
                         : "memory");
    return r;
}
#else
#error "unsupported arch"
#endif

/* 补 0 到 6 个参数 */
#define SC3(n, a, b, c) sc((n), (a), (b), (c), 0, 0, 0)
#define SC4(n, a, b, c, d) sc((n), (a), (b), (c), (d), 0, 0)

#define ASHMEM_GET_SIZE 0x7704UL /* _IO(0x77, 4) */
#define AT_FDCWD -100
#define O_WRONLY_CREAT_APPEND 0x441
#define SEEK_END 2

static void logmsg(const char *s, long len) {
    long fd = SC4(SYS_OPENAT, AT_FDCWD, (long)"/data/local/tmp/ashfix.log",
                  O_WRONLY_CREAT_APPEND, 0644);
    if (fd >= 0) {
        SC3(SYS_WRITE, fd, (long)s, len);
        SC3(SYS_CLOSE, fd, 0, 0);
    }
}

static int has_prefix(const char *s, const char *p) {
    if (!s || !p) return 0;
    while (*p) {
        if (*s != *p) return 0;
        s++;
        p++;
    }
    return 1;
}

static int real_setprop(const char *k, const char *v) {
    static int (*fn)(const char *, const char *);
    if (!fn && dlsym) fn = (int (*)(const char *, const char *))dlsym((void *)-1, "__system_property_set");
    return fn ? fn(k, v) : -1;
}

/* ③ 接管「int 型 sysprop 被写入 long 值」的属性前缀：该镜像的 property_contexts
   把 crashrecovery.* 和蓝牙的 cache_key.* 都定义成 int，而调用方写入的是 64 位值，
   native_set 必失败 → 前者让 system_server 崩循环，后者让 com.android.bluetooth 反复崩。
   这些属性只是提示/缓存用途，直接认成功不影响功能。
   2026-12-11 ARM 实测：蓝牙 cache_key.bluetooth.* 反复 FATAL EXCEPTION 即此因。 */
int __system_property_set(const char *key, const char *val) {
    if (has_prefix(key, "crashrecovery.") || has_prefix(key, "cache_key.")) {
        static const char m[] = "[ashmemfix] bypass int-typed prop\n";
        logmsg(m, sizeof(m) - 1);
        return 0;
    }
    return real_setprop(key, val);
}

/* ① 构造即置 sys.use_memfd=1：libcutils 只在它为 true 时才尝试 memfd。 */
__attribute__((constructor)) static void ashmemfix_init(void) {
    static const char a[] = "[ashmemfix] loaded\n";
    logmsg(a, sizeof(a) - 1);
    int r = real_setprop("sys.use_memfd", "1");
    static const char ok[] = "[ashmemfix] sys.use_memfd=1 ok\n";
    static const char bad[] = "[ashmemfix] sys.use_memfd set FAILED\n";
    logmsg(r == 0 ? ok : bad, r == 0 ? sizeof(ok) - 1 : sizeof(bad) - 1);
}

/* ② 拦截 ASHMEM_GET_SIZE：内核无 ashmem-memfd 兼容补丁，用 lseek 补上真实大小。
   注意（2026-12-11 实测教训）：**只能精确匹配 0x7704**。曾把条件放宽成
   (req>>8)==0x77，结果误伤 zygote 启动期的其它 ioctl，让 zygote 反复 abort
   (signal 6，4 次后 init 放弃)，整机停在前台不动。此处保持严格相等。 */
long ioctl(int fd, ulong req, ulong arg) {
    if (req == ASHMEM_GET_SIZE) {
        long sz = SC3(SYS_LSEEK, fd, 0, SEEK_END);
        if (sz >= 0) {
            static const char m[] = "[ashmemfix] hooked ASHMEM_GET_SIZE\n";
            logmsg(m, sizeof(m) - 1);
            return sz;
        }
    }
    long r = SC3(SYS_IOCTL, fd, req, arg);
    if (r < 0 && r > -4096) {
        if (__errno) *__errno() = (int)-r;
        return -1;
    }
    return r;
}
