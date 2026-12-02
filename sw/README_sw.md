# lab11/sw —— 软件侧说明（v4 / r25 之后）

> 最后更新：2026-11-21
> 归属：win（软件/工具/综合）；RTL 归 mac
> 相关文档：`lab00/ARCH_EVOLUTION.md`（架构路线）、`lab00/COLLAB.md`（协作规范）

---

## 1. 目录与文件

| 文件 | 作用 |
| --- | --- |
| `start.S` | **独立程序**入口（设 sp=0xF800，`call main`，返回后死循环） |
| `sections.ld` | 独立程序链接脚本（基址 0，所有段连续） |
| `shell.c` | shell 主程序（命令、帮助、应用表、串口 bootloader） |
| `shell.hex` / `.coe` | 编译产物（1739 字 / 6956 B） |
| `app_start.S` | **可加载应用**入口（**不设 sp**，`call main; ret`） |
| `app.ld` | 应用链接脚本（基址 **0x2000**，**单输出段**） |
| `v4io.h` | 应用用的 IO 封装（显示/键盘/串口/定时器/`app_exit`） |
| `bench.c` | benchmark 应用（ALU / 调用 / 内存三负载） |
| `app_demo.c` | 最小示例应用（打印启动信息 + 每秒 tick） |
| `build.py` | 编译脚本（`--app` 走应用模式；`APP_BASE` 环境变量指定基址） |
| `hexgen.py` | `.verilog` → `.hex`/`.coe`（按字节累积再切字） |
| `rv32sim.py` | RV32I 功能模拟器（`--start/--app/--poke/--trace/--keys`） |
| `../tools/uart_load.py` | 串口下载器（协议见下） |
| `../tools/merge_hex.py` | 合并 hex + 注册应用到应用表 |
| `v4_image.hex` | **烧进 bit 的统一镜像**（shell + bench + 应用表） |

---

## 2. 编译

```bash
cd lab11/sw

# shell（独立程序，基址 0）
python build.py                       # -> shell.hex / shell.coe / shell.disasm.txt

# 可加载应用（基址 0x2000，入口 app_start.S）
python build.py --app bench.c         # -> bench.hex

# 其它基址的独立程序（一般不用）
set APP_BASE=0x2000 && python build.py start.S app_demo.c
```

---

## 3. 应用机制（"下载 vim，然后在 shell 里敲 vim"）

### 3.1 原理
```
shell 里： int (*fn)(int,char**) = (int(*)(int,char**))entry;
           fn(0, 0);                    ← 直接 jalr 调用
应用侧：   app_start.S: _start: call main; ret    ← ret 回 shell
```
- **不设 sp**：应用复用 shell 的栈（栈从 0xF800 向下，空间充足）
- **返回**：`main` 结束 → `ret` → 回到 shell，屏幕内容天然衔接（同一个 text_stream）

### 3.2 应用表（放 RAM 固定区，复位不丢）
```c
#define APP_BASE 0x0000E000u
struct app_rec { char name[12]; unsigned int entry; unsigned int size; };  /* 20 B/条，共 8 条 */
```
- 位置 `0xE000`：在下载区（`0x2000..0xDFFF`）之外、shell（`0..0x1B2C`）之外
- **复位 CPU 不清 RAM** ⇒ `cpureset` 后应用表仍在
- 名字首字节 0 = 空位

### 3.3 shell 行为
| 输入 | 行为 |
| --- | --- |
| `help` | 列出内置命令 + **`-- loaded apps --` 段动态列出已注册应用** |
| `bench`（任意已注册名） | 调用该应用，返回后继续 shell |
| 未知名字 | `Unknown Command` |

### 3.4 注册协议（`load` 命令内的扩展命令）
```
0x10 <name:12 字节> <entry:4 LE> <size:4 LE>    → 注册应用，硬件应答 'R'（成功）/ 'E'（表满/越界）
```

---

## 4. 串口协议（8O1 115200）

| 字节 | 含义 | 应答 |
| --- | --- | --- |
| `0x01 <addr:4LE> <data:1>` | 写 RAM[addr] | `.` 成功 / `E` 越界 |
| `0x02` | 在 0x2000 运行 | `G\n` |
| `0x03` | 状态（已收字节数 / 累加和） | 文本 |
| `0x00` | 复位 CPU（回 shell；跑飞自救） | — |
| `0x10 <name:12><entry:4><size:4>` | 注册应用 | `R` / `E` |

地址范围：**0x2000 .. 0xDFFF**（不碰 shell 和栈）

---

## 5. 工具用法

