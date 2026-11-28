from __future__ import annotations

from pathlib import Path
import argparse
import re
from typing import Dict, Iterable, Optional

import numpy as np


THIS_DIR = Path(__file__).resolve().parent
# When this file is inside Behavioral_model/, repo root is parent.
# When it is copied elsewhere for testing, --repo-root can override this.
REPO_ROOT = THIS_DIR.parent if THIS_DIR.name == "Behavioral_model" else Path.cwd()

# ---------------- CNN dimensions ----------------
IMG_H = 28
IMG_W = 28
CONV_H = 26
CONV_W = 26
POOL_H = 13
POOL_W = 13
CONV_OUT_CH = 32
CONV_TAPS = 9
LANES = 16
GROUPS = 2

FC_INPUT_SIZE = 5408
FC_OUTPUT_SIZE = 10

# ---------------- RTL quantization constants ----------------
CONV_IN_ZERO_POINT = -128
CONV_OUT_ZERO_POINT = -128
FC_IN_ZERO_POINT = -128
FC_OUT_ZERO_POINT = 51
FC_SHIFT = 24
FC_M = np.array([3217, 3899, 3724, 3373, 4576, 4397, 3852, 3553, 3982, 4146], dtype=np.int64)

# Hardcoded in rtl/fullyconnected/fullyconnected.sv
FC_BIAS = np.array([323, 4155, 372, -1527, -441, 1383, -272, 1302, -3159, -547], dtype=np.int64)


# =============================================================================
# Small RTL-style helpers
# =============================================================================

def _clamp_s8(v: int) -> int:
    v = int(v)
    if v > 127:
        return 127
    if v < -128:
        return -128
    return v


def _hex_to_signed(value: int, bits: int) -> int:
    value = int(value) & ((1 << bits) - 1)
    sign_bit = 1 << (bits - 1)
    return value - (1 << bits) if value & sign_bit else value


def _s8_from_byte(value: int) -> int:
    return _hex_to_signed(value, 8)


def _pack_signed_bytes_to_128(values: Iterable[int], valid_count: int = 10) -> int:
    vals = [int(v) for v in values]
    packed = 0
    for lane in range(16):
        if lane < valid_count:
            byte = vals[lane] & 0xFF
        else:
            byte = 0
        packed |= byte << (8 * lane)
    return packed


def pack_fc_output_128(fc_classes: np.ndarray) -> int:
    vals = np.asarray(fc_classes, dtype=np.int8).reshape(-1)
    if vals.size != FC_OUTPUT_SIZE:
        raise ValueError(f"Expected {FC_OUTPUT_SIZE} FC values, got {vals.size}")
    return _pack_signed_bytes_to_128(vals, valid_count=FC_OUTPUT_SIZE)


def _rtl_fc_round_q24(tmp64: int) -> int:
    """Match fullyconnected.sv lines:

        scaled = tmp64 >>> 24;
        if (tmp64[23] && (|tmp64[22:0] || scaled[0])) scaled = scaled + 1;

    This is round-half-to-even on the Q24 product using SystemVerilog bit tests.
    """
    tmp64 = int(tmp64)
    scaled = tmp64 >> FC_SHIFT  # Python right shift is arithmetic for signed ints.

    # SV bit selects on signed logic inspect the two's-complement bit pattern.
    tmp64_u = tmp64 & ((1 << 64) - 1)
    bit23 = (tmp64_u >> 23) & 1
    lower23_nonzero = (tmp64_u & ((1 << 23) - 1)) != 0

    if bit23 and (lower23_nonzero or (scaled & 1)):
        scaled += 1
    return int(scaled)


# =============================================================================
# Parameter loading from current RTL files
# =============================================================================

def _extract_sv_array(text: str, name: str) -> str:
    # Handles localparam ... NAME[...] = '{ ... };
    pattern = rf"{re.escape(name)}\s*\[[^\]]+\]\s*=\s*'\{{(.*?)\n\}};"
    match = re.search(pattern, text, flags=re.S)
    if not match:
        raise ValueError(f"Could not find SystemVerilog array {name}")
    return match.group(1)


