# LAB12 硬件验证记录

验证版本由 `main@e097bda`、`lab12@a0256a5` 的图形文件、`lab12_hw_contrib` 和补发的 `ip/nexys_a7_ddr2.prj` 组成。用原贡献包的两份补丁重建工程后，`sim/check.sh` 的 8 次测试全部通过。三份自检镜像可从对应的汇编代码重新生成，输出与包里的 `.hex` 一致。

## 仿真覆盖

| 贡献文件 | 通过的检查 |
| --- | --- |
| `axi_lite_master.v`、`axi_lite_regs.v`、`soc_axi_bus.v` | AW/W 两种到达顺序、写掩码、读写背压、响应保持、未映射地址 DECERR，以及 12 个从端和两个新增地址页 |
| `rv32m.v`、`board_io.v` | 八种 RV32M 指令、除零和有符号溢出、连续运算与前递、拨码开关到 LED 和数码管 |
| `rv32_machine_trap.v`、`timer_regs.v` | PACK16 依赖、ECALL/MRET、单次定时器中断及确认；补充测试验证六种 CSR 指令、零操作数规则、EBREAK、MEPC 和 MSTATUS |
| `ddr_port.v`、`async_word_fifo.v`、`spi_flash_reader.v` | CPU 跨时钟域访问 DDR 模型、32 位到 64 位 AXI 数据通道和字节使能、多个 DDR 地址、字节及半字写入、Flash JEDEC ID 和读取字节序 |
| `gfx_regs.v`、`piano_regs.v`、`sd_spi_regs.v` | 图形与音频寄存器交错访问、像素写入、一个音符触发、SD 无卡分支、80 个启动时钟和 CMD0 响应 |
| `top/lab11_top_v4.v`、两份集成补丁 | 重建后的顶层和集成回归，含 PS/2 编辑、VGA 滚屏、UART 下载和钢琴应用返回终端 |
| 四份 XDC、`nexys_a7_ddr2.prj`、`build_lab12.tcl` | 静态对齐 127 位顶层端口和封装脚，检查无重名和重复管脚；使用 Tcl 检查四种构建模式的输入、MIG 配置复制和产物路径 |

MIG、FIFO 和 Flash/SD 外部器件在仿真中由模型提供。真实时序、DDR 校准和板上外设响应由下述实板测试确认。

## 构建并上板

在已设置 `$vivado` 的 PowerShell 窗口，从完整整合工程运行。之前使用的 `lab12_cte_ready` 已包含下面的脚本和镜像。

```powershell
Set-Location 'D:\digitaldesign\lab12\lab12_cte_ready'
foreach ($mode in 'hw_test', 'expansion_test', 'storage_test', 'shell') {
    & $vivado -mode batch -source .\synth\build_lab12.tcl -tclargs $mode
    if ($LASTEXITCODE -ne 0) { throw "Vivado failed in $mode" }
}
```

用 Vivado Hardware Manager 逐个烧录 `build\<mode>\lab12_<mode>.bit`。每次烧录后，按下并松开 BTNC 重新执行自检。

| 镜像 | 上板操作和预期 | 实测 |
| --- | --- | --- |
| `hw_test` | 拨几组开关。LED 始终跟随，数码管显示 `600Dxxxx`，低四位等于开关值 | 待填 |
| `expansion_test` | 连接 VGA 和音频输出。按复位后短暂出声，VGA 第一行像素为红色。无卡时数码管 `E001600D`，插卡后重置并得到 CMD0 响应时显示 `E000600D`。两个场景的 LED 都应为 `600D` | 待填 |
| `storage_test` | 等待 DDR 校准与读回。通过时 LED 为 `600D`，数码管为 `D0xxxxxx`，低六位是 Flash JEDEC ID。`BAD00001` 到 `BAD00005` 分别指向存储就绪、DDR 字比较、DDR 字节或半字比较、Flash ID 和 Flash 重复读取 | 待填 |
| `shell` | 用键盘测试 `hello`、`time`、`fib 10`、编辑和滚屏。输入 `irq on`，两次执行 `irq` 检查计数增长，再执行 `irq off`。如果要测板上的 UART 下载，使用项目自带的 `tools/uart_load.py` 下载 `sw/piano.hex`，按键出声，按 Esc 返回 | 待填 |

扩展镜像的 SD 检查覆盖 SPI 初始化和 CMD0。Flash 接口覆盖读取。多于 10 个 AXI 从端的场景用 `axi_expand_tb` 验证。

交付时保留同一次构建的 `timing.rpt`、`drc.rpt`、`lab12_mig.xci` 和 `.bit`。报告和 bit 在 `build\<mode>`，在该目录下的 `project` 中递归搜索 XCI。

## 复跑补充 CSR 仿真

把本包的 `sw`、`sim` 中三个测试文件复制到整合工程的对应目录。在工程根目录用 Icarus Verilog 运行以下命令。汇编源码与所需的 BRAM 镜像均随附。

```sh
iverilog -g2012 -s trap_csr_tb -o /tmp/lab12-trap-csr.vvp rtl/*.v sim/trap_csr_tb.sv
vvp /tmp/lab12-trap-csr.vvp
```


## storage_test 时序修复复测

使用 `synth/build_lab12_timing_fix.tcl -tclargs storage_test` 生成新版储存自检镜像，产物位于 `build_timing_fix/storage_test`。本次实现在报告的全部用户时序约束下通过。WNS 为 +0.385 ns，WHS 为 +0.051 ns，时序失败端点为 0。

CDC 报告将 DDR 校准信号识别为带 ASYNC_REG 的两级同步结构。MIG IP 的内部复位同步链入口仍有一条 CDC-10。四类模式中，本次复测的构建产物对应 storage_test。
