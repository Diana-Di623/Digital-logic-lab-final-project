/* 独立键盘钢琴：通过 UART 下载到 0x2000，由 Shell 调用。
 * 编译：python3 sw/build.py --app piano.c
 * Shell 输入 load 后下载：
 * python3 tools/uart_load.py --port COM5 sw/piano.hex --register piano --run
 * 演奏输入仅来自 PS/2 键盘；键位映射和演奏参数完全属于本应用。
 */
#include "v4io.h"

static const char piano_keys[] = "asdfghjk";

/* 显示写由硬件自动镜像到 UART，无需再写 UART_TX。 */
static void puts_display(const char *s)
{
    while (*s) DISP_W = (unsigned int)(unsigned char)*s++;
}

static void play_key(unsigned char c)
{
    unsigned int i;
    if ((c >= 'A') && (c <= 'Z')) c += 'a' - 'A';
    for (i = 0u; i < sizeof(piano_keys) - 1u; ++i) {
        if (c == (unsigned char)piano_keys[i]) {
            AUDIO_NOTE = 8u | i;
            return;
        }
    }
    if (c == '-') {
        unsigned int volume = AUDIO_VOLUME;
        if (volume > 0u) AUDIO_VOLUME = volume - 1u;
    } else if ((c == '=') || (c == '+')) {
        unsigned int volume = AUDIO_VOLUME;
        if (volume < 4u) AUDIO_VOLUME = volume + 1u;
    }
}

int main(void)
{
    AUDIO_NOTE = 0u;
    AUDIO_HOLD = 6250000u;  /* 0.25 秒，25 MHz */
    AUDIO_VOLUME = 2u;
    puts_display("Piano: A S D F G H J K, -/+, Esc exits\r");
    for (;;) {
        unsigned char key;
        if (KB_STAT == 0u) continue;
        key = (unsigned char)KB_DATA;
        if (key == 0x1Bu) break;
        play_key(key);
    }
    AUDIO_NOTE = 0u;
    puts_display("\rPiano closed\r");
    return 0;              /* 正常返回 Shell，无需复位 CPU */
}
