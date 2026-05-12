# Physical Design 常调参数速查（ICC）

本文整理本工程 `Physical_design/` 脚本里常见可调参数，给出用途、常见取值和调参方向。  
说明：不同工艺/PDK/版本会有差异，下述范围是课程与常见 180nm 流程的经验值。

## 1. 输入与库配置（`icc.tcl` / `run_data_setup.tcl`）

| 参数 | 位置 | 作用 | 常见取值/建议 |
|---|---|---|---|
| `verilog_file` | `icc.tcl` | 后端导入的门级网表 | 指向最新综合网表，如 `../design/cnn_top_clk_with_driving.v` |
| `sdc_file` | `icc.tcl` | 后端约束输入 | 指向综合导出的 SDC；端口名必须与网表一致 |
| `target_library` | `icc.tcl` | 优化映射使用库 | 常含 stdcell + SRAM 宏 `.db`，需覆盖所有实例宏 |
| `link_library` | `icc.tcl` | 解析引用单元 | 常写 `* + stdcell + io + 宏库` |
| `set_min_library` | `icc.tcl` | min 角关联 | 没有 min 宏库可 `-none`；有就绑定 fast/min |
| `search_path` | `icc.tcl` | 查找库/脚本目录 | 保证 DB/TCL/网表可找到 |
| `mw_reference_library` | `run_data_setup.tcl` | Milkyway 参考物理库 | 需包含 stdcell MW + IO MW + 所有 SRAM 宏 MW |
| `tech_file` | `icc.tcl` | 工艺技术文件 | 固定为工艺 `.tf` |
| `tlup_max/min/map` | `icc.tcl` | RC 抽取模型 | 保证 max/min 与库角一致 |

---

## 2. Floorplan 参数（`run_design_planning.tcl`）

| 参数 | 作用 | 常见范围 | 调参建议 |
|---|---|---|---|
| `-core_utilization` | 核心利用率（拥塞/面积平衡） | `0.45 ~ 0.70` | 先用 `0.50~0.60`；拥塞高就降，面积吃紧就升 |
| `-left/right/top/bottom_io2core` | IO 到 core 间距 | `20 ~ 80 um` | 宏多/电源环宽时增大；太小易 DRC/拥塞 |
| 宏 `is_fixed` | 是否固定宏位置 | `true/false` | 初期建议固定，收敛后再微调 |
| 宏 placement blockage | 宏周边禁止放置区 | 依宏尺寸经验设置 | DRC/拥塞高时扩大 blockage |

---

## 3. 电源规划 PNS（`pns.tcl`）

| 参数 | 作用 | 常见范围 | 调参建议 |
|---|---|---|---|
| `-nets {VDD VSS}` | 电源网名 | 固定匹配网表 | 必须与库 pin/网表一致 |
| `-voltage_supply` | 分析供电电压 | 1.8V 工艺常见 `1.8~1.98` | 与项目设定一致 |
| strap `-layer` / `-direction` | 电源条带层与方向 | M4/M5 常见 | 上层做宽条带、上下正交 |
| strap `-min_width/-max_width` | 电源线宽 | `1~8 um`（随规则） | IR 差就加宽，拥塞高则减小 |
| strap `-spacing` | 电源线间距 | `0.4~2.0 um` | 需满足 DRC，过大浪费资源 |
| strap `-min_strap/-max_strap` | strap 数量 | `2~40` | IR 差加 strap，拥塞高减 strap |
| ring `-ring_min/max_width` | 核心电源环宽度 | `6~20 um` | 大核或电流大时加宽 |
| `-no_routing_over_hard_macros` | 禁止跨宏走线 | 常开启 | 可降低宏上方布线风险 |
| `-power_budget` | 功耗预算 | 视设计而定，如 `10~200` | 主要用于规划参考，不是硬约束 |

---

## 4. 放置优化（`run_placement.tcl` + `common_*`）

| 参数/命令 | 作用 | 常见设置 | 调参建议 |
|---|---|---|---|
| `place_opt` | 放置+预优化 | 默认 | 先跑默认；若拥塞高，先改 floorplan/PNS 再重跑 |
| `set_max_area 0` | 面积目标 | `0` 常表示不强限 | 若面积爆炸可给软目标 |
| `set_fix_multiple_port_nets -buffer_constants` | 常量/多端口网络缓冲 | 常开启 | 可降低常量网高扇出问题 |
| `set_auto_disable_drc_nets -constant false` | 常量网 DRC 策略 | 常见该设置 | 与 fanout DRC相关，按签核策略选 |

