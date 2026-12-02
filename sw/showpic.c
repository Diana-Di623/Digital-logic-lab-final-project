/* showpic.c —— 开机直接展示一张图（程序化生成）
 *
 * 画面：
 *   - 渐变背景（深蓝 -> 紫红 -> 深紫）
 *   - 星空点缀（伪随机亮点）
 *   - 中央一个彩色圆环（多层同心圆，像素化）
 *   - 底部 "lab12  VPGA" 文字
 *
 * 按 q 退出（清屏，关图形层，回 shell）。
 *
 * 编译：APP_BASE=0x2000 python build.py --app showpic.c
 * 下载：uart_load.py --port COM5 showpic.hex --register pic --no-wait
 * 运行：板子上敲 pic
 */

#include "font8x16.h"

#define DISP_MIRROR (*(volatile unsigned int *)0x00200010u)
#define DISP_CLR    (*(volatile unsigned int *)0x00200008u)

#define GFX_ADDR    (*(volatile unsigned int *)0x00900000u)
#define GFX_COLOR   (*(volatile unsigned int *)0x00900004u)
#define GFX_DATA    (*(volatile unsigned int *)0x00900008u)
#define GFX_EN      (*(volatile unsigned int *)0x00900010u)
#define GFX_OR      (*(volatile unsigned int *)0x00900014u)

#define KB_STAT     (*(volatile unsigned int *)0x00300004u)
#define KB_DATA     (*(volatile unsigned int *)0x00300000u)
#define KB_CLEAR    (*(volatile unsigned int *)0x0030001Cu)

#define UART_RST    (*(volatile unsigned int *)0x00500010u)

#define W 320
#define H 240

/* ---------- 图形基础 ---------- */
static void gfx_px(int x, int y, unsigned int c)
{
    if (x < 0 || x >= W || y < 0 || y >= H) {
        return;
    }
    GFX_ADDR  = (unsigned int)(y * W + x);
    GFX_COLOR = c;
    GFX_DATA  = 1u;
}

/* 8x16 字符：亮点 fg，暗点 bg */
static void gfx_glyph16(int x, int y, unsigned char ch,
                        unsigned int fg, unsigned int bg)
{
    int row, col;
    unsigned int bits;
    if (ch < 0x20 || ch > 0x7E) {
        ch = '?';
    }
    for (row = 0; row < 16; row++) {
        int yy = y + row;
        if (yy < 0 || yy >= H) {
            continue;
        }
        bits = (unsigned int)font8x16[ch - 0x20][row];
        {
            unsigned int addr = (unsigned int)(yy * W + x);
            for (col = 0; col < 8; col++) {
                int xx = x + col;
                if (xx >= 0 && xx < W) {
                    GFX_ADDR  = addr;
                    GFX_COLOR = (bits & (0x80u >> col)) ? fg : bg;
                    GFX_DATA  = 1u;
                }
                addr++;
            }
        }
    }
}

/* 中点画圆（只画圆周，可选粗）*/
static void gfx_circle(int cx, int cy, int r, unsigned int c)
{
    int x = 0, y = r, d = 1 - r;
    while (x <= y) {
        gfx_px(cx + x, cy + y, c);
        gfx_px(cx - x, cy + y, c);
        gfx_px(cx + x, cy - y, c);
        gfx_px(cx - x, cy - y, c);
        gfx_px(cx + y, cy + x, c);
        gfx_px(cx - y, cy + x, c);
        gfx_px(cx + y, cy - x, c);
        gfx_px(cx - y, cy - x, c);
        if (d < 0) {
            d += 2 * x + 3;
        } else {
            d += 2 * (x - y) + 5;
            y--;
        }
        x++;
    }
}

/* ---------- 颜色工具 ---------- */
static unsigned int rgb(int r, int g, int b)
{
    return ((unsigned int)(r & 0xF) << 8) |
           ((unsigned int)(g & 0xF) << 4) |
           ((unsigned int)(b & 0xF));
}

/* ---------- 随机 ---------- */
static unsigned int rng_state = 0xACE1u;
static unsigned int rnd(void)
{
    unsigned int x = rng_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rng_state = x;
    return x;
}

