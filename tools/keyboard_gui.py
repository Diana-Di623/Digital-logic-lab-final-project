#!/usr/bin/env python3
"""lab11 字符输入界面 —— Mac 键盘演示 GUI（软件模拟，非 RTL）。

用途：不用上板就能看「按键 → PS/2 帧 → 解码 → 30x70 字符屏」的全过程。
注意：这是**逻辑复刻**，不是 RTL 实测，不能替代上板验收。

硬件延迟模拟：
  * PS/2 帧 = 11 位（起始 + 8 数据 + 奇校验 + 停止），一位 60µs（16.7kHz），
    一帧约 0.66ms；字符要等帧传完才出现在屏幕上。
  * 松开键会发 F0 + make code 两帧，被解码器吃掉，不产生字符。
  * 按住不放：系统键盘重复会被当作 PS/2 typematic 重复帧处理。

运行：python3 keyboard_gui.py
"""
import queue
import sys
import time
from pathlib import Path

import numpy as np
import tkinter as tk
from PIL import Image, ImageTk

BASE = Path(__file__).resolve().parent.parent
FONT_FILE = BASE / "rtl" / "font.hex"

COLS, ROWS = 70, 30
CW, CH = 9, 16                 # 每字符 9x16 点
SCR_W, SCR_H = 640, 480        # VGA 有效区
FRAME_BITS = 11
BIT_US = 60                    # 每 bit 60us (16.7kHz)
FRAME_MS = FRAME_BITS * BIT_US / 1000.0   # 一帧 0.66ms

# ----------------------------------------------------------------------------
# 字体：4096 行 12bit，bit0 = 最左点
# ----------------------------------------------------------------------------
def load_font():
    rows = [line.strip() for line in FONT_FILE.read_text().splitlines() if line.strip()]
    if len(rows) != 4096:
        sys.exit(f"font.hex 行数 {len(rows)} != 4096")
    arr = np.zeros((256, CH, CW), dtype=np.uint8)
    for code in range(256):
        for r in range(CH):
            bits = int(rows[code * CH + r], 16)
            for c in range(CW):
                arr[code, r, c] = (bits >> c) & 1
    return arr


FONT = load_font()

# ----------------------------------------------------------------------------
# PS/2 set2 扫描码表
# ----------------------------------------------------------------------------
BASE_MAP = {
    0x0E: '`', 0x16: '1', 0x1E: '2', 0x26: '3', 0x25: '4', 0x2E: '5',
    0x36: '6', 0x3D: '7', 0x3E: '8', 0x46: '9', 0x45: '0',
    0x4E: '-', 0x55: '=', 0x5D: '\\', 0x54: '[', 0x5B: ']',
    0x4C: ';', 0x52: "'", 0x41: ',', 0x49: '.', 0x4A: '/',
    0x15: 'q', 0x1D: 'w', 0x24: 'e', 0x2D: 'r', 0x2C: 't',
    0x35: 'y', 0x3C: 'u', 0x43: 'i', 0x44: 'o', 0x4D: 'p',
    0x1C: 'a', 0x1B: 's', 0x23: 'd', 0x2B: 'f', 0x34: 'g',
    0x33: 'h', 0x3B: 'j', 0x42: 'k', 0x4B: 'l',
    0x1A: 'z', 0x22: 'x', 0x21: 'c', 0x2A: 'v', 0x32: 'b',
    0x31: 'n', 0x3A: 'm',
    0x29: ' ', 0x5A: '\r', 0x66: '\x08', 0x0D: '\t', 0x76: '\x1b',
}
SHIFT_MAP = {
    0x0E: '~', 0x16: '!', 0x1E: '@', 0x26: '#', 0x25: '$', 0x2E: '%',
    0x36: '^', 0x3D: '&', 0x3E: '*', 0x46: '(', 0x45: ')',
    0x4E: '_', 0x55: '+', 0x5D: '|', 0x54: '{', 0x5B: '}',
    0x4C: ':', 0x52: '"', 0x41: '<', 0x49: '>', 0x4A: '?',
}
CHAR2CODE = {v: k for k, v in BASE_MAP.items() if not v.isalpha() or len(v) == 1}
CHAR2CODE.update({v.upper(): k for k, v in BASE_MAP.items() if v.isalpha()})
CHAR2CODE.update({v: k for k, v in SHIFT_MAP.items()})


