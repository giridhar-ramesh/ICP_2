"""
g9_ref.py - bridge between the UVM scoreboard and Group 7's fixed-point model.

The scoreboard writes one image as 784 lines of two-digit hex (same format
as Group 7's mnist_sample*_input_u8.hex), runs this script, and reads back
one line with the ten expected int8 scores.

    python ref/g9_ref.py --in g9_ref_in.hex --out g9_ref_out.txt --root dut

--root is the folder holding Group 7's Behavioral_model/ and rtl/ (the model
reads its weights from rtl/conv/*.svh and rtl/fullyconnected/Data/).
Exit code 0 on success; anything else means "no reference for this image".
"""
import argparse
import sys
from pathlib import Path


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--in", dest="inp", required=True, help="input image hex file (784 lines)")
    p.add_argument("--out", required=True, help="output file for the ten scores")
    p.add_argument("--root", default="dut", help="folder with Behavioral_model/ and rtl/")
    a = p.parse_args()

    root = Path(a.root).resolve()
    sys.path.insert(0, str(root / "Behavioral_model"))
    import fixed_point_model as fpm  # Group 7's model, unchanged

    x = fpm.read_input_hex(Path(a.inp))
    model = fpm.FixedPointModel(repo_root=root)
    r = model.run(x, include_fc=True)
    scores = [int(v) for v in r["fc_out_int8"]]

    Path(a.out).write_text(" ".join(str(s) for s in scores) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
