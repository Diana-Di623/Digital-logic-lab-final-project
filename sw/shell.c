/* shell.c —— lab12 / v4 验收用的最小 shell
 *
 * 验收（讲义 §12.5）：
 *   hello     -> 显示 Hello World!
 *   time      -> 显示时间
 *   fib n     -> 计算斐波那契并显示结果
 *   其它       -> Unknown Command
 *
 * 硬件接口（与 mac 确认过的约定）：
 *   显示 0x00200000 + 0   写一个字符 -> 追加到文本流末尾（硬件换行/滚屏，不动编辑光标）
 *   显示 0x00200008 + 0   写 1       -> 清屏
 *   键盘 0x00300000 + 0   读         -> 取一个键（无键返回 0）
 *   键盘 0x00300004 + 0   读         -> 状态（非 0 = 有键）
 *   定时器 0x00400000 + 0 读         -> 25 MHz 自由计数器（有则 time 精确，没有则回退软件计时）
 *
 * 内存：冯·诺依曼统一 RAM 128 KiB（0x00000000~0x0001FFFF），指令与数据同址。
 *
 * 两个必须遵守的语义：
 *   1) 换行只用 0x0D（CR）。**提示符 '>' 由软件输出**（硬件不再补）：
 *      - 每次等命令前输出一个 '>'（shell 提示符）
 *      - 程序内部输入（如以后的 cin）由程序自己输出提示，不要输出 '>'
 *   2) 打字回显由硬件 editor 负责，程序**不要**回显键盘字符（否则屏幕上是双份）。
 */

#define DISP_W   (*(volatile unsigned int *)0x00200000u)   /* 写字符 */
#define DISP_CLR (*(volatile unsigned int *)0x00200008u)   /* 写 1 清屏 */
#define KB_DATA  (*(volatile unsigned int *)0x00300000u)   /* 读键（pop） */
#define KB_STAT  (*(volatile unsigned int *)0x00300004u)   /* 读状态 */
#define TIMER      (*(volatile unsigned int *)0x00400000u)   /* 25MHz 自由计数器（171.8 秒回绕） */
#define UPTIME_SEC (*(volatile unsigned int *)0x00400004u)   /* uptime 秒（硬件 1Hz，136 年回绕） */
#define IRQ_PERIOD (*(volatile unsigned int *)0x00400008u)   /* 中断周期（25MHz 拍数） */
#define IRQ_CTRL   (*(volatile unsigned int *)0x0040000Cu)   /* bit0 使能，bit1 周期 */
#define IRQ_PENDING (*(volatile unsigned int *)0x00400010u)  /* 读挂起；写 1 清除 */

extern volatile unsigned int irq_count;

/* 颜色寄存器（v4_r20：0x002+0x0C，低 3 位，0..7） */
#define DISP_COLOR   (*(volatile unsigned int *)0x0020000Cu)

/* ---------- 串口 MMIO（0x005 段，r26 起） ---------- */
#define UART_RX     (*(volatile unsigned int *)0x00500000u)  /* 读：收一字节（读即出队） */
#define UART_RXOK   (*(volatile unsigned int *)0x00500004u)  /* bit0 = 有数据 */
#define UART_TX     (*(volatile unsigned int *)0x00500008u)  /* 写：发一字节 */
#define UART_STAT   (*(volatile unsigned int *)0x0050000Cu)  /* bit0 = TX 满, bit1 = RX 溢出 */
#define UART_RST    (*(volatile unsigned int *)0x00500010u)  /* 写 1：复位 CPU（回到 shell） */

/* ---------- 可加载应用表（放 RAM 固定区 0xE000，复位 CPU 不清 RAM ⇒ 复位后仍在） ---------- */
#define APP_MAX   1
#define APP_BASE  0x0000E000u

struct app_rec {
    char         name[12];      /* 空名 = 空位 */
    unsigned int entry;         /* 入口地址（0x2000 起） */
    unsigned int size;          /* 字节数 */
};

#define APP_TAB  ((volatile struct app_rec *)APP_BASE)

#define CR  0x0D
#define BS  0x08