def build_frames(ch):
    """把一个字符变成 PS/2 帧序列 [(code, is_break, is_ext), ...]"""
    if ch in CHAR2CODE:
        code = CHAR2CODE[ch]
        need_shift = (ch.isupper()) or (ch in SHIFT_MAP.values())
        frames = []
        if need_shift:
            frames.append((0x12, False, False))       # LShift make
        frames.append((code, False, False))            # 主键 make
        frames.append((0xF0, True,  False))            # 断码前缀（is_break 标记，对应 ps2_rx）
        frames.append((code, False, False))            # 主键 break
        if need_shift:
            frames.append((0xF0, True,  False))
            frames.append((0x12, False, False))        # LShift break
        return frames
    return []


# ----------------------------------------------------------------------------
# 解码器（复刻 ps2_decode）
# ----------------------------------------------------------------------------
class Decoder:
    def __init__(self):
        self.break_next = False
        self.ext_next = False
        self.shift = False
        self.caps = False
        self.last = None

    def feed(self, code, is_break, is_ext):
        self.last = (code, is_break, is_ext)
        if is_break:
            self.break_next = True
            return None
        if is_ext:
            self.ext_next = True
            return None
        if self.break_next:
            if code in (0x12, 0x59):
                self.shift = False
            self.break_next = False
            self.ext_next = False
            return None
        if self.ext_next:
            self.ext_next = False
            special = {0x6B: 1, 0x74: 2, 0x72: 3, 0x75: 4}.get(code, 0)
            return (0, special) if special else None
        if code in (0x12, 0x59):
            self.shift = True
            return None
        if code == 0x58:
            self.caps = not self.caps
            return None
        base = BASE_MAP.get(code)
        if base is None:
            return None
        if base.isalpha():
            ch = base.upper() if (self.shift ^ self.caps) else base
        else:
            ch = SHIFT_MAP.get(code, base) if self.shift else base
        return (ord(ch), 0)


