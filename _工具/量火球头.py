# 量火球裁剪区的「最亮连通块」—— 弹头锚点要用它，不能用亮度质心
#   ⚠ 同样的坑：亮度质心会被周围的光晕拉偏。
# 用法：python _工具/量火球头.py
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout

CX, CY, CW, CH = 1254, 366, 22, 27
px = []
for y in range(CH):
    for x in range(CW):
        i = ((CY + y) * W + (CX + x)) * 4
        a = DATA[i + 3]
        lum = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
        if a >= 120:
            px.append((x, y, lum, a))

print("=== 火球裁剪区 (%d,%d %dx%d) ===" % (CX, CY, CW, CH))
peak = max(px, key=lambda p: p[2])
print("  最亮像素（区内坐标） = (%.0f, %.0f) lum=%d" % (peak[0], peak[1], peak[2]))

for thr in (170, 200, 220):
    hot = set((p[0], p[1]) for p in px if p[2] > thr)
    lumof = {(p[0], p[1]): p[2] for p in px}
    seen = set()
    best = None
    for k in hot:
        if k in seen:
            continue
        stack = [k]
        seen.add(k)
        comp = []
        while stack:
            a0, b0 = stack.pop()
            comp.append((a0, b0))
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    k2 = (a0 + dx, b0 + dy)
                    if k2 in hot and k2 not in seen:
                        seen.add(k2)
                        stack.append(k2)
        if best is None or len(comp) > len(best):
            best = comp
    if not best:
        continue
    cw = sum(lumof[p] for p in best)
    cx = sum(p[0] * lumof[p] for p in best) / cw
    cy = sum(p[1] * lumof[p] for p in best) / cw
    print("  lum>%d 最大连通块 %d px  质心 (%.2f, %.2f)  包围盒 x[%d,%d] y[%d,%d]" % (
        thr, len(best), cx, cy,
        min(p[0] for p in best), max(p[0] for p in best),
        min(p[1] for p in best), max(p[1] for p in best)))
    # 沿飞行方向（源图斜角）的跨度
    import math
    TILT = -0.41
    dx, dy = math.cos(TILT), math.sin(TILT)
    pr = [(p[0] * dx + p[1] * dy, -p[0] * dy + p[1] * dx) for p in best]
    print("       沿飞行方向跨度 %.1f px，垂直方向 %.1f px" % (
        max(q[0] for q in pr) - min(q[0] for q in pr),
        max(q[1] for q in pr) - min(q[1] for q in pr)))