---

## 5. CTS 参数（`run_cts.tcl`）

| 参数 | 作用 | 常见范围 | 调参建议 |
|---|---|---|---|
| `set_clock_tree_options -target_skew` | 目标时钟偏斜 | `0.05 ~ 0.30 ns` | 时钟难收敛时先放宽到 `0.2~0.3` |
| `set_clock_uncertainty` | CTS 阶段不确定度 | `0.1 ~ 0.5 ns` | 与前端约束保持一致，避免过悲观/乐观 |
| `set_fix_hold [all_clocks]` | hold 修复开关 | 常开启 | 出现 hold 违例时保留开启 |
| `clock_opt -only_cts` | 仅建树 | 固定流程 | 不建议随意改 |
| `clock_opt -only_psyn` | CTS 后时序修复 | 固定流程 | hold/setup 调优主要看该阶段报告 |

---

## 6. 布线参数（`run_route.tcl` + `common_route_si_settings_zrt_icc.tcl`）

| 参数 | 作用 | 常见范围 | 调参建议 |
|---|---|---|---|
| `route_opt -initial_route_only` | 初始布线 | 固定流程 | 先看初始拥塞与 DRC |
| `route_opt -skip_initial_route -power` | 功耗导向优化 | 开/关 | 功耗敏感可开，时序敏感可再加增量轮 |
| `route_opt -incremental` | 增量修复 | 多轮 | DRC/时序尾差常用 |
| `route_zrt_eco` | ECO 布线修补 | 常用 | 最后一轮收尾 |
| `set_route_zrt_detail_options -optimize_wire_via_effort_level` | 线/孔优化力度 | `low/medium/high` | DRC多可 `high`，runtime 会增加 |
| `set_route_zrt_common_options -post_detail_route_redundant_via_insertion` | 冗余 via 插入力度 | `low/medium/high` | 可靠性要求高可 `medium/high` |

---

## 7. 收尾与签核前参数（`run_finishing.tcl`）

| 参数/命令 | 作用 | 常见设置 | 调参建议 |
|---|---|---|---|
| `spread_zrt_wires` | 降短路临界面积 | 开启 | short CCA 高时有用 |
| `widen_zrt_wires` | 降开路临界面积 | 开启 | open CCA 高时有用 |
| `insert_stdcell_filler` | 插 filler 补井/电源连续性 | 按库可用 filler 列表 | 名称需与库一致（FILL64...） |
| `insert_zrt_redundant_vias -effort` | 冗余孔提升可靠性 | `low/medium/high` | EM/可靠性要求高用 `medium/high` |
| `write_stream` | 导出 GDS | 固定 | 最终版单元名需正确 |
| `write_verilog -no_corner_pad_cells` | 导出后端网表 | 常用 | 与 LVS/签核流程保持一致 |

---

## 8. 常见问题对应“优先改哪里”

| 现象 | 优先调参 |
|---|---|
| 全局拥塞高 | 降 `core_utilization`，增大 `io2core`，扩大宏 blockage |
| IR-drop 风险/PG 不稳 | 增加 strap 数量/宽度，增大 ring 宽度，检查电源网连接 |
| hold 违例多 | 保持 `set_fix_hold`，适当放宽 skew 目标，增量 `clock_opt/route_opt` |
| setup 收不住 | 检查 SDC，适度放宽不确定度或优化路径分组，增加 route incremental |
| DRC 多（后期） | 提高 route detail effort，增加增量 route，检查宏周边拥塞 |
| 常量网 fanout 违例 | 使用 `-buffer_constants`，必要时对 tie/constant net DRC策略单独处理 |

---

## 9. 建议调参顺序（实战）

1. **先修输入一致性**：网表、SDC、库、宏 MW/DB 全部匹配。  
2. **再修 floorplan/PNS**：这是后续收敛上限。  
3. **然后 place/CTS/route 逐段看报告**：每段只改少量参数。  
4. **最后做 finishing 与 signoff 检查**。  

如果你告诉我当前卡在“拥塞/时序/DRC/IR”哪一种，我可以给你一版“只改 3~5 个参数”的最小改动方案。

