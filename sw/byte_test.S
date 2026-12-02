/* byte_test.S —— 专门覆盖 sb / sh / lb / lbu / lh / lhu 的测试程序
 *
 * 因为 prime 程序只有 lw/sw，字节路径从来没被测过。
 * 本程序把结果按顺序写到 0x400 起的固定地址，tb 直接断言这些字即可。
 *
 * 数据区放在 0x400，避免和代码（<0x200）重叠。
 */
    .section .text.start, "ax"
    .globl _start
_start:
    li      t0, 0x400               /* 数据区基址 */
    li      t1, 0x11223344
    sw      t1, 0x00(t0)            /* [0x400] = 0x11223344 */

    li      t2, 0xAA
    sb      t2, 0x01(t0)            /* [0x401] = 0xAA  -> [0x400] = 0x1122AA44 */
    li      t2, 0xBB
    sb      t2, 0x02(t0)            /* [0x402] = 0xBB  -> [0x400] = 0x11BBAA44 */

    lb      t3, 0x01(t0)            /* 0xFFFFFFAA */
    sw      t3, 0x10(t0)            /* [0x410] */
    lbu     t3, 0x01(t0)            /* 0x000000AA */
    sw      t3, 0x14(t0)            /* [0x414] */

    lb      t3, 0x02(t0)            /* 0xFFFFFFBB */
    sw      t3, 0x18(t0)            /* [0x418] */
    lbu     t3, 0x02(t0)            /* 0x000000BB */
    sw      t3, 0x1C(t0)            /* [0x41C] */

    lh      t3, 0x00(t0)            /* 0xFFFFAA44（bit15=1 -> 符号扩展） */
    sw      t3, 0x20(t0)            /* [0x420] */
    lhu     t3, 0x02(t0)            /* 0x000011BB */
    sw      t3, 0x24(t0)            /* [0x424] */

    li      t2, 0x5566
    sh      t2, 0x02(t0)            /* [0x402..3] = 0x66,0x55 -> [0x400] = 0x5566AA44 */
    lw      t4, 0x00(t0)
    sw      t4, 0x28(t0)            /* [0x428] = 0x5566AA44 */

    li      t2, 0x7F
    sb      t2, 0x03(t0)            /* [0x403] = 0x7F -> [0x400] = 0x7F66AA44 */
    lw      t4, 0x00(t0)
    sw      t4, 0x2C(t0)            /* [0x42C] = 0x7F66AA44 */
    sw      t4, 0x00(t0)            /* 最终 [0x400] = 0x7F66AA44 */

    li      t2, 0xC0DE
    sw      t2, 0x30(t0)            /* [0x430] = 0x0000C0DE  <- done 标志 */
1:  j       1b
