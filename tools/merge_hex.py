#!/usr/bin/env python3
"""merge_hex.py —— 把多个 hex 合并成一个（可选：往应用表里注册应用）

用途：
  1. 板级测试镜像：shell(0x0000) + bench(0x2000) + 应用表(0xE000)
     —— 这样不用串口下载就能验证"输入 bench 运行应用并返回"
  2. 任何需要"预置多段程序"的场合

用法：
    # shell + bench，并把 bench 注册为 0x2000
    python merge_hex.py -o test_app.hex shell.hex bench.hex --reg bench:0x2000

    # 只合并，不注册
    python merge_hex.py -o both.hex shell.hex bench.hex

应用表布局（见 shell.c）：RAM 0xE000 起，每条 20 字节
    struct app_rec { char name[12]; u32 entry; u32 size; }
    名字首字节为 0 表示空位
"""
import argparse
import sys

APP_BASE = 0xE000
APP_MAX = 8
REC = 20          # 12 + 4 + 4


def parse_hex(path):
    """返回 {byte_addr: byte}，支持多个 @ 块"""
    mem = {}
    base = 0
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.split("//")[0].strip()
            if not line:
                continue
            if line.startswith("@"):
                base = int(line[1:], 16) * 4        # hex 里 @ 是字地址
                continue
            w = int(line, 16) & 0xFFFFFFFF
            for i in range(4):
                mem[base + i] = (w >> (8 * i)) & 0xFF
            base += 4
    return mem


def main():
    ap = argparse.ArgumentParser(description="合并 hex，并可注册应用到应用表")
    ap.add_argument("inputs", nargs="+", help="输入的 hex 文件（按顺序合并，后写覆盖前写）")
    ap.add_argument("-o", "--out", default="merged.hex")
    ap.add_argument("--reg", action="append", default=[],
                    help="注册应用 NAME:ADDR[:SIZE]，可多次")
    ap.add_argument("--slots", type=int, default=0, help="预留空槽数（写零名，一般不用）")
    args = ap.parse_args()

    mem = {}
    for p in args.inputs:
        part = parse_hex(p)
        lo = min(part)
        hi = max(part)
        print("  %-24s %#06x .. %#06x  (%d B)" % (p, lo, hi, len(part)))
        mem.update(part)

    for i, spec in enumerate(args.reg):
        if i >= APP_MAX:
            print("警告: 应用数超过 %d，忽略 %s" % (APP_MAX, spec))
            continue
        parts = spec.split(":")
        name = parts[0][:11]
        entry = int(parts[1], 0)
        size = int(parts[2], 0) if len(parts) > 2 else 0
        rec = APP_BASE + i * REC
        nb = name.encode("ascii")
        for k in range(12):
            mem[rec + k] = nb[k] if k < len(nb) else 0
        for k in range(4):
            mem[rec + 12 + k] = (entry >> (8 * k)) & 0xFF
            mem[rec + 16 + k] = (size >> (8 * k)) & 0xFF
        print("  注册 %-12s -> %#06x  (size=%d)" % (name, entry, size))

    # 输出：按字地址排序，每个字只输出一次；只有地址不连续时才用 @ 跳转。
    # 旧实现按字节循环，满 4 字节后已经 flush，却在下一个字开始时再次
    # flush 空缓冲，写出一个零字，随后用 @ 回退重写同一地址。
    words = sorted({a // 4 for a in mem})
    if not words:
        print("空")
        return 1
    lines = []
    previous = None
    for word_addr in words:
        if previous is None or word_addr != previous + 1:
            lines.append("@%08x" % word_addr)
        byte_addr = word_addr * 4
        value = sum(mem.get(byte_addr + i, 0) << (8 * i) for i in range(4))
        lines.append("%08x" % value)
        previous = word_addr

    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("写出 %s（%d 行）" % (args.out, len(lines)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
