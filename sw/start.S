/* start.S —— v4 程序入口（冯·诺依曼统一内存版）
 *
 * 内存：64 KiB 统一 RAM（unified_ram：16384 x 32），地址 0x00000000 ~ 0x0000FFFF
 *       —— 指令和数据都在里面（程序被加载/烧写到地址 0）
 * MMIO：0x00200000 显示、0x00300000 键盘、0x00400000 定时器
 *
 * 栈放在统一 RAM 顶部附近：sp = 0x0001F000（向上留 4 KiB 余量）。
 */
    .section .text.start, "ax"
    .globl _start
_start:
    lui     sp, 0x00010          /* sp = 0x00010000 = 64 KiB 顶端（unified_ram 只有 64 KiB） */
    addi    sp, sp, -2048        /* sp = 0x0000F800，栈向下生长，不越界 */
    call    main
1:  j       1b                   /* main 不应返回，兜底死循环 */
    .size _start, .-_start
