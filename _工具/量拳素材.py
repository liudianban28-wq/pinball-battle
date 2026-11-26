"""逐帧量刺拳四招的可见范围，用来定 MOVES 里的 reach / half / impact。

用法：python _工具/量拳素材.py

每帧输出：可见像素数、包围盒、**离锚点最远的可见像素**（= 这一帧的伸展）。
最后给出：面积峰值帧（impact 就取它）、伸展最远的帧。

⚠ reach 的口径 = **面积峰值那一帧**的伸展，不是「全程最远」。全程最远基本都出现在
  快消失的收尾帧（突刺 f10 只剩 400px 还伸到 141），拿它当判定会有「隔空打人」的观感。
⚠ half = atan(峰值帧的半宽 / 峰值帧的伸展)，全向招直接给 180°。
⚠ 读像素走 ffmpeg rawvideo（本机没有 PIL）。
"""
import os
import subprocess

FF = r"C:/Users/liudianban/AppData/Roaming/bilibili/ffmpeg/ffmpeg.exe"
ROOT = r"D:/我的项目/弹球对战"

# 名称, 相对路径, 单帧宽, 单帧高, 列数, 帧数, 锚点x, 锚点y
SHEETS = [
    ("100_thrust", "特效/sheets/melee/100_thrust.png", 196, 76, 4, 24, 30.0, 41.0),
    ("101_uppercut", "特效/sheets/melee/101_uppercut.png", 132, 128, 6, 27, 62.0, 108.0),
    ("098_spin-slash", "特效/sheets/melee/098_spin-slash.png", 208, 104, 4, 25, 104.0, 62.0),
    ("092_dagger-flurry", "特效/sheets/melee/092_dagger-flurry.png", 148, 104, 5, 30, 32.0, 63.0),
]


def dump(rel, w, h):
    out = os.path.join(ROOT, "_工具", "_m.raw")
    subprocess.run([FF, "-hide_banner", "-loglevel", "error", "-i", os.path.join(ROOT, rel),
                    "-f", "rawvideo", "-pix_fmt", "rgba", "-y", out], check=True)
    data = open(out, "rb").read()
    os.remove(out)
    return data, w, h


for name, rel, FW, FH, COLS, NFR, AX, AY in SHEETS:
    rows = (NFR + COLS - 1) // COLS
    data, W, H = dump(rel, FW * COLS, FH * rows)
    print("=" * 72)
    print(f"{name}  frame={FW}x{FH} cols={COLS} anchor=({AX},{AY})")

    best_px, best_fi = -1, -1
    far, far_fi = 0.0, -1
    peak_bbox = None
    for fi in range(NFR):
        col, row = fi % COLS, fi // COLS
        x0, y0 = col * FW, row * FH
        if y0 + FH > H:
            break
        n = 0
        minx, maxx, miny, maxy = 9999, -1, 9999, -1
        for y in range(y0, y0 + FH):
            base = (y * W + x0) * 4
            for x in range(x0, x0 + FW):
                if data[base + (x - x0) * 4 + 3] > 8:
                    n += 1
                    if x < minx: minx = x
                    if x > maxx: maxx = x
                    if y < miny: miny = y
                    if y > maxy: maxy = y
        if n == 0:
            print(f"  f{fi:02d}  空")
            continue
        bx = (minx - x0, maxx - x0, miny - y0, maxy - y0)
        ext = max(abs(bx[0] - AX), abs(bx[1] - AX), abs(bx[2] - AY), abs(bx[3] - AY))
        print(f"  f{fi:02d}  {n:5d}px  bbox x{bx[0]}..{bx[1]} y{bx[2]}..{bx[3]}  离锚点最远 {ext:.0f}")
        if n > best_px:
            best_px, best_fi, peak_bbox = n, fi, (bx, ext)
        if ext > far:
            far, far_fi = ext, fi

    bx, ext = peak_bbox
    # 半宽 = 垂直于招式朝向的那一边
    import math
    half_w = max(abs(bx[2] - AY), abs(bx[3] - AY)) if name != "101_uppercut" else max(abs(bx[0] - AX), abs(bx[1] - AX))
    half = math.degrees(math.atan2(half_w, max(ext, 0.001)))
    print(f"  → 面积峰值 f{best_fi} ({best_px}px)：reach={ext:.0f}  half≈{half:.0f}°"
          f"  (半宽 {half_w:.0f} / 伸展 {ext:.0f})")
    print(f"  → 伸展最远 f{far_fi} ({far:.0f}px) —— ⚠ 不要拿它当 reach")
