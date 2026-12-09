/* v4io.h —— 应用（app）用的板级 IO 封装
 *
 * 应用由 shell 通过函数指针调用，复用 shell 的栈，
 * 所有外设都走固定 MMIO 地址（见 ARCH_EVOLUTION.md §4 段表）。
 */
#ifndef V4IO_H
#define V4IO_H

#define DISP_W     (*(volatile unsigned int *)0x00200000u)   /* 追加字符 */
#define DISP_CLR   (*(volatile unsigned int *)0x00200008u)   /* 写 1 清屏 */
#define DISP_COLOR (*(volatile unsigned int *)0x0020000Cu)   /* 行颜色 RGB444 */
#define KB_STAT    (*(volatile unsigned int *)0x00300004u)   /* 键盘非空 */
#define KB_DATA    (*(volatile unsigned int *)0x00300000u)   /* 弹键 */
#define TIMER      (*(volatile unsigned int *)0x00400000u)   /* 25MHz 计数 */
#define IRQ_PERIOD (*(volatile unsigned int *)0x00400008u)   /* 中断周期拍数 */
#define IRQ_CTRL   (*(volatile unsigned int *)0x0040000Cu)   /* bit0 使能，bit1 周期 */
#define IRQ_PENDING (*(volatile unsigned int *)0x00400010u)  /* 读挂起，写 1 清除 */
#define UART_RX    (*(volatile unsigned int *)0x00500000u)   /* 收字符（读即出队） */
#define UART_RXOK  (*(volatile unsigned int *)0x00500004u)   /* bit0 有数据 */
#define UART_TX    (*(volatile unsigned int *)0x00500008u)   /* 发字符 */
#define UART_STAT  (*(volatile unsigned int *)0x0050000Cu)   /* bit0 TX 满 */
#define UART_RST   (*(volatile unsigned int *)0x00500010u)   /* 写 1 复位 CPU（exit） */
#define AUDIO_NOTE (*(volatile unsigned int *)0x00600000u)   /* bit3 发声，bit2:0 音符 */
#define AUDIO_VOLUME (*(volatile unsigned int *)0x00600004u) /* 音量 0..4 */
#define AUDIO_HOLD (*(volatile unsigned int *)0x00600008u)   /* 持续 25MHz 拍数，0=保持 */
#define SD_CTRL    (*(volatile unsigned int *)0x00700000u)   /* bit0: CS asserted */
#define SD_DIV     (*(volatile unsigned int *)0x00700004u)   /* SCK half-period minus 1 */
#define SD_DATA    (*(volatile unsigned int *)0x00700008u)   /* write TX byte/read last RX */
#define SD_STATUS  (*(volatile unsigned int *)0x0070000Cu)   /* bit0 busy, bit1 done, bit2 raw CD */

#define CR 0x0D

static inline void pc(char c)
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

static inline void ps(const char *s)
{
    while (*s) {
        pc(*s++);
    }
}

static inline void pdec(unsigned int v)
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

/* 取一个键：串口优先，其次键盘；返回 0 表示暂时没有 */
static inline char key_poll(void)
{
    if ((UART_RXOK & 1u) != 0u) {
        unsigned char u = (unsigned char)(UART_RX & 0xFFu);
        if (u != 0u) {
            if (u == 0x0Au) u = CR;
            pc((char)u);
            return (char)u;
        }
        /* u==0：标志误报或空读，继续查键盘 */
    }
    if (KB_STAT != 0) {
        return (char)(KB_DATA & 0xFFu);
    }
    return 0;
}

/* 阻塞取键 */
static inline char key_wait(void)
{
    char c;
    while ((c = key_poll()) == 0) {
    }
    return c;
}

/* 退出应用，回 shell（复位 CPU；shell 代码在 0~0x1967 不会被覆盖） */
static inline void app_exit(void)
{
    DISP_COLOR = 0xFFFu;      /* 先恢复白色：cur_color 只被 rst 复位，cpu_rst 不动它 */
    UART_RST = 1u;
    for (;;) {
    }
}

#endif /* V4IO_H */
