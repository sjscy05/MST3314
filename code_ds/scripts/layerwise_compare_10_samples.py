import argparse
import math
import re
from pathlib import Path
from typing import Dict, List, Tuple


def read_ints(path: Path) -> List[int]:
    text = path.read_text(encoding="utf-8")
    return [int(x) for x in re.findall(r"-?\d+", text)]


def read_two_floats(path: Path) -> Tuple[float, float]:
    text = path.read_text(encoding="utf-8")
    vals = [float(x) for x in re.findall(r"-?\d+(?:\.\d+)?", text)]
    if len(vals) < 2:
        raise ValueError(f"expected at least 2 floats in {path}")
    return vals[0], vals[1]


def parse_scale(path: Path) -> Dict[str, float]:
    scales: Dict[str, float] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.search(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)", line)
        if m:
            scales[m.group(1)] = float(m.group(2))
    return scales


def sat_int8(x: int) -> int:
    if x > 127:
        return 127
    if x < -128:
        return -128
    return x


def quantize(acc: int, bias: int, m0: int, n: int, relu: bool) -> int:
    v = acc + bias
    if relu and v < 0:
        v = 0
    q = (v * m0) >> n
    return sat_int8(q)


def reshape_input(vals: List[int]) -> List[List[int]]:
    if len(vals) != 300:
        raise ValueError(f"input size mismatch, got {len(vals)}")
    out = []
    for r in range(30):
        out.append(vals[r * 10:(r + 1) * 10])
    return out


def conv1(inp: List[List[int]], w: List[int], b: List[int], m0: int, n: int) -> List[List[List[int]]]:
    # w shape: [32,1,11,7]
    out = [[[0 for _ in range(4)] for _ in range(20)] for _ in range(32)]
    for oc in range(32):
        base = oc * 77
        for i in range(20):
            for j in range(4):
                acc = 0
                for ki in range(11):
                    for kj in range(7):
                        acc += inp[i + ki][j + kj] * w[base + ki * 7 + kj]
                out[oc][i][j] = quantize(acc, b[oc], m0, n, relu=True)
    return out


def depthwise(inp: List[List[List[int]]], w: List[int], b: List[int], m0: int, n: int) -> List[List[List[int]]]:
    # inp: [32,20,4], w shape [32,1,3,3]
    out = [[[0 for _ in range(2)] for _ in range(18)] for _ in range(32)]
    for c in range(32):
        base = c * 9
        for i in range(18):
            for j in range(2):
                acc = 0
                for ki in range(3):
                    for kj in range(3):
                        acc += inp[c][i + ki][j + kj] * w[base + ki * 3 + kj]
                out[c][i][j] = quantize(acc, b[c], m0, n, relu=True)
    return out


def pointwise(inp: List[List[List[int]]], w: List[int], b: List[int], m0: int, n: int) -> List[List[List[int]]]:
    # inp: [32,18,2], w shape [32,32,1,1] flattened as [32,32]
    out = [[[0 for _ in range(2)] for _ in range(18)] for _ in range(32)]
    for oc in range(32):
        wbase = oc * 32
        for i in range(18):
            for j in range(2):
                acc = 0
                for ic in range(32):
                    acc += inp[ic][i][j] * w[wbase + ic]
                # pointwise in current RTL is no relu
                out[oc][i][j] = quantize(acc, b[oc], m0, n, relu=False)
    return out


def pooling(inp: List[List[List[int]]]) -> List[List[List[int]]]:
    # inp: [32,18,2] -> out: [32,9,1], with 2x2 max and floor at 0
    out = [[[0] for _ in range(9)] for _ in range(32)]
    for c in range(32):
        for r in range(9):
            vals = [
                inp[c][2 * r][0],
                inp[c][2 * r][1],
                inp[c][2 * r + 1][0],
                inp[c][2 * r + 1][1],
            ]
            m = max(vals)
            if m < 0:
                m = 0
            out[c][r][0] = m
    return out


def flatten(inp: List[List[List[int]]]) -> List[int]:
    # channel-major then row-major
    out: List[int] = []
    for c in range(32):
        for r in range(9):
            out.append(inp[c][r][0])
    return out


def fc(inp: List[int], w: List[int], b: List[int], m0: int, n: int) -> Tuple[int, int]:
    if len(inp) != 288:
        raise ValueError("fc input size mismatch")
    acc0 = 0
    acc1 = 0
    for k in range(288):
        acc0 += inp[k] * w[k]
        acc1 += inp[k] * w[288 + k]
    o0 = quantize(acc0, b[0], m0, n, relu=False)
    o1 = quantize(acc1, b[1], m0, n, relu=False)
    return o0, o1


def sigmoid_from_int8(x: int, linear_out_scale: float) -> float:
    z = x * linear_out_scale
    return 1.0 / (1.0 + math.exp(-z))


def load_optional_test_golden(root: Path):
    tdir = root / "CNN_test_data" / "Test"
    golden = {}
    files = {
        "conv": "Out_Conv.txt",
        "dw": "Out_DWConv.txt",
        "pw": "Out_PWConv.txt",
        "flat": "Out_Flatten.txt",
        "linear": "Out_Linear.txt",
        "sig": "Out.txt",
    }
    for k, v in files.items():
        p = tdir / v
        if p.exists():
            if k == "sig":
                golden[k] = list(read_two_floats(p))
            else:
                golden[k] = read_ints(p)
    return golden