def _parse_sv_decimal_literals(text: str) -> list[int]:
    # Matches 32'd123, -32'sd123, 8'sd0, etc.
    values: list[int] = []
    for match in re.finditer(r"(-?)\s*\d+'s?d(\d+)", text):
        sign = -1 if match.group(1) == "-" else 1
        values.append(sign * int(match.group(2)))
    return values


def load_conv_rtl_params(repo_root: Path = REPO_ROOT) -> Dict[str, np.ndarray]:
    repo_root = Path(repo_root)
    weight_path = repo_root / "rtl" / "conv" / "conv_weight_data.svh"
    quant_path = repo_root / "rtl" / "conv" / "conv_quant_data.svh"

    weight_text = weight_path.read_text()
    quant_text = quant_path.read_text()

    weights = _parse_sv_decimal_literals(_extract_sv_array(weight_text, "ALL_WEIGHTS"))
    biases = _parse_sv_decimal_literals(_extract_sv_array(weight_text, "ALL_BIAS"))
    multipliers = _parse_sv_decimal_literals(_extract_sv_array(quant_text, "CONV_MULTIPLIER"))
    shifts = _parse_sv_decimal_literals(_extract_sv_array(quant_text, "CONV_SHIFT"))

    if len(weights) != CONV_OUT_CH * CONV_TAPS:
        raise ValueError(f"Expected {CONV_OUT_CH * CONV_TAPS} conv weights, got {len(weights)}")
    if len(biases) != CONV_OUT_CH:
        raise ValueError(f"Expected {CONV_OUT_CH} conv biases, got {len(biases)}")
    if len(multipliers) != CONV_OUT_CH:
        raise ValueError(f"Expected {CONV_OUT_CH} conv multipliers, got {len(multipliers)}")
    if len(shifts) != CONV_OUT_CH:
        raise ValueError(f"Expected {CONV_OUT_CH} conv shifts, got {len(shifts)}")

    return {
        "weights": np.array(weights, dtype=np.int16).reshape(CONV_OUT_CH, CONV_TAPS),
        "biases": np.array(biases, dtype=np.int64),
        "multipliers": np.array(multipliers, dtype=np.int64),
        "shifts": np.array(shifts, dtype=np.int64),
    }


def _load_fc_weight_class_file(path: Path) -> np.ndarray:
    """Read one RTL FC weight file.

    RTL file weights_i.txt has 1352 lines of 32-bit hex words.
    fullyconnected.sv extracts weights_i[word][n*8+:8], so lane 0 is low byte.
    """
    values: list[int] = []
    for line in Path(path).read_text().splitlines():
        line = line.strip()
        if not line:
            continue
        word = int(line, 16) & 0xFFFFFFFF
        for lane in range(4):
            byte = (word >> (8 * lane)) & 0xFF
            values.append(_s8_from_byte(byte))
    if len(values) != FC_INPUT_SIZE:
        raise ValueError(f"Expected {FC_INPUT_SIZE} weights in {path}, got {len(values)}")
    return np.array(values, dtype=np.int16)


def load_fc_rtl_params(repo_root: Path = REPO_ROOT) -> Dict[str, np.ndarray]:
    repo_root = Path(repo_root)
    data_dir = repo_root / "rtl" / "fullyconnected" / "Data"
    weights = np.zeros((FC_OUTPUT_SIZE, FC_INPUT_SIZE), dtype=np.int16)

    for cls in range(FC_OUTPUT_SIZE):
        weights[cls, :] = _load_fc_weight_class_file(data_dir / f"weights_{cls}.txt")

    return {
        "weights": weights,
        "biases": FC_BIAS.copy(),
        "multipliers": FC_M.copy(),
        "shift": np.int64(FC_SHIFT),
        "out_zero_point": np.int64(FC_OUT_ZERO_POINT),
    }


# =============================================================================
# RTL-compatible layer models
# =============================================================================

