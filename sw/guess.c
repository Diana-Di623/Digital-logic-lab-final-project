/* guess.c —— 猜数字游戏（1~100）
 *
 * 用硬件 uptime 秒当随机种子，键盘输入数字 + 回车。
 * 键盘回显由 editor 硬件完成，本程序不写 DISP_W。
 *
 * 编译：APP_BASE=0x2000 python build.py --app guess.c
 * 下载：uart_load.py --port COM5 guess.hex --no-wait --run
 */

#define DISP_W     (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR   (*(volatile unsigned int *)0x00200008u)
#define DISP_COLOR (*(volatile unsigned int *)0x0020000Cu)
#define KB_STAT    (*(volatile unsigned int *)0x00300004u)
#define KB_DATA    (*(volatile unsigned int *)0x00300000u)
#define UART_TX    (*(volatile unsigned int *)0x00500008u)
#define UART_STAT  (*(volatile unsigned int *)0x0050000Cu)
#define UART_RST   (*(volatile unsigned int *)0x00500010u)
#define UPTIME_SEC (*(volatile unsigned int *)0x00400004u)

#define CR 0x0D
#define BS 0x08

static void pc(char c)
{
    DISP_W = (unsigned int)(unsigned char)c;
    if ((UART_STAT & 1u) == 0u) {
        UART_TX = (unsigned int)(unsigned char)c;
    }
    if ((unsigned char)c == CR) {
        if ((UART_STAT & 1u) == 0u) {
            UART_TX = 0x0Au;
        }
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
    char b[12];
    int n = 0;
    if (v == 0u) {
        pc('0');
        return;
    }
    while (v) {
        b[n++] = (char)('0' + (int)(v % 10u));
        v /= 10u;
    }
    while (n) {
        pc(b[--n]);
    }
}

/* 读键盘：等一个字符（不写屏幕，editor 已回显） */
static char gc(void)
{
    for (;;) {
        if (KB_STAT != 0) {
            return (char)(KB_DATA & 0xFF);
        }
    }
}

/* 读一个十进制数（回车结束） */
static unsigned int read_num(void)
{
    unsigned int v = 0;
    int any = 0;
    for (;;) {
        char c = gc();
        if (c == CR) {
            pc(CR);
            if (!any) {
                continue;
            }
            return v;
        }
        if (c == BS) {
            if (any) {
                v /= 10u;
                /* editor 已处理退格显示 */
            }
            continue;
        }
        if (c >= '0' && c <= '9') {
            v = v * 10u + (unsigned int)(c - '0');
            any = 1;
        }
    }
}

void main(void)
{
    unsigned int target, guess, tries;
    unsigned int seed;

    DISP_CLR = 1;
    seed = UPTIME_SEC * 7919u + 13u;          /* uptime 当种子 */
    target = seed % 100u + 1u;

    DISP_COLOR = 0x0FFu;
    ps("=== GUESS THE NUMBER (1..100) ===");
    pc(CR);
    DISP_COLOR = 0xFFFu;
    ps("Type a number and press Enter. Press q to quit.");
    pc(CR);
    pc(CR);

    tries = 0u;
    for (;;) {
        DISP_COLOR = 0xFF0u;
        ps("guess #");
        pdec(tries + 1u);
        ps(": ");
        DISP_COLOR = 0xFFFu;

        {
            char c = gc();
            if (c == 'q' || c == 'Q') {
                pc(CR);
                ps("the number was ");
                pdec(target);
                pc(CR);
                goto done;
            }
            /* 把刚读到的第一个字符退回去：用简易方式——重新解析 */
            if (c >= '0' && c <= '9') {
                unsigned int v = (unsigned int)(c - '0');
                for (;;) {
                    char d = gc();
                    if (d == CR) {
                        pc(CR);
                        break;
                    }
                    if (d >= '0' && d <= '9' && v < 100000u) {
                        v = v * 10u + (unsigned int)(d - '0');
                    }
                }
                guess = v;
            } else {
                continue;
            }
        }

        tries++;
        if (guess < target) {
            DISP_COLOR = 0xF80u;
            ps("too LOW");
            pc(CR);
        } else if (guess > target) {
            DISP_COLOR = 0x08Fu;
            ps("too HIGH");
            pc(CR);
        } else {
            DISP_COLOR = 0x0F0u;
            ps("*** CORRECT! ***  tries = ");
            pdec(tries);
            pc(CR);
            goto done;
        }
    }

done:
    DISP_COLOR = 0xFFFu;
    ps("bye");
    pc(CR);
    UART_RST = 1u;
    for (;;) {
    }
}
