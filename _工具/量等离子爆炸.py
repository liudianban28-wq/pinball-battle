# -*- coding: utf-8 -*-
"""量 034_plasma-explosion 的逐帧包围盒 / 质心，确定锚点和可播帧数。"""

import subprocess, struct

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\explosions\034_plasma-explosion.png"
FW, FH, COLS = 224, 200, 7
FRAMES = 52

with open(PNG, "rb") as f:
    head = f.read(33)
W, H = struct.unpack(">II", head[16:24])
raw = subprocess.run([FF, "-v", "error", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
assert len(raw) == W * H * 4, (len(raw), W * H * 4)
print("sheet {}x{}".format(W, H))

print("帧   x0~x1    y0~y1    宽  高   质心x   质心y  过阈值像素")
for i in range(FRAMES):
    fx = (i % COLS) * FW
    fy = (i // COLS) * FH
    x0 = x1 = y0 = y1 = -1
    sx = sy = sm = 0
    n = 0
    for y in range(FH):
        base = ((fy + y) * W + fx) * 4
        for x in range(FW):
            a = raw[base + x * 4 + 3]
            if a <= 8:
                continue
            n += 1
            sx += x * a
            sy += y * a
            sm += a
            if x0 < 0 or x < x0:
                x0 = x
            if x > x1:
                x1 = x
            if y0 < 0 or y < y0:
                y0 = y
            if y > y1:
                y1 = y
    if n == 0:
        print("{:3d}  空".format(i))
        continue
    if i % 2 == 0:
        print("{:3d}  {:3d}~{:3d}  {:3d}~{:3d}  {:3d} {:3d}  {:6.1f}  {:6.1f}  {:6d}".format(
            i, x0, x1, y0, y1, x1 - x0 + 1, y1 - y0 + 1, sx / sm, sy / sm, n))
