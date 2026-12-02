/* turtle.c —— 独立小乌龟（图形层）
 *
 * 屏幕布局：
 *   y = 0  .. 223    画布
 *   y = 224.. 231    输入行（黑底白字，"T> " + 命令）
 *
 * 命令：
 *   fd N / bk N      前进/后退 N 像素（画线）
 *   rt N / lt N      右转/左转 N 度
 *   pu / pd          抬笔/落笔
 *   cs               清屏
 *   home             回中心
 *   exit             退出（回 shell）
 *
 * 编译：APP_BASE=0x2000 python build.py --app turtle.c
 * 下载：uart_load.py --port COM5 turtle.hex --register turtle --no-wait
 * 运行：板子上敲 turtle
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
#define CANVAS_H 224       /* 画布高度 */
#define INPUT_Y  224       /* 输入行 y（16 像素高，用 8x16 字体）*/
#define CH 8               /* 字符宽 */
#define CHH 16             /* 字符高 */

/* ---------- 图形 ---------- */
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

/* 8x16 字符：亮点画 fg，暗点画 bg（bg 传背景色，保证字迹清晰）*/
static void gfx_glyph16(int x, int y, unsigned char ch,
                        unsigned int fg, unsigned int bg)
{
    int row, col;
    unsigned int bits;
    if (ch < 0x20 || ch > 0x7E) {
        ch = '?';
    }
    for (row = 0; row < CHH; row++) {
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

static void gfx_line(int x0, int y0, int x1, int y1, unsigned int c)
{
    int dx, dy, sx, sy, err;
    dx = (x1 > x0) ? (x1 - x0) : (x0 - x1);
    dy = (y1 > y0) ? (y1 - y0) : (y0 - y1);
    sx = (x0 < x1) ? 1 : -1;
    sy = (y0 < y1) ? 1 : -1;
    err = ((dx > dy) ? dx : -dy) / 2;
    for (;;) {
        /* 只画在画布区（y < CANVAS_H）*/
        if (x0 >= 0 && x0 < W && y0 >= 0 && y0 < CANVAS_H) {
            GFX_ADDR  = (unsigned int)(y0 * W + x0);
            GFX_COLOR = c;
            GFX_DATA  = 1u;
        }
        if (x0 == x1 && y0 == y1) {
            break;
        }
        {
            int e2 = err;
            if (e2 > -dx) { err -= dy; x0 += sx; }
            if (e2 < dy)  { err += dx; y0 += sy; }
        }
    }
}

/* ---------- sin/cos 表（0..90 度，放大 1000） ---------- */
static const short sin_tab[91] = {
    0, 17, 35, 52, 70, 87, 105, 122, 139, 156,
    173, 190, 208, 225, 242, 259, 276, 292, 309, 326,
    342, 358, 375, 391, 407, 423, 438, 454, 469, 485,
    500, 515, 530, 545, 559, 574, 588, 602, 616, 629,
    643, 656, 669, 682, 695, 707, 719, 731, 743, 755,
    766, 777, 788, 799, 809, 819, 829, 839, 848, 857,
    866, 875, 883, 891, 899, 906, 914, 921, 927, 934,
    940, 946, 951, 956, 961, 966, 970, 974, 978, 982,
    985, 988, 990, 993, 995, 996, 998, 999, 999, 1000,
    1000
};

static int tsin(int deg)
{
    int a = ((deg % 360) + 360) % 360;
    if (a <= 90)  return  (int)sin_tab[a];
    if (a <= 180) return  (int)sin_tab[180 - a];
    if (a <= 270) return -(int)sin_tab[a - 180];
    return -(int)sin_tab[360 - a];
}

static int tcos(int deg) { return tsin(deg + 90); }

/* ---------- 海龟状态 ---------- */
static int tx = 160, ty = 112;   /* 画布中心 */
static int tdir = 90;            /* 0=右 90=上 */
static int pen = 1;

/* ---------- 输入行 ---------- */
static char inbuf[40];
static int  inlen = 0;

static void draw_input(void)
{
    int i;
    /* 灰底 + 黑字，暗点画灰（保持背景），字迹清晰 */
    gfx_rect_fast(0, INPUT_Y, W, CHH, 0xFFFu);
    gfx_glyph16(0,  INPUT_Y, 'T', 0x000u, 0xFFFu);
    gfx_glyph16(8,  INPUT_Y, '>', 0x000u, 0xFFFu);
    gfx_glyph16(16, INPUT_Y, ' ', 0x000u, 0xFFFu);
    for (i = 0; i < inlen && i < 37; i++) {
        gfx_glyph16(24 + i * 8, INPUT_Y, (unsigned char)inbuf[i],
                    0x000u, 0xFFFu);
    }
}

/* ---------- 解析十进制 ---------- */
static int parse_dec(const char *s, unsigned int *out)
{
    unsigned int v = 0u;
    int any = 0;
    while (*s == ' ') s++;
    while (*s >= '0' && *s <= '9') {
        v = v * 10u + (unsigned int)(*s - '0');
        s++;
        any = 1;
    }
    while (*s == ' ') s++;
    if (*s != 0) return 0;
    *out = v;
    return any;
}

static int streq(const char *a, const char *b)
{
    while (*a && *b) {
        if (*a != *b) return 0;
        a++; b++;
    }
    return (*a == 0) && (*b == 0);
}

/* ---------- 执行命令 ---------- */
static void do_cmd(const char *cmd)
{
    unsigned int v;
    int c0 = cmd[0], c1 = cmd[1];
    const char *arg = cmd + 2;
    while (*arg == ' ') arg++;

    if (cmd[0] == 0) {
        return;
    }
    if (streq(cmd, "exit") || streq(cmd, "quit")) {
        unsigned int d;
        DISP_CLR = 1;           /* 清文本层：把硬件回显进去的输入擦掉 */
        for (d = 0; d < 50000u; d++) {
        }
        GFX_EN = 0u;            /* 关图形层，让文本层回来 */
        GFX_OR = 0u;
        for (d = 0; d < 50000u; d++) {   /* 等 MMIO 写稳定再复位 */
        }
        UART_RST = 1u;
        for (;;) {
        }
    }
    if (streq(cmd, "pu")) { pen = 0; return; }
    if (streq(cmd, "pd")) { pen = 1; return; }
    if (streq(cmd, "home")) { tx = 160; ty = 112; tdir = 90; return; }
    if (streq(cmd, "cs")) {
        gfx_rect_fast(0, 0, W, CANVAS_H, 0u);
        return;
    }
    /* fd N / bk N / rt N / lt N */
    if ((c0 == 'f' && c1 == 'd') ||
        (c0 == 'b' && c1 == 'k') ||
        (c0 == 'r' && c1 == 't') ||
        (c0 == 'l' && c1 == 't')) {
        if (!parse_dec(arg, &v)) {
            return;
        }
        if (c0 == 'f' || c0 == 'b') {
            int d = (c0 == 'f') ? (int)v : -(int)v;
            int nx = tx + (d * tcos(tdir)) / 1000;
            int ny = ty - (d * tsin(tdir)) / 1000;
            if (pen) gfx_line(tx, ty, nx, ny, 0xFFFu);
            tx = nx; ty = ny;
        } else if (c0 == 'r') {
            tdir = ((tdir - (int)v) % 360 + 360) % 360;
        } else {
            tdir = ((tdir + (int)v) % 360 + 360) % 360;
        }
    }
}

/* ---------- 主程序 ---------- */
void main(void)
{
    unsigned int w;

    /* 每次进入都重置海龟状态（static 变量跨次保留旧值）*/
    tx     = 160;      /* 回到画布中心 */
    ty     = 112;
    tdir   = 90;       /* 朝上 */
    pen    = 1;        /* 落笔 */
    inlen  = 0;        /* 清空输入缓冲 */
    inbuf[0] = 0;

    DISP_MIRROR = 0u;
    DISP_CLR = 1;         /* 清文本层：退出后 shell 里不会残留敲过的字 */
    GFX_OR = 0u;          /* 覆盖模式：图形层独占屏幕（输入行自己画）*/
    GFX_EN = 0u;          /* 先关着，清干净再开，避免闪一下旧内容 */

    gfx_rect_fast(0, 0, W, H, 0u);    /* 全屏黑（此时屏幕还显示文本）*/
    GFX_EN = 1u;          /* 现在才打开图形层 */
    draw_input();         /* 画输入行（灰底 T> ）*/

    KB_CLEAR = 1u;
    for (w = 0; w < 20000u; w++) {
    }

    for (;;) {
        if ((KB_STAT & 1u) != 0u) {
            unsigned int k = KB_DATA & 0xFFu;
            if (k == 0x0Du) {                /* CR：提交 */
                inbuf[inlen] = 0;
                draw_input();
                do_cmd(inbuf);
                inlen = 0;
                draw_input();
            } else if (k == 0x08u) {         /* BS：退格 */
                if (inlen > 0) {
                    inlen--;
                    draw_input();
                }
            } else if (k >= 0x20u && k <= 0x7Eu) {
                if (inlen < 38) {
                    inbuf[inlen++] = (char)k;
                    draw_input();
                }
            } else if (k >= 0x81u && k <= 0x84u) {
                /* 方向键：暂时忽略 */
            }
        }
    }
}
