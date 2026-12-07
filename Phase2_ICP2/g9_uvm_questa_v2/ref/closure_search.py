"""
closure_search.py - finds images for coverage bins that random images miss.

Runs generated images (noise, blocks, lines, sparse dots) through Group 7's
fixed-point model and keeps the first image that hits each wanted bin:
  win<c>   class c gets the highest score
  zero_c<c> class c scores exactly 0
  min_c<c>  class c scores -128
For a bin the random search can't find, a hill climb pushes that one score
down (used for min_c5). Writes closure_data/<name>.hex (784 lines, 2-digit hex).

    python ref/closure_search.py --root dut --out closure_data --seconds 240

This is how the files in closure_data/ were made (5 Dec 2026).
"""
import argparse
import sys
import time
from pathlib import Path

import numpy as np


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--root", default="dut")
    p.add_argument("--out", default="closure_data")
    p.add_argument("--seconds", type=float, default=240)
    p.add_argument("--seed", type=int, default=7)
    a = p.parse_args()

    root = Path(a.root).resolve()
    sys.path.insert(0, str(root / "Behavioral_model"))
    import fixed_point_model as fpm

    model = fpm.FixedPointModel(repo_root=root)
    rng = np.random.default_rng(a.seed)

    def scores(x):
        return [int(v) for v in model.run(x.astype(np.uint8), include_fc=True)["fc_out_int8"]]

    def gen():
        k = rng.integers(4)
        x = np.zeros((28, 28), np.int32)
        if k == 0:
            x = rng.integers(0, 256, (28, 28))
        elif k == 1:
            for _ in range(rng.integers(1, 6)):
                r, c = rng.integers(0, 28, 2)
                h, w = rng.integers(2, 14, 2)
                x[r:r + h, c:c + w] = rng.integers(64, 256)
        elif k == 2:
            for _ in range(rng.integers(1, 4)):
                r0, c0, r1, c1 = rng.integers(3, 25, 4)
                for t in np.linspace(0, 1, 40):
                    r, c = int(r0 + (r1 - r0) * t), int(c0 + (c1 - c0) * t)
                    x[max(r - 1, 0):r + 2, max(c - 1, 0):c + 2] = 255
        else:
            x = (rng.random((28, 28)) < rng.random() * 0.3) * 255
        return np.clip(x, 0, 255)

    want = {"win0": lambda s: int(np.argmax(s)) == 0,
            "win9": lambda s: int(np.argmax(s)) == 9}
    for c in range(1, 10):
        want[f"zero_c{c}"] = (lambda c: lambda s: s[c] == 0)(c)
    for c in (1, 2, 5):
        want[f"min_c{c}"] = (lambda c: lambda s: s[c] == -128)(c)

    found = {}
    t0 = time.time()
    while time.time() - t0 < a.seconds and len(found) < len(want):
        x = gen()
        s = scores(x)
        for n, test in want.items():
            if n not in found and test(s):
                found[n] = x
                print(f"{n:8s} {s}", flush=True)

    # hill climb for any min_c<c> still missing
    for n in [n for n in want if n.startswith("min_c") and n not in found]:
        c = int(n[5:])
        for _ in range(40):
            x = (rng.random((28, 28)) < 0.3) * 255
            v = scores(x)[c]
            for _ in range(150):
                y = x.copy()
                r, cc = rng.integers(0, 28, 2)
                h, w = rng.integers(1, 6, 2)
                y[r:r + h, cc:cc + w] = rng.choice([0, 255, rng.integers(256)])
                v2 = scores(y)[c]
                if v2 <= v:
                    x, v = y, v2
                if v == -128:
                    break
            if v == -128:
                found[n] = x
                print(f"{n:8s} {scores(x)} (hill climb)", flush=True)
                break

    out = Path(a.out)
    out.mkdir(exist_ok=True)
    for n, x in found.items():
        fpm.write_input_hex(out / f"{n}.hex", x.astype(np.uint8))
    missing = [n for n in want if n not in found]
    print("missing:", missing if missing else "none")
    return 0


if __name__ == "__main__":
    sys.exit(main())
