# 量爆炸帧 24 的「最亮点」在帧内的位置 —— 这才是玩家眼睛盯着的地方
#   ⚠ 亮度加权质心会被左上方那一大团拉偏，不能拿它当锚点。
#   用法：python _工具/量爆炸帧24.py
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
FW, FH = 240, 116
COLS = 6
DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout


def frame(fi):
    cx = (fi % COLS) * FW
    cy = (fi // COLS) * FH
    px = []
    for y in range(FH):
        for x in range(FW):
            i = ((cy + y) * W + (cx + x)) * 4
            a = DATA[i + 3]
            lum = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
            if a >= 160:
                px.append((x, y, lum, a))
    return px


def report(fi):
    px = frame(fi)
    peak = max(px, key=lambda p: p[2])
    top = sorted(px, key=lambda p: -p[2])[:30]
    tx = sum(p[0] for p in top) / 30.0
    ty = sum(p[1] for p in top) / 30.0
    # 最大亮度连通块（亮度 > 200）
    hot = set((p[0], p[1]) for p in px if p[2] > 200)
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
    cx = sum(p[0] * lumof[p] for p in best) / sum(lumof[p] for p in best)
    cy = sum(p[1] * lumof[p] for p in best) / sum(lumof[p] for p in best)
    print("帧 %02d  最亮像素 (%.0f, %.0f)  lum=%d" % (fi, peak[0], peak[1], peak[2]))
    print("        top30 质心 (%.1f, %.1f)" % (tx, ty))
    print("        最亮连通块 %d px 质心 (%.1f, %.1f)  包围盒 x[%d,%d] y[%d,%d]" % (
        len(best), cx, cy,
        min(p[0] for p in best), max(p[0] for p in best),
        min(p[1] for p in best), max(p[1] for p in best)))


for fi in [24, 25, 26, 28, 30, 33, 38]:
    report(fi)
    print()
