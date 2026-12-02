/* clear_apps.c —— 清空应用表（应用表在 RAM 0xE000，cpureset 不清它）
 *
 * 用途：注册表被写乱/有重复项时，用它一键清零，然后重新下载应用。
 * 编译：set APP_BASE=0x4000 && python build.py --app clear_apps.c
 * 下载：uart_load.py --port COM5 clear_apps.hex --no-wait --run
 * 运行后打印 "APPS CLEARED" 并 app_exit() 回 shell
 */

#define DISP_W     (*(volatile unsigned int *)0x00200000u)
#define DISP_CLR   (*(volatile unsigned int *)0x00200008u)
#define DISP_COLOR (*(volatile unsigned int *)0x0020000Cu)
#define UART_TX    (*(volatile unsigned int *)0x00500008u)
#define UART_STAT  (*(volatile unsigned int *)0x0050000Cu)
#define UART_RST   (*(volatile unsigned int *)0x00500010u)

#define CR 0x0D
#define APP_MAX   8
#define APP_BASE  0x0000E000u

struct app_rec {
    char         name[12];
    unsigned int entry;
    unsigned int size;
};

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

void main(void)
{
    volatile struct app_rec *t = (volatile struct app_rec *)APP_BASE;
    int i, k;

    DISP_COLOR = 0xFF0u;
    ps("CLEARING APP TABLE...");
    pc(CR);

    for (i = 0; i < APP_MAX; i++) {
        for (k = 0; k < 12; k++) {
            t[i].name[k] = 0;
        }
        t[i].entry = 0u;
        t[i].size  = 0u;
    }

    DISP_COLOR = 0x0F0u;
    ps("APPS CLEARED - download again");
    pc(CR);
    DISP_COLOR = 0xFFFu;

    for (i = 0; i < 800000; i++) {
    }
    DISP_COLOR = 0xFFFu;
    UART_RST = 1u;      /* 用复位回 shell（ret 路径有问题） */
    for (;;) {
    }
}
