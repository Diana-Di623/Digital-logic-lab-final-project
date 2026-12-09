    .section .text
    .globl _start
    .option norvc

_start:
    lui s0, 0x700
    lui s1, 0x800
    lui s2, 0xa00
    li s3, 5000000
    li t0, 0xd0000000
    sw t0, 0(s0)
wait_storage:
    lw t0, 4(s1)
    andi t0, t0, 3
    li t1, 3
    beq t0, t1, ddr_test
    addi s3, s3, -1
    bnez s3, wait_storage
    li s4, 1
    j fail

ddr_test:
    li s4, 2
    li t0, 0x80000100
    li t1, 0x84000100
    li t2, 0x87fffffc
    li t3, 0x11223344
    li t4, 0x55667788
    li t5, 0xa5c3f00d
    sw t3, 0(t0)
    sw t4, 4(t0)
    sw t5, 0(t1)
    sw t3, 0(t2)
    lw a0, 0(t0)
    bne a0, t3, fail
    lw a0, 4(t0)
    bne a0, t4, fail
    lw a0, 0(t1)
    bne a0, t5, fail
    lw a0, 0(t2)
    bne a0, t3, fail

    li s4, 3
    li a1, 0xaa
    sb a1, 1(t0)
    li a1, 0xbbcc
    sh a1, 6(t0)
    lw a0, 0(t0)
    li a1, 0x1122aa44
    bne a0, a1, fail
    lw a0, 4(t0)
    li a1, 0xbbcc7788
    bne a0, a1, fail

    li s4, 4
    lui t0, 0x31000
    lw s5, 0(t0)
    lw a0, 0(t0)
    bne a0, s5, fail
    beqz s5, fail
    li a1, 0xffffff
    beq s5, a1, fail
    srli a1, s5, 16
    beqz a1, fail

    li s4, 5
    lui t0, 0x30000
    lw t1, 0(t0)
    lw t2, 0(t0)
    bne t1, t2, fail

    li t0, 0x600d
    sw t0, 0(s2)
    li t0, 0xd0000000
    or t0, t0, s5
    sw t0, 0(s0)
pass: j pass

fail:
    li t0, 0xdead
    sw t0, 0(s2)
    li t0, 0xbad00000
    or t0, t0, s4
    sw t0, 0(s0)
halt: j halt
