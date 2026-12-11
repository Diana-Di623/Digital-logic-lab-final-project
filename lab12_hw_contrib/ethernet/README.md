# LAB12 网卡贡献

- [网卡贡献压缩包](lab12_ethernet_contrib.zip)包含补丁与构建、上板说明。
- [网卡源码补丁](lab12_ethernet.patch)以 `lab12_integrated.zip` 为基线，包含 RMII、MDIO、AXI-Lite 网卡外设、约束、测试固件和仿真。

Nexys A7-100T 与 Windows 电脑网线直连，`ping -4 192.168.77.2` 四发四收，丢包率 0%，平均往返 2 ms。

当前 `main` 的顶层和 CPU 核含队友的中断和地址映射改动。最终工程需将网卡接入统一总线后重新构建并上板联测。
