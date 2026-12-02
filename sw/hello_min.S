    .section .text
    .globl _start
_start:
    # 验证流水线/工具链最小程序：往 0x00200000（显示段）写 "HI"
    lui   t0, 0x00200          # t0 = 0x00200000
    li    t1, 0x48             # 'H'
    sw    t1, 0(t0)
    li    t1, 0x49             # 'I'
    sw    t1, 0(t0)
    li    t1, 0x0D             # CR（v3/v4 只用 0x0D 换行）
    sw    t1, 0(t0)
spin:
    j     spin
