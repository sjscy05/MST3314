if {[file exists rtl_stream/work]} {
    vdel -lib rtl_stream/work -all
}
vlib rtl_stream/work
vmap work rtl_stream/work

vlog -work work +acc -sv \
    +incdir+rtl_stream/conv1 \
    +incdir+rtl_stream/depthwise \
    +incdir+rtl_stream/pointwise \
    +incdir+rtl_stream/fc \
    +incdir+rtl_stream/flatten \
    +incdir+rtl_stream/pooling \
    +incdir+rtl_stream/sigmoid \
    "SRAM/144x8.tar/S018V3EBCDSP_X36Y4D8_PR.v" \
    "SRAM/32x32.tar/S018V3EBCDSP_X8Y4D32_PR.v" \
    "SRAM/288x8.tar/S018V3EBCDSP_X72Y4D8_PR.v" \
    "SRAM/576x8.tar/S018V3EBCDSP_X144Y4D8_PR.v" \
    "SRAM/1152x8.tar/S018V3EBCDSP_X288Y4D8_PR.v" \
    "SRAM/2560x8.tar/S018V3EBCDSP_X640Y4D8_PR.v" \
    "rtl_stream/conv1/conv1_layer.v" \
    "rtl_stream/depthwise/depthwise_layer.v" \
    "rtl_stream/pointwise/pointwise_layer.v" \
    "rtl_stream/fc/fc_layer.v" \
    "rtl_stream/pooling/pooling.v" \
    "rtl_stream/flatten/flatten.v" \
    "rtl_stream/sigmoid/sigmoid.v" \
    "rtl_stream/global_ctrl.v" \
    "rtl_stream/input_distributor.v" \
    "rtl_stream/output_interface.v" \
    "rtl_stream/cnn_top.v" \
    "rtl_stream/tb_cnn_top.v"

vopt +acc tb_cnn_top -o tb_opt

vsim -c tb_opt
run -all
quit -f

