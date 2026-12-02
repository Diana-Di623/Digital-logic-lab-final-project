"""编译 rv32i 程序：gcc -> elf -> objcopy -> hexgen(hex/coe) -> disasm

用法：
    python build.py                 # 默认编译 start.S + shell.c -> shell.*
    python build.py start.S byte_test.S   # -> byte_test.*
"""
import os
import shutil
import subprocess
import sys

SW = os.path.dirname(os.path.abspath(__file__))


def find_tool(name):
    """支持 PATH、RISCV_PREFIX，以及本机 Vivado 2025.2 自带工具链。"""
    prefix = os.environ.get("RISCV_PREFIX", "")
    candidates = []
    if prefix:
        candidates.append(prefix + name)
    for triplet in ("riscv-none-elf-", "riscv64-unknown-elf-",
                    "riscv32-unknown-elf-"):
        p = shutil.which(triplet + name)
        if p:
            candidates.append(p)
    candidates.append(os.path.join(
        "/data/Xilinx/2025.2/gnu/riscv/lin/bin",
        "riscv64-unknown-elf-" + name))
    for p in candidates:
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    raise FileNotFoundError(
        "找不到 RISC-V 工具 %s；请把工具链加入 PATH 或设置 RISCV_PREFIX" % name)


def run(cmd, cwd=SW):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        print("FAILED:", " ".join(cmd))
        print(p.stdout)
        print(p.stderr)
        sys.exit(1)
    return p.stdout


def main():
    gcc = find_tool("gcc")
    objcopy = find_tool("objcopy")
    objdump = find_tool("objdump")
    size_tool = find_tool("size")

    argv = sys.argv[1:]
    app_mode = "--app" in argv
    argv = [a for a in argv if a != "--app"]

    if app_mode:
        # 可加载应用：app_start.S（call main; ret）+ app.ld（基址默认 0x2000）
        srcs = ["app_start.S"] + (argv or ["app.c"])
        stem = os.path.splitext(srcs[-1])[0]
        abase = os.environ.get("APP_BASE", "0x2000")
        if int(abase, 0) == 0x2000:
            ld_used = "app.ld"
            print("app 模式：入口 app_start.S，链接脚本 app.ld（基址 0x2000）")
        else:
            ld_used = "app_gen.ld"
            txt = open(os.path.join(SW, "app.ld"), encoding="utf-8").read()
            txt = txt.replace(". = 0x00002000;", ". = %#010x;" % int(abase, 0))
            open(os.path.join(SW, ld_used), "w", encoding="utf-8", newline="\n").write(txt)
            print("app 模式：基址 %#x（%s）" % (int(abase, 0), ld_used))
    else:
        srcs = argv or ["start.S", "shell.c"]
        stem = os.path.splitext(srcs[-1])[0]
        ld_used = "sections.ld"

    elf = stem + ".elf"

    # 独立程序也可链接到其它基址（APP_BASE 环境变量）
    base = os.environ.get("APP_BASE", "0")
    if (not app_mode) and int(base, 0) != 0:
        ld_used = "sections_gen.ld"
        txt = open(os.path.join(SW, "sections.ld"), encoding="utf-8").read()
        txt = txt.replace(". = 0x00000000;", ". = %d;" % int(base, 0))
        open(os.path.join(SW, ld_used), "w", encoding="utf-8", newline="\n").write(txt)
        print("链接基址 = %#x（%s）" % (int(base, 0), ld_used))

    run([gcc, "-march=rv32i", "-mabi=ilp32", "-Os", "-ffreestanding", "-fno-builtin",
         "-nostdlib", "-nostartfiles", "-Wl,--build-id=none",
         "-T", ld_used, "-o", elf] + srcs + ["-lgcc"])

    print("=== size ===")
    print(run([size_tool, elf]).strip())

    verilog = stem + ".verilog"
    run([objcopy, "-O", "verilog", elf, verilog])

    dis = run([objdump, "-d", elf])
    open(os.path.join(SW, stem + ".disasm.txt"), "w", encoding="utf-8", newline="\n").write(dis)
    print("=== 反汇编已写 %s.disasm.txt（%d 行）===" % (stem, len(dis.splitlines())))

    r = subprocess.run([sys.executable, "-X", "utf8", "hexgen.py", verilog,
                        "-o", stem + ".hex", "--coe", stem + ".coe"],
                       cwd=SW, capture_output=True, text=True)
    print(r.stdout.strip())
    if r.returncode != 0:
        print(r.stderr)
        sys.exit(1)

    n = sum(1 for _ in open(os.path.join(SW, stem + ".hex"), encoding="utf-8"))
    print("hex 行数:", n)
    if n > 1025:
        print("!! 超过 1K x 32 容量（lab10 老 ROM）")


if __name__ == "__main__":
    main()
