# lab12 —— 完整 Vivado 工程

> **解压后直接用 Vivado 2025.2 打开 `lab12.xpr`。**

---

## 打开

```
Vivado 2025.2 → File → Open Project → 选 lab12.xpr
```

**顶层模块**：`lab12_top`（在 `top/lab12_top.v`）

---

## 目录结构

```
lab12/
├── lab12.xpr                    ← ★ 用这个打开
├── rtl/                         ← 18 个 RTL 模块 + font.hex
│   ├── lab11_core_v4.v          （核，模块名保留 lab11_ 前缀，不影响）
│   ├── lab10_cpu.v
│   ├── editor_v4.v
│   ├── display.v
│   ├── ps2_rx.v / ps2_decode.v / kb_fifo.v
│   ├── app_fifo.v / text_stream.v
│   ├── uart_tx.v / uart_rx.v / uart_fifo.v
│   ├── unified_ram.v / vga_ctrl.v / font_rom.v
│   ├── font.hex
│   └── imem_bram.v / unified_mem.v   （旧文件，未例化）
├── top/
│   └── lab12_top.v              ← 顶层（含 clk_wiz 实例、rst_sync）
├── constraints/
│   └── lab12.xdc                ← 引脚约束
├── ip/
│   └── clk_wiz_25MHZ/           ← ★ IP 核（必需）
├── sw/                          ← 软件（shell.c / term.c / build.py / *.hex）
└── tools/                       ← uart_load.py / merge_hex.py
```

---

## `.xpr` 引用的相对路径（已改好）

```xml
$PPRDIR/../rtl/*.v                                 ← rtl/
$PPRDIR/../top/lab12_top.v                         ← top/
$PPRDIR/../constraints/lab12.xdc                   ← constraints/
$PPRDIR/../ip/clk_wiz_25MHZ/clk_wiz_25MHZ.xci      ← ip/
$PPRDIR/lab12.xpr                                  ← 自己
```

---

## 综合

```
Flow Navigator → Generate Bitstream
```

**约 6~8 分钟。** 检查：
- **`=== SYNTH OK ===`**
- **WNS > 0**（r69 是 +0.540）
- **bit**：`lab12.runs/impl_1/lab12_top.bit`

---

## 软件编译

**工具链**：`riscv-none-elf-gcc`（放进 `PATH`）

```bash
cd sw

# shell（默认 APP_BASE=0）
python build.py

# 应用（APP_BASE=0x2000）
set APP_BASE=0x2000
python build.py --app term.c
set APP_BASE=0

# 重生成镜像
python ../tools/merge_hex.py shell.hex -o v4_image.hex
```

**`v4_image.hex` 被 `top/lab12_top.v` 的 `INIT_FILE = "../sw/v4_image.hex"` 引用。**

---

## 上板

**烧 bit** → 板子上敲 `load`（屏幕显示 `LOAD ready`）→

```bash
# 下载应用
python tools/uart_load.py --port COM5 app.hex --register app --no-wait

# 复位 CPU 回 shell
python tools/uart_load.py --port COM5 --reset
```

**板子上敲 `app`** 运行。

## 板载耳机输出 / 键盘钢琴

工程已启用 Nexys A7 的 J8 3.5 mm 音频输出口。烧写 bitstream 后插入有线耳机，
使用 PS/2 键盘按下列按键即可演奏；松开琴键后停止发声：

| 按键 | A | S | D | F | G | H | J | K |
|---|---|---|---|---|---|---|---|---|
| 音名 | C5 | D5 | E5 | F5 | G5 | A5 | B5 | C6 |

使用 `-` 降低音量、`=`（或 `+`）提高音量，共五档：静音、25%、50%、
75%、100%，复位后的默认音量为 50%。

音频采用 48 kHz 采样、16 位 DDS 相位累加器和约 390.625 kHz 的 8 位 PWM。
为了保护听力，正弦波数字幅度默认限制在满量程约 31%。第一次测试时请先摘下
耳机或把耳机放远，确认音量合适后再佩戴。

## 简单定时中断

CPU 支持固定向量 `0x00001F00` 的单级中断：进入中断时保存返回 PC、屏蔽
嵌套中断，并由标准编码的 `mret` 返回。定时器中断寄存器位于 `0x004` 段：

| 地址 | 功能 |
|---|---|
| `0x00400008` | 中断周期，单位为 25 MHz 时钟拍 |
| `0x0040000C` | bit0 使能，bit1 周期模式 |
| `0x00400010` | bit0 挂起；写 1 清除 |

Shell 中输入 `irq on` 启动 1 Hz 周期中断，等待几秒后输入 `irq` 查看中断
计数；输入 `irq off` 关闭。该机制用于课程实验演示，不包含完整的 RISC-V
特权 CSR、优先级或中断嵌套。

---

## 关键注意

1. **`ip/clk_wiz_25MHZ/` 必须包含** —— `.xpr` 直接引用其中两个 Verilog 文件，避免旧版 XCI 在 Vivado 2025.2 中被锁定
2. **`top/lab12_top.v` 的 `INIT_FILE`** 是 `"../sw/v4_image.hex"`（Vivado 相对 `rtl/unified_ram.v` 所在目录解析）—— 移动目录时要注意
3. **Vivado 打开时会自动重建** `.cache/`、`.hw/`、`.ip_user_files/`（本包里没有）
4. **`rtl/imem_bram.v` 和 `unified_mem.v` 是旧文件**，没被例化，不影响

---

## 版本

**r69**（2026-11-22 11:55）
- WNS +0.540 / WHS +0.029
- BRAM 22 块（16.3%）
- bit SHA256：`D89807E4387DBFDB6E40B940A2196A8954ED41DAA093FA6C1E9E45CCD6BB262F`

---

## 相关文档

- **`../DEVELOPER_GUIDE.md`**（1034 行完整手册）
- **`../DEMO.md`**（8 分钟演示方案）
