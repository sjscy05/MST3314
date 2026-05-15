本目录为「自动化脚本 + 运行日志」快照（来自 code_ds 仓库既有文件）。

scripts/
  仓库根Python/        对比、分层检查等（code_ds/scripts/*.py）
  仿真ModelSim/        run_sim.do、modelsim.ini（code_ds/sim/）
  Design_sum镜像/      Design_sum/misc/scripts；若有 run_sim_from_design_sum.do 为 Design_sum 侧副本

logs/
  ZenSyn_PD_zs_shell/  zs_shell：Physical_design/reports 与 Design_sum/reports 各一份（已改名）
  仿真_debug_logs/    transcript、sim_dump_* 等（Design_sum/debug_logs）
  仿真_tmp_logs/       大量 msim_*.log、回归摘要（Design_sum/misc/tmp_logs，体积大）
  ICC_scripts_command_log/  ICC 一次运行的 command.log（若仓库中存在）

若需精简提交包体积，可整目录删除 logs/仿真_tmp_logs 后再打包。