def quant_adapter_u8_to_s8(x_uint8: np.ndarray) -> np.ndarray:
    x = np.asarray(x_uint8, dtype=np.uint8)
    return (x.astype(np.int16) - 128).astype(np.int8)


def conv2d_relu_rtl_int8(x_int8: np.ndarray, params: Dict[str, np.ndarray]) -> np.ndarray:
    x = np.asarray(x_int8, dtype=np.int8)
    if x.shape == (1, IMG_H, IMG_W, 1):
        x = x[0, :, :, 0]
    if x.shape != (IMG_H, IMG_W):
        raise ValueError(f"Expected conv input shape 28x28 or 1x28x28x1, got {x.shape}")

    weights = params["weights"]
    biases = params["biases"]
    multipliers = params["multipliers"]
    shifts = params["shifts"]

    out = np.zeros((CONV_H, CONV_W, CONV_OUT_CH), dtype=np.int8)
    x_i = x.astype(np.int64)

    for row in range(CONV_H):
        for col in range(CONV_W):
            window = [
                int(x_i[row + 0, col + 0]), int(x_i[row + 0, col + 1]), int(x_i[row + 0, col + 2]),
                int(x_i[row + 1, col + 0]), int(x_i[row + 1, col + 1]), int(x_i[row + 1, col + 2]),
                int(x_i[row + 2, col + 0]), int(x_i[row + 2, col + 1]), int(x_i[row + 2, col + 2]),
            ]

            for ch in range(CONV_OUT_CH):
                acc = int(biases[ch])
                for tap in range(CONV_TAPS):
                    # RTL: (in_window[tap] - CONV_IN_ZERO_POINT) * weight
                    acc += (window[tap] - CONV_IN_ZERO_POINT) * int(weights[ch, tap])

                prod = acc * int(multipliers[ch])
                shift = int(shifts[ch])
                round_term = 1 << (shift - 1)
                if prod >= 0:
                    scaled = (prod + round_term) >> shift
                else:
                    scaled = (prod - round_term) >> shift

                q = scaled + CONV_OUT_ZERO_POINT
                clamped = _clamp_s8(q)

                # RTL ReLU in quantized domain: clamp lower than output zero point.
                if clamped < CONV_OUT_ZERO_POINT:
                    clamped = CONV_OUT_ZERO_POINT

                out[row, col, ch] = np.int8(clamped)

    return out


def maxpool2x2_rtl_int8(conv_out: np.ndarray) -> np.ndarray:
    x = np.asarray(conv_out, dtype=np.int8)
    if x.shape != (CONV_H, CONV_W, CONV_OUT_CH):
        raise ValueError(f"Expected maxpool input shape 26x26x32, got {x.shape}")

    out = np.zeros((POOL_H, POOL_W, CONV_OUT_CH), dtype=np.int8)
    for row in range(POOL_H):
        for col in range(POOL_W):
            patch = x[row * 2:row * 2 + 2, col * 2:col * 2 + 2, :]
            out[row, col, :] = np.max(patch, axis=(0, 1))
    return out


def flatten_rtl_order(pool_out: np.ndarray) -> np.ndarray:
    """Match maxpool/flatten stream order.

    Maxpool emits for each output spatial position two 128-bit groups:
      group 0: channels 0..15
      group 1: channels 16..31
    Flatten passes those beats to FC in the same order.
    """
    x = np.asarray(pool_out, dtype=np.int8)
    if x.shape != (POOL_H, POOL_W, CONV_OUT_CH):
        raise ValueError(f"Expected flatten input shape 13x13x32, got {x.shape}")

    values: list[int] = []
    for row in range(POOL_H):
        for col in range(POOL_W):
            for grp in range(GROUPS):
                base = grp * LANES
                for lane in range(LANES):
                    values.append(int(x[row, col, base + lane]))
    return np.array(values, dtype=np.int8)


