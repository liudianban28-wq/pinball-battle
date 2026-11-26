# -*- coding: utf-8 -*-
# 量「整体可见尺寸」：alpha 非透明的面积 + 包围盒 + 等效直径
# 目的：火球和爆炸要用【同一个口径】比较，白核口径和整团口径会差 4 倍。
import subprocess, sys, math

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"
W, H = 1440, 1044

raw = subprocess.run([FF, "-v", "quiet", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
assert len(raw) == W * H * 4, (len(raw), W * H * 4)


def px(x, y):
    o = (y * W + x) * 4
    return raw[o], raw[o + 1], raw[o + 2], raw[o + 3]


def scan(x0, y0, w, h, a_thr=8, name=""):
    """在给定矩形里统计 alpha>a_thr 的像素：数量、包围盒、质心、PCA、亮度质心"""
    xs, ys, lums = [], [], []
    n = 0
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            r, g, b, a = px(x, y)
            if a <= a_thr:
                continue
            n += 1
            xs.append(x - x0)
            ys.append(y - y0)
            lums.append(0.299 * r + 0.587 * g + 0.114 * b)

    if n == 0:
        print(f"  {name}: 空")
        return None

    bx0, bx1, by0, by1 = min(xs), max(xs), min(ys), max(ys)
    cx, cy = sum(xs) / n, sum(ys) / n
    # 亮度质心
    ls = sum(lums)
    lx = sum(x * l for x, l in zip(xs, lums)) / ls if ls > 0 else 0
    ly = sum(y * l for y, l in zip(ys, lums)) / ls if ls > 0 else 0
    # PCA
    sxx = sum((x - cx) ** 2 for x in xs) / n
    syy = sum((y - cy) ** 2 for y in ys) / n
    sxy = sum((xs[i] - cx) * (ys[i] - cy) for i in range(n)) / n
    tr, det = sxx + syy, sxx * syy - sxy * sxy
    d = math.sqrt(max(tr * tr / 4 - det, 0))
    l1 = tr / 2 + d
    long_ax = 4 * math.sqrt(max(l1, 0))      # 均匀分布下 4σ ≈ 长轴跨度
    eq_d = 2 * math.sqrt(n / math.pi)         # 等效直径（同面积圆）

    print(f"  {name}")
    print(f"    可见像素 = {n}")
    print(f"    包围盒   = {bx1-bx0+1} x {by1-by0+1}   (x {bx0}~{bx1}, y {by0}~{by1})")
    print(f"    面积中心 = ({cx:.1f}, {cy:.1f})   亮度质心 = ({lx:.1f}, {ly:.1f})")
    print(f"    PCA 长轴 = {long_ax:.1f}px    等效直径 = {eq_d:.1f}px")
    print(f"    √面积    = {math.sqrt(n):.1f}")
    return {"n": n, "w": bx1-bx0+1, "h": by1-by0+1,
            "eq_d": eq_d, "long": long_ax, "sqrtA": math.sqrt(n)}


print("=" * 60)
print("图集 1440x1044  单帧 240x116  6列9行")
print("=" * 60)

print("\n[火球] 裁剪区 (1254,366) 22x27 —— 渲染时 sc = 1.5 * missile_size")
m = scan(1254, 366, 22, 27, name="火球裁剪区（alpha>8）")

print("\n[火球] 同上，但把范围放大到 40x40 看有没有拖尾伸出裁剪区")
scan(1245, 357, 40, 40, name="火球 40x40 大范围")

print("\n[爆炸] 帧 24 → col=0 row=4 → (0,464) 240x116")
b24 = scan(0, 464, 240, 116, name="爆炸帧24 整帧")

print("\n[爆炸] 帧 25/26/27/28 对照（看涨开速度）")
for f in (25, 26, 27, 28, 30, 33, 38):
    col, row = f % 6, f // 6
    scan(col * 240, row * 116, 240, 116, name=f"爆炸帧{f}")

print("\n" + "=" * 60)
print("结论：同口径比")
print("=" * 60)
if m and b24:
    MSL_SCALE = 1.5
    MIS = 3.0
    print(f"  火球 渲染后（missile_size={MIS}, scale={MSL_SCALE}）:")
    k = MSL_SCALE * MIS
    print(f"    可见像素 √面积 = {m['sqrtA']*k:.1f}")
    print(f"    等效直径       = {m['eq_d']*k:.1f}")
    print(f"    长轴           = {m['long']*k:.1f}")
    print(f"    包围盒         = {m['w']*k:.0f} x {m['h']*k:.0f}")
    print(f"  爆炸帧24（缩放 s 时）:")
    print(f"    要 √面积 相等 → s = {m['sqrtA']*k/b24['sqrtA']:.4f}")
    print(f"    要等效直径相等 → s = {m['eq_d']*k/b24['eq_d']:.4f}")
    print(f"    要长轴相等     → s = {m['long']*k/b24['long']:.4f}")
    print(f"    要包围盒宽相等 → s = {m['w']*k/b24['w']:.4f}")
