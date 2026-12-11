# LAB12 硬件贡献交付包

- `lab12_hw_contrib/` 包含硬件源码、板级约束、MIG 参数、上板构建脚本、集成补丁和自检镜像。合并方法见该目录的 [README.md](lab12_hw_contrib/README.md)。
- `verification/` 包含 [硬件验证记录](verification/LAB12_HW_CHECK.md) 和补充的 CSR、EBREAK 仿真测试。

## 加入本机的 Vivado 构建结果

解压后，在本文件所在目录打开 PowerShell，运行以下命令。最后一个参数是实际运行 Vivado 时的工程目录。

```powershell
py .\add_vivado_outputs.py 'D:\digitaldesign\lab12\lab12_cte_ready'
```

命令会在解压目录的上一级生成 `lab12_hardware_complete.zip`。其中 `vivado/` 下按 `hw_test`、`expansion_test`、`storage_test` 和 `shell` 收集各次构建的 `lab12_mig.xci`、`timing.rpt`、`.bit` 及已有的 `drc.rpt`。使用 `--modes storage_test` 可以只收集存储自检的产物。如果 Python 的启动命令是 `python`，用它代替 `py`。

源代码仓库使用 `lab12_hw_contrib/` 中的文件。验收时可共享完整压缩包，并在验证记录里填写实际的上板结果。