def fc_rtl_int8(flat_int8: np.ndarray, params: Dict[str, np.ndarray]) -> np.ndarray:
    x = np.asarray(flat_int8, dtype=np.int8).reshape(-1)
    if x.size != FC_INPUT_SIZE:
        raise ValueError(f"Expected FC input length {FC_INPUT_SIZE}, got {x.size}")

    weights = params["weights"]
    biases = params["biases"]
    multipliers = params["multipliers"]

    # RTL: in_reg[n] <= $signed(input_buf[k+n]) + 9'sd128;
    x_offset = x.astype(np.int64) - FC_IN_ZERO_POINT  # same as x + 128

    out = np.zeros((FC_OUTPUT_SIZE,), dtype=np.int8)
    for cls in range(FC_OUTPUT_SIZE):
        acc = int(biases[cls])
        # Full dot product equivalent of the FC MAC datapath.
        acc += int(np.dot(x_offset, weights[cls, :].astype(np.int64)))

        tmp64 = acc * int(multipliers[cls])
        scaled = _rtl_fc_round_q24(tmp64)
        q = scaled + FC_OUT_ZERO_POINT
        out[cls] = np.int8(_clamp_s8(q))

    return out


# =============================================================================
# File writers for integration testbench golden files
# =============================================================================

def write_input_hex(path: Path, x_uint8: np.ndarray) -> None:
    flat = np.asarray(x_uint8, dtype=np.uint8).reshape(-1)
    with Path(path).open("w") as f:
        for value in flat:
            f.write(f"{int(value):02X}\n")


def write_quant_hex(path: Path, quant_out: np.ndarray) -> None:
    flat = np.asarray(quant_out, dtype=np.int8).reshape(-1)
    with Path(path).open("w") as f:
        for value in flat:
            f.write(f"{int(value) & 0xFF:02X}\n")


def write_windows_txt(path: Path, quant_out: np.ndarray) -> None:
    x = np.asarray(quant_out, dtype=np.int8)
    if x.shape != (IMG_H, IMG_W):
        raise ValueError(f"Expected quantized input shape 28x28, got {x.shape}")

    with Path(path).open("w") as f:
        for row in range(CONV_H):
            for col in range(CONV_W):
                window = [
                    x[row + 0, col + 0], x[row + 0, col + 1], x[row + 0, col + 2],
                    x[row + 1, col + 0], x[row + 1, col + 1], x[row + 1, col + 2],
                    x[row + 2, col + 0], x[row + 2, col + 1], x[row + 2, col + 2],
                ]
                vals = " ".join(str(int(v)) for v in window)
                f.write(f"{row} {col} {vals}\n")


def write_conv_txt(path: Path, conv_out: np.ndarray) -> None:
    y = np.asarray(conv_out, dtype=np.int8)
    with Path(path).open("w") as f:
        for row in range(y.shape[0]):
            for col in range(y.shape[1]):
                vals = " ".join(str(int(v)) for v in y[row, col, :])
                f.write(f"{row} {col} {vals}\n")


def write_pool_txt(path: Path, pool_out: np.ndarray) -> None:
    y = np.asarray(pool_out, dtype=np.int8)
    with Path(path).open("w") as f:
        for row in range(y.shape[0]):
            for col in range(y.shape[1]):
                vals = " ".join(str(int(v)) for v in y[row, col, :])
                f.write(f"{row} {col} {vals}\n")


def write_flat_hex(path: Path, flat_out: np.ndarray) -> None:
    flat = np.asarray(flat_out, dtype=np.int8).reshape(-1)
    with Path(path).open("w") as f:
        for value in flat:
            f.write(f"{int(value) & 0xFF:02X}\n")


def write_fc_classes_txt(path: Path, fc_out: np.ndarray) -> None:
    vals = [str(int(v)) for v in np.asarray(fc_out, dtype=np.int8).reshape(-1)]
    Path(path).write_text(" ".join(vals) + "\n")


def write_packed128_hex(path: Path, packed128: int) -> None:
    Path(path).write_text(f"{int(packed128):032X}\n")


