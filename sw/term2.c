/* term2.c —— 按键诊断终端
 *
 * 每次读到一个键盘字符，立刻：
 *   CR + 该字符的 2 位十六进制 + CR
 * 这样 PC 端看到的是「\rXX\r」序列，能直接看到 kb_fifo 里到底是什么字节，
 * 不受任何显示/镜像/解析逻辑干扰。
 *
 * 编译：APP_BASE=0x2000 python build.py --app term2.c
 * 下载：uart_load.py --port COM5 term2.hex --no-wait --run
 */

#define DISP_W      (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR    (*(volatile unsigned int *)0x00200008u)
#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)   /* 写 0 关镜像 */

#define KB_STAT     (*(volatile unsigned int *)0x00300004u)
#define KB_DATA     (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR    (*(volatile unsigned int *)0x0030001Cu)   /* 写 1 清空键盘 FIFO */

#define UART_RX     (*(volatile unsigned int *)0x00500000u)
#define UART_RXOK   (*(volatile unsigned int *)0x00500004u)
#define UART_TX     (*(volatile unsigned int *)0x00500008u)
#define UART_STAT   (*(volatile unsigned int *)0x0050000Cu)

#define CR 0x0D

/* 直接写串口（不等显示）*/
static void u(unsigned int c)
{
    while ((UART_STAT & 1u) != 0u) {
    }
    UART_TX = c & 0xFFu;
}

/* 2 位十六进制 */
static void hex2(unsigned int v)
{
    unsigned int lo = v & 0xFu;
    unsigned int hi = (v >> 4) & 0xFu;
    u(hi < 10u ? ('0' + hi) : ('a' + hi - 10u));
    u(lo < 10u ? ('0' + lo) : ('a' + lo - 10u));
}

void main(void)
{
    volatile unsigned int w;
    unsigned int c;
    unsigned int cnt = 0u;

    /* 关镜像：本程序自己控制串口 */
    DISP_MIRROR = 0u;
    /* 硬件清空键盘 FIFO */
    KB_CLEAR = 1u;
    for (w = 0; w < 2000u; w++) {
    }

    DISP_CLR = 1;
    {
        const char *s = "[term2] each key -> CR <hex> CR\r";
        while (*s) {
            DISP_W = (unsigned int)(unsigned char)*s++;
        }
    }

    /* 起始标记：告诉 PC 端我准备好了 */
    u(CR); u('S'); u('T'); u('A'); u('R'); u('T'); u(CR);

    for (;;) {
        /* 顺便把串口收到的东西也显示到屏幕（不进串口，避免回环） */
        if ((UART_RXOK & 1u) != 0u) {
            unsigned int r = UART_RX & 0xFFu;
            if (r != 0u) {
                DISP_W = r;
            }
        }

        if ((KB_STAT & 1u) != 0u) {
            c = KB_DATA & 0xFFu;
            cnt++;
            /* 立刻：CR + 序号 + ':' + 2位hex + CR */
            u(CR);
            u('0' + (cnt / 100u) % 10u);
            u('0' + (cnt / 10u) % 10u);
            u('0' + cnt % 10u);
            u(':');
            hex2(c);
            u(CR);
        }
    }
}
