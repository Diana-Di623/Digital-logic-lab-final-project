/* app_demo.c —— 串口 bootloader 的示例"应用"
 *
 * 用途：验证 load 协议（下载到 0x2000 后跳转执行）
 * 编译：set APP_BASE=0x2000 && python build.py start.S app_demo.c
 * 下载：python uart_load.py --port COM5 app_demo.hex --run
 * 退出：按键盘或串口发 'q' → app_exit() → 复位 CPU 回 shell
 *
 * 注意：本文件不能和 shell.c 一起编（都有 main）
 */

#define DISP_W     (*(volatile unsigned int *)0x00200000u)   /* 显示：追加字符 */
#define DISP_CLR   (*(volatile unsigned int *)0x00200008u)   /* 显示：清屏 */
#define DISP_COLOR (*(volatile unsigned int *)0x0020000Cu)   /* 显示：行颜色 RGB444 */
#define UART_TX    (*(volatile unsigned int *)0x00500008u)   /* 串口：发一字节 */
#define UART_STAT  (*(volatile unsigned int *)0x0050000Cu)   /* 串口：bit0=TX 满 */
#define TIMER      (*(volatile unsigned int *)0x00400000u)   /* 25MHz 计数 */
#define UART_RX    (*(volatile unsigned int *)0x00500000u)   /* 收字符（读即出队） */
#define UART_RXOK  (*(volatile unsigned int *)0x00500004u)   /* bit0 有数据 */
#define UART_RST   (*(volatile unsigned int *)0x00500010u)   /* 写 1 复位 CPU */
#define KB_STAT    (*(volatile unsigned int *)0x00300004u)   /* 键盘非空 */
#define KB_DATA    (*(volatile unsigned int *)0x00300000u)   /* 弹键 */

#define CR 0x0D

static void pc(char c)
{
    DISP_W = (unsigned int)(unsigned char)c;
    while ((UART_STAT & 1u) != 0u) {
    }
    UART_TX = (unsigned int)(unsigned char)c;
    if ((unsigned char)c == CR) {
        while ((UART_STAT & 1u) != 0u) {
        }
        UART_TX = 0x0Au;
    }
}

static char key_poll(void)
{
    if ((UART_RXOK & 1u) != 0u) {
        unsigned char u = (unsigned char)(UART_RX & 0xFFu);
        if (u != 0u) {
            if (u == 0x0Au) u = CR;
            pc((char)u);
            return (char)u;
        }
    }
    if (KB_STAT != 0) {
        return (char)(KB_DATA & 0xFFu);
    }
    return 0;
}

static void app_exit(void)
{
    DISP_COLOR = 0xFFFu;      /* 先恢复白色：cur_color 只被 rst 复位，cpu_rst 不动它 */
    UART_RST = 1u;
    for (;;) {
    }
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
    if (v == 0u) {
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

/* 应用入口（start.S 会 call main） */
void main(void)
{
    unsigned int t0 = TIMER;

    DISP_CLR = 1;

    DISP_COLOR = 0x0F0u;             /* 绿 */
    ps("=== APP at 0x2000 ===");
    pc(CR);

    DISP_COLOR = 0x0FFu;             /* 青 */
    ps("this program was loaded over UART");
    pc(CR);

    DISP_COLOR = 0xFFFu;             /* 白 */
    ps("timer start: ");
    pdec(t0);
    pc(CR);

    for (;;) {
        /* 按 q（键盘或串口）退出，回 shell —— app_exit 会复位 CPU */
        if (key_poll() == 'q') {
            pc(CR);                  /* 先换行，别让 bye 紧跟在回显的 q 后面 */
            DISP_COLOR = 0xF00u;
            ps("bye");
            pc(CR);
            app_exit();
        }

        /* 每 1 秒打印一次 tick，验证程序真的在跑 */
        unsigned int t = TIMER;
        unsigned int sec = (t - t0) / 25000000u;
        static unsigned int last = 0xFFFFFFFFu;
        if (sec != last) {
            last = sec;
            DISP_COLOR = 0xFF0u;      /* 黄 */
            ps("tick ");
            pdec(sec);
            ps(" s");
            pc(CR);
            DISP_COLOR = 0xFFFu;
        }
    }
}