def max_abs_diff_int(a: List[int], b: List[int]) -> int:
    if len(a) != len(b):
        raise ValueError(f"len mismatch: {len(a)} vs {len(b)}")
    return max(abs(x - y) for x, y in zip(a, b)) if a else 0


def main() -> None:
    parser = argparse.ArgumentParser(description="Compute first 10 sample layer outputs and compare.")
    parser.add_argument("--root", default=".", help="workspace root")
    parser.add_argument("--samples", type=int, default=10, help="number of samples from In/ to evaluate")
    args = parser.parse_args()

    root = Path(args.root).resolve()
    param = root / "CNN_test_data" / "Param"
    scale = root / "CNN_test_data" / "Scale" / "Scale.txt"

    conv_w = read_ints(param / "Param_Conv_Weight.txt")
    conv_b = read_ints(param / "Param_Conv_Bias.txt")
    dw_w = read_ints(param / "Param_DWConv_Weight.txt")
    dw_b = read_ints(param / "Param_DWConv_Bias.txt")
    pw_w = read_ints(param / "Param_PWConv_Weight.txt")
    pw_b = read_ints(param / "Param_PWConv_Bias.txt")
    fc_w = read_ints(param / "Param_Linear_Weight.txt")
    fc_b = read_ints(param / "Param_Linear_Bias.txt")

    scales = parse_scale(scale)
    linear_out_scale = scales.get("Linear_Out_Scale", 0.09915946424007416)

    # fixed-point rescale params from RTL (already validated)
    conv_n, conv_m0 = 14, 111
    dw_n, dw_m0 = 11, 59
    pw_n, pw_m0 = 13, 69
    fc_n, fc_m0 = 15, 11

    test_golden = load_optional_test_golden(root)

    print("== Layerwise Compare (No Global Control) ==")
    print(f"root={root}")
    print(f"samples=0..{args.samples - 1}")
    print(f"Linear_Out_Scale={linear_out_scale}")

    fail_count = 0
    for i in range(args.samples):
        in_file = root / "CNN_test_data" / "In" / f"{i}.txt"
        out_file = root / "CNN_test_data" / "Out" / f"{i}.txt"
        inp_vals = read_ints(in_file)
        inp = reshape_input(inp_vals)

        out_conv = conv1(inp, conv_w, conv_b, conv_m0, conv_n)
        out_dw = depthwise(out_conv, dw_w, dw_b, dw_m0, dw_n)
        out_pw = pointwise(out_dw, pw_w, pw_b, pw_m0, pw_n)
        out_pool = pooling(out_pw)
        out_flat = flatten(out_pool)
        fc0, fc1 = fc(out_flat, fc_w, fc_b, fc_m0, fc_n)
        sig0 = sigmoid_from_int8(fc0, linear_out_scale)
        sig1 = sigmoid_from_int8(fc1, linear_out_scale)

        exp0, exp1 = read_two_floats(out_file)
        err0 = abs(sig0 - exp0)
        err1 = abs(sig1 - exp1)
        ok = (err0 <= 0.15) and (err1 <= 0.15)
        if not ok:
            fail_count += 1

        print(
            f"sample={i} fc=({fc0:4d},{fc1:4d}) "
            f"sig=({sig0:.6f},{sig1:.6f}) exp=({exp0:.6f},{exp1:.6f}) "
            f"err=({err0:.6f},{err1:.6f}) pass={1 if ok else 0}"
        )

    print(f"summary: pass={args.samples - fail_count}/{args.samples}, fail={fail_count}")

    # optional: compare test input intermediate goldens when available
    t_input = root / "CNN_test_data" / "Test" / "Input.txt"
    if t_input.exists() and test_golden:
        print("\n== Optional Cross-check: Test/Input.txt intermediate goldens ==")
        tinp = reshape_input(read_ints(t_input))
        t_conv = conv1(tinp, conv_w, conv_b, conv_m0, conv_n)
        t_dw = depthwise(t_conv, dw_w, dw_b, dw_m0, dw_n)
        t_pw = pointwise(t_dw, pw_w, pw_b, pw_m0, pw_n)
        t_pool = pooling(t_pw)
        t_flat = flatten(t_pool)
        tfc0, tfc1 = fc(t_flat, fc_w, fc_b, fc_m0, fc_n)
        ts0 = sigmoid_from_int8(tfc0, linear_out_scale)
        ts1 = sigmoid_from_int8(tfc1, linear_out_scale)

        conv_flat = [v for ch in t_conv for row in ch for v in row]
        dw_flat = [v for ch in t_dw for row in ch for v in row]
        pw_flat = [v for ch in t_pw for row in ch for v in row]

        if "conv" in test_golden:
            print(f"test conv max_abs_diff={max_abs_diff_int(conv_flat, test_golden['conv'])}")
        if "dw" in test_golden:
            print(f"test dw   max_abs_diff={max_abs_diff_int(dw_flat, test_golden['dw'])}")
        if "pw" in test_golden:
            print(f"test pw   max_abs_diff={max_abs_diff_int(pw_flat, test_golden['pw'])}")
        if "flat" in test_golden:
            print(f"test flat max_abs_diff={max_abs_diff_int(t_flat, test_golden['flat'])}")
        if "linear" in test_golden:
            l = test_golden["linear"]
            if len(l) >= 2:
                print(f"test fc   diff=({abs(tfc0 - l[0])},{abs(tfc1 - l[1])})")
        if "sig" in test_golden:
            s = test_golden["sig"]
            print(f"test sig  err=({abs(ts0 - s[0]):.6f},{abs(ts1 - s[1]):.6f})")


if __name__ == "__main__":
    main()