/* ---------- 只写屏幕（不碰串口）——自检专用 ---------- */
/* ---------- 基础输出 ---------- */
static void pc(char c)
{
    /* 只写显示：硬件把「显示写」自动镜像到串口（0x002+0x10 开关，默认开）
     * 这样屏幕和串口物理上不可能不一致，也少一个 MMIO 写。 */
    DISP_W = (unsigned int)(unsigned char)c;
}

static void pcolor(unsigned int c)
{
    DISP_COLOR = c & 0x0FFFu;    /* 12 位 RGB444（r25 起） */
}

static void ps(const char *s)
{
    while (*s) {
        pc(*s++);
    }
}

static void pdec(unsigned int v)
{
    char b[11];
    int i = 0;
    if (v == 0) {
        pc('0');
        return;
    }
    while (v) {
        b[i++] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    while (i) {
        pc(b[--i]);
    }
}

static void pint(int v)
{
    if (v < 0) {
        pc('-');
        pdec(0u - (unsigned int)v);
    } else {
        pdec((unsigned int)v);
    }
}

static void phex(unsigned int v)
{
    int i;
    for (i = 7; i >= 0; i--) {
        unsigned int d = (v >> (4 * i)) & 0xFu;
        pc((char)(d < 10u ? ('0' + d) : ('a' + d - 10u)));
    }
}

static void pdec64(unsigned long long v)
{
    char b[21];
    int i = 0;
    if (v == 0ull) {
        pc('0');
        return;
    }
    while (v) {
        b[i++] = (char)('0' + (int)(v % 10ull));
        v /= 10ull;
    }
    while (i) {
        pc(b[--i]);
    }
}

/* ---------- 软件计时（没有硬件定时器时的近似 uptime） ----------
 * 每次空转 +1，校准值见 TICKS_PER_SEC。
 * 如果以后硬件在 0x00400000 提供 25MHz 自由计数器，把 uptime_s() 换成
 *     return (*(volatile unsigned int *)0x00400000u) / 25000000u;
 * 即可，其它代码不用动。
 */
#define TICKS_PER_SEC 4166666u

static volatile unsigned int ticks = 0;

static void tick_loop(void)
{
    ticks++;
}

static unsigned int uptime_s(void)
{
    return UPTIME_SEC;        /* 硬件 1Hz 秒计数器（0x004+0x04），不再依赖软件 ticks */
}

/* ---------- 串口收发 ---------- */
static unsigned char uart_getc_wait(void)
{
    while (!(UART_RXOK & 1u)) {
    }
    return (unsigned char)(UART_RX & 0xFFu);
}

/* ---------- 串口下载（bootloader）：协议见 ARCH/COLORDOC ----------
 * 0x01 <addr:4 LE> <data:1>  写一个字节到 RAM[addr]（addr 限 0x2000..0xDFFF）
 * 0x02                       启动：跳转到 0x2000 执行
 * 0x03                       状态：打印已收字节数与累加和
 * 0x00                       复位 CPU（回到 shell；用于程序跑飞后自救）
 */
static void cmd_load(void)
{
    unsigned int addr = 0u, n = 0u, sum = 0u, i = 0u;
    unsigned char c;

    ps("LOAD ready");
    pc(CR);
    /* 关键：等 TX FIFO 里的 "LOAD ready\r" 全部发完，再进入接收循环。
     * 否则这些残渣会留在 uart_fifo 里，被后面跑的 app（term 等）误当成
     * 键盘回传的数据发出去，污染串口。 */
    while ((UART_STAT & 1u) != 0u) {
    }

    for (;;) {
        c = uart_getc_wait();
        if (c == 0x01u) {
            addr = 0u;
            for (i = 0u; i < 4u; i = i + 1u) {
                addr |= ((unsigned int)uart_getc_wait()) << (8u * i);
            }
            c = uart_getc_wait();
            if ((addr >= 0x2000u) && (addr < 0xE000u)) {
                *(volatile unsigned char *)addr = c;
                sum += c;
                n   += 1u;
                UART_TX = '.';          /* uart_load.py 每写一个字节等待一次应答 */
            } else {
                UART_TX = 'E';
            }
        } else if (c == 0x02u) {
            UART_TX = 'G';
            UART_TX = 0x0Au;
            ((void (*)(void))0x2000u)();
            return;
        } else if (c == 0x03u) {
            ps("n=");
            pdec(n);
            ps(" sum=");
            pdec(sum);
            pc(CR);
        } else if (c == 0x10u) {
            /* 0x10 <name:12> <entry:4 LE> <size:4 LE>：注册一个应用 */
            char nm[12];
            unsigned int entry = 0u, size = 0u;
            int k, slot = -1;
            for (k = 0; k < 12; k++) {
                nm[k] = (char)uart_getc_wait();
            }
            nm[11] = 0;
            for (k = 0; k < 4; k++) {
                entry |= ((unsigned int)uart_getc_wait()) << (8 * k);
            }
            for (k = 0; k < 4; k++) {
                size |= ((unsigned int)uart_getc_wait()) << (8 * k);
            }
            /* 单程序模式：只有槽 0，新程序覆盖旧程序（不再找空槽/查重名）*/
            slot = 0;
            if ((entry < 0x2000u) || (entry > 0xDFFFu)) {
                UART_TX = 'E';
            } else {
                /* 先把整个表清零，保证旧程序名不会残留 */
                for (k = 0; k < APP_MAX; k++) {
                    int k2;
                    for (k2 = 0; k2 < 12; k2++) {
                        APP_TAB[k].name[k2] = 0;
                    }
                    APP_TAB[k].entry = 0;
                    APP_TAB[k].size  = 0;
                }
                for (k = 0; k < 12; k++) {
                    APP_TAB[slot].name[k] = nm[k];
                }
                APP_TAB[slot].name[11] = 0;
                APP_TAB[slot].entry = entry;
                APP_TAB[slot].size  = size;
                UART_TX = 'R';
            }
        } else if (c == 0x00u) {
            /* 0x00：软件侧自救 —— 复位 CPU（回到 shell 提示符） */
            UART_RST = 1u;
        } else if (c == 0x0Au) {
            /* 忽略 LF */
        } else {
            UART_TX = '?';
        }
    }
}

/* ---------- 键盘 ---------- */
static char gc(void)
{
    for (;;) {
        /* 串口优先：电脑发来的字符等同键盘输入（回显到屏幕，终端侧请关本地回显） */
        if ((UART_RXOK & 1u) != 0u) {
            unsigned char u = (unsigned char)(UART_RX & 0xFFu);
            if (u == 0x0Au) {
                u = CR;                     /* LF → CR */
            }
            if ((u == 0x08u) || (u == 0x7Fu)) {
                u = CR;                     /* 串口退格：软件不支持删字符，当作空行提交 */
            }
            if (u != 0u) {
                pc((char)u);                /* 回显：屏幕 + 串口 */
                return (char)u;
            }
            /* u==0：标志误报或空读，落到下面继续查键盘 */
        }
        if (KB_STAT != 0) {
            unsigned char k = (unsigned char)(KB_DATA & 0xFFu);
            return (char)k;
        }
        /* 空转等待；uptime 的软件计时也在这里累加 */
        tick_loop();
    }
}

/* ---------- fib ---------- */
static int parse_dec(const char *s, unsigned int *out)
{
    unsigned int v = 0;
    int any = 0;
    while (*s == ' ') {
        s++;
    }
    while (*s >= '0' && *s <= '9') {
        v = v * 10u + (unsigned int)(*s - '0');
        s++;
        any = 1;
    }
    while (*s == ' ') {
        s++;
    }
    if (*s != 0 || !any) {
        return 0;
    }
    *out = v;
    return 1;
}

/* fib 用 64 位：fib(92) = 7540113804746346429 < 2^63，n <= 92 不溢出 */
#define FIB_MAX_N 92u

static unsigned long long fib(unsigned int n)
{
    unsigned long long a = 0, b = 1;
    while (n--) {
        unsigned long long t = a + b;
        a = b;
        b = t;
    }
    return a;
}

/* ---------- 命令 ---------- */
static int streq(const char *a, const char *b)
{
    while (*a && *b) {
        if (*a != *b) {
            return 0;
        }
        a++;
        b++;
    }
    return (*a == 0) && (*b == 0);
}

static int strprefix(const char *s, const char *p)
{
    while (*p) {
        if (*s != *p) {
            return 0;
        }
        s++;
        p++;
    }
    return 1;
}

/* ---------- 简单整数表达式：括号、一元正负、乘除、加减 ---------- */
static const char *expr_p;
static int expr_error;

static void expr_spaces(void)
{
    while (*expr_p == ' ') expr_p++;
}

static int expr_sum(void);

static int expr_factor(void)
{
    int v = 0;
    int any = 0;
    expr_spaces();
    if (*expr_p == '+') {
        expr_p++;
        return expr_factor();
    }
    if (*expr_p == '-') {
        expr_p++;
        return -expr_factor();
    }
    if (*expr_p == '(') {
        expr_p++;
        v = expr_sum();
        expr_spaces();
        if (*expr_p != ')') {
            expr_error = 1;
            return 0;
        }
        expr_p++;
        return v;
    }
    while (*expr_p >= '0' && *expr_p <= '9') {
        v = v * 10 + (*expr_p++ - '0');
        any = 1;
    }
    if (!any) expr_error = 1;
    return v;
}

static int expr_term(void)
{
    int v = expr_factor();
    for (;;) {
        int rhs;
        char op;
        expr_spaces();
        op = *expr_p;
        if (op != '*' && op != '/') return v;
        expr_p++;
        rhs = expr_factor();
        if (op == '*') {
            v *= rhs;
        } else if (rhs == 0) {
            expr_error = 2;
            return 0;
        } else {
            v /= rhs;
        }
    }
}

static int expr_sum(void)
{
    int v = expr_term();
    for (;;) {
        int rhs;
        char op;
        expr_spaces();
        op = *expr_p;
        if (op != '+' && op != '-') return v;
        expr_p++;
        rhs = expr_term();
        v = (op == '+') ? v + rhs : v - rhs;
    }
}

static int eval_expr(const char *s, int *out)
{
    int v;
    expr_p = s;
    expr_error = 0;
    v = expr_sum();
    expr_spaces();
    if (*expr_p != 0) expr_error = 1;
    *out = v;
    return expr_error;
}

/* 按名字调用已注册的应用；返回 1=找到并执行了，0=没找到 */
static int run_app(const char *name)
{
    int i;
    for (i = 0; i < APP_MAX; i++) {
        const char *an = (const char *)APP_TAB[i].name;
        if (an[0] == 0) {
            continue;
        }
        if (streq(an, name)) {
            int (*fn)(int, char **) = (int (*)(int, char **))APP_TAB[i].entry;
            fn(0, 0);
            return 1;
        }
    }
    return 0;
}

static void handle(const char *line)
{
    if (line[0] == 0) {
        return;                      /* 空行：硬件已经换行并补了 '>'，无需输出 */
    }
    if (streq(line, "load")) {
        cmd_load();
        return;
    }
    if (streq(line, "help")) {
        ps("help          - this list");
        pc(CR);
        ps("hello         - Hello World! (random color)");
        pc(CR);
        ps("time          - uptime in seconds");
        pc(CR);
        ps("irq on/off    - timer interrupt demo");
        pc(CR);
        ps("irq           - show interrupt count");
        pc(CR);
        ps("(9+6*6)-3     - integer expression");
        pc(CR);
        ps("fib <n>       - fib(n), 0 <= n <= 92");
        pc(CR);
        ps("load          - serial bootloader");
        pc(CR);
        {
            int i, any = 0;
            for (i = 0; i < APP_MAX; i++) {
                const char *an = (const char *)APP_TAB[i].name;
                if (an[0] != 0) {
                    if (!any) {
                        ps("-- loaded apps --");
                        pc(CR);
                        any = 1;
                    }
                    ps("  ");
                    ps(an);
                    pc(CR);
                }
            }
        }
        return;
    }
    if (streq(line, "fib")) {
        ps("Usage: fib <n>");
        pc(CR);
        return;
    }
    if (streq(line, "hello")) {
        /* 每次 hello 递增，走 12 色相环（RGB444）：红橙黄黄绿绿青绿青蓝青蓝紫品红玫红 */
        static const unsigned int k_wheel[12] = {
            0xF00u, 0xF80u, 0xFF0u, 0x8F0u,
            0x0F0u, 0x0F8u, 0x0FFu, 0x08Fu,
            0x00Fu, 0x80Fu, 0xF0Fu, 0xF08u
        };
        static unsigned int g_col = 0;
        pcolor(k_wheel[g_col++ % 12u]);        /* 该行染成 c */
        ps("Hello World!");
        pcolor(0xFFFu);                        /* 恢复白（在 CR 之前，保证下一行白） */
        pc(CR);
        return;
    }
    if (streq(line, "time")) {
        ps("Time: ");
        pdec(uptime_s());
        ps(" s");
        pc(CR);
        return;
    }
    if (streq(line, "irq on")) {
        IRQ_CTRL = 0u;
        IRQ_PENDING = 1u;
        irq_count = 0u;
        IRQ_PERIOD = 25000000u;
        IRQ_CTRL = 3u;              /* enable + periodic，1 秒一次 */
        ps("IRQ enabled: 1 Hz");
        pc(CR);
        return;
    }
    if (streq(line, "irq off")) {
        IRQ_CTRL = 0u;
        IRQ_PENDING = 1u;
        ps("IRQ disabled");
        pc(CR);
        return;
    }
    if (streq(line, "irq")) {
        ps("IRQ count: ");
        pdec(irq_count);
        ps((IRQ_CTRL & 1u) ? " (on)" : " (off)");
        pc(CR);
        return;
    }
    if (strprefix(line, "fib ")) {
        unsigned int n;
        if (!parse_dec(line + 4, &n)) {
            ps("Usage: fib <n>");
            pc(CR);
            return;
        }
        if (n > FIB_MAX_N) {        /* 64 位上限：fib(92) < 2^63 */
            ps("fib: n too large (max 92)");
            pc(CR);
            return;
        }
        ps("fib(");
        pdec(n);
        ps(") = ");
        pdec64(fib(n));
        pc(CR);
        return;
    }
    if (run_app(line)) {
        return;                     /* 应用跑完并返回了 */
    }
    {
        int value;
        int err = eval_expr(line, &value);
        if (err == 0) {
            pint(value);
            pc(CR);
            return;
        }
        if (err == 2) {
            ps("Expression error: divide by zero");
            pc(CR);
            return;
        }
    }
    ps("Unknown Command: ");
    ps(line);
    pc(CR);
}

int main(void)
{
    char line[32];
    int n;          /* 当前长度 */
    int cur;        /* 光标位置 0..n */
    int i;
    ps("RISC-V shell (v4). try: (9+6*6)-3");
    pc(CR);

    for (;;) {
        pc('>');                     /* 命令提示符：在用户可以输入的这一刻就出现 */
        n = 0;
        cur = 0;
        for (;;) {
            char c = gc();
            if (c == CR) {
                break;
            }
            if (c == BS) {
                /* 退格：删光标前一个字符（屏幕上的退格由 editor 硬件处理）*/
                if (cur > 0) {
                    int k;
                    for (k = cur - 1; k < n - 1; k++) {
                        line[k] = line[k + 1];
                    }
                    n--;
                    cur--;
                }
                continue;
            }
            if ((unsigned char)c == 0x81u) {
                /* 左方向键 */
                if (cur > 0) cur--;
                continue;
            }
            if ((unsigned char)c == 0x82u) {
                /* 右方向键 */
                if (cur < n) cur++;
                continue;
            }
            if (c >= 0x20 && c <= 0x7E && n < (int)sizeof(line) - 1) {
                /* 插入到光标位置（屏幕上的显示由 editor 硬件处理）*/
                int k;
                for (k = n; k > cur; k--) {
                    line[k] = line[k - 1];
                }
                line[cur] = c;
                n++;
                cur++;
            }
        }
        line[n] = 0;
        handle(line);
    }
}
