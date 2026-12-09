    .section .text
    .globl _start
    .option norvc

    .macro check number, insn, left, right, expected
        li t2, \number
        li t0, \left
        li t1, \right
        \insn a0, t0, t1
        li a1, \expected
        bne a0, a1, fail
    .endm

_start:
    lui s0, 0xa00
    lui s1, 0x700
    lui s2, 0x800

    check 1,  mul,    -123, 17, -2091
    check 2,  mulh,   -2, 3, -1
    check 3,  mulhsu, -3, -1, 0xfffffffd
    check 4,  mulhu,  -1, -1, 0xfffffffe
    check 5,  div,    -17, 5, -3
    check 6,  divu,   -1, 4, 0x3fffffff
    check 7,  rem,    -17, 5, -2
    check 8,  remu,   -1, 4, 3
    check 9,  div,    0x80000000, -1, 0x80000000
    check 10, rem,    0x80000000, -1, 0
    check 11, divu,   5, 0, -1
    check 12, rem,    -7, 0, -7

    # 连续 M 指令及前递
    li t2, 13
    li t0, 9
    li t1, 4
    mul a0, t0, t1
    div a1, a0, t1
    rem a2, a0, a1
    bne a1, t0, fail
    bnez a2, fail

    # M 紧跟在 store 后，再由 load 为 M 的 rs2 提供数据。
    li t2, 14
    li a2, 0x1000
    sw t1, 0(a2)
    mul a0, t0, t1
    lw a1, 0(a2)
    div a0, a0, a1
    bne a0, t0, fail

    lui a1, 0x600d0
show_switches:
    lw a0, 0(s2)
    sw a0, 0(s0)
    or a3, a1, a0
    sw a3, 0(s1)
    j show_switches

fail:
    li a0, 0xdead
    sw a0, 0(s0)
    lui a1, 0xbad00
    or a1, a1, t2
    sw a1, 0(s1)
halt:
    j halt
