/* bench.c —— 可加载应用：性能测试（benchmark）
 *
 * 由 shell 通过函数指针调用（见 app_start.S），返回后回 shell。
 * 用 25 MHz 硬件定时器测各负载耗时，输出 MIPS 与结果校验值。
 *
 * 编译：set APP_BASE=0x2000 && python build.py --app bench.c
 * 下载：python uart_load.py --port COM5 bench.hex --register bench --run
 */
#include "v4io.h"

/* ---------------- 计时辅助 ---------------- */
static unsigned int now(void)
{
    return TIMER;
}

/* 跑 fn n 次，返回耗时（25MHz tick 数） */
typedef unsigned int (*work_fn)(unsigned int);

static unsigned int time_it(work_fn fn, unsigned int n, unsigned int *sink)
{
    unsigned int t0 = now();
    unsigned int r = fn(n);
    unsigned int t1 = now();
    *sink = r;
    return t1 - t0;
}

/* ---------------- 负载 1：整数加乘混合 ---------------- */
static unsigned int w_alu(unsigned int n)
{
    unsigned int i, a = 1u, b = 0x12345678u;
    for (i = 0; i < n; i++) {
        a = a * 1103515245u + 12345u;      /* LCG，主要是 mul/add */
        b ^= (a >> 13);
    }
    return a ^ b;
}

/* ---------------- 负载 2：fib 递归（调用密集） ---------------- */
static unsigned int fib_r(unsigned int n)
{
    return (n < 2u) ? n : (fib_r(n - 1u) + fib_r(n - 2u));
}

static unsigned int w_call(unsigned int n)
{
    return fib_r(n);                        /* n 小一点，指数增长 */
}

/* ---------------- 负载 3：冒泡排序（内存密集） ---------------- */
#define SORT_N 64
static unsigned int g_arr[SORT_N];

static unsigned int w_mem(unsigned int n)
{
    unsigned int i, j, t, rounds = n;
    for (rounds = 0; rounds < n; rounds++) {
        /* 每次重新填一个伪随机数组 */
        unsigned int seed = 0x9E3779B9u + rounds;
        for (i = 0; i < SORT_N; i++) {
            seed = seed * 1664525u + 1013904223u;
            g_arr[i] = seed >> 8;
        }
        /* 冒泡排序 */
        for (i = 0; i < SORT_N; i++) {
            for (j = 0; j + 1u < SORT_N - i; j++) {
                if (g_arr[j] > g_arr[j + 1u]) {
                    t = g_arr[j];
                    g_arr[j] = g_arr[j + 1u];
                    g_arr[j + 1u] = t;
                }
            }
        }
    }
    return g_arr[0] ^ g_arr[SORT_N - 1u];
}

/* ---------------- 输出一个测试行 ---------------- */
static void report(const char *name, unsigned int ticks, unsigned int n,
                   unsigned int checksum, unsigned int ops_per_unit)
{
    ps("  ");
    ps(name);
    ps(": ");
    pdec(n);
    ps(" x ");
    pdec(ops_per_unit);
    ps(" ops, ticks=");
    pdec(ticks);
    ps(", ms=");
    pdec(ticks / 25000u);
    ps(", chk=0x");
    /* 简单 hex 输出 */
    {
        int i;
        unsigned int v = checksum;
        for (i = 7; i >= 0; i--) {
            unsigned int d = (v >> (4 * i)) & 0xFu;
            pc((char)(d < 10u ? ('0' + d) : ('a' + d - 10u)));
        }
    }
    pc(CR);
}

/* 用 volatile 防止 -Os 在编译期把循环算完（否则测出来 ticks=1） */
static volatile unsigned int g_n_alu  = 20000u;
static volatile unsigned int g_n_call = 20u;
static volatile unsigned int g_n_mem  = 8u;

void main(void)
{
    unsigned int sink = 0;

    DISP_COLOR = 0x0FFu;                     /* 青标题 */
    ps("=== BENCH (v4, 25MHz) ===");
    pc(CR);
    DISP_COLOR = 0xFFFu;

    ps("timer now = ");
    pdec(now());
    pc(CR);
    pc(CR);

    /* 1) ALU：20000 次 LCG 迭代 */
    {
        unsigned int n = g_n_alu;
        unsigned int t = time_it(w_alu, n, &sink);
        report("alu ", t, n, sink, 2u);
    }

    /* 2) 调用：fib(20) */
    {
        unsigned int n = g_n_call;
        unsigned int t = time_it(w_call, n, &sink);
        report("call", t, n, sink, 0u);
    }

    /* 3) 内存：8 轮 64 元素冒泡排序 */
    {
        unsigned int n = g_n_mem;
        unsigned int t = time_it(w_mem, n, &sink);
        report("mem ", t, n, sink, 64u);
    }

    pc(CR);
    DISP_COLOR = 0xFF0u;
    ps("press any key to return to shell");
    pc(CR);
    DISP_COLOR = 0xFFFu;

    /* 等按键返回；最多轮询 200 万次（约 0.5 秒 @25MHz）后自动返回，
       避免无人按键时永久占用（也方便在模拟器里跑完整流程） */
    {
        unsigned int t0 = TIMER;
        for (;;) {
            if (key_poll() != 0) {            /* 任意键返回 */
                break;
            }
            if ((TIMER - t0) > 750000000u) {  /* 30 秒兜底，避免走开时永久占用 */
                break;
            }
        }
    }
    pc(CR);          /* 先换行，别让 bye 紧跟在回显的按键后面 */
    ps("bye");
    pc(CR);
    app_exit();      /* 用复位回 shell（ret 路径已修为尾调用，两种都行） */
}