def write_label_txt(path: Path, label: Optional[int]) -> None:
    if label is not None:
        Path(path).write_text(f"{int(label)}\n")


def shape_range(values: np.ndarray) -> str:
    x = np.asarray(values)
    return f"{x.shape}, {int(x.min())} .. {int(x.max())}"


def read_input_hex(path: Path) -> np.ndarray:
    vals: list[int] = []
    for line in Path(path).read_text().splitlines():
        line = line.strip()
        if line:
            vals.append(int(line, 16) & 0xFF)
    if len(vals) != IMG_H * IMG_W:
        raise ValueError(f"Expected {IMG_H * IMG_W} input pixels in {path}, got {len(vals)}")
    return np.array(vals, dtype=np.uint8).reshape(IMG_H, IMG_W)


class FixedPointModel:
    def __init__(self, repo_root: Path = REPO_ROOT, conv_params=None, fc_params=None):
        self.repo_root = Path(repo_root)
        self.conv_params = conv_params if conv_params is not None else load_conv_rtl_params(self.repo_root)
        self.fc_params = fc_params if fc_params is not None else load_fc_rtl_params(self.repo_root)

    def run(self, x_uint8: np.ndarray, include_fc: bool = True) -> Dict[str, np.ndarray | int]:
        x = np.asarray(x_uint8, dtype=np.uint8)
        if x.shape == (1, IMG_H, IMG_W, 1):
            x = x[0, :, :, 0]
        if x.shape != (IMG_H, IMG_W):
            raise ValueError(f"Expected input shape 28x28 or 1x28x28x1, got {x.shape}")

        qinput = quant_adapter_u8_to_s8(x)
        conv_out = conv2d_relu_rtl_int8(qinput, self.conv_params)
        pool_out = maxpool2x2_rtl_int8(conv_out)
        flat_out = flatten_rtl_order(pool_out)

        result: Dict[str, np.ndarray | int] = {
            "qinput_int8": qinput,
            "conv_out_int8": conv_out,
            "pool_out_int8": pool_out,
            "flat_out_int8": flat_out,
        }

        if include_fc:
            fc_out = fc_rtl_int8(flat_out, self.fc_params)
            packed128 = pack_fc_output_128(fc_out)
            result.update({
                "fc_out_int8": fc_out,
                "fc_packed128": packed128,
                "pred_from_fc": int(np.argmax(fc_out.astype(np.int16))),
            })

        return result

    def export_integration_golden(
        self,
        x_uint8: np.ndarray,
        sample_index: int,
        out_dir: Path,
        label: Optional[int] = None,
        legacy_fc_behavior_names: bool = False,
    ) -> Dict[str, Path]:
        out_dir = Path(out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)
        stem = f"mnist_sample{int(sample_index)}"

        result = self.run(x_uint8, include_fc=True)
        packed128 = int(result["fc_packed128"])

        paths = {
            "input": out_dir / f"{stem}_input_u8.hex",
            "quant": out_dir / f"{stem}_expected_quant_int8.hex",
            "windows": out_dir / f"{stem}_expected_windows_int8.txt",
            "conv": out_dir / f"{stem}_expected_conv_int8.txt",
            "pool": out_dir / f"{stem}_expected_pool_int8.txt",
            "flat": out_dir / f"{stem}_expected_flat_int8.hex",
            "fc_classes": out_dir / f"{stem}_expected_fc_rtl_classes_int8.txt",
            "fc_packed": out_dir / f"{stem}_expected_fc_rtl_packed128.hex",
            "label": out_dir / f"{stem}_label.txt",
        }

        write_input_hex(paths["input"], x_uint8)
        write_quant_hex(paths["quant"], result["qinput_int8"])
        write_windows_txt(paths["windows"], result["qinput_int8"])
        write_conv_txt(paths["conv"], result["conv_out_int8"])
        write_pool_txt(paths["pool"], result["pool_out_int8"])
        write_flat_hex(paths["flat"], result["flat_out_int8"])
        write_fc_classes_txt(paths["fc_classes"], result["fc_out_int8"])
        write_packed128_hex(paths["fc_packed"], packed128)
        write_label_txt(paths["label"], label)

        # Optional compatibility for older TBs that still read *_fc_behavior_*.
        # These files will contain RTL-style FC output, despite the legacy name.
        if legacy_fc_behavior_names:
            legacy_classes = out_dir / f"{stem}_expected_fc_behavior_classes_int8.txt"
            legacy_packed = out_dir / f"{stem}_expected_fc_behavior_packed128.hex"
            write_fc_classes_txt(legacy_classes, result["fc_out_int8"])
            write_packed128_hex(legacy_packed, packed128)
            paths["legacy_fc_behavior_classes"] = legacy_classes
            paths["legacy_fc_behavior_packed"] = legacy_packed

        return paths


