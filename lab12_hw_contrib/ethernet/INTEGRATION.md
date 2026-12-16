# LAB12 AXI-Lite 网卡整机联测

本次更新给出了能独立构建的 AXI-Lite 工程，网卡挂在 `0x00C00000`。工程以 `lab12_cte_c_ready.zip` 为基线，包含 DDR2 时序修复、RMII 网卡、50 MHz PHY 参考时钟相位修正和联测固件。

- [lab12_ethernet_axi_integrated.zip](lab12_ethernet_axi_integrated.zip) 可直接解压构建。
- [lab12_ethernet_axi_integration.patch](lab12_ethernet_axi_integration.patch) 可用于审查改动，或在原始 `lab12_cte_c_ready` 目录运行 `git apply --check` 后应用。
- [network_test_timing.rpt.gz](network_test_timing.rpt.gz) 是 2026-12-16 16:22 的 Vivado 2020.2 时序报告。报告中的构建设备名和本机绝对路径已移除。

- [lab12_network_test.bit](lab12_network_test.bit) 是同一轮构建生成的 Nexys A7-100T 镜像。
  SHA-256 为 `0e3182a1c0f559868978bdb6b03e08541c2356ddda4dec341ccea4961b4a9d63`。

## 构建

解压进入 `lab12_axi_ethernet`，在设置好 `$vivado` 的 PowerShell 中执行：

```powershell
& $vivado -mode batch -source .\synth\build_lab12_timing_fix.tcl -tclargs network_test
```

输出镜像为 `build_timing_fix/network_test/lab12_network_test.bit`。该构建先执行 DDR2、Flash、指令扩展、中断、图形和音频自检，并在检出 SD 卡时检查 CMD0，再启动以太网联测。

## 验证

| 检查 | Setup 最差余量 | Hold 最差余量 | 失败端点 |
|---|---:|---:|---:|
| 全局 | +0.008 ns | +0.011 ns | 0 |
| RMII 接收 | +1.180 ns | +0.970 ns | 0 |
| RMII 发送 | +1.563 ns | +9.350 ns | 0 |

此前的独立网卡镜像在板上 Ping 直连四发四收。修正后的整机镜像已完成 Vivado 时序检查，整机上板 Ping 结果待记录。
