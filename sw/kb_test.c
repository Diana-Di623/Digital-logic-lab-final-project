/* kb_test.c —— 最小键盘测试：只做「键盘 → 串口」，不碰 UART RX、不写 DISP_W
 *
 * 目的：隔离 term.c 的双份/乱序问题。
 *   - 如果本程序也双份  => 问题在 kb_fifo/ps2 硬件路径
 *   - 如果本程序单份    => 问题在 term.c 的 UART/DISP 交互
 *
 * 编译：APP_BASE=0x2000 python build.py --app kb_test.c
 * 下载：uart_load.py --port COM5 kb_test.hex --no-wait --run
 */

#define DISP_W    (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR  (*(volatile unsigned int *)0x00200008u)
#define KB_STAT   (*(volatile unsigned int *)0x00300004u)
#define KB_HP     (*(volatile unsigned int *)0x00300008u)   /* {tail[4:0], head[4:0]} */
#define KB_BUF    (*(volatile unsigned int *)0x0030000Cu)   /* kbbuf[0..3] */
#define KB_KVCNT  (*(volatile unsigned int *)0x00300010u)   /* key_valid 计数 */
#define KB_CNT1   (*(volatile unsigned int *)0x00300014u)   /* {dwe_p 次数, dwe 高电平拍数} */
#define KB_CNT2   (*(volatile unsigned int *)0x00300018u)   /* {uart_tx_wr 次数, disp_store 次数} */
#define KB_DATA   (*(volatile unsigned int *)0x00300000u)
#define UART_TX   (*(volatile unsigned int *)0x00500008u)
#define UART_STAT (*(volatile unsigned int *)0x0050000Cu)
#define TIMER     (*(volatile unsigned int *)0x00400000u)
#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)
#define UART_RST  (*(volatile unsigned int *)0x00500010u)

#define CR 0x0D

/* 调试专用：直接写串口（不经过 pc/DISP_W/镜像）*/
static void dbgu(char c)
{
    while ((UART_STAT & 1u) != 0u) {
    }
    UART_TX = (unsigned int)(unsigned char)c;
}

static void dbg_hex(unsigned int v)
{
    int i;
    for (i = 7; i >= 0; i--) {
        unsigned int d = (v >> (4 * i)) & 0xFu;
        dbgu((char)(d < 10u ? ('0' + d) : ('a' + d - 10u)));
    }
}

static void dbg_s(const char *s)
{
    while (*s) {
        dbgu(*s++);
    }
}

static void pc(char c)
{
    DISP_W = (unsigned int)(unsigned char)c;
}

static void ps(const char *s)
{
    while (*s) {
        pc(*s++);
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

void main(void)
{
    unsigned int c;

    DISP_MIRROR = 0u;      /* 关镜像：排除「显示写 → 串口」对本次测试的干扰 */
    DISP_CLR = 1;
    {
        const char *s = "[kb_test] type abcde, watch the serial output\r";
        while (*s) {
            DISP_W = (unsigned int)(unsigned char)*s++;
        }
    }

    /* 等 1 秒：让提示文本的「显示→串口镜像」排空，避免和键盘输入混在一起 */
    {
        unsigned int t0 = TIMER;
        while ((TIMER - t0) < 25000000u) {
        }
    }

    /* 最后清空键盘 fifo：放在延时之后，排除之前的一切残留。
     * 每条读之间空转几拍，等 kb_fifo 的 head 更新（组合读 + 下一拍更新）。 */
    {
        volatile unsigned int drain = 0;
        while ((KB_STAT & 1u) != 0u) {
            volatile unsigned int w;
            (void)KB_DATA;
            for (w = 0; w < 100u; w++) {
            }
            if (++drain > 2000u) {
                break;
            }
        }
    }

    /* 打印 dwe / dwe_p / disp_store / uart_tx_wr 的累计次数 */
    dbg_s("\rCNT1="); dbg_hex(KB_CNT1);
    dbg_s(" CNT2="); dbg_hex(KB_CNT2);
    dbg_s("\r");

    /* 启动即发 5 个 'S'：如果 PC 收到 SSSSS 说明程序确实在跑 */
    {
        int i;
        for (i = 0; i < 5; i++) {
            while ((UART_STAT & 1u) != 0u) {
            }
            UART_TX = (unsigned int)'S';
        }
        while ((UART_STAT & 1u) != 0u) {
        }
        UART_TX = 0x0Au;
    }

    /* 打印 kb_fifo 内部状态（调试口，直接写串口）*/
    dbg_s("\rINIT HP="); dbg_hex(KB_HP);
    dbg_s(" B="); dbg_hex(KB_BUF);
    dbg_s(" KV="); dbg_hex(KB_KVCNT);
    dbg_s("\r");

    for (;;) {
        if ((KB_STAT & 1u) != 0u) {
            c = KB_DATA & 0xFFu;
            if (c != 0u) {
                /* 边界标记：[ 字符 ] —— 这样才能看出「读了几次」和「读到了什么」 */
                while ((UART_STAT & 1u) != 0u) {
                }
                UART_TX = '[';
                while ((UART_STAT & 1u) != 0u) {
                }
                UART_TX = c;
                while ((UART_STAT & 1u) != 0u) {
                }
                UART_TX = ']';
                /* 读后打印：c 的原始值 + head/tail/kbbuf[0..3]/key_valid 计数 */
                dbg_s("\rC="); dbg_hex(c);
                dbg_s(" HP="); dbg_hex(KB_HP);
                dbg_s(" B="); dbg_hex(KB_BUF);
                dbg_s(" KV="); dbg_hex(KB_KVCNT);
                dbg_s(" C1="); dbg_hex(KB_CNT1);
                dbg_s(" C2="); dbg_hex(KB_CNT2);
                dbg_s("\r");
                if (c == 0x0Du) {
                    while ((UART_STAT & 1u) != 0u) {
                    }
                    UART_TX = 0x0Au;
                }
            }
        }
    }
}
