# pad_cell_cons：cnn_top（与 ICC/design/cnn_top_clk_with_driving.v 顶层端口一致）
# 宽输入 256bit + 握手 + FIFO 状态 + irq/config_done
# Pad 实例名需与 pad ring / 带 pad 网表中的 IO cell 实例名一致。
# 端口对应：clk, rst_n, start, input_data_wide[255:0], input_valid, output_ready, config_done
#          input_ready, output_data[31:0], output_valid, fifo_*, irq_out

# Corners and P/G pads（与原版 pad_cell_cons 相同）
create_cell {CornerLL CornerLR CornerTR CornerTL} PCORNERW
create_cell {vss1_l vss1_r vss1_t vss1_b} PVSS1W
create_cell {vdd1_l vdd1_r vdd1_t vdd1_b} PVDD1W
create_cell {vss2_l vss2_r vss2_t vss2_b} PVSS2W
create_cell {vdd2_l vdd2_r vdd2_t vdd2_b} PVDD2W

set_pad_physical_constraints -pad_name "CornerTL" -side 1
set_pad_physical_constraints -pad_name "CornerTR" -side 2
set_pad_physical_constraints -pad_name "CornerLR" -side 3
set_pad_physical_constraints -pad_name "CornerLL" -side 4

# --- 以下为各边 order；每边独立从 1 递增 ---
# Side 1：控制 + input_data_wide[0:73] + PG + [74:99]
set o 1
foreach n {PIW_clk PIW_rst_n PIW_start PIW_input_valid PIW_output_ready PIW_config_done} {
    set_pad_physical_constraints -pad_name $n -side 1 -order $o
    incr o
}
for {set i 0} {$i <= 73} {incr i} {
    set_pad_physical_constraints -pad_name "PIW_idw$i" -side 1 -order $o
    incr o
}
foreach n {vdd2_l vdd1_l vss1_l vss2_l} {
    set_pad_physical_constraints -pad_name $n -side 1 -order $o
    incr o
}
for {set i 74} {$i <= 99} {incr i} {
    set_pad_physical_constraints -pad_name "PIW_idw$i" -side 1 -order $o
    incr o
}

# Side 2：input_data_wide[100:199] + PG + [200:223]
set o 1
for {set i 100} {$i <= 199} {incr i} {
    set_pad_physical_constraints -pad_name "PIW_idw$i" -side 2 -order $o
    incr o
}
foreach n {vdd2_t vdd1_t vss1_t vss2_t} {
    set_pad_physical_constraints -pad_name $n -side 2 -order $o
    incr o
}
for {set i 200} {$i <= 223} {incr i} {
    set_pad_physical_constraints -pad_name "PIW_idw$i" -side 2 -order $o
    incr o
}

# Side 3：input_data_wide[224:255] + 输出总线低位 + 握手/部分 FIFO
set o 1
for {set i 224} {$i <= 255} {incr i} {
    set_pad_physical_constraints -pad_name "PIW_idw$i" -side 3 -order $o
    incr o
}
foreach n {vdd2_r vdd1_r vss1_r vss2_r} {
    set_pad_physical_constraints -pad_name $n -side 3 -order $o
    incr o
}
foreach n {PO8W_input_ready PO8W_output_valid PO8W_od0 PO8W_od1 PO8W_od2 PO8W_od3 PO8W_od4 PO8W_od5 PO8W_od6 PO8W_od7 PO8W_od8 PO8W_od9 PO8W_od10 PO8W_od11 PO8W_od12 PO8W_od13 PO8W_od14 PO8W_od15} {
    set_pad_physical_constraints -pad_name $n -side 3 -order $o
    incr o
}

# Side 4：output_data[16:31] + FIFO 状态 + irq + PG
set o 1
foreach n {PO8W_od16 PO8W_od17 PO8W_od18 PO8W_od19 PO8W_od20 PO8W_od21 PO8W_od22 PO8W_od23 PO8W_od24 PO8W_od25 PO8W_od26 PO8W_od27 PO8W_od28 PO8W_od29 PO8W_od30 PO8W_od31 PO8W_fifo_full PO8W_fifo_empty PO8W_fifo_almost_full PO8W_fifo_almost_empty PO8W_irq_out} {
    set_pad_physical_constraints -pad_name $n -side 4 -order $o
    incr o
}
foreach n {vdd2_b vdd1_b vss1_b vss2_b} {
    set_pad_physical_constraints -pad_name $n -side 4 -order $o
    incr o
}
