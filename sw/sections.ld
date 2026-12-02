/* sections.ld —— v4 程序链接脚本
 *
 * 关键两点：
 *  1) _start 必须落在地址 0（CPU 复位后 pc=0）
 *  2) 所有可加载内容（.text/.rodata/.data）必须**连续**放在一个输出段里。
 *     否则 ld 会给 .rodata 一个单独的 LMA，objcopy -O verilog 会多打一个 @ 行，
 *     两个 @ 块地址还可能重叠（实测出现过 @00000000 与 @000000f9 重叠一个字），
 *     下载器按块写就会把同一个字写两次。
 *
 * 指令 ROM 只有 1K x 32 = 4 KiB。
 */
ENTRY(_start)

SECTIONS
{
    . = 0x00000000;

    .text : {
        *(.text.start)      /* start.S 永远排第一 */
        *(.text*)
        *(.rodata*)
        *(.srodata*)
        *(.data*)
        *(.sdata*)
    }

    ASSERT(SIZEOF(.text) <= 0x00001F00, "shell text overlaps IRQ vector")

    .irq_vector 0x00001F00 : {
        KEEP(*(.irq_vector))
    }

    .bss (NOLOAD) : {
        *(.bss*)
        *(.sbss*)
        *(COMMON)
    }

    ASSERT(. <= 0x00002000, "shell data overlaps application area")

    /DISCARD/ : {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
        *(.riscv.attributes)
    }
}
