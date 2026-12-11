# lab12 —— 完整 Vivado 工程

> **解压后直接用 Vivado 2025.2 打开 `lab12.xpr`。**

---

## 打开

```
Vivado 2025.2 → File → Open Project → 选 lab12.xpr
```

**顶层模块**：`lab12_top`（在 `top/lab12_top.v`）

**显示模式**：VGA 800×600 @ 60 Hz，40 MHz 独立像素时钟；Shell 为 80 列×37 行。
CPU、串口、定时器及音频控制仍使用原有 25 MHz 时钟。显示模式改变后需要重新生成并下载 bitstream，单独重载软件不会改变分辨率。
字模仍为 9×16 点阵（每格第 10 列留白）；本次提高的是实际输出像素数和可见字符数，不是字形抗锯齿。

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
- **WNS > 0**（当前版本是 +1.574）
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
python tools/uart_load.py --port COM5 app.hex --register app
```

下载完成后脚本会自动发送 `0x00` 退出下载模式并回到 Shell，无需再按
BTNC 手动复位。如使用 `--run`，则改为发送 `0x02` 直接运行应用。

**板子上敲 `app`** 运行。

## 板载耳机输出 / 软件键盘钢琴

工程已启用 Nexys A7 的 J8 3.5 mm 音频输出口。钢琴是独立的可加载应用
`sw/piano.c`，不包含在 Shell 或默认 bitstream 中。先烧写本版本 bitstream，
插入有线耳机，在板子键盘输入 `load` 并回车，看到 `LOAD ready` 后，
关闭占用该串口的终端，在项目根目录执行：

```bash
# 修改键位后重新编译应用即可
python3 sw/build.py --app piano.c
# Linux：把端口改成实际查到的设备；本机示例为 /dev/ttyUSB1
python3 tools/uart_load.py --port /dev/ttyUSB1 sw/piano.hex --register piano --run
```

Linux 上下载脚本可直接使用 Python 标准库，无需创建虚拟环境或安装 pyserial。
Windows 原生 Python 将端口改为 `COM5`，并在同一 Python 环境中安装 pyserial。

串口用于传输程序，演奏输入来自板子连接的 PS/2 键盘：

| 按键 | A | S | D | F | G | H | J | K |
|---|---|---|---|---|---|---|---|---|
| 音名 | C5 | D5 | E5 | F5 | G5 | A5 | B5 | C6 |

使用 `-` 降低音量、`=`（或 `+`）提高音量，按 `Esc` 停音并正常返回 Shell。
共五档：静音、25%、50%、75%、100%，默认音量为 50%。每个按键触发约
0.25 秒音符。

下载时 `--register piano` 将名称写入通用应用表；返回 Shell 后再输入
`piano` 即可重新启动。未下载注册时没有这个命令。应用保存在易失 RAM 中，
断电或重新烧写 bitstream 后需要重新下载。目前只有一个应用槽，下载其它应用时
应同时注册其名称，覆盖旧记录。

PS/2 接收器把键值放入 FIFO，独立应用读取键值，在 `piano_keys` 表中决定
音符编号，再通过 `v4io.h` 的音频 MMIO 接口发声。Shell 只负责通用加载、注册、
调用和返回，不识别钢琴按键，也不包含音频寄存器操作。
修改映射只需重编译并重新串口下载 `piano.hex`，无需重新生成 bitstream。
音频硬件负责 DDS/PWM 发声，当前接口提供八个音符编号：

| 地址 | 功能 |
|---|---|
| `0x00600000` | bit3 发声，bit2:0 音符编号；每次写入重新触发 |
| `0x00600004` | 音量 0..4 |
| `0x00600008` | 持续时间，单位为 25 MHz 时钟拍；0 表示持续到 note off |

回归仿真（在 `rtl/` 目录运行）：

```bash
iverilog -g2012 -s piano_load_tb -o /tmp/piano_load_tb ../tests/piano_load_tb.v *.v
vvp /tmp/piano_load_tb
```

测试通过 UART 串行帧加载独立应用（仿真加速波特率），验证逐字节应答、下载内容、
键盘 FIFO 输入、八键映射、音量边界、Esc 返回、注册名称重启和返回后的表达式计算。
键盘事件从 PS/2 解码输出处注入；此测试不覆盖 PS/2 物理时序，也不代替上板试听。

音频采用 48 kHz 采样、16 位 DDS 相位累加器和约 390.625 kHz 的 8 位 PWM。
为了保护听力，正弦波数字幅度默认限制在满量程约 31%。第一次测试时请先摘下
耳机或把耳机放远，确认音量合适后再佩戴。

## 简单定时中断

CPU 支持固定向量 `0x00001FC0` 的单级中断：进入中断时保存返回 PC、屏蔽
嵌套中断，并由标准编码的 `mret` 返回。定时器中断寄存器位于 `0x004` 段：

| 地址 | 功能 |
|---|---|
| `0x00400008` | 中断周期，单位为 25 MHz 时钟拍 |
| `0x0040000C` | bit0 使能，bit1 周期模式 |
| `0x00400010` | bit0 挂起；写 1 清除 |

Shell 中输入 `irq on` 启动 1 Hz 周期中断，等待几秒后输入 `irq` 查看中断
计数；输入 `irq off` 关闭。该机制用于课程实验演示，不包含完整的 RISC-V
特权 CSR、优先级或中断嵌套。

## 整数表达式计算

Shell 可以通过 PS/2 键盘（也可使用 115200 8O1 串口）直接计算包含整数、空格、括号和
`+ - * /` 的简单表达式，并按通常的乘除优先级求值。例如输入
`(9+6*6)-3` 后按回车，串口直接输出 `42`（无等号）。同时支持一元正负号；
除数为零时显示错误信息。

---

## 关键注意

1. **`ip/clk_wiz_25MHZ/` 必须包含** —— `.xpr` 直接引用其中两个 Verilog 文件，避免旧版 XCI 在 Vivado 2025.2 中被锁定
2. **`top/lab12_top.v` 的 `INIT_FILE`** 是 `"../sw/v4_image.hex"`（Vivado 相对 `rtl/unified_ram.v` 所在目录解析）—— 移动目录时要注意
3. **Vivado 打开时会自动重建** `.cache/`、`.hw/`、`.ip_user_files/`（本包里没有）
4. **`rtl/imem_bram.v` 和 `unified_mem.v` 是旧文件**，没被例化，不影响

---

## 版本

**r72**（2026-12-02 20:37）
- 钢琴移至独立 UART 可加载应用 `sw/piano.c`（下载 368 字节），Shell 不内置钢琴逻辑
- 修正下载协议应答：每写入一个字节回复 `.`，与电脑下载脚本一致
- UART 加载、键盘映射、音量边界、应用返回及注册重启的整机仿真通过
- 保留整数表达式直接输出和下载完成自动回 Shell
- WNS +1.574 / WHS +0.039
- BRAM 22 块（16.3%）
- bit SHA256：`E03D7F3CF05650357FCCCF9F12AE085AF321B8B89036F4BF09B44AE0FA6584A7`

---

## 相关文档

- **`../DEVELOPER_GUIDE.md`**（1034 行完整手册）
- **`../DEMO.md`**（8 分钟演示方案）
