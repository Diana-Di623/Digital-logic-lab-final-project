"""Build the three bare-metal tests with a RISC-V GNU binutils toolchain."""
from pathlib import Path
import os
import struct
import subprocess
import tempfile


def build(prefix, name, root, build_dir):
    obj = build_dir / "test.o"
    elf = build_dir / "test.elf"
    binary = build_dir / "test.bin"
    subprocess.run([prefix + "as", "-march=rv32im_zicsr", "-mabi=ilp32",
                    "-o", obj, root / (name + ".S")], check=True)
    subprocess.run([prefix + "ld", "-m", "elf32lriscv", "--no-relax", "-Ttext=0",
                    "-o", elf, obj], check=True)
    subprocess.run([prefix + "objcopy", "-O", "binary", elf, binary], check=True)
    words = struct.iter_unpack("<I", binary.read_bytes())
    text = "".join(f"{word:08x}\n" for (word,) in words)
    (root / (name + ".hex")).write_text(text, encoding="ascii", newline="\n")


if __name__ == "__main__":
    root = Path(__file__).resolve().parent
    prefix = os.environ.get("LAB12_RISCV_PREFIX", "riscv-none-elf-")
    with tempfile.TemporaryDirectory() as temporary:
        for program in ("hw_test", "storage_test", "expansion_test"):
            build(prefix, program, root, Path(temporary))