/* ---------- 主程序 ---------- */
void main(void)
{
    int x, y;
    int k;
    unsigned int w;

    DISP_MIRROR = 0u;
    GFX_OR = 0u;           /* 覆盖模式 */
    GFX_EN = 1u;

    /* ① 渐变背景：亮蓝 -> 品红 -> 紫（整体提亮，RGB444 暗色在 VGA 上会压得很低）*/
    for (y = 0; y < H; y++) {
        int r, g, b;
        if (y < 120) {
            /* 亮蓝 -> 品红 */
            r = 2 + (y * 13) / 120;          /*  2 -> 15 */
            g = 6 + (y * 6) / 120;           /*  6 -> 12 */
            b = 15 - (y * 3) / 120;          /* 15 -> 12 */
        } else {
            /* 品红 -> 紫 */
            r = 15 - ((y - 120) * 6) / 120;  /* 15 ->  9 */
            g = 12 - ((y - 120) * 8) / 120;  /* 12 ->  4 */
            b = 12 - ((y - 120) * 4) / 120;  /* 12 ->  8 */
        }
        {
            unsigned int c = rgb(r, g, b);
            for (x = 0; x < W; x++) {
                gfx_px(x, y, c);
            }
        }
    }

    /* ② 星空：600 个随机亮点，越靠上越亮 */
    for (k = 0; k < 600; k++) {
        int sx = (int)(rnd() % (unsigned int)W);
        int sy = (int)(rnd() % 200u);
        unsigned int bright = (rnd() & 3u) == 0u ? 0xFu : 0x9u;
        gfx_px(sx, sy, rgb(bright, bright, bright));
    }

    /* ③ 中央彩色圆环（多层同心圆） */
    {
        int cx = 160, cy = 110;
        /* 外圈：暗紫 */
        gfx_circle(cx, cy, 80, rgb(10, 4, 14));
        gfx_circle(cx, cy, 79, rgb(10, 4, 14));
        /* 主环：青色 -> 绿色渐变（用几层叠） */
        gfx_circle(cx, cy, 68, rgb(2, 14, 12));
        gfx_circle(cx, cy, 67, rgb(4, 15, 10));
        gfx_circle(cx, cy, 66, rgb(6, 15, 8));
        gfx_circle(cx, cy, 65, rgb(8, 15, 6));
        /* 内环：黄色 */
        gfx_circle(cx, cy, 50, rgb(15, 14, 2));
        gfx_circle(cx, cy, 49, rgb(15, 14, 2));
        /* 中心点 */
        for (y = -6; y <= 6; y++) {
            for (x = -6; x <= 6; x++) {
                if (x * x + y * y <= 36) {
                    gfx_px(cx + x, cy + y, rgb(15, 15, 15));
                }
            }
        }
    }

    /* ④ 底部文字 "lab12  VPGA"（白色，带阴影） */
    {
        const char *s1 = "lab12";
        const char *s2 = "VPGA";
        int tx = 160 - (5 * 8) / 2;      /* "lab12" 居中 */
        int i;
        /* 阴影 */
        for (i = 0; i < 5; i++) {
            gfx_glyph16(tx + i * 8 + 1, 201, (unsigned char)s1[i], 0x000u, 0x000u);
        }
        /* 正文 */
        for (i = 0; i < 5; i++) {
            gfx_glyph16(tx + i * 8, 200, (unsigned char)s1[i], 0xFFFu, 0x000u);
        }
        /* VPGA 在右边 */
        tx = 160 - (4 * 8) / 2;
        for (i = 0; i < 4; i++) {
            gfx_glyph16(tx + i * 8 + 1, 221, (unsigned char)s2[i], 0x000u, 0x000u);
        }
        for (i = 0; i < 4; i++) {
            gfx_glyph16(tx + i * 8, 220, (unsigned char)s2[i], 0x8FFu, 0x000u);
        }
    }

    /* ⑤ 四角装饰线 */
    for (k = 0; k < 20; k++) {
        unsigned int c = rgb(15, 15, 15);
        gfx_px(4 + k, 4, c);
        gfx_px(4, 4 + k, c);
        gfx_px(W - 5 - k, 4, c);
        gfx_px(W - 5, 4 + k, c);
        gfx_px(4 + k, H - 5, c);
        gfx_px(4, H - 5 - k, c);
        gfx_px(W - 5 - k, H - 5, c);
        gfx_px(W - 5, H - 5 - k, c);
    }

    KB_CLEAR = 1u;
    for (w = 0; w < 20000u; w++) {
    }

    /* ⑥ 等按键 q 退出 */
    for (;;) {
        if ((KB_STAT & 1u) != 0u) {
            unsigned int kk = KB_DATA & 0xFFu;
            if (kk == 'q' || kk == 'Q') {
                unsigned int d;
                DISP_CLR = 1;
                for (d = 0; d < 50000u; d++) {
                }
                GFX_EN = 0u;
                for (d = 0; d < 50000u; d++) {
                }
                UART_RST = 1u;
                for (;;) {
                }
            }
        }
    }
}
