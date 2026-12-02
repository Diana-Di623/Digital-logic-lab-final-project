# lab12 —— 完整 Vivado 工程

> **解压后直接用 Vivado 2020.2 打开 `lab12.xpr`。**

---

## 打开

```
Vivado 2020.2 → File → Open Project → 选 lab12.xpr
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

---

## 关键注意

1. **`ip/clk_wiz_25MHZ/` 必须包含** —— `.xpr` 引用它，丢了会综合失败
2. **`top/lab12_top.v` 的 `INIT_FILE`** 是 `"../sw/v4_image.hex"`（**相对 `lab12/`**）—— 移动目录时要注意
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
