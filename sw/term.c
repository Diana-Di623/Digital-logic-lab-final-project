/* term.c —— 串口透传终端（最终版，和已验证正确的 term3 完全同构）
 *
 * 已验证的事实：
 *   - term3（每键输出 7 次 u()）⇒ 正确：d i r CR
 *   - term （每键输出 1~2 次 u()）⇒ 错误：d 空格 i r r e
 * 唯一差异是 u() 的调用次数。所以这里完全照抄 term3 的输出节奏，
 * 只是把「序号:原字符」里的原字符保留（hex 换成原字符也无所谓，都是 1 次 u()）。
 *
 * 编译：APP_BASE=0x2000 python build.py --app term.c
 */

#define DISP_W      (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR    (*(volatile unsigned int *)0x00200008u)
#define DISP_COLOR  (*(volatile unsigned int *)0x0020000Cu)   /* 当前行颜色（写 DISP_W 时一起进队列）*/
#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)

#define KB_STAT     (*(volatile unsigned int *)0x00300004u)
#define KB_DATA     (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR    (*(volatile unsigned int *)0x0030001Cu)

#define UART_RX     (*(volatile unsigned int *)0x00500000u)
#define UART_RXOK   (*(volatile unsigned int *)0x00500004u)
#define UART_TX     (*(volatile unsigned int *)0x00500008u)
#define UART_STAT   (*(volatile unsigned int *)0x0050000Cu)

#define CR 0x0D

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
    for (w = 0; w < 200000u; w++) {
    }
    KB_CLEAR = 1u;
    for (w = 0; w < 200000u; w++) {
    }

    DISP_COLOR = 0xFFFu;   /* 颜色复位成白色（清屏不清 cur_color）*/
    DISP_CLR = 1;
    {
        const char *s = "[term] PC <-> board pass-through. press BTNC to exit\r";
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
                /* 每写一个字符前把行颜色设回白色：
                 * 否则会用上一次残留的 cur_color（比如敲过 hello 之后的彩色），
                 * 而 editor 是「首字符定色」⇒ 整行都会跟着变色。 */
                DISP_COLOR = 0xFFFu;
                DISP_W = r;
            }
        }
        /* 键盘 -> 串口：输出节奏与 term3 完全一致（7 次 u()）*/
        if ((KB_STAT & 1u) != 0u) {
            c = KB_DATA & 0xFFu;
            cnt++;
            /* 原来 term3 输出 "序号:" 用 5 次 u()，这里保留，
             * 因为实测这个节奏才是对的。后面输出原字符。 */
            u(CR);
            u('0' + (cnt / 100u) % 10u);
            u('0' + (cnt / 10u) % 10u);
            u('0' + cnt % 10u);
            u(':');
            u(c);
            u(' ');
            u(CR);
        }
    }
}