```bash
# 下载并运行一个应用（含注册）
python tools/uart_load.py --port COM5 --register bench bench.hex --run

# 只下载
python tools/uart_load.py --port COM5 prog.hex

# 查状态 / 复位 CPU
python tools/uart_load.py --port COM5 --status
python tools/uart_load.py --port COM5 --reset

# 不连串口，预览协议
python tools/uart_load.py bench.hex --dry-run

# 生成"shell + bench + 注册"的统一镜像（烧进 bit 用）
python tools/merge_hex.py -o v4_image.hex shell.hex bench.hex --reg bench:0x2000:2200

# 模拟器跑（应用模式需 --app，会设 sp=0xF800）
python rv32sim.py v4_image.hex --keys "help\rbench\r" --max-steps 60000000
```

---

## 6. benchmark（`bench.c`）

| 负载 | 内容 | 模拟器实测（ticks=指令数） |
| --- | --- | --- |
| `alu` | 20000 次 LCG（乘加混合） | 3,640,026 ticks / 145 ms |
| `call` | `fib(20)` 递归 | 284,595 ticks / 11 ms |
| `mem` | 8 轮 64 元素冒泡排序 | 180,584 ticks / 7 ms |

**注意**：
- 模拟器里 `ticks` = 指令数；**真实硬件 `ticks` = 25 MHz 周期数** ⇒ 可直接算 CPI / MIPS
- 三个负载的输入用 `volatile` 变量，防止 `-Os` 在编译期把循环算完（否则 `ticks=1`）

---

## 7. 三个踩过的坑（都已修，勿回退）

1. **应用链接脚本必须是单输出段**
   GCC 会把小数据放进 `.sdata`，若 `.data` 没匹配它，ld 会给它单独地址，`objcopy -O verilog`
   就打出**两个 `@` 块**（中间有对齐空洞）⇒ 下载器按块写会丢数据。
   **实测后果**：`bench` 的 `g_n_alu/g_n_call/g_n_mem` 落进第二块 `@0x2728`，
   参数读成 0 ⇒ 循环一次都不跑 ⇒ `ticks=1`。

2. **测试负载的输入要 `volatile`**
   否则 `-Os` 在编译期把常量输入的循环算完（`alu`/`call` 都中过），`ticks=1`。

3. **`key_poll` 里 UART 读出 0 不能直接 return**
   否则 `UART_RXOK` 误报（或硬件不存在）时会跳过键盘检查 ⇒ 应用卡在等键。
   正确写法：`u==0` 时继续往下查键盘。

---

## 8. 上板流程

```bash
# 1) 生成镜像（把要预置的应用一起塞进去）
python tools/merge_hex.py -o v4_image.hex shell.hex bench.hex --reg bench:0x2000:2200

# 2) 综合（win 来做，需人点头）
vivado -mode batch -source lab11/win/run_v4.tcl
#    top 的 INIT_FILE 指向 lab11/sw/v4_image.hex

# 3) 上板：屏幕应显示 shell 提示符
#    >help        → 能看到 "-- loaded apps --  bench"
#    >bench       → 跑三个负载，按键（或 1 秒超时）后回 shell
```

若要**只烧 shell**（不预置应用）：把 `v4_image.hex` 换成 `shell.hex` 后再综合。

---

## 9. 与 RTL 的接口（冻结项见 ARCH_EVOLUTION.md §4）

| 段 | 用途 |
| --- | --- |
| `0x002` | 显示：`+0` 字符 / `+0x08` 清屏 / `+0x0C` 行颜色 RGB444 |
| `0x003` | 键盘：`+0` 弹键 / `+0x04` 非空 |
| `0x004` | 定时器：`+0` 25 MHz 计数 |
| `0x005` | 串口：`+0` 读（出队）/ `+0x04` 可读 / `+0x08` 写 / `+0x0C` 状态 / `+0x10` 写 1 复位 CPU |


---

## 10. ★ 应用的退出约定（重要，别用 `ret`）

**所有 app 必须用 `app_exit()` 退出，不要依赖 `main` 返回的 `ret`。**

```c
static void app_exit(void)
{
    DISP_COLOR = 0xFFFu;   /* 先恢复白色：cur_color 只被 rst 复位 */
    UART_RST = 1u;         /* 写 0x005+0x010 → 复位 CPU → 回 shell */
    for (;;) {
    }
}
```

**原因**：`cmd_load` 的调用链是 `main → handle → cmd_load → APP`（三层），
APP 用 `ret` 返回时**会卡死**（`ra` 在某一层没接住，待修）。
用 `app_exit()`（复位 CPU）绕开了这条路径，**实测稳定**。

