#!/usr/bin/env python3
"""uart_load.py —— 通过串口把 hex 程序下载到 FPGA 的 RAM 并运行

硬件要求：v4_r26 及以后（UART MMIO 0x005 段）
串口参数：115200, 8 数据位, 奇校验(O), 1 停止位

用法：
    # 下载并运行（程序必须用 APP_BASE=0x2000 编译）
    python uart_load.py --port COM5 lab11/sw/app_demo.hex --run

    # 只下载不运行
    python uart_load.py --port COM5 prog.hex

    # 查状态（已收字节数 / 累加和）
    python uart_load.py --port COM5 --status

    # 复位 CPU（程序跑飞后回到 shell）
    python uart_load.py --port COM5 --reset

    # 不连串口，只解析 hex 并打印将发送的内容统计
    python uart_load.py prog.hex --dry-run

协议（与 lab11/sw/shell.c 的 load 命令一致）：
    0x01 <addr:4 LE> <data:1>   写 RAM[addr]，应答 '.'=成功 'E'=越界
    0x02                       在 0x2000 运行，应答 "G\\n"
    0x03                       状态
    0x00                       复位 CPU
    地址范围：0x2000 .. 0xDFFF

注意：hex 文件里的 @ADDR 是**字地址**（$readmemh 格式），字节地址 = ADDR*4。
      因此用 APP_BASE=0x2000 编译的程序，hex 头是 @00000800。
"""
import argparse
import os
import sys
import time

# 允许用工作区里手动解压的 pyserial（pip 装不上时）
_HERE = os.path.dirname(os.path.abspath(__file__))
for _p in (os.path.join(_HERE, "..", "..", "lab00_pylibs"),):
    if os.path.isdir(_p):
        sys.path.insert(0, _p)

ADDR_LO = 0x2000
ADDR_HI = 0xDFFF

PROTO_WRITE = 0x01
PROTO_RUN = 0x02
PROTO_STATUS = 0x03
PROTO_RESET = 0x00


class PosixSerial:
    """Linux/Unix 上使用标准库的 8O1 串口，接口兼容本脚本所需的 pyserial 方法。"""

    def __init__(self, port, baud, timeout):
        import termios

        speed = getattr(termios, "B%d" % baud, None)
        if speed is None:
            raise ValueError("当前系统不支持 %d 波特率" % baud)
        self.fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        self.timeout = timeout
        try:
            attr = termios.tcgetattr(self.fd)
            attr[0] = 0                         # 原始输入，保留 0x00 等协议字节
            attr[1] = 0                         # 不做输出转换
            attr[2] &= ~(termios.CSIZE | termios.CSTOPB)
            if hasattr(termios, "CRTSCTS"):
                attr[2] &= ~termios.CRTSCTS
            attr[2] |= (termios.CS8 | termios.CLOCAL | termios.CREAD |
                        termios.PARENB | termios.PARODD)
            attr[3] = 0                         # 非规范模式，不回显
            attr[4] = speed
            attr[5] = speed
            attr[6][termios.VMIN] = 0
            attr[6][termios.VTIME] = 0
            termios.tcsetattr(self.fd, termios.TCSANOW, attr)
            termios.tcflush(self.fd, termios.TCIFLUSH)
        except BaseException:
            os.close(self.fd)
            raise

    def read(self, count=1):
        import select

        if count <= 0:
            return b""
        deadline = None if self.timeout is None else time.monotonic() + self.timeout
        data = bytearray()
        while len(data) < count:
            remaining = None if deadline is None else max(0, deadline - time.monotonic())
            if not select.select([self.fd], [], [], remaining)[0]:
                break
            try:
                chunk = os.read(self.fd, count - len(data))
            except BlockingIOError:
                continue
            if not chunk:
                break
            data.extend(chunk)
        return bytes(data)

    def write(self, data):
        import select

        view = memoryview(data)
        sent = 0
        while sent < len(view):
            select.select([], [self.fd], [], None)
            try:
                sent += os.write(self.fd, view[sent:])
            except BlockingIOError:
                continue
        return sent

    def flush(self):
        import termios

        termios.tcdrain(self.fd)

    def close(self):
        os.close(self.fd)


