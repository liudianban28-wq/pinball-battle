# -*- coding: utf-8 -*-
# 分析 002_arcane-missiles_fire 图集：
#   帧 24~41 里「左边火球拖尾」和「右边爆炸」到底怎么分界？
#   爆炸中心大约 (173, 59)，看以它为中心的圆外还有多少东西（= 别的物体的污染）
import subprocess, math

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"
W, H = 1440, 1044
FW, FH, COLS = 240, 116, 6

raw = subprocess.run([FF, "-v", "quiet", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
assert len(raw) == W * H * 4


def alpha(x, y):
    return raw[(y * W + x) * 4 + 3]


def frame_origin(f):
    return (f % COLS) * FW, (f // COLS) * FH


print("=" * 78)
print("帧 24~41：按 x 做列投影（每 10 列一格），找拖尾与爆炸的分界")
print("=" * 78)
for f in range(24, 42):
    ox, oy = frame_origin(f)
    cols = []
    for bx in range(0, FW, 10):
        n = 0
        for y in range(oy, oy + FH):
            for x in range(ox + bx, min(ox + bx + 10, ox + FW)):
                if alpha(x, y) > 8:
                    n += 1
        cols.append(n)
    bar = "".join(" .:-=+*#@"[min(8, c // 14)] for c in cols)
    print(f"帧{f:2d} |{bar}|  峰值={max(cols):4d}")
    if f == 24:
        print("      " + "".join(str((i * 10) // 100 % 10) for i in range(len(cols)))
              + "   ← 百位（x 坐标 /100）")

print()
print("=" * 78)
print("爆炸中心 (173, 59) 为中心，不同半径圆内 / 圆外的可见像素")
print("=" * 78)
CX, CY = 173.0, 59.0
for f in (24, 26, 28, 30, 32, 34, 36, 38, 40):
    ox, oy = frame_origin(f)
    inside = outside = 0
    far_out = []          # 圆外那些像素集中在哪
    for y in range(FH):
        for x in range(FW):
            if alpha(ox + x, oy + y) <= 8:
                continue
            d = math.hypot(x - CX, y - CY)
            if d <= 60:
                inside += 1
            else:
                outside += 1
                if d > 90:
                    far_out.append((x, y))
    desc = ""
    if far_out:
        xs = [p[0] for p in far_out]
        desc = f"  远处(x>90) {len(far_out)}px，x 范围 {min(xs)}~{max(xs)}"
    print(f"帧{f:2d}  圆内(r<=60)={inside:5d}   圆外={outside:5d}{desc}")

print()
print("=" * 78)
print("帧 24~41 在 x[118,228] y[4,114] 这个正方形里，是不是只剩爆炸")
print("=" * 78)
for f in range(24, 42):
    ox, oy = frame_origin(f)
    n = 0
    for y in range(4, 115):
        for x in range(118, 229):
            if alpha(ox + x, oy + y) > 8:
                n += 1
    total = 0
    for y in range(FH):
        for x in range(FW):
            if alpha(ox + x, oy + y) > 8:
                total += 1
    print(f"帧{f:2d}  方块内 {n:5d} / 整帧 {total:5d}   ({100.0*n/max(total,1):5.1f}%)")
