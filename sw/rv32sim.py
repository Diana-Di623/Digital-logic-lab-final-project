"""rv32sim.py —— 极简 RV32I 模拟器，用来在不接板子的情况下验证 shell.hex 的行为。

只实现本工程用到的指令子集（RV32I 基础整数指令，无 CSR/中断）。
把 0x00200000 / 0x00200008 / 0x00300000 / 0x00300004 当作 MMIO，
其余 0x00100000 段当作 128 KiB 数据 RAM。

用法：
    python rv32sim.py shell.hex --keys "hello\\rfib 10\\rtime\\rxyz\\r"
"""
import argparse
import sys

BASE_RAM = 0x00000000            # 冯·诺依曼：指令与数据同一块 128 KiB
RAM_WORDS = 32 * 1024            # 128 KiB

DISP_W = 0x00200000
DISP_CLR = 0x00200008
KB_DATA = 0x00300000
KB_STAT = 0x00300004
TIMER = 0x00400000


def load_hex(path):
    """返回 (base_word_addr, [words...])，支持 @ 字地址（讲义格式）。"""
    words = {}
    addr = 0
    for line in open(path, encoding="utf-8", errors="replace"):
        line = line.strip()
        if not line:
            continue
        if line.startswith("@"):
            addr = int(line[1:], 16)
            continue
        words[addr] = int(line, 16) & 0xFFFFFFFF
        addr += 1
    n = max(words) + 1
    mem = [0] * n
    for a, w in words.items():
        mem[a] = w
    return mem


