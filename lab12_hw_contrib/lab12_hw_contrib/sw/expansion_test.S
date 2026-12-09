    .section .text
    .globl _start
    .option norvc

_start:
    li s0, 0x00a00000
    li s1, 0x00700000
    li s2, 0x00400000
    li s3, 0x00900000
    li s4, 0x00600000
    li s5, 0x00b00000
    li s6, 0
    li t0, 0xe0000000
    sw t0, 0(s1)
    la t0, trap_handler
    csrw mtvec, t0

    # PACK16 with dependencies through both ALU forwarding and load-use.
    li s7, 1
    li t0, 0x12345678
    li t1, 0x9abcdef0
    li t3, 0x1000
    sw t1, 0(t3)
    lw t1, 0(t3)
    .insn r 0x0b, 0, 0, t2, t0, t1
    li t0, 0xdef05678
    bne t2, t0, fail

    li s7, 2
    li a0, 41
env_call:
    ecall
    li t0, 42
    bne a0, t0, fail
    csrr t0, mcause
    li t1, 11
    bne t0, t1, fail

    # One-shot IRQ, including AXI store acknowledgement in the handler.
    li s7, 3
    li t0, 100
    sw t0, 8(s2)
    li t0, 1
    sw t0, 12(s2)
    li t0, 4096
wait_irq:
    bnez s6, got_irq
    addi t0, t0, -1
    bnez t0, wait_irq
    j fail
got_irq:
    li t0, 1
    bne s6, t0, fail
    lw t0, 16(s2)
    bnez t0, fail

    # Interleave audio and pixel writes so address/data cross-device isolation
    # is visible. Draw the first row in red and leave the text overlay enabled.
    li s7, 4
    li t0, 0xf00
    sw t0, 4(s3)
    li t0, 4
    sb t0, 4(s4)
    li t0, 12500000
    sw t0, 8(s4)
    li t0, 8
    sb t0, 0(s4)
    li t0, 0
    li t1, 320
    li t2, 1
pixel_loop:
    sw t0, 0(s3)
    sw t2, 8(s3)
    addi t0, t0, 1
    bne t0, t1, pixel_loop
    sw t2, 16(s3)
    sw t2, 20(s3)
    lw t0, 4(s4)
    li t1, 4
    bne t0, t1, fail
    lw t0, 4(s3)
    li t1, 0xf00
    bne t0, t1, fail

    # A real card is optional. Check its CMD0 idle response without writing it.
    li s7, 5
    lw t0, 0(s5)
    andi t0, t0, 2
    beqz t0, no_sd
    li t0, 250000
slot_power_up:
    addi t0, t0, -1
    bnez t0, slot_power_up
    li s8, 10
idle_clocks:
    li a0, 0xff
    call spi_byte
    addi s8, s8, -1
    bnez s8, idle_clocks
    sw zero, 4(s5)
    li a0, 0x40
    call spi_byte
    li s8, 4
cmd0_arg:
    li a0, 0
    call spi_byte
    addi s8, s8, -1
    bnez s8, cmd0_arg
    li a0, 0x95
    call spi_byte
    li s8, 16
cmd0_poll:
    li a0, 0xff
    call spi_byte
    li t0, 1
    beq a0, t0, card_ok
    addi s8, s8, -1
    bnez s8, cmd0_poll
    j fail
card_ok:
    li t0, 1
    sw t0, 4(s5)
    li a0, 0xff
    call spi_byte
    li t1, 0xe000600d
    j passed
no_sd:
    li t1, 0xe001600d
passed:
    li t0, 0x600d
    sw t0, 0(s0)
    sw t1, 0(s1)
halt:
    j halt

fail:
    li t0, 1
    sw t0, 4(s5)
    li t0, 0xdead
    sw t0, 0(s0)
    li t0, 0xbae00000
    or t0, t0, s7
    sw t0, 0(s1)
    j halt

spi_byte:
    sb a0, 12(s5)
spi_busy:
    lw t0, 0(s5)
    andi t0, t0, 1
    bnez t0, spi_busy
    lbu a0, 12(s5)
    ret

trap_handler:
    csrr t4, mcause
    li t5, 11
    beq t4, t5, handle_ecall
    li t5, 0x80000007
    bne t4, t5, fail
    li t4, 1
    sw t4, 16(s2)
    addi s6, s6, 1
    mret
handle_ecall:
    csrr t4, mepc
    la t5, env_call
    bne t4, t5, fail
    addi t4, t4, 4
    csrw mepc, t4
    addi a0, a0, 1
    mret
