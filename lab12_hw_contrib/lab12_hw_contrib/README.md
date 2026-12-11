# LAB12 硬件贡献

这个目录提交本组硬件部分的新增模块、集成改动和自检。保留仓库原有工程结构。

| 内容 | 文件 |
|---|---|
| AXI4-Lite 互连、主端和从端 | `rtl/soc_axi_bus.v`、`rtl/axi_lite_master.v`、`rtl/axi_lite_regs.v` |
| 外设和存储 | `rtl/ddr_port.v`、`rtl/async_word_fifo.v`、`rtl/spi_flash_reader.v`、`rtl/sd_spi_regs.v`、`rtl/board_io.v` |
| 中断、音频和图形寄存器接口 | `rtl/timer_regs.v`、`rtl/piano_regs.v`、`rtl/gfx_regs.v` |
| CPU 扩展 | `rtl/rv32m.v`、`rtl/rv32_machine_trap.v`，以及对原 CPU 流水线的集成补丁 |
| 上板与回归 | `top/`、`constraints/`、`synth/`、`sim/`、`sw/` 下的顶层、引脚、构建脚本和硬件自检 |
| DDR2 MIG 配置 | `ip/nexys_a7_ddr2.prj` |

## 共享文件的改动

- `integration/main.patch` 对应原仓库 `main` 的 `e097bda`。它记录 CPU、SoC 核和现有钢琴回归测试的集成改动。
- `integration/graphics.patch` 对应原仓库 `lab12` 的 `a0256a5`。它记录在现有 VGA 图层合成上调整消隐行为的改动。

Shell、钢琴合成器和应用、帧缓冲、小乌龟及串口下载工具沿用各自原始分支。DDR/MIG
参数来自课程参考工程，已随附在 `ip/nexys_a7_ddr2.prj`。
这个目录用于提交与审阅硬件贡献，完整构建需要这些已有依赖。

## 后续集成

请在独立的构建工作目录中，以 `main@e097bda` 为底稿，取 `lab12@a0256a5`
的 `rtl/display.v` 和 `rtl/framebuffer.v`，在该底稿根目录应用两份补丁。
把本目录的 `rtl`、`top`、`constraints`、`synth`、`sim`、`sw` 和 `ip` 合入对应目录，
再把补丁更新后的 `tests/piano_load_tb.v` 放到 `sim/piano_load_tb.v`。
运行 `bash sim/check.sh` 做回归。上板构建使用 `synth/build_lab12.tcl`。

总线在整合版中挂载 10 个 AXI4-Lite 从端。地址 `0x00C00000` 起可继续扩容。
钢琴保持 `0x00600000`，LED 迁至 `0x00A00000`。SD 卡自检覆盖 SPI CMD0。
