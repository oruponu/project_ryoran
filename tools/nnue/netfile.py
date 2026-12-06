"""NNUE net file format. Must match the C++ loader exactly."""

import struct
from dataclasses import dataclass

import numpy as np

from features import FEATURE_COUNT

MAGIC = b"RYNN"
VERSION = 1
FT_SIZE = 256
L1_SIZE = 32
L2_SIZE = 32
MAX_ACTIVE_FEATURES = 157
ACC_LIMIT = 32767
BIAS_LIMIT = 2**30
HEADER_SIZE = 32
FILE_SIZE = 1218372


@dataclass
class Net:
    ft_bias: np.ndarray
    ft_weight: np.ndarray
    b1: np.ndarray
    w1: np.ndarray
    b2: np.ndarray
    w2: np.ndarray
    b3: np.ndarray
    w3: np.ndarray
    out_num: int
    out_den: int


_LAYOUT = (
    ("ft_bias", "<i2", (FT_SIZE,)),
    ("ft_weight", "<i2", (FEATURE_COUNT, FT_SIZE)),
    ("b1", "<i4", (L1_SIZE,)),
    ("w1", "i1", (L1_SIZE, 2 * FT_SIZE)),
    ("b2", "<i4", (L2_SIZE,)),
    ("w2", "i1", (L2_SIZE, L1_SIZE)),
    ("b3", "<i4", (1,)),
    ("w3", "i1", (L2_SIZE,)),
)


def write_net(path, net: Net) -> None:
    parts = [
        struct.pack(
            "<4s5Iii",
            MAGIC, VERSION, FEATURE_COUNT, FT_SIZE, L1_SIZE, L2_SIZE, net.out_num, net.out_den,
        )  # fmt: skip
    ]
    for name, dtype, shape in _LAYOUT:
        array = getattr(net, name)
        if array.shape != shape:
            raise ValueError(f"{name}: shape {array.shape}, expected {shape}")
        parts.append(np.ascontiguousarray(array).astype(dtype, copy=False).tobytes())
    data = b"".join(parts)
    assert len(data) == FILE_SIZE
    with open(path, "wb") as f:
        f.write(data)


def check_bounds(net: Net) -> None:
    """Loadable-net bounds: accumulator and int32 layers cannot overflow."""
    magnitude = np.abs(net.ft_weight.astype(np.int64))
    top = np.sort(magnitude, axis=0)[-MAX_ACTIVE_FEATURES:].sum(axis=0)
    worst = np.abs(net.ft_bias.astype(np.int64)) + top
    if int(worst.max()) > ACC_LIMIT:
        raise ValueError("accumulator bound exceeded")
    for name in ("b1", "b2", "b3"):
        if int(np.abs(getattr(net, name).astype(np.int64)).max()) > BIAS_LIMIT:
            raise ValueError(f"{name} out of range")


def read_net(path) -> Net:
    with open(path, "rb") as f:
        data = f.read()
    if len(data) != FILE_SIZE:
        raise ValueError(f"file size {len(data)}, expected {FILE_SIZE}")
    magic, version, feature_count, ft_size, l1_size, l2_size, out_num, out_den = struct.unpack_from(
        "<4s5Iii", data
    )
    if magic != MAGIC:
        raise ValueError("bad magic")
    if (version, feature_count, ft_size, l1_size, l2_size) != (
        VERSION, FEATURE_COUNT, FT_SIZE, L1_SIZE, L2_SIZE,
    ):  # fmt: skip
        raise ValueError("unsupported header")
    if out_den <= 0:
        raise ValueError("out_den must be positive")
    arrays = {}
    offset = HEADER_SIZE
    for name, dtype, shape in _LAYOUT:
        count = int(np.prod(shape))
        array = np.frombuffer(data, dtype=dtype, count=count, offset=offset)
        arrays[name] = array.reshape(shape).astype(array.dtype.newbyteorder("="))
        offset += array.nbytes
    net = Net(out_num=out_num, out_den=out_den, **arrays)
    check_bounds(net)
    return net


def random_net(seed: int) -> Net:
    # Ranges keep the intermediate values mostly inside (0, 127) and the cp of both signs.
    # Worst-case accumulator: 64 + 157 * 16 = 2576, well within the loadable-net bounds.
    rng = np.random.default_rng(seed)

    def uniform(low, high, shape, dtype):
        return rng.integers(low, high + 1, size=shape, dtype=np.int64).astype(dtype)

    return Net(
        ft_bias=uniform(-64, 64, (FT_SIZE,), np.int16),
        ft_weight=uniform(-16, 16, (FEATURE_COUNT, FT_SIZE), np.int16),
        b1=uniform(-(2**9), 2**9, (L1_SIZE,), np.int32),
        w1=uniform(-4, 4, (L1_SIZE, 2 * FT_SIZE), np.int8),
        b2=uniform(-(2**9), 2**9, (L2_SIZE,), np.int32),
        w2=uniform(-16, 16, (L2_SIZE, L1_SIZE), np.int8),
        b3=uniform(-(2**8), 2**8, (1,), np.int32),
        w3=uniform(-127, 127, (L2_SIZE,), np.int8),
        out_num=1,
        out_den=16,
    )
