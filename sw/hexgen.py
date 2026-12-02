"""objcopy -O verilog 的输出 → 讲义格式的 imem.hex（@字地址 + 每行一个 32 位字）。

复刻讲义 §12.3.1 Makefile 里那段 awk 的语义：
    @<byte_addr> ...  →  打印 "@%08x" % (byte_addr/4)     ← 字地址
    数据行的字节按 4 个一组翻转成 32 位字，每行一个
用法：
    python hexgen.py hello_min.verilog -o hello_min.hex
    python hexgen.py hello_min.verilog --coe hello_min.coe
"""
import argparse
import re


def parse_verilog(text):
    """返回 [(byte_addr, [word, ...]), ...]

    注意：objcopy 按**字节**输出，行的字节数不一定是 4 的倍数
    （.rodata 里的字符串长度随意）。所以这里先累积字节流，再按 4 字节切字。
    """
    blocks = []
    addr = None
    buf = []          # 累积字节
    words = []

    def flush_words(pad=0x00):
        nonlocal buf, words
        while len(buf) >= 4:
            b = buf[:4]
            words.append(b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24))
            buf = buf[4:]

    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("@"):
            if addr is not None:
                flush_words()
                if buf:
                    words.append(buf[0] | (buf[1] << 8) | (buf[2] << 16) | (buf[3] << 24))
                    buf = []
                blocks.append((addr, words))
            addr = int(line[1:], 16)
            buf = []
            words = []
        else:
            buf.extend(int(x, 16) for x in line.split())
            flush_words()
    if addr is not None:
        flush_words()
        while buf:
            buf.append(0x00)
            flush_words()
        blocks.append((addr, words))
    return blocks


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("verilog")
    ap.add_argument("-o", "--out", default="imem.hex")
    ap.add_argument("--coe", help="同时输出 coe 格式")
    args = ap.parse_args()

    blocks = parse_verilog(open(args.verilog, encoding="utf-8", errors="replace").read())
    lines, total = [], 0
    for addr, words in blocks:
        lines.append("@%08x" % (addr // 4))          # ★ 字地址
        for w in words:
            lines.append("%08x" % w)
        total += len(words)
    open(args.out, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    print("%s: %d 个字（%d 字节），%d 个块" % (args.out, total, total * 4, len(blocks)))

    if args.coe:
        # $readmemh 用的 coe：用字节地址换算成从 0 开始的连续字序列
        flat = []
        for addr, words in blocks:
            base = addr // 4
            while len(flat) < base:
                flat.append(0)
            flat = flat[:base] + words
        body = ",\n".join("%08x" % w for w in flat)
        open(args.coe, "w", encoding="utf-8", newline="\n").write(
            "memory_initialization_radix=16;\nmemory_initialization_vector=\n" + body + ";\n")
        print("%s: %d 个字" % (args.coe, len(flat)))


if __name__ == "__main__":
    main()
