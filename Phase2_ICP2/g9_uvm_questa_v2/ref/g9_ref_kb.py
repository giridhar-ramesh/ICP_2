"""
g9_ref_kb.py - reference model WITH Group 7's known FC bug (known-bug mode).

The bug (fullyconnected.sv): mac_valid is one clock ahead of prod_acc, so the
first add of every image uses the product of the PREVIOUS image's last read:
in_reg = last 4 FC inputs (+128) of the previous image, w_reg = last 4 weights.
These registers are only cleared by reset, so after a reset the extra term is 0.

This script prints two lines:
    line 1: the correct scores (Group 7's model, unchanged)
    line 2: the scores the buggy RTL gives (model + extra term)

    python ref/g9_ref_kb.py --in img.hex [--prev prev.hex] --out out.txt --root dut

Leave out --prev for the first image after a reset (extra term = 0).
"""
import argparse
import sys
from pathlib import Path

import numpy as np


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--in", dest="inp", required=True)
    p.add_argument("--prev", default=None, help="previous image sent to the core since reset")
    p.add_argument("--out", required=True)
    p.add_argument("--root", default="dut")
    a = p.parse_args()

    root = Path(a.root).resolve()
    sys.path.insert(0, str(root / "Behavioral_model"))
    import fixed_point_model as fpm  # Group 7's model, unchanged

    model = fpm.FixedPointModel(repo_root=root)
    prm = model.fc_params

    def flat(path):
        x = fpm.read_input_hex(Path(path))
        return model.run(x, include_fc=False)["flat_out_int8"].astype(np.int64)

    f = flat(a.inp)
    fp = flat(a.prev) if a.prev else None

    good, buggy = [], []
    for c in range(fpm.FC_OUTPUT_SIZE):
        w = prm["weights"][c].astype(np.int64)
        acc = int(prm["biases"][c]) + int(np.dot(f + 128, w))
        extra = int(np.dot(fp[-4:] + 128, w[-4:])) if fp is not None else 0
        for total, lst in ((acc, good), (acc + extra, buggy)):
            q = fpm._rtl_fc_round_q24(total * int(prm["multipliers"][c])) + fpm.FC_OUT_ZERO_POINT
            lst.append(fpm._clamp_s8(q))

    Path(a.out).write_text(" ".join(map(str, good)) + "\n" + " ".join(map(str, buggy)) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
