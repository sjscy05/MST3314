# Apply lab FAQ 4.1 / 4.2 to gate-level verilog for ICC.
#
# 4.1 PVDD1CANPW -> tie-high (.Y), PVSS1CANPW -> tie-low (.Y); FAQ 常写 TIEHI/TIWLO，
#    实际 SMIC slow.db 多为 TIEHHD / TIELHD（可通过 env 覆盖）。
# 4.2 ZenSyn escaped identifiers: \\NAME -> sanitized legal id
#
# Env (optional):
#   ICC_TIE_HIGH=TIEHI
#   ICC_TIE_LOW=TIELO
#   ICC_TIE_PIN=Y
#
# Usage: python syn/scripts/fix_netlist_for_icc.py [path/to/netlist.v]
#
# IMPORTANT: Run on the ORIGINAL write_verilog output. If a previous run corrupted
# bus concatenations like {conv1_progress[3:0]}, restore the netlist from synthesis
# backup before running this script.

import os
import re
import sys
from pathlib import Path
from typing import Tuple


def tie_high_name() -> str:
    return os.environ.get("ICC_TIE_HIGH", "TIEHI")


def tie_low_name() -> str:
    return os.environ.get("ICC_TIE_LOW", "TIELO")


def tie_pin_name() -> str:
    return os.environ.get("ICC_TIE_PIN", "Y")


def escaped_token_to_id(raw: str) -> str:
    s = re.sub(r"[^A-Za-z0-9_]", "_", raw)
    s = re.sub(r"_+", "_", s).strip("_")
    return "_" + s if s else "_escaped"


def replace_verilog_escaped_ids(text: str) -> Tuple[str, int]:
    """Replace each \\-escaped identifier (through next whitespace) with a legal name."""
    out = []
    i = 0
    n = 0
    while i < len(text):
        if text[i] == "\\" and i + 1 < len(text):
            j = i + 1
            while j < len(text) and text[j] not in " \t\n\r":
                j += 1
            raw = text[i + 1 : j]
            out.append(escaped_token_to_id(raw))
            n += 1
            i = j
            continue
        out.append(text[i])
        i += 1
    return "".join(out), n


def main():
    root = Path(__file__).resolve().parents[2]
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "Logic_syn" / "cnn_top_clk_with_driving.v"
    text = path.read_text(encoding="utf-8", errors="replace")
    th, tl, tp = tie_high_name(), tie_low_name(), tie_pin_name()

    # --- 4.1 connected pads (before escaped-id pass so ports may still use \names) ---
    text, n_pvdd = re.subn(
        r"PVDD1CANPW\s+(\S+)\s*\(\s*\.SVDD1CANP\s*\(\s*([^)]+)\s*\)\s*\)",
        rf"{th} \1 (.{tp}(\2))",
        text,
    )
    text, n_pvss = re.subn(
        r"PVSS1CANPW\s+(\S+)\s*\(\s*\.SVSS1CANP\s*\(\s*([^)]+)\s*\)\s*\)",
        rf"{tl} \1 (.{tp}(\2))",
        text,
    )
    text, n_empty = re.subn(
        r"PVSS1CANPW\s+(\S+)\s*\(\s*\)\s*;",
        rf"{tl} \1 (.{tp}(_tie_unused_\1));",
        text,
    )

    # 若网表已是 FAQ 里的 TIEHI/TIWLO（slow.db 无此名），映射到实际 tie 单元
    text = re.sub(r"\bTIEHI\b", th, text)
    text = re.sub(r"\bTIELO\b", tl, text)
    text = re.sub(r"\bTIWLO\b", tl, text)
    text = re.sub(r"\bTIEHHD\b", th, text)
    text = re.sub(r"\bTIELHD\b", tl, text)
    text = re.sub(r"\bLOGIC1\b", th, text)
    text = re.sub(r"\bLOGIC0\b", tl, text)
    # remap pin names on already-converted instances
    text = re.sub(rf"\b{re.escape(th)}(\s+\S+\s*\()\s*\.Y\(", rf"{th}\1 .{tp}(", text)
    text = re.sub(rf"\b{re.escape(tl)}(\s+\S+\s*\()\s*\.Y\(", rf"{tl}\1 .{tp}(", text)

    # Dummy wires for empty tie ports (FAQ empty instances)
    if "_tie_unused_u35698" in text and "wire _tie_unused_u35698" not in text:
        text = text.replace(
            "output [255:0] pe_done_bus;\n",
            "output [255:0] pe_done_bus;\nwire _tie_unused_u35698;\n",
            1,
        )
    if "_tie_unused_u3075" in text and "wire _tie_unused_u3075" not in text:
        text = text.replace(
            "module cnn_top(clk, rst_n, start, input_data_wide, input_valid, input_ready,\n"
            "     output_data, output_valid, output_ready, fifo_full, fifo_empty,\n"
            "     fifo_almost_full, fifo_almost_empty, irq_out, config_done);\n"
            "input clk, rst_n, start, input_valid, output_ready, config_done;\n"
            "output input_ready, output_valid, fifo_full, fifo_empty, fifo_almost_full,\n"
            "     fifo_almost_empty, irq_out;\n"
            "input  [255:0] input_data_wide;\n"
            "output [31:0] output_data;\n",
            "module cnn_top(clk, rst_n, start, input_data_wide, input_valid, input_ready,\n"
            "     output_data, output_valid, output_ready, fifo_full, fifo_empty,\n"
            "     fifo_almost_full, fifo_almost_empty, irq_out, config_done);\n"
            "input clk, rst_n, start, input_valid, output_ready, config_done;\n"
            "output input_ready, output_valid, fifo_full, fifo_empty, fifo_almost_full,\n"
            "     fifo_almost_empty, irq_out;\n"
            "input  [255:0] input_data_wide;\n"
            "output [31:0] output_data;\n"
            "wire _tie_unused_u3075;\n",
            1,
        )

    # --- 4.2 escaped names (character scan; does not touch normal bus bits without \\) ---
    text, n_esc = replace_verilog_escaped_ids(text)

    path.write_text(text, encoding="utf-8", newline="\n")
    print(f"Wrote {path}")
    print(
        f"{th}.{tp}:{n_pvdd} {tl}.{tp}:{n_pvss} empty->{tl}.{tp}:{n_empty} "
        f"escaped-id tokens:{n_esc}"
    )


if __name__ == "__main__":
    main()
