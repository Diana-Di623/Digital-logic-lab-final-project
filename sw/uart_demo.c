/* uart_demo.c -- 可通过 UART bootloader 下载的简单串口程序
 *
 * 功能：读取一行文字，输出字符数并倒序打印。单独输入 q 退出回 Shell。
 * 编译：python3 build.py --app uart_demo.c
 * 下载：python3 ../tools/uart_load.py --port COM5 uart_demo.hex --run
 */

#include "v4io.h"

#define LINE_MAX 32

void main(void)
{
    char line[LINE_MAX];

    DISP_CLR = 1u;
    DISP_COLOR = 0x0FFu;
    ps("UART text demo");
    pc(CR);
    DISP_COLOR = 0xFFFu;
    ps("Type a line; enter q to quit.");
    pc(CR);

    for (;;) {
        unsigned int n = 0u;
        char c;

        ps("> ");
        for (;;) {
            c = key_wait();
            if (c == CR) {
                break;
            }
            if (n + 1u < LINE_MAX) {
                line[n++] = c;
            }
        }
        line[n] = 0;

        if ((n == 1u) && (line[0] == 'q')) {
            ps("bye");
            pc(CR);
            app_exit();
        }

        DISP_COLOR = 0xFF0u;
        ps("length: ");
        pdec(n);
        pc(CR);
        ps("reverse: ");
        while (n != 0u) {
            pc(line[--n]);
        }
        pc(CR);
        DISP_COLOR = 0xFFFu;
    }
}
