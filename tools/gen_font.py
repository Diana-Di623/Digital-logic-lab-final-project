#!/usr/bin/env python3
"""生成 lab11 字符点阵 font.hex。

格式（lab11 §11.1）：
- 256 个字符 × 16 行，共 4096 行
- 每行 12bit，高 3 位恒 0，低 9 位为点阵
- 一行 9 个点里，**最左边那个点 = bit0**
- 每行写 3 个十六进制数字，供 $readmemh 读取

生成方式：Pillow 渲染等宽字体到 8×16 格，第 9 位（bit8）恒 0 作字符间隔。

用法：
  python3 gen_font.py           # 生成 ../rtl/font.hex
  python3 gen_font.py --check   # 生成后自检
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

BASE = Path(__file__).resolve().parent.parent
OUT = BASE / "rtl" / "font.hex"

W, H = 8, 16            # 字符本体 8×16，第 9 位留空
PRINTABLE = range(32, 127)
FONT_CANDIDATES = [
    "/System/Library/Fonts/Menlo.ttc",
    "/System/Library/Fonts/Monaco.ttf",
    "/System/Library/Fonts/SFNSMono.ttf",
    "/System/Library/Fonts/Supplemental/Courier New.ttf",
]


def load_font():
    for path in FONT_CANDIDATES:
        if Path(path).exists():
            try:
                return path, ImageFont.truetype(path, 48)
            except OSError:
                continue
    raise SystemExit("找不到可用的等宽字体")


def render_char(font, ch):
    """返回 16 行、每行 9bit 的整数列表（bit0 = 最左点，bit8 = 0）。

    做法：先在 256×256 大画布上渲染，裁出字形，再等比缩到 8×16，
    最后二值化。小字号直接画会糊成一团。
    """
    if ch == " ":
        return [0] * H
    big = 256
    img = Image.new("L", (big, big), 0)
    ImageDraw.Draw(img).text((big // 8, big // 8), ch, font=font, fill=255)
    box = img.getbbox()
    if not box:
        return [0] * H
    glyph = img.crop(box)
    gw, gh = glyph.size
    scale = min(W / gw, H / gh)
    nw, nh = max(1, round(gw * scale)), max(1, round(gh * scale))
    glyph = glyph.resize((nw, nh), Image.LANCZOS)
    canvas = Image.new("L", (W, H), 0)
    canvas.paste(glyph, ((W - nw) // 2, (H - nh) // 2))
    rows = []
    for y in range(H):
        bits = 0
        for x in range(W):
            if canvas.getpixel((x, y)) > 110:
                bits |= 1 << x          # 最左点 -> bit0
        rows.append(bits)               # bit8 保持 0
    return rows


def build():
    path, font = load_font()
    print(f"字体：{path}（大画布渲染 + 缩放到 8×16）")
    table = []
    for code in range(256):
        if code in PRINTABLE:
            table.extend(render_char(font, chr(code)))
        else:
            table.extend([0] * H)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8") as fh:
        for value in table:
            fh.write(f"{value:03X}\n")
    print(f"写出 {OUT}：{len(table)} 行，{OUT.stat().st_size} 字节")
    return table


def check(table):
    errors = []
    if len(table) != 4096:
        errors.append(f"行数 {len(table)} != 4096")
    for i, v in enumerate(table):
        if v > 0x1FF:
            errors.append(f"第 {i + 1} 行 {v:03X} 超过 9bit")
    # 空格必须全 0
    if any(table[32 * 16:33 * 16]):
        errors.append("空格(0x20) 不是全 0")
    # 每个可打印字符（空格除外）至少一行有点
    blank = [chr(c) for c in PRINTABLE
             if chr(c) != " " and not any(table[c * 16:(c + 1) * 16])]
    if blank:
        errors.append(f"这些字符渲染成空白：{blank}")

    print("\n== 'A'(0x41) 16 行 ==")
    for r in range(16):
        v = table[0x41 * 16 + r]
        print(f"  row{r:2d}: {v:03X}  {v:09b}")
    print("\n== 抽查 ==")
    for ch in "0a!Z~":
        rows = [table[ord(ch) * 16 + r] for r in range(16)]
        print(f"  '{ch}' 非空行数={sum(1 for r in rows if r)}")

    if errors:
        print("\n自检失败：")
        for e in errors:
            print("  -", e)
        return False
    print("\n自检通过：4096 行、全部 ≤ 0x1FF、空格全 0、可打印字符均非空。")
    return True


def main():
    table = build()
    if "--check" in sys.argv and not check(table):
        sys.exit(1)


if __name__ == "__main__":
    main()
