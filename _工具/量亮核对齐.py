# 对比「火球亮核」与「爆炸帧24亮核」的真实尺寸，算出让两者一样大所需的起始缩放
#   用法：python _工具/量亮核对齐.py
#   ⚠ 口径必须一致：拿「整团实心框」比「亮核」就是错的（这是上一版 3 倍误差的来源）。
import math
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout


def lum(x, y):
    i = (y * W + x) * 4
    return (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000, DATA[i + 3]


def blob(cx, cy, cw, ch, lthr, athr=160, tag=""):
    """区域里最大的「亮核连通块」，返回面积/包围盒/亮度质心"""
    px = {}
    for y in range(ch):
        for x in range(cw):
            l, a = lum(cx + x, cy + y)
            if a >= athr and l > lthr:
                px[(x, y)] = l
    seen = set()
    best = None
    for k in px:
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
                    if k2 in px and k2 not in seen:
                        seen.add(k2)
                        stack.append(k2)
        if best is None or len(comp) > len(best):
            best = comp
    if not best:
        return None
    sw = sum(px[p] for p in best)
    gx = sum(p[0] * px[p] for p in best) / sw
    gy = sum(p[1] * px[p] for p in best) / sw
    x0 = min(p[0] for p in best); x1 = max(p[0] for p in best)
    y0 = min(p[1] for p in best); y1 = max(p[1] for p in best)
    # 主成分方向（长轴）上投影跨度 —— 不靠包围盒猜
    sxx = sum((p[0] - gx) ** 2 for p in best) / len(best)
    syy = sum((p[1] - gy) ** 2 for p in best) / len(best)
    sxy = sum((p[0] - gx) * (p[1] - gy) for p in best) / len(best)
    ang = 0.5 * math.atan2(2 * sxy, sxx - syy)
    dx, dy = math.cos(ang), math.sin(ang)
    pr = [p[0] * dx + p[1] * dy for p in best]
    pp = [-p[0] * dy + p[1] * dx for p in best]
    long_ax = max(pr) - min(pr)
    short_ax = max(pp) - min(pp)
    print("%s 面积 %d px   包围盒 %dx%d   亮度质心 (%.1f,%.1f)" % (
        tag, len(best), x1 - x0 + 1, y1 - y0 + 1, gx, gy))
    print("        长轴 %.1f（角度 %.1f°）  短轴 %.1f   等效直径 %.1f（按面积）" % (
        long_ax, math.degrees(ang), short_ax, 2 * math.sqrt(len(best) / math.pi)))
    return {"area": len(best), "long": long_ax, "short": short_ax,
            "d": 2 * math.sqrt(len(best) / math.pi), "ang": math.degrees(ang)}


print("=== 火球亮核（裁剪区 1254,366 22x27）===")
m = blob(1254, 366, 22, 27, 170, tag="  火球")
print()
print("=== 爆炸帧 24 亮核 ===")
b = blob(0, 4 * 116, 240, 116, 200, tag="  爆炸24")
print()
print("=== 爆炸帧 24 「整团实心框」（⚠ 上一版拿这个当分母，所以错了）===")
x0, x1, y0, y1 = 240, -1, 116, -1
for y in range(116):
    for x in range(240):
        l, a = lum(x, 4 * 116 + y)
        if a >= 160 and l > 170:
            x0 = min(x0, x); x1 = max(x1, x)
            y0 = min(y0, y); y1 = max(y1, y)
print("  包围盒 %dx%d  （亮核只占其中的 %d/%d = %.0f%%）" % (
    x1 - x0 + 1, y1 - y0 + 1, b["area"], (x1 - x0 + 1) * (y1 - y0 + 1),
    100.0 * b["area"] / ((x1 - x0 + 1) * (y1 - y0 + 1))))
print()

SP = 1.5   # MSL_SCALE
MS = 3.0   # 用户存档里的 missile_size
print("=== 用户 missile_size=%.1f 时各口径算出来的起始缩放 ===" % MS)
for name, num, den in (
    ("长轴对长轴  %.1f / %.1f" % (m["long"], b["long"]), m["long"], b["long"]),
    ("短轴对短轴  %.1f / %.1f" % (m["short"], b["short"]), m["short"], b["short"]),
    ("等效直径    %.1f / %.1f" % (m["d"], b["d"]), m["d"], b["d"]),
    ("旧算法     18.0 / 148.0", 18.0, 148.0),
):
    s0 = num / den * SP * MS
    print("  %-26s → 起始缩放 %.3f   爆炸整帧宽 %.0f 世界像素   亮核长轴 %.0f" % (
        name, s0, 240 * s0, b["long"] * s0))
print()
print("火球那边：亮核长轴 %.1f × %.1f × %.1f = %.1f 世界像素，整张裁剪 %.0f 宽" % (
    m["long"], SP, MS, m["long"] * SP * MS, 22 * SP * MS))
