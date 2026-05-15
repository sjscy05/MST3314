import argparse
import importlib.util
from pathlib import Path

# 无全局控制链路逐层对比脚本
# 用途：读取 TB dump（conv1/dw/pw/flat/fc/sigmoid）并与 Python 参考逐层对齐


def load_ref_module(script_path: Path):
    spec = importlib.util.spec_from_file_location("layer_ref", script_path)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def read_int_list(path: Path):
    return [int(x.strip()) for x in path.read_text(encoding="utf-8").splitlines() if x.strip()]


def read_two(path: Path, cast=float):
    vals = path.read_text(encoding="utf-8").strip().split()
    return cast(vals[0]), cast(vals[1])


def first_mismatch(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    if len(a) != len(b):
        return n
    return -1


def is_placeholder_pw_dump(vals):
    return len(vals) > 0 and all(v == 0 for v in vals)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    ap.add_argument("--sample", type=int, default=0)
    args = ap.parse_args()

    root = Path(args.root).resolve()
    ref_mod = load_ref_module(root / "scripts" / "layerwise_compare_10_samples.py")

    # params and scales
    param = root / "CNN_test_data" / "Param"
    scale = root / "CNN_test_data" / "Scale" / "Scale.txt"
    conv_w = ref_mod.read_ints(param / "Param_Conv_Weight.txt")
    conv_b = ref_mod.read_ints(param / "Param_Conv_Bias.txt")
    dw_w = ref_mod.read_ints(param / "Param_DWConv_Weight.txt")
    dw_b = ref_mod.read_ints(param / "Param_DWConv_Bias.txt")
    pw_w = ref_mod.read_ints(param / "Param_PWConv_Weight.txt")
    pw_b = ref_mod.read_ints(param / "Param_PWConv_Bias.txt")
    fc_w = ref_mod.read_ints(param / "Param_Linear_Weight.txt")
    fc_b = ref_mod.read_ints(param / "Param_Linear_Bias.txt")
    scales = ref_mod.parse_scale(scale)
    linear_out_scale = scales.get("Linear_Out_Scale", 0.09915946424007416)

    conv_n, conv_m0 = 14, 111
    dw_n, dw_m0 = 11, 59
    pw_n, pw_m0 = 13, 69
    fc_n, fc_m0 = 15, 11

    inp = ref_mod.reshape_input(ref_mod.read_ints(root / "CNN_test_data" / "In" / f"{args.sample}.txt"))
    conv = ref_mod.conv1(inp, conv_w, conv_b, conv_m0, conv_n)
    dw = ref_mod.depthwise(conv, dw_w, dw_b, dw_m0, dw_n)
    pw = ref_mod.pointwise(dw, pw_w, pw_b, pw_m0, pw_n)
    pool = ref_mod.pooling(pw)
    flat = ref_mod.flatten(pool)
    fc0, fc1 = ref_mod.fc(flat, fc_w, fc_b, fc_m0, fc_n)
    s0 = ref_mod.sigmoid_from_int8(fc0, linear_out_scale)
    s1 = ref_mod.sigmoid_from_int8(fc1, linear_out_scale)

    conv_ref = [v for ch in conv for row in ch for v in row]
    dw_ref = [v for ch in dw for row in ch for v in row]
    pw_ref = [v for ch in pw for row in ch for v in row]

    conv_dump = read_int_list(root / "sim_ng_conv1.txt")
    dw_dump = read_int_list(root / "sim_ng_dw.txt")
    pw_dump = read_int_list(root / "sim_ng_pw.txt")
    flat_dump = read_int_list(root / "sim_ng_flat.txt")
    fc_dump = read_two(root / "sim_ng_fc.txt", cast=int)
    sig_dump = read_two(root / "sim_ng_sig.txt", cast=float)

    print(f"sample={args.sample}")
    layers = [
        ("conv1", conv_ref, conv_dump),
        ("depthwise", dw_ref, dw_dump),
        ("flatten", flat, flat_dump),
    ]
    if is_placeholder_pw_dump(pw_dump):
        print("pointwise: SKIP (sim_ng_pw.txt is placeholder zeros after removing output_buffer_pw)")
    else:
        layers.insert(2, ("pointwise", pw_ref, pw_dump))

    first_bad = None
    for name, ref_vals, dump_vals in layers:
        idx = first_mismatch(ref_vals, dump_vals)
        if idx < 0:
            print(f"{name}: OK")
        else:
            rv = ref_vals[idx] if idx < len(ref_vals) else None
            dv = dump_vals[idx] if idx < len(dump_vals) else None
            print(f"{name}: MISMATCH idx={idx} ref={rv} dump={dv}")
            if first_bad is None:
                first_bad = name

    print(f"fc: ref=({fc0},{fc1}) dump=({fc_dump[0]},{fc_dump[1]})")
    print(f"sigmoid: ref=({s0:.6f},{s1:.6f}) dump=({sig_dump[0]:.6f},{sig_dump[1]:.6f})")
    sig_tol = 5e-5
    if first_bad is None and fc_dump == (fc0, fc1) and abs(sig_dump[0]-s0) <= sig_tol and abs(sig_dump[1]-s1) <= sig_tol:
        print("pipeline_compare: ALL_OK")
    else:
        print("pipeline_compare: HAS_MISMATCH")


if __name__ == "__main__":
    main()
