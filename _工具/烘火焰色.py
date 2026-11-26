import struct, subprocess, colorsys

BASE = r"D:\我的项目\弹球对战\特效\sheets\arcane"
SRC = BASE + r"\002_arcane-missiles.png"
DST = BASE + r"\002_arcane-missiles_fire.png"
FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"

with open(SRC, "rb") as f:
    d = f.read(33)
W, H = struct.unpack(">II", d[16:24])
raw = bytearray(subprocess.run([FF, "-v", "error", "-i", SRC, "-f", "rawvideo",
                                "-pix_fmt", "rgba", "-"], capture_output=True).stdout)
print("size", W, H, len(raw))

# ── 1. 量单颗飞镖：第 23 帧（x=1200, y=348）左侧那颗
FX, FY = 1200, 348
rx0, ry0, rx1, ry1 = 36, 14, 84, 54
best = (-1, 0, 0)
for y in range(ry0, ry1):
    for x in range(rx0, rx1):
        i = ((FY + y) * W + FX + x) * 4
        if raw[i + 3] < 200:
            continue
        s = raw[i] + raw[i + 1] + raw[i + 2]
        if s > best[0]:
            best = (s, x, y)
print("弹头最亮点（帧内坐标）:", best[1], best[2], "亮度", best[0])
print("弹头绝对坐标:", FX + best[1], FY + best[2])

# 弹头附近 alpha 加权重心（半径 10）
sx = sy = sm = 0.0
for y in range(best[2] - 10, best[2] + 11):
    for x in range(best[1] - 10, best[1] + 11):
        i = ((FY + y) * W + FX + x) * 4
        a = raw[i + 3]
        sx += x * a; sy += y * a; sm += a
print("弹头重心（帧内）:", round(sx / sm, 1), round(sy / sm, 1))

# 拖尾方向：该区域 alpha>60 的整体重心 vs 弹头重心
tx = ty = tm = 0.0
for y in range(ry0, ry1):
    for x in range(rx0, rx1):
        i = ((FY + y) * W + FX + x) * 4
        a = raw[i + 3]
        if a <= 60:
            continue
        tx += x * a; ty += y * a; tm += a
import math
cx, cy = tx / tm, ty / tm
hx, hy = sx / sm, sy / sm
print("整体重心（帧内）:", round(cx, 1), round(cy, 1))
print("拖尾→弹头 方向角（度，屏幕坐标 y 向下）:",
      round(math.degrees(math.atan2(hy - cy, hx - cx)), 1))

# ── 2. 色相旋转：紫(≈275°) → 火焰橙(≈25°)
SHIFT = 110.0 / 360.0
out = bytearray(len(raw))
for i in range(0, len(raw), 4):
    r, g, b, a = raw[i], raw[i + 1], raw[i + 2], raw[i + 3]
    if a == 0:
        continue
    hh, ss, vv = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
    if ss < 0.02:
        out[i:i + 4] = bytes((r, g, b, a))
        continue
    hh = (hh + SHIFT) % 1.0
    # 低饱和的那些「灰紫柔光」也要染暖，否则留在画面上像一块脏灰
    t = max(0.0, 0.35 - ss) / 0.35
    ss = min(1.0, ss * (1.18 + 2.20 * t))
    vv = min(1.0, vv * (1.06 + 0.10 * t))
    rr, gg, bb = colorsys.hsv_to_rgb(hh, ss, vv)
    out[i:i + 4] = bytes((int(rr * 255 + .5), int(gg * 255 + .5), int(bb * 255 + .5), a))

p = subprocess.run([FF, "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgba",
                    "-s", f"{W}x{H}", "-i", "-", "-y", DST],
                   input=bytes(out), capture_output=True)
print("recolor rc", p.returncode, p.stderr.decode()[:300])
