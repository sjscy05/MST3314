CNN_submmit — 提交包目录说明（已重新整理）
============================================

设计说明见同目录：**设计报告.md**（架构、验证与实现流程、仿真/综合/布线后时序、结论与后续工作）。

命名说明：文件夹名 CNN_submmit 按原要求保留拼写。

一、01_原始RTL
  rtl_stream/   来自 Raw_rtl/rtl_stream（已排除 modelsim 目录 work/）
  params/       来自 Raw_rtl/params（如 sigmoid_lut.hex）

二、02_逻辑综合
  constraints/  ZenSyn 约束源（cnn.sdc、cnn_v1p5/1p8 等）
  scripts/      综合脚本（zs.tcl、zs_v1p8.tcl、fix_netlist_for_icc.py 等）
  reports/      综合报告（面积/时序/violators，当前含 v1p8）
  gate_netlist/ Logic_syn 根目录门级网表与配套 SDC：
                cnn_top_clk_with_driving.v / .sdc（ICC 常用）
                cnn_top_clk_with_driving_v1p8.v / .sdc（V1p8 角）
  libs_SRAM/    Logic_syn/libs/SRAM（SRAM .lib/.v/.lef 等）

三、03_物理设计（设计名：cnn_top）
  cnn_top_ICC输入/
    cnn_top_clk_with_driving.v / .sdc — 与 ICC icc.tcl 中 verilog_file / sdc_file 一致
  icc_scripts/
    Physical_design/ICC_flow/scripts 全量 Tcl（排除 *~）
    另并入 Physical_design 根目录下、且与 scripts 内不重名的 .tcl / .md
  reports_ICC_自行填入/
    空目录占位：请将你本机 ICC 跑出的报告拷入后再打包；不包含仓库内历史示例报告。

  刻意不包含：
  - cnn_chip* 网表/DEF/SDC（非本设计主线，仅为仓库示例）
  - Milkyway 库（*.mw）、PD libs/sram_db_mw 等大库（路径在 PDK/服务器）

四、04_仿真辅助
  tb_input_buffer_fc_unit.v — input_buffer_fc 单元级 iverilog 用（与 01 中 rtl_stream 一致）

五、05_自动化与日志
  scripts/仓库根Python/        code_ds/scripts 下对比/分层脚本（*.py）
  scripts/仿真ModelSim/      sim/scripts/run_sim.do、sim/modelsim.ini
  scripts/Design_sum镜像/     Design_sum/misc/scripts 下脚本；另含 run_sim_from_design_sum.do（若存在）
  logs/ZenSyn_PD_zs_shell/    Physical_design 与 Design_sum 两侧的 zs_shell.log（已改名区分）
  logs/仿真_debug_logs/       Design_sum/debug_logs（transcript、sim_dump 等）
  logs/仿真_tmp_logs/         Design_sum/misc/tmp_logs（大量 msim_*.log / 回归摘要，体积较大）
  logs/ICC_scripts_command_log/  Physical_design/ICC_flow/scripts/command.log（若存在）
  更细说明见：05_自动化与日志 内 README.txt

仓库内未自动拷贝（若需要请自行加入本包）：
  - Logic_syn/syn_flow/outputs/（若 ZenSyn 写到该目录）
  - Physical_design/ICC_flow/cnn_top.mw 或历史 cnn_chip.mw
  - legacy_icc/ 等镜像目录
