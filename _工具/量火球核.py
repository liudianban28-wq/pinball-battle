# 量火球贴图裁剪区的亮度分布 + 亮核重心，用来定弹头锚点
#   用法：python _工具/量火球核.py
# ⚠ 本机没有 PIL，走 ffmpeg 导 rawvideo + 手撸字节。
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout


def lum(x, y):
    i = (y * W + x) * 4
    a = DATA[i + 3]
    l = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
    return a, l


def dump(cx, cy, cw, ch, title):
    print("=== %s (%d,%d %dx%d) 逐行亮度分布 ===" % (title, cx, cy, cw, ch))
    print("   x:", "".join("%d" % (x % 10) for x in range(cx, cx + cw)))
    for y in range(cy, cy + ch):
        row = ""
        for x in range(cx, cx + cw):
            a, l = lum(x, y)
            if a < 24:
                row += "."
            elif l > 200:
                row += "#"
            elif l > 140:
                row += "+"
            elif l > 80:
                row += "-"
            else:
                row += ":"
        print("y%-4d %s" % (y - cy, row))
    print()


CUR = (1254, 366, 22, 27)
dump(1220, 350, 80, 60, "火球附近大范围")
dump(*CUR, "当前代码裁剪区")

# ── 亮核（实心区）的亮度加权重心 —— 这才是玩家眼里「火球在哪」
for athr, lthr, label in [(200, 170, "实心核心 a>200 l>170"), (120, 90, "亮核+光晕 a>120 l>90")]:
    sw = sx = sy = 0.0
    bx0, by0, bx1, by1 = 10**9, 10**9, -1, -1
    cnt = 0
    for y in range(CUR[1], CUR[1] + CUR[3]):
        for x in range(CUR[0], CUR[0] + CUR[2]):
            a, l = lum(x, y)
            if a > athr and l > lthr:
                w = l
                sw += w
                sx += x * w
                sy += y * w
                cnt += 1
                bx0 = min(bx0, x); by0 = min(by0, y)
                bx1 = max(bx1, x); by1 = max(by1, y)
    if cnt:
        cx = sx / sw
        cy = sy / sw
        print("%s：%d px  包围盒 x[%d,%d] y[%d,%d] (宽%d 高%d)" % (
            label, cnt, bx0, bx1, by0, by1, bx1 - bx0 + 1, by1 - by0 + 1))
        print("   亮度重心（绝对）= (%.2f, %.2f)  → 裁剪区内 (%.2f, %.2f)" % (
            cx, cy, cx - CUR[0], cy - CUR[1]))
print()

# ── 沿飞行方向（源图自带 MSL_TILT=-0.41 斜着）看亮核的纵向跨度
import math
TILT = -0.41
dirx, diry = math.cos(TILT), math.sin(TILT)
proj = []
for y in range(CUR[1], CUR[1] + CUR[3]):
    for x in range(CUR[0], CUR[0] + CUR[2]):
        a, l = lum(x, y)
        if a > 200 and l > 170:
            proj.append(((x - CUR[0]) * dirx + (y - CUR[1]) * diry,
                         (x - CUR[0]) * -diry + (y - CUR[1]) * dirx))
if proj:
    print("沿飞行方向(源图斜角)的跨度：%.1f ~ %.1f  = %.1f px" % (
        min(p[0] for p in proj), max(p[0] for p in proj),
        max(p[0] for p in proj) - min(p[0] for p in proj)))
    print("垂直方向跨度：%.1f ~ %.1f  = %.1f px" % (
        min(p[1] for p in proj), max(p[1] for p in proj),
        max(p[1] for p in proj) - min(p[1] for p in proj)))
