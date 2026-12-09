# 板载 microSD（Nexys A7-100T）

本工程把板载插槽接成 SPI 模式。已实现 SD v2 卡初始化、512 字节原始扇区读写；32GB SDHC 用 LBA 块地址访问。硬件不解释键盘、文件名或文件系统。

## 使用

1. 将 `lab12.xpr` 重新综合并下载新的 bitstream（只加载软件不能增加 SD 引脚）。插入 32GB microSD 卡。
2. 编译独立诊断程序：`python3 sw/build.py --app sd_card.c sd_demo.c`。
3. 从串口加载：`python3 tools/uart_load.py --port /dev/ttyUSB1 sw/sd_demo.hex --register sd_demo --run`。按实际端口修改。加载器需要 `pyserial`。
4. 程序只读 LBA 0，输出前 64 字节和末尾的 `55AA` 签名；不会改动卡内容。没有卡时会超时返回错误。

其他应用可链接 `sd_card.c` 并调用 `sd_init()`、`sd_read_sector(lba, buffer)`、`sd_write_sector(lba, buffer)`。缓冲区至少 512 字节。返回 0 表示成功，负数表示错误。写函数会直接覆盖指定 LBA 的整扇区，务必先确认扇区未被文件系统占用。

## MMIO（CPU 25 MHz 域）

| 地址 | 寄存器 | 说明 |
| --- | --- | --- |
| `0x00700000` | CTRL | bit0=1 拉低 CS，0 释放 |
| `0x00700004` | DIV | SCK 半周期的时钟拍数减 1，初始化 31，传输 1 |
| `0x00700008` | DATA | 写入启动 1 字节传输；读取得到最近收到的字节 |
| `0x0070000C` | STATUS | bit0 忙，bit1 完成，bit2 卡检测引脚原始电平 |

板上 `SD_RESET` 由 FPGA 保持低电平以启用卡电源。SPI 引脚使用 SCK、CMD(MOSI)、DAT0(MISO)、DAT3(CS)。未使用 DAT1/DAT2。32GB SDHC 采用块寻址；驱动同时支持 SD v2 的 SDSC 字节寻址，但不支持旧版 MMC/SD v1。

这只是原始块设备接口：不能通过文件名读写 FAT32/exFAT，也没有磨损均衡或掉电事务保护。若要读写普通文件，下一步需接入文件系统库并实现磁盘 I/O 适配。32GB 卡格式化成 FAT32 会比较容易在嵌入式侧使用；格式化会清除原有数据，请先备份。