**已用此约定的 app**：`bench.c`（跑完按键 → `bye` → 回 shell）、`app_demo.c`（按 `q` → `bye` → 回 shell）。

---

## 11. 槽位化（多个应用共存）

每个应用下载到**不同基址**，避免互相覆盖：

| 应用 | 基址 | 大小 |
| --- | --- | --- |
| `bench` | `0x2000` | 2128 B |
| `demo`（app_demo） | `0x3000` | 1024 B |
| `clear_apps` | `0x4000` | 344 B |

编译：
```bash
set APP_BASE=0x2000 && python build.py --app bench.c
set APP_BASE=0x3000 && python build.py --app app_demo.c
```

**注意**：槽大小建议 **0x1000（4096 B）**。之前按 0x800 分槽，
`bench`（2120 B）超出槽位，被 `demo` 踩坏尾部 ⇒ 运行 bench 卡死（踩过的坑）。

**下载**：
```bash
uart_load.py --port COM5 --register bench bench.hex  --no-wait
uart_load.py --port COM5 --register demo  app_demo.hex --no-wait
uart_load.py --port COM5 --reset
```

---

## 12. 已验证能力清单（2026-11-21 实测）

| 能力 | 状态 | 备注 |
| --- | --- | --- |
| 串口输出（VGA + 串口双写） | ✅ | 115200 8O1，`tick N s` 实测正确 |
| 串口输入（电脑敲命令） | ✅ | `gc()` 先查串口再查键盘 |
| 下载程序到 RAM | ✅ | 2128 B / 0.88 秒 |
| 注册到应用表 | ✅ | `help` 里能看到 |
| shell 里调用应用 | ✅ | `bench` / `demo` 各跑各的 |
| 应用退出回 shell | ✅ | 统一用 `app_exit()` |
| 多应用分槽共存 | ✅ | bench 0x2000 / demo 0x3000 |
| **改软件不用综合** | ✅ | 改一行 C → 编译 0.2 s → 下载 0.9 s |

---

## 13. 待修清单（下一轮综合）

| # | 问题 | 影响 | 规避 |
| --- | --- | --- | --- |
| 1 | `uptime_s()` 有软件 fallback：`TIMER` 偶发读到 0 时回退到复位清零的 `ticks` ⇒ `time` 显示 0 | 偶发 | 无 |
| 2 | `LOAD ready` 回传仍有少量乱码（字符与进度点混 FIFO） | 仅观感 | 进度点已改每 256 字节 |

**已全部修复（2026-11-21 晚，r33 上板验证）**：
- ~~串口 TX 接错线 + 两处占位 assign~~ → r30
- ~~`uart_fifo` 是 LIFO~~ → r27
- ~~`uart_tx_start` 自锁不可靠~~ → `tx_pending` 两拍
- ~~屏幕全黑（`cur_color` 复位 0=黑）~~ → r29
- ~~颜色钉在物理行（滚屏不搬颜色表）~~ → r32 方案 A
- ~~行内混色（整行最后色赢）~~ → r31 首字符定色
- ~~app 用 `ret` 返回死循环~~ → `app_start.S` 尾调用 `j main`
- ~~注册不去重~~ → 同名覆盖
- ~~selftest 残留~~ → 已删（shell 1751 字）


---

## 14. ★ 串口输出是硬件镜像的（软件只写 `DISP_W`）

**从 r44 起，`pc()` 只写显示：**
```c
static void pc(char c)
{
    DISP_W = (unsigned int)(unsigned char)c;   /* 串口由硬件自动镜像 */
}
```
硬件侧（`lab11_core_v4.v`）：
```verilog
wire uart_mirror = mirror_en && (daddr[31:20]==12'h002) && dwe_p
                && !stall_cpu && (daddr[11:0]==12'h000);
wire uart_tx_wr  = (is_uart && dwe_p && !stall_cpu && (off==12'h008)) || uart_mirror;
```
**好处**：屏幕和串口**物理上不可能不一致**，也少一个 MMIO 写（少一个 bug 来源）。

**镜像开关**：`0x002+0x10`，写 1 开（默认）/ 写 0 关。
**透传类程序（`term.c`）必须写 0 关闭**，否则 `PC→屏幕`会镜像回串口 ⇒ **无限回环**：
```c
DISP_MIRROR = 0u;   /* term.c 启动第一件事 */
```

**注意**：`0x005+0x08`（直接写串口）**仍然保留**，供需要独立控制串口的程序使用。
