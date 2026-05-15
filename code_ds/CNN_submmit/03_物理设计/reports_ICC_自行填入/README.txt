在此目录放入你本机跑 ICC 生成的报告（timing、DRC、功耗等）。提交包内已纳入与《设计报告》§5 一致的一套 ICC 文本快照。

当前随包文件说明：
- 设计名均为 **cnn_top**（与 **`cnn_top_ICC输入`** 网表一致），工具 **ICC O-2018.06-SP1**。
- ***.timing**：各阶段 **`report_timing -path full -delay max -max_paths 1`** 的快照；**`route_initial1.timing` / `route_power1.timing`** 为布线后寄生反标（**LPE / RealRC / MIN_MAX**，derate **0/25/125**，**slow**）；表中 slack 仅为各 path group **单条示例路径**，正式 **WNS/TNS** 仍以 **`report_qor`** 等汇总为准。
- **cca.*.rpt**：临界面积（Critical Area）统计，非 DRC 违例清单。
- **area_report_route.rpt**：布线完成后 `report_area` 汇总（含标准单元、宏与互连面积）。

仓库 **`Physical_design/ICC_flow/reports`** 已与本目录 **同名报告同步**，便于主线与提交包交叉引用。
