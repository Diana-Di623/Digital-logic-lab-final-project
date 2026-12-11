"""Regression for sparse shell/IRQ/app RAM-image address mapping."""
import pathlib
import subprocess
import sys
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from merge_hex import parse_hex  # noqa: E402


def read_words(path):
    """Model $readmemh word addresses and reject duplicate assignments."""
    result = {}
    address = 0
    with open(path, encoding="utf-8") as source:
        for raw in source:
            line = raw.strip()
            if line.startswith("@"):
                address = int(line[1:], 16)
            elif line:
                if address in result:
                    raise AssertionError(f"duplicate word address {address:#x}")
                result[address] = int(line, 16)
                address += 1
    return result


class MergeHexTest(unittest.TestCase):
    def test_shell_irq_bench_and_registration_addresses(self):
        with tempfile.TemporaryDirectory() as directory:
            output = pathlib.Path(directory) / "image.hex"
            subprocess.run(
                [sys.executable, str(ROOT / "tools/merge_hex.py"),
                 str(ROOT / "sw/shell.hex"), str(ROOT / "sw/bench.hex"),
                 "-o", str(output), "--reg", "bench:0x2000:2200"],
                check=True, capture_output=True, text=True,
            )
            image = read_words(output)
            shell = read_words(ROOT / "sw/shell.hex")
            bench = read_words(ROOT / "sw/bench.hex")
            for address, value in shell.items():
                self.assertEqual(image[address], value)
            for address, value in bench.items():
                self.assertEqual(image[address], value)
            self.assertEqual(image[0x1FF8 // 4], 0x30200073)  # mret
            image_bytes = parse_hex(output)
            self.assertEqual([image_bytes[0xE000 + i] for i in range(5)],
                             list(b"bench"))
            self.assertEqual(image, read_words(ROOT / "sw/v4_image.hex"))


if __name__ == "__main__":
    unittest.main()
