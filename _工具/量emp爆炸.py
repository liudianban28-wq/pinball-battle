import subprocess, struct, sys

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\scifi\140_emp-blast.png"
FW, FH, COLS = 152, 116, 9
FRAMES = 97

# 整张 sheet → rawvideo rgba
raw = subprocess.run([FF, "-y", "-v", "error", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
W, H = 1368, 1276
assert len(raw) == W * H * 4, (len(raw), W * H * 4)


def frame_px(i):
    """返回第 i 帧的 alpha 索引集合的统计"""
    fx = (i % COLS) * FW
    fy = (i // COLS) * FH
    xs = []
    ys = []
    for y in range(FH):
        base = ((fy + y) * W + fx) * 4
        row = raw[base: base + FW * 4]
        for x in range(FW):
            if row[x * 4 + 3] > 8:
                xs.append(x)
                ys.append(y)
    if not xs:
        return None
    return {
        "x0": min(xs), "x1": max(xs),
        "y0": min(ys), "y1": max(ys),
        "cx": (min(xs) + max(xs)) / 2.0,
        "n": len(xs),
    }


print("帧    x0~x1    y0~y1    宽  高  中心x  像素数")
peak = None
for i in range(FRAMES):
    s = frame_px(i)
    if s is None:
        print("%3d   空" % i)
        continue
    w = s["x1"] - s["x0"] + 1
    h = s["y1"] - s["y0"] + 1
    if i % 6 == 0 or i < 12:
        print("{:3d}  {:3d}~{:3d}  {:3d}~{:3d}  {:3d} {:3d}  {:6.1f}  {:5d}".format(
            i, s["x0"], s["x1"], s["y0"], s["y1"], w, h, s["cx"], s["n"]))
    if peak is None or s["n"] > peak[1]["n"]:
        peak = (i, s)

print()
print("最满的一帧 = {}".format(peak[0]))
p = peak[1]
print("  包围盒 x {}~{}  y {}~{}  宽 {} 高 {} 中心x {:.1f}".format(
    p["x0"], p["x1"], p["y0"], p["y1"], p["x1"] - p["x0"] + 1,
    p["y1"] - p["y0"] + 1, p["cx"]))
print("  相对帧中心(76,116)的偏移: dx={:.1f}  dy(底边)={}".format(
    p["cx"] - FW / 2.0, p["y1"] - FH))