# =============================================================================
# CLI: lets this file directly generate reference files without TensorFlow.
# =============================================================================

def _load_sample_from_pynq_npy(repo_root: Path, sample_index: int) -> tuple[np.ndarray, Optional[int]]:
    x_path = repo_root / "PYNQ" / "x_test.npy"
    y_path = repo_root / "PYNQ" / "y_test.npy"
    if not x_path.exists():
        raise FileNotFoundError(f"Could not find {x_path}. Use --input-hex instead.")
    x_test = np.load(x_path)
    x = np.asarray(x_test[int(sample_index)], dtype=np.uint8)

    label: Optional[int] = None
    if y_path.exists():
        y_test = np.load(y_path)
        label = int(y_test[int(sample_index)])
    return x, label


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Generate RTL-bit-exact fixed-point golden files for the CNN integration testbench."
    )
    parser.add_argument("--repo-root", type=Path, default=Path.cwd(), help="Repository root. Default: current directory.")
    parser.add_argument("--sample-index", type=int, default=0, help="MNIST/PYNQ sample index.")
    parser.add_argument("--input-hex", type=Path, default=None, help="Optional 784-line uint8 input hex file.")
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=None,
        help="Output directory. Default: <repo-root>/tb/integration/data",
    )
    parser.add_argument(
        "--legacy-fc-behavior-names",
        action="store_true",
        help="Also overwrite *_expected_fc_behavior_* files with RTL-style FC output for older TBs.",
    )
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    out_dir = args.out_dir if args.out_dir is not None else repo_root / "tb" / "integration" / "data"

    if args.input_hex is not None:
        x_uint8 = read_input_hex(args.input_hex)
        label = None
    else:
        x_uint8, label = _load_sample_from_pynq_npy(repo_root, args.sample_index)

    model = FixedPointModel(repo_root=repo_root)
    paths = model.export_integration_golden(
        x_uint8=x_uint8,
        sample_index=args.sample_index,
        out_dir=out_dir,
        label=label,
        legacy_fc_behavior_names=args.legacy_fc_behavior_names,
    )
    result = model.run(x_uint8, include_fc=True)

    print("RTL fixed-point golden export")
    print("-----------------------------")
    print(f"sample index   : {args.sample_index}")
    if label is not None:
        print(f"MNIST label    : {label}")
    print(f"input          : {shape_range(x_uint8)}")
    print(f"quant          : {shape_range(result['qinput_int8'])}")
    print(f"conv           : {shape_range(result['conv_out_int8'])}")
    print(f"pool           : {shape_range(result['pool_out_int8'])}")
    print(f"flatten        : {result['flat_out_int8'].shape[0]}, {int(result['flat_out_int8'].min())} .. {int(result['flat_out_int8'].max())}")
    print(f"FC values      : {[int(v) for v in result['fc_out_int8']]}")
    print(f"FC pred        : {int(result['pred_from_fc'])}")
    print(f"FC packed128   : {int(result['fc_packed128']):032X}")
    print("Wrote:")
    for key, path in paths.items():
        try:
            display_path = path.relative_to(repo_root)
        except ValueError:
            display_path = path
        print(f"  {key:28s} {display_path}")


if __name__ == "__main__":
    main()
