#!/usr/bin/env python3
"""校验并修正老师给的 vga_font.txt，输出 $readmemh 可直接用的 rtl/font.hex。

发现的问题（2026-11-16，mac）：
  老师原文件第 N 行（从 1 数）= 地址 N 的数据。
  即 A(0x41) 的 16 行从「第 1040 行」开始（000 000 010 038 …），
  而 $readmemh 会把文件第 1 行写进 mem[0] —— 直接读进去整体**错位一行**，
  每个字符都会显示成「自己的下半截 + 下一个字符的上半截」。

修正：开头补一行 000（地址 0），丢掉末尾多出的那一行，得到 4096 行：
  mem[i] = 地址 i 的数据。
"""
import re
import sys
from pathlib import Path

BASE = Path(__file__).resolve().parent
SRC = BASE / "vga_font.txt"
OUT = BASE.parent / "rtl" / "font.hex"

# lab11 原文里的 A（16 行，地址 1040..1055）
GOLDEN_A = ["000", "000", "010", "038", "06C", "0C6", "0C6", "0FE",
            "0C6", "0C6", "0C6", "0C6", "000", "000", "000", "000"]


def art(rows):
    return "\n".join(
        "".join("#" if (int(r, 16) >> x) & 1 else "." for x in range(9))
        for r in rows
    )


def main():
    raw = SRC.read_text(encoding="utf-8").splitlines()
    raw = [line.strip() for line in raw if line.strip()]

    errors = []
    if len(raw) != 4096:
        errors.append(f"行数 {len(raw)} != 4096")
    bad = [i + 1 for i, line in enumerate(raw)
           if not re.fullmatch(r"[0-9A-Fa-f]{3}", line)]
    if bad:
        errors.append(f"格式不对的行：{bad[:10]}")
    over = [(i + 1, line) for i, line in enumerate(raw)
            if re.fullmatch(r"[0-9A-Fa-f]{1,3}", line) and int(line, 16) > 0x1FF]
    if over:
        errors.append(f"超过 9bit 的行：{over[:10]}")

    if len(raw) < 4096:
        print("原文行数不够，没法继续", errors)
        sys.exit(1)

    # 判定对齐：raw[1040:1056] 是 A 则 mem[i]=地址 i；raw[1039:1055] 是 A 则错位一行
    def norm(rows):
        return [r.upper() for r in rows]

    aligned_at = None
    for offset in (0, -1):
        start = 1040 + offset
        if norm(raw[start:start + 16]) == GOLDEN_A:
            aligned_at = offset
            break

    print("== 对齐判定 ==")
    print(f"按 raw[1040:1056] 取 A：{'匹配' if norm(raw[1040:1056]) == GOLDEN_A else '不匹配'}")
    print(f"按 raw[1039:1055] 取 A：{'匹配' if norm(raw[1039:1055]) == GOLDEN_A else '不匹配'}")

    print("\n== 原文 A（第 1041 行起） ==")
    print(art(norm(raw[1040:1056])))

    if aligned_at is None:
        print("\n!! 两种对齐都不匹配，先别生成，人工看一眼", file=sys.stderr)
        sys.exit(2)

    if aligned_at == 0:
        # 文件本身就是 $readmemh 的对齐方式：文件第 i+1 行 -> mem[i]，直接可用
        fixed = raw[:4096]
        note = "文件本身对齐正确，无需修改"
    else:
        # 整体错位一行：开头补 000（地址 0），丢末尾一行
        fixed = ["000"] + raw[:4095]
        note = "文件错位一行，已补 000 并丢末尾行"

    print(f"\n== 处理：{note} ==")
    got = norm(fixed[1040:1056])
    if got != GOLDEN_A:
        print("处理后的 A 对不上！", got, file=sys.stderr)
        sys.exit(3)
    print("修正后 A（mem[1040..1055]）：")
    print(art(got))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(fixed) + "\n", encoding="utf-8")
    print(f"\n写出 {OUT}：{len(fixed)} 行")

    if errors:
        print("\n注意（不影响转换）：")
        for e in errors:
            print("  -", e)
        return
    print("校验：行数/格式/位宽全部通过，A 已对齐。")


if __name__ == "__main__":
    main()
