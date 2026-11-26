# -*- coding: utf-8 -*-
# 量 007_mana-burst_fire 每一帧：可见面积 / √面积 / 包围盒 / 白核质心
# 目的：定 ① 从第几帧开始播（要有明显白光，不能是个小点）
#       ② 爆炸锚点（白核质心）
#       ③ BOOM_SOLID（起始帧的 √面积，和火球同口径）
import subprocess, math

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\007_mana-burst_fire.png"
W, H = 1456, 1200
FW, FH, COLS = 208, 150, 7

raw = subprocess.run([FF, "-v", "quiet", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
assert len(raw) == W * H * 4, (len(raw), W * H * 4)

NF = len(__import__("json").load(open(
    r"D:\我的项目\弹球对战\特效\sheets\arcane\007_mana-burst.json",
    encoding="utf-8"))["frames"])
print(f"图集 {W}x{H}  单帧 {FW}x{FH}  {COLS}列  共 {NF} 帧")
print()
print("帧   可见px  √面积   包围盒        白核(>200) 白核质心     白核√面积")
print("-" * 78)

best_rows = []
for f in range(NF):
    ox, oy = (f % COLS) * FW, (f // COLS) * FH
    if oy + FH > H:
        break
    vis = 0
    vx0 = vy0 = 10 ** 9
    vx1 = vy1 = -1
    wn = 0
    wx = wy = 0
    for y in range(FH):
        for x in range(FW):
            i = ((oy + y) * W + ox + x) * 4
            if raw[i + 3] <= 8:
                continue
            vis += 1
            if x < vx0: vx0 = x
            if x > vx1: vx1 = x
            if y < vy0: vy0 = y
            if y > vy1: vy1 = y
            r, g, b = raw[i], raw[i + 1], raw[i + 2]
            if r > 200 and g > 200 and b > 200:
                wn += 1
                wx += x
                wy += y
    if vis == 0:
        print(f"{f:3d}  —空—")
        continue
    wc = f"({wx/wn:5.1f},{wy/wn:5.1f})" if wn else "     —      "
    print(f"{f:3d} {vis:7d} {math.sqrt(vis):7.1f}  "
          f"{vx1-vx0+1:3d}x{vy1-vy0+1:<4d}   {wn:6d}   {wc}  "
          f"{math.sqrt(wn):6.1f}")
    best_rows.append((f, vis, wn, wx / max(wn, 1), wy / max(wn, 1)))

print()
print("=" * 78)
print("挑起始帧：要「白核够亮够大」但又不是最大那帧")
print("=" * 78)
for f, vis, wn, lx, ly in best_rows:
    if wn > 300:
        print(f"  帧{f:3d}  白核 {wn:6d} px  (√{math.sqrt(wn):6.1f})  "
              f"质心 ({lx:5.1f},{ly:5.1f})   可见√{math.sqrt(vis):6.1f}")
