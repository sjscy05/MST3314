# SRAM需求

## 1. 统计依据

- 统计对象：当前 RTL 中显式定义的主要存储阵列（`reg [...] mem[...]`）
- 统计口径：只给出字宽（Word Width）、深度（Word Depth）和总尺寸（bit/Byte）
- 说明：按功能分为两类
  - 运行时可写数据存储（通常实现为 SRAM）
  - 参数只读存储（权重/偏置/LUT，通常实现为 ROM）
- 当前架构说明：`input_distributor` 已改为直通分发，输入重排在 testbench 完成，不再保留 `source_mem` 缓存

公式：

- 单体位数 = 字宽 x 深度
- 总位数 = 单体位数 x 份数
- 总字节 = 总位数 / 8

## 2. 运行时可写数据存储（SRAM）

| 模块 | 存储体 | 字宽(bit) | 深度(word) | 份数 | 总位数(bit) | 总字节(B) | SRAM接入状态 |
|---|---|---:|---:|---:|---:|---:|---|
| conv1 | input_buffer_group buffer0/1 | 8 | 140 | 16 (8组x双缓冲) | 17,920 | 2,240 | 已接入（使用144x8宏） |
| conv1 | output_buffer sram_mem | 8 | 2560 | 1 | 20,480 | 2,560 | 已接入（使用144x8宏分bank） |
| depthwise | output_buffer_dw sram_mem | 8 | 1152 | 1 | 9,216 | 1,152 | 已接入（使用144x8宏分bank） |
| pointwise | input_buffer_pw buffer0/1 | 8 | 576 | 2 | 9,216 | 1,152 | 已接入（使用144x8宏分bank） |
| pointwise | output_buffer_pw sram_mem | 8 | 1152 | 1 | 9,216 | 1,152 | 已接入（使用144x8宏分bank） |
| fc | input_buffer_fc buffer0 | 8 | 288 | 1 | 2,304 | 288 | 已接入（使用144x8宏分bank） |
| output_interface | fifo_mem | 32 | 8 | 1 | 256 | 32 | 已接入（8x32映射32x32宏） |
| **合计** |  |  |  |  | **68,608** | **8,576** |  |

## 3. 参数只读存储（ROM）

| 模块 | 存储体 | 字宽(bit) | 深度(word) | 份数 | 总位数(bit) | 总字节(B) |
|---|---|---:|---:|---:|---:|---:|
| conv1 | weight_rom_group (逻辑有效容量) | 8 | 77 | 32 | 19,712 | 2,464 |
| depthwise | weight_rom_dw | 8 | 9 | 32 | 2,304 | 288 |
| pointwise | weight_rom_pw | 8 | 32 | 64 (2组x32通道) | 16,384 | 2,048 |
| fc | weight_rom_fc | 8 | 576 | 1 | 4,608 | 576 |
| conv1 | bias_memory | 16 | 32 | 1 | 512 | 64 |
| depthwise | bias_memory_dw | 16 | 32 | 1 | 512 | 64 |
| pointwise | bias_memory_pw | 16 | 32 | 1 | 512 | 64 |
| fc | bias_memory_fc | 16 | 2 | 1 | 32 | 4 |
| sigmoid | sigmoid_lut | 16 | 256 | 1 | 4,096 | 512 |
| **合计** |  |  |  |  | **48,672** | **6,084** |

## 4. 总尺寸汇总

- 运行时可写数据存储（SRAM）：`68,608 bit`（`8,576 B`，约 `8.38 KB`）
- 参数只读存储（ROM）：`48,672 bit`（`6,084 B`，约 `5.94 KB`）
- 全部存储总量：`117,280 bit`（`14,660 B`，约 `14.32 KB`）

备注：

- 本文仅做“字宽/深度/总尺寸”统计，不限定最终选用的 SRAM 编译器规格。
- 若后续需要映射到具体宏（例如 256x32、32x128 等），可在此统计基础上再做分割与拼接。
- 本文 SRAM 接入状态对应当前 RTL：中间缓存与输出FIFO均已接入 SRAM 宏；回归验证以 `+notimingchecks` 功能仿真为准。
