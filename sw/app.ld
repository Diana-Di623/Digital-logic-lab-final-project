/* app.ld —— 可加载应用（由 shell 通过函数指针调用）的链接脚本
 *
 * 与 sections.ld 的区别：
 *   1) 基址 0x2000（下载区起点）
 *   2) 入口是 `_start`，但 _start 只做 `call main; ret`（不设 sp，用 shell 的栈）
 *
 * 关键：**所有可加载内容必须放在同一个输出段里**。
 * 否则 GCC 会把小数据放进 .sdata（不在 .data 里），ld 会给它单独的地址，
 * objcopy -O verilog 就打出两个 @ 块，中间还有对齐空洞 ⇒
 * 下载器按块写会出现"地址不连续"甚至丢数据（实测踩过：bench 的
 * g_n_alu/g_n_call/g_n_mem 落进 @0x2728 的第二块，导致参数读成 0，
 * 循环一次都不跑，ticks=1）。
 *
 * 用法：python build.py --app bench.c
 */
ENTRY(_start)

SECTIONS
{
    . = 0x00002000;

    .app : {
        *(.text.start)          /* app_start.S 的 _start 必须最先 */
        *(.text*)
        *(.rodata*) *(.srodata*)
        *(.data*)   *(.sdata*)
        *(.bss*)    *(.sbss*) *(COMMON)
    }

    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.debug*) }
}
