#!/usr/bin/env python3
"""cafe-tables-r1: the café GUESTS' pair table `cafetable_pair`: the ends table narrowed so the two guests, who can stand only 0.85 from its middle (the back-right stands are held by the wall and the sofa),
are no longer half inside it. Same mesh, vertex colours and AO as food_cafetable_3.bin (the Blender export); every vertex with |x| >= 0.75 (legs, end rims, handles) moves D = 0.75 toward the middle,
so they keep their size and the table is 0.5 wide (half width 0.25, was 0.55 for the ends table).

usage: make_pair.py <food_cafetable_3.bin> <out_dir>      then:  convert_food_art.py <out_dir> BobV1/Dining/Resources cafetable_pair
"""
import struct, sys, os, json
B, D = 0.75, 0.75
def warp(x):
    s, a = (1 if x >= 0 else -1), abs(x)
    return x if a < B else s * (a - D)
src, out = sys.argv[1], sys.argv[2]
d = open(src, "rb").read()
nv, ni = struct.unpack("<II", d[:8])
V = [struct.unpack("<10f", d[8 + k * 40: 48 + k * 40]) for k in range(nv)]
I = struct.unpack("<%dH" % ni, d[8 + nv * 40:])
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "cafetable_pair.obj"), "w") as f:
    for v in V: f.write("v %.6f %.6f %.6f %.6f %.6f %.6f %.6f\n" % (warp(v[0]), v[1], v[2], v[6], v[7], v[8], v[9]))
    for v in V: f.write("vn %.6f %.6f %.6f\n" % v[3:6])
    for k in range(0, ni, 3): f.write("f %d//%d %d//%d %d//%d\n" % (I[k]+1, I[k]+1, I[k+1]+1, I[k+1]+1, I[k+2]+1, I[k+2]+1))
json.dump({"id": "cafetable_pair", "grip_point": None, "note": "cafetable_3 narrowed to half width 0.25"}, open(os.path.join(out, "cafetable_pair.json"), "w"))
print("ok", nv, "verts")