# ----------------------------------------------------------------------------
# 编辑器（复刻 text_editor：光标 / row_last / 环形滚屏）
# ----------------------------------------------------------------------------
class Editor:
    def __init__(self):
        self.mem = np.full((ROWS, COLS), 0x20, dtype=np.uint8)
        self.cx = 0
        self.cy = 0
        self.top = 0
        self.row_last = [0] * ROWS
        self.max_line = 0          # 已创建的最大行（回车才 +1，滚屏后 = 29）
        self.scrolling = False
        self.s_row = 0
        self.s_col = 0

    def phys(self, screen_y):
        return (screen_y + self.top) % ROWS

    def cur_row_empty(self):
        return self.row_last[self.phys(self.cy)] == 0

    def tick(self):
        """滚屏清行：每 tick 写一格空格"""
        if self.scrolling:
            if self.s_row < ROWS and self.s_col < COLS:
                self.mem[self.s_row, self.s_col] = 0x20
            self.s_col += 1
            if self.s_col >= COLS:
                self.scrolling = False

    def start_scroll(self):
        # 同步清行（numpy 切片很快），不依赖异步状态机，
        # 避免和级联换行互相干扰
        old_top = self.top
        self.top = (self.top + 1) % ROWS
        self.mem[old_top] = 0x20
        self.row_last[old_top] = 0
        self.max_line = ROWS - 1      # 滚屏后整屏都算已创建
        self.scrolling = False

    def _insert_cascade(self, row, col, ch):
        """在 row 行 col 位置插入 ch；满行时溢出字符级联到下一行（递归下传）"""
        p = self.phys(row)
        last = self.row_last[p]
        if last >= COLS:
            overflow = int(self.mem[p, COLS - 1])
            if col < COLS - 1:
                self.mem[p, col + 1:COLS] = self.mem[p, col:COLS - 1].copy()
            self.mem[p, col] = ch
            self._cascade(row + 1, overflow)
        else:
            if col < last:
                self.mem[p, col + 1:last + 1] = self.mem[p, col:last].copy()
            self.mem[p, col] = ch
            self.row_last[p] = last + 1

    def _cascade(self, row, ch):
        """把 ch 插到 row 行开头；该行也满则继续下传；撞底先滚屏"""
        while True:
            if row > ROWS - 1:
                self.start_scroll()
                row = ROWS - 1
            p = self.phys(row)
            last = self.row_last[p]
            if last >= COLS:
                overflow = int(self.mem[p, COLS - 1])
                self.mem[p, 1:COLS] = self.mem[p, 0:COLS - 1].copy()
                self.mem[p, 0] = ch
                ch = overflow
                row += 1
            else:
                if last > 0:
                    self.mem[p, 1:last + 1] = self.mem[p, 0:last].copy()
                self.mem[p, 0] = ch
                self.row_last[p] = min(last + 1, COLS)
                return

    def _split_row(self, row, col):
        """行中回车：把 [col, row_last) 移到下一行开头（从后往前插，保序）"""
        p = self.phys(row)
        last = self.row_last[p]
        tail = self.mem[p, col:last].copy()
        self.mem[p, col:last] = 0x20          # 源格子必须物理清空（显示链只看显存）
        self.row_last[p] = col
        for ch in tail[::-1]:                  # 从后往前
            self._insert_cascade(row + 1, 0, int(ch))

    def _merge_row(self, row):
        """行首退格：本行内容接到上一行末尾，本行删除、下方整体上移。

        与 RTL 一致：上一行放不下（合并后超过 70 列）时什么都不做。
        「读本行 + 级联写回本行」会互相覆盖，需要额外行缓冲才能安全做；
        RTL 那边取同样保守语义。
        """
        p = self.phys(row)
        prev = self.phys(row - 1)
        if self.row_last[prev] + self.row_last[p] > COLS:
            return                             # 放不下：不合并
        for ch in self.mem[p, :self.row_last[p]].copy():
            self._insert_cascade(row - 1, self.row_last[prev], int(ch))
        self.mem[p] = 0x20
        self.row_last[p] = 0
        self._shift_up(row)

    def _shift_up(self, row):
        """把 row+1..max_line 整体上移一行，最后一行清空"""
        for y in range(row, self.max_line):
            src, dst = self.phys(y + 1), self.phys(y)
            self.mem[dst] = self.mem[src].copy()
            self.row_last[dst] = self.row_last[src]
        last = self.phys(self.max_line)
        self.mem[last] = 0x20
        self.row_last[last] = 0
        self.max_line = max(0, self.max_line - 1)
        self.cy -= 1
        self.cx = self.row_last[self.phys(self.cy)]

    def key(self, ascii_code, special=0):
        if special:
            # 终端式光标：右不越过本行内容末尾；上下只在已创建行之间，列钳到目标行末尾
            p = self.phys(self.cy)
            if special == 1 and self.cx > 0:
                self.cx -= 1
            elif special == 2 and self.cx < self.row_last[p]:
                self.cx += 1
            elif special == 3 and self.cy > 0:
                self.cy -= 1
                self.cx = min(self.cx, self.row_last[self.phys(self.cy)])
            elif special == 4 and self.cy < self.max_line:
                self.cy += 1
                self.cx = min(self.cx, self.row_last[self.phys(self.cy)])
            return
        p = self.phys(self.cy)
        if ascii_code == 0x0D:                     # 回车
            if self.cx < self.row_last[p]:
                # 行中回车：分割行（光标后内容移到下一行开头）
                self._split_row(self.cy, self.cx)
                self.cx = 0
                if self.cy < ROWS - 1:
                    self.cy += 1
                    self.max_line = max(self.max_line, self.cy)
            elif self.cy == ROWS - 1:
                self.start_scroll()
                self.cx = 0
            else:
                self.cx = 0
                self.cy += 1
                if self.cy >= self.max_line:
                    self.max_line = self.cy
        elif ascii_code == 0x08:                   # 退格（行内删除，后续左移）
            if self.cx > 0:
                last = self.row_last[p]
                if self.cx < last:                 # 中间删除：后续左移一格
                    self.mem[p, self.cx - 1:last - 1] = self.mem[p, self.cx:last].copy()
                    self.mem[p, last - 1] = 0x20
                else:                              # 删的就是最后一个字符
                    self.mem[p, self.cx - 1] = 0x20
                self.row_last[p] = max(0, last - 1)
                self.cx -= 1
            elif self.cy > 0:
                # 行首退格：合并行（本行接到上一行末尾，本行删除、下方上移）
                self._merge_row(self.cy)
        elif 0x20 <= ascii_code <= 0x7E:
            # 行内插入 + 满行级联换行（与 RTL v14 一致）
            self._insert_cascade(self.cy, self.cx, ascii_code)
            if self.cx == COLS - 1:
                if self.cy == ROWS - 1:
                    self.start_scroll()
                    self.cx = 0
                else:
                    self.cx = 0
                    self.cy += 1
                    if self.cy >= self.max_line:
                        self.max_line = self.cy
            else:
                self.cx += 1


