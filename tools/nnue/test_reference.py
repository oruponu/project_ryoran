import struct
import tempfile
import unittest
from pathlib import Path

import numpy as np

from netfile import random_net, read_net, write_net

FIELDS = ("ft_bias", "ft_weight", "b1", "w1", "b2", "w2", "b3", "w3")


def zero_net(b3=0, out_num=1, out_den=1):
    net = random_net(1)
    for name in FIELDS:
        getattr(net, name)[...] = 0
    net.b3[0] = b3
    net.out_num = out_num
    net.out_den = out_den
    return net


class ReferenceTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.path = Path(self._tmp.name) / "net.bin"

    def test_roundtrip(self):
        net = random_net(1)
        write_net(self.path, net)
        self.assertEqual(self.path.stat().st_size, 1218372)
        loaded = read_net(self.path)
        for name in FIELDS:
            a, b = getattr(net, name), getattr(loaded, name)
            self.assertEqual(a.dtype, b.dtype, name)
            self.assertEqual(a.shape, b.shape, name)
            self.assertTrue(np.array_equal(a, b), name)
        self.assertEqual((loaded.out_num, loaded.out_den), (1, 16))

    def test_shapes_and_dtypes(self):
        net = random_net(2)
        self.assertEqual(net.ft_bias.shape, (256,))
        self.assertEqual(net.ft_weight.shape, (2344, 256))
        self.assertEqual(net.w1.shape, (32, 512))
        self.assertEqual(net.w2.shape, (32, 32))
        self.assertEqual(net.w3.shape, (32,))
        self.assertEqual(net.b3.shape, (1,))
        self.assertEqual(net.ft_weight.dtype, np.int16)
        self.assertEqual(net.w1.dtype, np.int8)
        self.assertEqual(net.b1.dtype, np.int32)

    def test_rejects_bad_files(self):
        write_net(self.path, random_net(1))
        good = self.path.read_bytes()

        def expect_rejected(data, label):
            self.path.write_bytes(data)
            with self.assertRaises(ValueError, msg=label):
                read_net(self.path)

        expect_rejected(b"XXXX" + good[4:], "magic")
        expect_rejected(good[:4] + struct.pack("<I", 2) + good[8:], "version")
        expect_rejected(good[:8] + struct.pack("<I", 2344 + 1) + good[12:], "feature_count")
        expect_rejected(good[:12] + struct.pack("<I", 128) + good[16:], "ft_size")
        expect_rejected(good[:20] + struct.pack("<I", 16) + good[24:], "l2_size")
        expect_rejected(good[:24] + struct.pack("<ii", 1, 0) + good[32:], "out_den 0")
        expect_rejected(good[:-1], "short")
        expect_rejected(good + b"\0", "long")
        expect_rejected(b"", "empty")

        net = random_net(1)
        net.ft_weight[:, 0] = 32767
        net.ft_bias[0] = 0
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)

        net = random_net(1)
        net.b1[0] = 2**30 + 1
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)

    def test_accepts_boundary_bounds(self):
        net = zero_net()
        net.ft_weight[:157, 0] = 200
        net.ft_bias[0] = 32767 - 157 * 200
        net.b1[0] = 2**30
        net.b2[0] = -(2**30)
        write_net(self.path, net)
        read_net(self.path)
        net.ft_bias[0] += 1
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)


if __name__ == "__main__":
    unittest.main()
