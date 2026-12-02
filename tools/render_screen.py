#!/usr/bin/env python3
"""把 tb_screen.v 导出的 640x480 像素位图拼成 PNG。

输入：sim/screen_dump.txt（每行 640 个 '0'/'1'，480 行一帧，可能多帧）
输出：sim/screen.png（放大后的截图）
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

BASE = Path(__file__).resolve().parent.parent
DUMP = BASE / "sim" / "screen_typed.txt"     # tb_screen.v 打字版导出
OUT = BASE / "sim" / "screen_typed.png"
SCALE = 2


def main():
    lines = [ln for ln in DUMP.read_text().splitlines() if len(ln) == 640]
    if not lines:
        sys.exit("screen_dump.txt 里没有 640 宽的像素行，先跑 tb_screen")

    frames = len(lines) // 480
    # 取最后一帧（打字完成后的画面）
    frame = lines[-480:] if len(lines) >= 480 else lines
    rows = np.array([[1 if c == "1" else 0 for c in r] for r in frame], dtype=np.uint8)
    img = Image.fromarray(rows * 255)
    img = img.resize((640 * SCALE, 480 * SCALE), Image.NEAREST)
    img.save(OUT)
    print(f"帧数 {frames}，用第一帧；写出 {OUT}（{img.width}x{img.height}）")


if __name__ == "__main__":
    main()