def open_serial(port, baud, timeout):
    try:
        import serial
    except ModuleNotFoundError as exc:
        if exc.name != "serial":
            raise
        if os.name != "posix":
            raise RuntimeError("当前系统需要 pyserial：python -m pip install pyserial") from exc
        return PosixSerial(port, baud, timeout)
    return serial.Serial(port, baud, timeout=timeout,
                         bytesize=serial.EIGHTBITS,
                         parity=serial.PARITY_ODD,
                         stopbits=serial.STOPBITS_ONE)


def parse_hex(path):
    """解析 $readmemh 格式：@ADDR（字地址）+ 每行一个 32 位字。返回 [(byte_addr, word)]"""
    words = []
    base = 0
    with open(path, encoding="utf-8", errors="replace") as f:
        for ln, line in enumerate(f, 1):
            line = line.split("//")[0].strip()
            if not line:
                continue
            if line.startswith("@"):
                base = int(line[1:], 16)
                continue
            w = int(line, 16) & 0xFFFFFFFF
            words.append((base * 4, w))
            base += 1
    return words


def bytes_of(words):
    """展开成 (byte_addr, byte_value) 序列（小端）"""
    out = []
    for addr, w in words:
        for i in range(4):
            out.append((addr + i, (w >> (8 * i)) & 0xFF))
    return out


