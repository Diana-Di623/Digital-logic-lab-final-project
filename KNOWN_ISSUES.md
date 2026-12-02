# lab12 已知问题清单

> 记录当前版本（r79）确认存在但暂未修复的问题。

---

## 1. `0x00` 软件复位不生效 ⚠️

**现象**：在 `load` 模式下发 `0x00`，CPU 不复位，屏幕停在 `LOAD ready` 或之前的内容。

**已确认**：
- 代码路径看起来正确：
  ```c
  // shell.c cmd_load
  } else if (c == 0x00u) { UART_RST = 1u; }   // 写 0x00500010
  ```
  ```verilog
  // lab11_core_v4.v
  wire is_uart = (seg == 12'h005);
  uart_cpureset <= is_uart && dwe_p && !stall_cpu && (off == 12'h010) && din[0];
  wire cpu_rst = rst | uart_cpureset;
  ```
- `0x03` 查询能正常响应（`n=3700 sum=223129`），说明 `cmd_load` 活着、`dwe_p` 在普通 MMIO 写时正常

**未确认**：
- `dwe_p` 在 `UART_RST` 那一拍是否真的拉高
- `c == 0x00u` 分支是否真的被走到（可能被前一条残缺命令吃掉了）

**建议修法**（下次综合一起做）：
1. **让 `uart_cpureset` 也清 `uart_fifo`**（现在 FIFO 只接系统 `rst`，不清）
   ```verilog
   wire tx_fifo_rst = rst | uart_cpureset;
   uart_fifo u_txfifo (.clk(clk25), .rst(tx_fifo_rst), ...);
   ```
2. **`cmd_load` 里加打印确认**：
   ```c
   } else if (c == 0x00u) {
       ps("RST");        // 走到这里会在屏幕上显示
       UART_RST = 1u;
   }
   ```
3. **`cmd_load` 开头清 `uart_fifo` 残渣**：
   ```c
   while (UART_RXOK & 1u) { (void)UART_RX; }
   ```

**临时绕开**：按板子 BTNC 硬件复位（一直可靠）。

---

## 2. `uart_fifo` 里会累积下载时的 `.` 进度字符

**现象**：连续下载多次后，`0x03` 的响应前面会有若干乱码字节（就是积压的 `.`）。

**根因**：`cmd_load` 每写 256 字节 `UART_TX = '.'`，这些字节进了 `uart_fifo`，`uart_tx` 慢慢发。如果 PC 端不读，它们会积在 FIFO 里；而 `UART_RST` **不清** `uart_fifo`（FIFO 只接系统 `rst`）。

**影响**：串口输出前面混入乱码，但不影响功能（屏幕显示正常）。

**修法**：同 1 的修法 1（让 `uart_cpureset` 清 FIFO）。

---

## 3. `app_fifo` 满时 MMIO 写可能被吞

**现象**：图形程序（turtle/rain/showpic）里敲太多字符后，`0x00` 复位失效。

**根因**：
```verilog
wire cpu_ce  = ~backpress;                    // backpress = disp_store && app_full
wire dwe_p   = dwe & cpu_ce_d & ~stall_cpu;   // ★ 依赖 cpu_ce
```
`app_fifo` 满 → `backpress=1` → `cpu_ce=0` → `dwe_p=0` → **所有 MMIO 写被吞**。

**建议修法**：把 `UART_RST` 的写单独拿出来，不受 `backpress` 影响：
```verilog
wire cpureset_wr = is_uart && dwe && !stall_cpu && (off == 12'h010) && din[0];
```
（注意要保证单拍，可能需要额外的边沿检测）

---

## 4. `REQP-1839`（约 42 条 DRC 警告）

**现象**：`framebuffer` 和 `unified_ram` 的地址被异步复位的寄存器驱动。

**影响**：正常运行时无影响，只在复位瞬间可能读错。

**修法**：把 CPU 的异步复位改成同步复位（`rst_sync`）。

---

## 5. `showpic.c` 的 `VPGA` 文字位置太靠底

**现象**：`VPGA` 在 y=220，几乎压在屏幕底边（240）。

**修法**：改到 y=210 左右。

---

## 6. `uart_load.py --no-wait` 的历史问题（已修）

**原问题**：`--no-wait` 时不检查 `R` 应答，导致「下载成功」是假的。

**已修**：现在无条件检查 `R`，收不到就报错退出。

**另外**：`ser.write` 逐字节写会丢字节（3700 发 3399），**已改成 64 字节批量写**（384 协议字节 < 512 深 FIFO）。