class RV32:
    def __init__(self, imem, keystrokes):
        self.imem = imem
        self.x = [0] * 32
        self.pc = 0
        self.ticks_val = 0
        self.ram = {}
        for i, w in enumerate(imem):          # 程序被“加载”到统一 RAM 的地址 0
            for b in range(4):
                self.ram[i * 4 + b] = (w >> (8 * b)) & 0xFF
        self.out = []                 # 写到显示的字符
        self.clears = 0
        self.keys = list(keystrokes)
        self.steps = 0
        self.storelog = []
        self.syscalls = []

    # ---------- 内存 ----------
    def _mmio_read(self, addr):
        if addr == KB_DATA:
            return ord(self.keys.pop(0)) if self.keys else 0
        if addr == KB_STAT:
            return 1 if self.keys else 0
        if addr == TIMER:
            return self.ticks_val & 0xFFFFFFFF
        return 0

    def fetch(self, pc):
        addr = pc & 0xFFFFFFFC
        if BASE_RAM <= addr < BASE_RAM + RAM_WORDS * 4:
            off = addr - BASE_RAM
            return (self.ram.get(off, 0) | (self.ram.get(off + 1, 0) << 8) |
                    (self.ram.get(off + 2, 0) << 16) | (self.ram.get(off + 3, 0) << 24))
        return 0

    def load(self, addr, size, signed):
        addr &= 0xFFFFFFFF
        if addr in (KB_DATA, KB_STAT, TIMER):
            v = self._mmio_read(addr)
        elif BASE_RAM <= addr < BASE_RAM + RAM_WORDS * 4:
            off = addr - BASE_RAM
            v = 0
            for i in range(size):
                b = self.ram.get(off + i, 0)
                v |= b << (8 * i)
        else:
            v = 0
        if signed:
            bits = 8 * size
            if v & (1 << (bits - 1)):
                v -= (1 << bits)
        return v & 0xFFFFFFFF

    def store(self, addr, size, value):
        addr &= 0xFFFFFFFF
        value &= 0xFFFFFFFF
        if addr == DISP_W:
            self.out.append(chr(value & 0xFF))
            return
        if addr == DISP_CLR:
            self.clears += 1
            self.out.append("\n[清屏]\n")
            return
        if BASE_RAM <= addr < BASE_RAM + RAM_WORDS * 4:
            off = addr - BASE_RAM
            for i in range(size):
                self.ram[off + i] = (value >> (8 * i)) & 0xFF
            self.storelog.append((self.pc, addr, size, value & ((1 << (8 * size)) - 1)))

    # ---------- 工具 ----------
    def rd(self, i):
        return 0 if i == 0 else self.x[i]

    def wr(self, i, v):
        if i != 0:
            self.x[i] = v & 0xFFFFFFFF

    @staticmethod
    def sext(v, bits):
        if v & (1 << (bits - 1)):
            v -= (1 << bits)
        return v & 0xFFFFFFFF

    # ---------- 主循环 ----------
    def run(self, max_steps=5_000_000):
        while self.steps < max_steps:
            # app 模式：main 的 ret 回到 ra=0 ⇒ 视为"应用返回"，正常结束
            if getattr(self, "app_mode", False) and self.pc == 0 and self.steps > 100:
                print("=== app 返回（pc=%#x ra=%#x）===" % (self.pc, self.x[1]))
                break
            self.steps += 1
            self.ticks_val += 1
            ins = self.fetch(self.pc)
            if getattr(self, "trace", False) and self.steps <= 480:
                print("  %08x: %08x  ra=%08x sp=%08x" % (self.pc, ins, self.x[1], self.x[2]))
            opcode = ins & 0x7F
            rd = (ins >> 7) & 0x1F
            f3 = (ins >> 12) & 0x7
            rs1 = (ins >> 15) & 0x1F
            rs2 = (ins >> 20) & 0x1F
            f7 = (ins >> 25) & 0x7F
            npc = (self.pc + 4) & 0xFFFFFFFF

            if opcode == 0x37:                                  # LUI
                self.wr(rd, ins & 0xFFFFF000)
            elif opcode == 0x17:                                # AUIPC
                self.wr(rd, (self.pc + (ins & 0xFFFFF000)) & 0xFFFFFFFF)
            elif opcode == 0x6F:                                # JAL
                imm = self.sext(((ins >> 31) << 20) | (((ins >> 12) & 0xFF) << 12) |
                                (((ins >> 20) & 1) << 11) | (((ins >> 21) & 0x3FF) << 1), 21)
                self.wr(rd, npc)
                npc = (self.pc + imm) & 0xFFFFFFFF
            elif opcode == 0x67:                                # JALR
                imm = self.sext(ins >> 20, 12)
                t = (self.rd(rs1) + imm) & 0xFFFFFFFE
                self.wr(rd, npc)
                npc = t
            elif opcode == 0x63:                                # BRANCH
                imm = self.sext(((ins >> 31) << 12) | (((ins >> 7) & 1) << 11) |
                                (((ins >> 25) & 0x3F) << 5) | (((ins >> 8) & 0xF) << 1), 13)
                a, b = self.rd(rs1), self.rd(rs2)
                sa = a - (1 << 32) if a & 0x80000000 else a
                sb = b - (1 << 32) if b & 0x80000000 else b
                take = {0: a == b, 1: a != b,
                        4: sa < sb, 5: sa >= sb,
                        6: a < b, 7: a >= b}.get(f3, False)
                if take:
                    npc = (self.pc + imm) & 0xFFFFFFFF
            elif opcode == 0x03:                                # LOAD
                imm = self.sext(ins >> 20, 12)
                addr = (self.rd(rs1) + imm) & 0xFFFFFFFF
                size = {0: 1, 1: 2, 2: 4, 4: 1, 5: 2}.get(f3, 4)
                signed = f3 in (0, 1, 2)
                self.wr(rd, self.load(addr, size, signed))
            elif opcode == 0x23:                                # STORE
                imm = self.sext(((ins >> 25) << 5) | ((ins >> 7) & 0x1F), 12)
                addr = (self.rd(rs1) + imm) & 0xFFFFFFFF
                size = {0: 1, 1: 2, 2: 4}.get(f3, 4)
                self.store(addr, size, self.rd(rs2))
            elif opcode == 0x13:                                # OP-IMM
                imm = self.sext(ins >> 20, 12)
                a = self.rd(rs1)
                if f3 == 0:
                    r = (a + imm) & 0xFFFFFFFF
                elif f3 == 2:
                    r = 1 if (a - (1 << 32) if a & 0x80000000 else a) < \
                              (imm - (1 << 32) if imm & 0x80000000 else imm) else 0
                elif f3 == 3:
                    r = 1 if a < imm else 0
                elif f3 == 4:
                    r = a ^ imm
                elif f3 == 6:
                    r = a | imm
                elif f3 == 7:
                    r = a & imm
                elif f3 == 1:
                    r = (a << (imm & 0x1F)) & 0xFFFFFFFF
                elif f3 == 5:
                    if f7 & 0x20:
                        sa = a - (1 << 32) if a & 0x80000000 else a
                        r = (sa >> (imm & 0x1F)) & 0xFFFFFFFF
                    else:
                        r = a >> (imm & 0x1F)
                else:
                    r = 0
                self.wr(rd, r)
            elif opcode == 0x33:                                # OP
                a, b = self.rd(rs1), self.rd(rs2)
                sa = a - (1 << 32) if a & 0x80000000 else a
                sb = b - (1 << 32) if b & 0x80000000 else b
                if f3 == 0:
                    r = (a - b) & 0xFFFFFFFF if (f7 & 0x20) else (a + b) & 0xFFFFFFFF
                elif f3 == 1:
                    r = (a << (b & 0x1F)) & 0xFFFFFFFF
                elif f3 == 2:
                    r = 1 if sa < sb else 0
                elif f3 == 3:
                    r = 1 if a < b else 0
                elif f3 == 4:
                    r = a ^ b
                elif f3 == 5:
                    r = (sa >> (b & 0x1F)) & 0xFFFFFFFF if (f7 & 0x20) else a >> (b & 0x1F)
                elif f3 == 6:
                    r = a | b
                else:
                    r = a & b
                self.wr(rd, r)
            elif opcode == 0x0F:                                # FENCE
                pass
            elif opcode == 0x73:                                # SYSTEM
                self.syscalls.append(self.pc)
                break
            else:
                raise SystemExit("未知指令 0x%08x @ pc=0x%08x" % (ins, self.pc))

            self.pc = npc
            if self.pc == self.pc and self.steps > 100 and self.pc == 0:
                pass
        return self.out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("hex")
    ap.add_argument("--keys", default="")
    ap.add_argument("--max-steps", type=int, default=3_000_000)
    ap.add_argument("--dump", default="", help="ADDR:COUNT，按字打印内存")
    ap.add_argument("--start", default="0", help="初始 pc（下载到非 0 地址的应用用）")
    ap.add_argument("--app", action="store_true", help="app 模式：pc 回 0 视为应用返回")
    ap.add_argument("--trace", action="store_true", help="打印前 480 条指令")
    ap.add_argument("--poke", action="append", default=[], help="ADDR:VALUE，启动前写内存（可多次）")
    ap.add_argument("--storelog", default="", help="只记录落在 ADDR:COUNT 范围内的 store")
    args = ap.parse_args()

    imem = load_hex(args.hex)
    keys = args.keys.encode("utf-8").decode("unicode_escape") if args.keys else ""
    cpu = RV32(imem, keys)
    if args.start and int(args.start, 0) != 0:
        cpu.pc = int(args.start, 0)
        print("初始 pc = %#x" % cpu.pc)
    for spec in args.poke:
        a_str, v_str = spec.split(":")
        a, v = int(a_str, 0), int(v_str, 0)
        for k in range(4):
            cpu.ram[a + k] = (v >> (8 * k)) & 0xFF
    if args.app:
        cpu.app_mode = True
        cpu.x[2] = 0x0000F800      # sp：模拟"由 shell 调用"的栈（见 start.S）
    if args.trace:
        cpu.trace = True
    out = cpu.run(args.max_steps)

    text = "".join(out)
    print("=== 输出（%d 字符）===" % len(text))
    print(text.replace("\r", "\\r\n"))
    if args.dump:
        base, cnt = args.dump.split(":")
        base = int(base, 0)
        cnt = int(cnt, 0)
        print("=== 内存 dump 0x%x 起 %d 个字 ===" % (base, cnt))
        for i in range(cnt):
            a = base + i * 4
            off = a - BASE_RAM
            w = (cpu.ram.get(off, 0) | (cpu.ram.get(off + 1, 0) << 8) |
                 (cpu.ram.get(off + 2, 0) << 16) | (cpu.ram.get(off + 3, 0) << 24))
            print("  0x%04x = 0x%08x" % (a, w))
    if args.storelog:
        base, cnt = args.storelog.split(":")
        lo, hi = int(base, 0), int(base, 0) + int(cnt, 0)
        print("=== store 日志（地址 %#x..%#x）===" % (lo, hi))
        for pc, addr, size, val in cpu.storelog:
            if lo <= addr < hi:
                print("   pc=%08x  %s  @%08x <- %0*x" % (pc, {1:"sb",2:"sh",4:"sw"}[size], addr, size*2, val))
    print("=== 统计 ===")
    print("指令数:", cpu.steps, " 清屏次数:", cpu.clears,
          " 剩余未消费按键:", len(cpu.keys))
    return 0


if __name__ == "__main__":
    sys.exit(main())
