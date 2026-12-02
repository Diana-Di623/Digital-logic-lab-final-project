/* char_rain.c —— 字符雨（Matrix 风格，8x8 字符 + 8 级亮度 + 拖尾）
 *
 * 每列一个"雨滴"：
 *   - 头部（y）：亮绿 + 随机字符
 *   - 尾巴（y-1 .. y-len）：逐格变暗，字符保持（随机换）
 *   - y-len 之后：黑色（擦掉）
 *
 * 速度：每帧下降一格（8 像素），约 80ms/帧。
 *
 * 按 q 退出。
 */

#include "font8x8.h"

#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)

#define GFX_ADDR    (*(volatile unsigned int *)0x00900000u)
#define GFX_COLOR   (*(volatile unsigned int *)0x00900004u)
#define GFX_DATA    (*(volatile unsigned int *)0x00900008u)
#define GFX_EN      (*(volatile unsigned int *)0x00900010u)
#define GFX_OR      (*(volatile unsigned int *)0x00900014u)

#define KB_STAT     (*(volatile unsigned int *)0x00300004u)
#define KB_DATA     (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR    (*(volatile unsigned int *)0x0030001Cu)

#define UART_RST    (*(volatile unsigned int *)0x00500010u)
#define TIMER       (*(volatile unsigned int *)0x00400000u)

#define W 320
#define H 240
#define CH 8

/* ---------- 快速绘图（地址自增，无乘法/无函数调用开销） ---------- */
static void gfx_px_fast(int x, int y, unsigned int c)
{
    GFX_ADDR  = (unsigned int)(y * W + x);
    GFX_COLOR = c;
    GFX_DATA  = 1u;
}

static void gfx_rect_fast(int x, int y, int w, int h, unsigned int c)
{
    unsigned int addr = (unsigned int)(y * W + x);
    int j;
    for (j = 0; j < h; j++) {
        unsigned int a = addr;
        int i;
        for (i = 0; i < w; i++) {
            GFX_ADDR  = a;
            GFX_COLOR = c;
            GFX_DATA  = 1u;
            a++;
        }
        addr += W;
    }
}

/* 画一个 8x8 字符：亮点用 color，暗点用 0（不透明覆盖）*/
static void gfx_glyph8(int x, int y, unsigned char ch, unsigned int color)
{
    int row, col;
    unsigned char bits;
    if (ch < 0x20 || ch > 0x7E) {
        ch = '?';
    }
    if (y + CH <= 0 || y >= H) {
        return;
    }
    for (row = 0; row < CH; row++) {
        int yy = y + row;
        if (yy < 0 || yy >= H) {
            continue;
        }
        bits = font8x8[ch - 0x20][row];
        {
            unsigned int addr = (unsigned int)(yy * W + x);
            for (col = 0; col < CH; col++) {
                int xx = x + col;
                if (xx >= 0 && xx < W) {
                    GFX_ADDR  = addr;
                    GFX_COLOR = (bits & (0x80u >> col)) ? color : 0u;
                    GFX_DATA  = 1u;
                }
                addr++;
            }
        }
    }
}

/* ---------- 随机 ---------- */
static unsigned int rng_state = 0xC0FFEEu;
static unsigned int rnd(void)
{
    unsigned int x = rng_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rng_state = x;
    return x;
}

static unsigned char rain_ch(void)
{
    unsigned int r = rnd();
    /* 数码雨：数字为主，少量大写字母 */
    if ((r & 7u) != 0u) {
        return (unsigned char)('0' + (int)((r >> 8) % 10u));
    }
    return (unsigned char)('A' + (int)((r >> 6) % 26u));
}

/* ---------- 8 级绿色（0=最暗 .. 7=最亮） ---------- */
static const unsigned int G8[8] = {
    0x000u,  /* 0 黑（用来擦）*/
    0x010u,  /* 1 极暗 */
    0x030u,  /* 2 很暗 */
    0x050u,  /* 3 暗 */
    0x070u,  /* 4 中 */
    0x0A0u,  /* 5 亮 */
    0x0D0u,  /* 6 很亮 */
    0x0F0u   /* 7 最亮（头）*/
};

/* ---------- 雨滴 ---------- */
#define NCOL 40
#define NROW 30

struct drop {
    int y;                  /* 头部的行号（0..NROW-1，可以是负）*/
    int len;                /* 尾巴长度（3..12）*/
    unsigned char ch[NROW]; /* 每行的字符 */
};

static struct drop drops[NCOL];

void main(void)
{
    unsigned int w;
    int i, r;
    int frame = 0;

    DISP_MIRROR = 0u;
    GFX_OR = 0u;           /* 覆盖模式：纯图形 */
    GFX_EN = 1u;

    gfx_rect_fast(0, 0, W, H, 0u);   /* 清屏 */

    KB_CLEAR = 1u;
    for (w = 0; w < 20000u; w++) {
    }

    /* 初始化：每列随机起始 + 长度 */
    for (i = 0; i < NCOL; i++) {
        drops[i].y   = -1 - (int)((rnd() >> 3) % (unsigned int)NROW);
        drops[i].len = 3 + (int)((rnd() >> 5) % 10u);
        for (r = 0; r < NROW; r++) {
            drops[i].ch[r] = rain_ch();
        }
    }

    for (;;) {
        for (i = 0; i < NCOL; i++) {
            int x = i * CH;
            int head = drops[i].y;
            int len  = drops[i].len;
            int rr;

            /* 1) 头往下走一格 */
            head++;

            /* 2) 整个可见范围重绘：从 (head-len) 到 head */
            for (rr = 0; rr < NROW; rr++) {
                int y = rr * CH;

                if (rr == head) {
                    /* 头部：最亮，字符随机换 */
                    drops[i].ch[rr] = rain_ch();
                    gfx_glyph8(x, y, drops[i].ch[rr], G8[7]);
                } else if ((rr < head) && (rr >= head - len)) {
                    /* 尾巴：按距离衰减 */
                    int dist = head - rr;          /* 1..len */
                    int lvl  = 6 - (dist * 4) / (len + 1);
                    if (lvl < 1) lvl = 1;
                    gfx_glyph8(x, y, drops[i].ch[rr], G8[lvl]);
                } else {
                    /* 不在雨滴范围：擦黑 */
                    gfx_rect_fast(x, y, CH, CH, 0u);
                }
            }

            drops[i].y = head;

            /* 3) 头出了屏幕底部：重生 */
            if (head >= NROW) {
                drops[i].y   = -1;
                drops[i].len = 3 + (int)((rnd() >> 5) % 10u);
                for (r = 0; r < NROW; r++) {
                    drops[i].ch[r] = rain_ch();
                }
            }
        }

        frame++;

        /* 退出检查 */
        if ((KB_STAT & 1u) != 0u) {
            unsigned int k = KB_DATA & 0xFFu;
            if (k == 'q' || k == 'Q') {
                GFX_EN = 0u;
                UART_RST = 1u;
                for (;;) {
                }
            }
        }

        /* 帧率：约 80ms（2M 拍 @25MHz）*/
        {
            unsigned int t0 = TIMER;
            while ((TIMER - t0) < 2000000u) {
            }
        }
    }
}
