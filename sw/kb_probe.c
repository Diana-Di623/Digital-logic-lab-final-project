/* kb_probe.c —— 键盘事件探针（定位「按键回传多一个垃圾字节」）
 *
 * 每个键盘事件发一串**全可打印**标记，PC 侧一眼看出是「多了事件」还是「TX 多发」：
 *
 *     事件 n ：  '<' hi lo '|'        (hi/lo 是该字节的两位十六进制)
 *     回车额外 ： 'E' 'N'             (测「成对写会不会丢字节」)
 *
 * 例：敲 d i r 回车，正常应为
 *     START<64|<69|<72|<0D|EN
 *
 * 判读：
 *   出现 <29| <4C| <4F| 之类        -> kb_fifo 里真的多出事件（ps2 侧 bug）
 *   出现 <664| 或 <64|| 之类错位    -> 串口 TX 多发/漏发字节（RTL TX 侧 bug）
 *
 * 编译：APP_BASE=0x2000 python build.py --app kb_probe.c
 * 下载：uart_load.py --port COM5 kb_probe.hex --no-wait --run
 */
#define DISP_W     (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR   (*(volatile unsigned int *)0x00200008u)
#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)
#define KB_STAT    (*(volatile unsigned int *)0x00300004u)
#define KB_DATA    (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR   (*(volatile unsigned int *)0x0030001Cu)
#define UART_RX    (*(volatile unsigned int *)0x00500000u)
#define UART_RXOK  (*(volatile unsigned int *)0x00500004u)
#define UART_TX    (*(volatile unsigned int *)0x00500008u)
#define UART_STAT  (*(volatile unsigned int *)0x0050000Cu)

static void u(unsigned int c)
{
    while ((UART_STAT & 1u) != 0u) {
    }
    UART_TX = c & 0xFFu;
}

static void hex2(unsigned int v)
{
    unsigned int hi = (v >> 4) & 0xFu;
    unsigned int lo = v & 0xFu;
    u(hi < 10u ? ('0' + hi) : ('a' + hi - 10u));
    u(lo < 10u ? ('0' + lo) : ('a' + lo - 10u));
}

void main(void)
{
    volatile unsigned int w;
    unsigned int c;

    DISP_MIRROR = 0u;               /* 关镜像：串口只由本程序控制 */

    /* 清键盘 FIFO（含存储）+ 清 UART RX 残留 */
    KB_CLEAR = 1u;
    for (w = 0; w < 2000u; w++) {
    }
    while ((UART_RXOK & 1u) != 0u) {
        (void)UART_RX;
        for (w = 0; w < 100u; w++) {
        }
    }

    DISP_CLR = 1;
    {
        const char *s = "[kb_probe] key -> '<hh|'  (Enter -> +EN)\r";
        while (*s) {
            DISP_W = (unsigned int)(unsigned char)*s++;
        }
    }

    /* 起始标记 */
    u('S'); u('T'); u('A'); u('R'); u('T');

    for (;;) {
        if ((KB_STAT & 1u) != 0u) {
            c = KB_DATA & 0xFFu;
            u('<');
            hex2(c);
            u('|');
            if (c == 0x0Du) {
                u('E');
                u('N');
            }
        }
    }
}
