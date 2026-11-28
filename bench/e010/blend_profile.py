#!/usr/bin/env python3
"""E010 revision: blend stock and trace counts. usage: blend_profile.py ALPHA OUT"""
import struct, sys
from pathlib import Path

A = Path("/home/trav/p100-research/artifacts/E010")
STOCK = Path("/home/trav/p100-research/b001-control/engine/data/expert-routes.bin")
alpha = float(sys.argv[1])
out = Path(sys.argv[2])
stock = struct.unpack("<%dI" % (STOCK.stat().st_size // 4), STOCK.read_bytes())
train = struct.unpack("<%dI" % ((A / "train/route-counts.bin").stat().st_size // 4),
                      (A / "train/route-counts.bin").read_bytes())
if len(stock) != len(train):
    sys.exit("size mismatch")
mix = [int(round((1.0 - alpha) * s + alpha * t)) for s, t in zip(stock, train)]
out.write_bytes(struct.pack("<%dI" % len(mix), *mix))
print(f"wrote {out} ({out.stat().st_size} bytes, alpha={alpha})")
