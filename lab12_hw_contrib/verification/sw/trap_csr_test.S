    .section .text
    .globl _start
    .option norvc
    .option norelax

    .macro expect actual, value
    li t3, \value
    bne \actual, t3, fail
    .endm

_start:
    li s0, 0x00a00000
    li s1, 1
    csrw mie, zero
    li t0, 0x12
    csrrw t2, mscratch, t0
    expect t2, 0
    li t0, 5
    csrrs t2, mscratch, t0
    expect t2, 0x12
    li t0, 3
    csrrc t2, mscratch, t0
    expect t2, 0x17
    csrrwi t2, mscratch, 9
    expect t2, 0x14
    csrrsi t2, mscratch, 2
    expect t2, 9
    csrrci t2, mscratch, 1
    expect t2, 11
    csrrs t2, mscratch, zero
    expect t2, 10
    csrrci t2, mscratch, 0
    expect t2, 10
    csrr t2, mscratch
    expect t2, 10

    li s1, 2
    la t0, trap_entry
    csrw mtvec, t0
    csrsi mstatus, 8
    li s2, 0
break_instruction:
    ebreak
    expect s2, 1
    csrr t2, mstatus
    andi t2, t2, 0x88
    expect t2, 0x88
    li t0, 0x600d
    sw t0, 0(s0)
halt:
    j halt

    .balign 4
trap_entry:
    csrr t2, mcause
    expect t2, 3
    csrr t2, mstatus
    andi t2, t2, 0x88
    expect t2, 0x80
    csrr t2, mepc
    la t3, break_instruction
    bne t2, t3, fail
    addi t2, t2, 4
    csrw mepc, t2
    addi s2, s2, 1
    mret

fail:
    li t0, 0x8000
    or t0, t0, s1
    sw t0, 0(s0)
    j halt