def main():
    ap = argparse.ArgumentParser(description="串口下载 hex 到 FPGA RAM（8O1 115200）",
                                 formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__)
    ap.add_argument("hexfile", nargs="?", help="hex 文件（$readmemh 格式）")
    ap.add_argument("--port", help="串口，如 COM5")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--run", action="store_true", help="下载后发送 0x02 启动")
    ap.add_argument("--status", action="store_true", help="查状态")
    ap.add_argument("--reset", action="store_true", help="复位 CPU")
    ap.add_argument("--dry-run", action="store_true", help="不连串口，只解析")
    ap.add_argument("--verbose", action="store_true")
    ap.add_argument("--register", default="", metavar="NAME",
                    help="下载后注册为应用（配合 --run）")
    ap.add_argument("--no-wait", action="store_true",
                    help="不等应答（TX 方向坏掉时用，例如只测 RX）")
    ap.add_argument("--timeout", type=float, default=2.0)
    args = ap.parse_args()

    # ---- 解析 hex ----
    payload = []
    if args.hexfile:
        if not os.path.isfile(args.hexfile):
            print("找不到文件:", args.hexfile)
            return 1
        words = parse_hex(args.hexfile)
        payload = bytes_of(words)
        if not payload:
            print("hex 为空")
            return 1
        lo = min(a for a, _ in payload)
        hi = max(a for a, _ in payload)
        print("解析: %d 字 (%d 字节), 范围 %#x .. %#x" % (len(words), len(payload), lo, hi))

        if lo < ADDR_LO or hi > ADDR_HI:
            print("错误: 地址超出可下载范围 %#x..%#x" % (ADDR_LO, ADDR_HI))
            print("      （提示：用 APP_BASE=0x2000 重新编译程序）")
            return 1
        if (hi - lo + 1) > (ADDR_HI - ADDR_LO + 1):
            print("错误: 程序过大")
            return 1

    if args.dry_run:
        print("dry-run: 不连串口。协议预览（前 5 条）：")
        for a, d in payload[:5]:
            print("  01 %02x %02x %02x %02x %02x    # 写 %#x <- %#x" %
                  (a & 0xFF, (a >> 8) & 0xFF, (a >> 16) & 0xFF, (a >> 24) & 0xFF, d, a, d))
        print("  共 %d 条写命令，约 %d 字节 @115200 ≈ %.1f 秒" %
              (len(payload), len(payload) * 6, len(payload) * 6 * 10 / args.baud))
        return 0

    if not args.port:
        print("需要 --port：Windows 通常是 COM5；Linux 通常是 /dev/ttyUSB0 或 /dev/ttyACM0")
        return 1

    if os.name != "nt" and args.port.upper().startswith("COM"):
        print("错误：当前是 Linux 环境，COM5 是 Windows 端口名。")
        print("请用 ls /dev/ttyUSB* /dev/ttyACM* 查找设备，再使用实际端口（例如 /dev/ttyUSB1）。")
        return 1

    try:
        ser = open_serial(args.port, args.baud, args.timeout)
    except (OSError, ValueError, RuntimeError) as exc:
        print("打开串口 %s 失败：%s" % (args.port, exc))
        return 1
    print("已打开 %s @ %d 8O1" % (args.port, args.baud))

    def send(b):
        ser.write(bytes([b]))

    def recv():
        c = ser.read(1)
        return c[0] if c else None

    try:
        if args.reset:
            print("发送 0x00（复位 CPU）")
            send(PROTO_RESET)
            time.sleep(0.2)
            return 0

        if args.status:
            print("发送 0x03（状态）")
            send(PROTO_STATUS)
            time.sleep(0.5)
            data = ser.read(256)
            print("回复:", data.decode("utf-8", "replace").strip())
            return 0

        # ---- 注册应用（0x10 <name:12> <entry:4> <size:4>）----
        if args.register:
            ent = payload[0][0]
            nm = args.register.encode("ascii", "ignore")[:11].ljust(12, b"\x00")
            print("注册应用 %r -> %#x (%d 字节)" % (args.register, ent, len(payload)))
            send(PROTO_REG if False else 0x10)
            for b in nm:
                send(b)
            for k in range(4):
                send((ent >> (8 * k)) & 0xFF)
            for k in range(4):
                send((len(payload) >> (8 * k)) & 0xFF)
            if not args.no_wait:
                r = recv()
                print("注册应答:", chr(r) if r else "无")

        # ---- 下载 ----
        t0 = time.time()
        ok = 0
        for i, (addr, data) in enumerate(payload):
            send(PROTO_WRITE)
            for k in range(4):
                send((addr >> (8 * k)) & 0xFF)
            send(data)
            if args.no_wait:
                ok += 1
                if (i + 1) % 256 == 0 or (i + 1) == len(payload):
                    sys.stdout.write("\r  发送 %d/%d" % (i + 1, len(payload)))
                    sys.stdout.flush()
                continue
            r = recv()
            if r == ord('.'):
                ok += 1
            elif r == ord('E'):
                print("\n地址被拒绝: %#x" % addr)
                return 1
            elif r is None:
                print("\n超时（第 %d 字节，地址 %#x）" % (i, addr))
                return 1
            else:
                if args.verbose:
                    print("意外应答 %r @ %#x" % (chr(r) if r else None, addr))

            if (i + 1) % 256 == 0 or (i + 1) == len(payload):
                sys.stdout.write("\r  下载 %d/%d (%.0f%%)" % (i + 1, len(payload),
                                                            100.0 * (i + 1) / len(payload)))
                sys.stdout.flush()
        dt = time.time() - t0
        print("\n完成: %d/%d 字节, 用时 %.2f 秒" % (ok, len(payload), dt))

        if args.run:
            print("发送 0x02（在 0x2000 运行）")
            send(PROTO_RUN)
            if args.no_wait:
                print("（--no-wait：不等应答，请看板子屏幕）")
            else:
                r = recv()
                print("应答:", chr(r) if r else "无")
            time.sleep(0.3)
            tail = ser.read(512)
            if tail:
                print("--- 程序输出 ---")
                print(tail.decode("utf-8", "replace"))
        elif payload:
            # cmd_load() 会一直等待协议字节。下载完成后主动复位 CPU，
            # 避免板子停在 "LOAD ready" 而必须按 BTNC。
            print("发送 0x00（退出下载模式并回到 Shell）")
            send(PROTO_RESET)
            ser.flush()
            time.sleep(0.2)
    finally:
        ser.close()

    return 0


if __name__ == "__main__":
    sys.exit(main())