# ----------------------------------------------------------------------------
# GUI
# ----------------------------------------------------------------------------
class App:
    def __init__(self, root):
        self.root = root
        self.root.title("lab11 字符输入界面 — Mac 键盘演示（软件模拟 PS/2）")
        self.root.geometry("+200+80")
        self.editor = Editor()
        self.decoder = Decoder()
        self.frames = queue.Queue()
        self.sent_chars = []

        self.canvas_img = Image.new("RGB", (SCR_W, SCR_H), (0, 0, 0))
        self.photo = ImageTk.PhotoImage(self.canvas_img)
        self.canvas = tk.Canvas(root, width=SCR_W, height=SCR_H,
                                bg="black", highlightthickness=0)
        self.canvas.pack(padx=8, pady=8)
        self.canvas_item = self.canvas.create_image(0, 0, anchor="nw", image=self.photo)
        self.last_blink = int(time.time() * 1000 // 671) % 2 == 0

        self.status = tk.StringVar(value="就绪 — 在窗口里随便敲键盘")
        tk.Label(root, textvariable=self.status, anchor="w", justify="left",
                 font=("Menlo", 11), bg="#111", fg="#0f0").pack(fill="x", padx=8, pady=(0, 8))

        self.root.bind("<KeyPress>", self.on_key)
        # 后台启动时窗口默认不前置，强制置顶并抢焦点
        try:
            self.root.attributes("-topmost", True)
            self.root.lift()
        except Exception:
            pass
        self.root.focus_force()

        self.render()
        self.root.after(1, self.tick)

    # ---- 键盘 ----
    def on_key(self, event):
        ks = event.keysym
        if ks == "Return":
            chars = ["\r"]
        elif ks == "BackSpace":
            chars = ["\x08"]
        elif ks in ("Left", "Right", "Up", "Down"):
            codes = {"Left": (0xE0, 0x6B), "Right": (0xE0, 0x74),
                     "Up": (0xE0, 0x72), "Down": (0xE0, 0x75)}
            self.frames.put(codes[ks][0:1] + (codes[ks][1],))
            return
        elif event.char and 32 <= ord(event.char) <= 126:
            chars = [event.char]
        else:
            return
        for ch in chars:
            for f in build_frames(ch):
                self.frames.put(f)
            self.sent_chars.append(ch)

    # ---- 主循环：每 ms 吃掉一帧 PS/2（≈ 一帧 0.66ms，接近真实） ----
    def tick(self):
        try:
            item = self.frames.get_nowait()
            if len(item) == 2:          # 方向键：E0 前缀 + code
                _, code = item
                self.decoder.ext_next = True
                res = self.decoder.feed(code, False, False)
            else:
                code, is_break, is_ext = item
                res = self.decoder.feed(code, is_break, is_ext)
            if res:
                ascii_code, special = res
                self.editor.key(ascii_code, special)
            self.update_status()
            self.render()
        except queue.Empty:
            self.editor.tick()          # 滚屏状态机也要推进
            if self.editor.scrolling:
                self.render()
            else:
                # 光标闪烁：没有按键时也必须按 0.671s 节奏重绘，
                # 否则光标只在人操作时才刷新，看起来「不闪烁」。
                now_blink = int(time.time() * 1000 // 671) % 2 == 0
                if now_blink != self.last_blink:
                    self.last_blink = now_blink
                    self.render()
        self.root.after(1, self.tick)

    # ---- 渲染 640x480 ----
    def render(self):
        img = np.zeros((SCR_H, SCR_W), dtype=np.uint8)
        blink = int(time.time() * 1000 // 671) % 2 == 0
        for sy in range(ROWS):
            py = self.phys_row(sy)
            for sx in range(COLS):
                code = int(self.editor.mem[py, sx])
                y0, x0 = sy * CH, sx * CW
                img[y0:y0 + CH, x0:x0 + CW] = FONT[code] * 255
        # 先画提示符（光标行空时显示 >）
        if self.editor.cur_row_empty():
            sy = self.editor.cy
            y0 = sy * CH
            img[y0:y0 + CH, 0:CW] = FONT[0x3E] * 255
        # 再画光标（反色，盖在提示符上面，否则 (0,0) 会被 > 盖掉看不见）
        if blink:
            sy, sx = self.editor.cy, self.editor.cx
            y0, x0 = sy * CH, sx * CW
            code = int(self.editor.mem[self.phys_row(sy), sx])
            img[y0:y0 + CH, x0:x0 + CW] = (1 - FONT[code]) * 255
        rgb = np.stack([img, img, img], axis=-1)
        self.canvas_img = Image.fromarray(rgb)
        self.photo = ImageTk.PhotoImage(self.canvas_img)
        self.canvas.itemconfig(self.canvas_item, image=self.photo)

    def phys_row(self, sy):
        return (sy + self.editor.top) % ROWS

    def update_status(self):
        ed, de = self.editor, self.decoder
        last = ""
        if de.last:
            c, b, e = de.last
            last = f"帧: 0x{c:02X}" + (" [break]" if b else "") + (" [ext]" if e else "")
        self.status.set(
            f"光标({ed.cy},{ed.cx})  top={ed.top}  shift={int(de.shift)} caps={int(de.caps)}  "
            f"{last}  队列={self.frames.qsize()}  屏帧 0.66ms/帧")


def main():
    root = tk.Tk()
    App(root)
    root.mainloop()


if __name__ == "__main__":
    main()
