/* term3.c —— 透传终端（基于已验证正确的 term2 结构）
 *
 * term2 已证明：kb_fifo 里就是 d i r 回车（64 69 72 0d），一字节不差。
 * 所以这里完全照抄 term2 的结构，只把「hex 输出」换成「原字符输出」。
 *
 * 编译：APP_BASE=0x2000 python build.py --app term3.c
 */

#define DISP_W      (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR    (*(volatile unsigned int *)0x00200008u)
#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)

#define KB_STAT     (*(volatile unsigned int *)0x00300004u)
#define KB_DATA     (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR    (*(volatile unsigned int *)0x0030001Cu)

#define UART_RX     (*(volatile unsigned int *)0x00500000u)
#define UART_RXOK   (*(volatile unsigned int *)0x00500004u)
#define UART_TX     (*(volatile unsigned int *)0x00500008u)
#define UART_STAT   (*(volatile unsigned int *)0x0050000Cu)

#define CR 0x0D

/* 完全照抄 term2 的 u()：等 FIFO 空再写 */
static void u(unsigned int c)
{
    while ((UART_STAT & 1u) != 0u) {
    }
    UART_TX = c & 0xFFu;
}

void main(void)
{
    volatile unsigned int w;
    unsigned int c;
    unsigned int cnt = 0u;

    DISP_MIRROR = 0u;
    KB_CLEAR = 1u;
    /* 等久一点：清空是同步的，但 ps2_decode 可能还在吐帧 */
    for (w = 0; w < 200000u; w++) {
    }
    /* 再清一次，确保彻底空 */
    KB_CLEAR = 1u;
    for (w = 0; w < 200000u; w++) {
    }

    DISP_CLR = 1;
    {
        const char *s = "[term3] PC <-> board pass-through. press BTNC to exit\r";
        while (*s) {
            DISP_W = (unsigned int)(unsigned char)*s++;
        }
    }

    u(CR); u('S'); u('T'); u('A'); u('R'); u('T'); u(CR);

    for (;;) {
        /* PC -> 屏幕 */
        if ((UART_RXOK & 1u) != 0u) {
            unsigned int r = UART_RX & 0xFFu;
            if (r != 0u) {
                DISP_W = r;
            }
        }
        /* 键盘 -> 串口：输出格式和 term2 完全一致（同样的 u() 次数），
         * 只是把 hex 换成原字符。这样两者时序条件相同，可直接对比。 */
        if ((KB_STAT & 1u) != 0u) {
            c = KB_DATA & 0xFFu;
            cnt++;
            u(CR);
            u('0' + (cnt / 100u) % 10u);
            u('0' + (cnt / 10u) % 10u);
            u('0' + cnt % 10u);
            u(':');
            /* term2 在这里调用两次 u() 输出 hex，这里只调用一次输出原字符
             * -> 为保持完全相同的节奏，补一次 u(' ') */
            u(c);
            u(' ');
            u(CR);
        }
    }
}
