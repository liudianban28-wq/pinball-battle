import subprocess, math

FF = r"C:/Users/liudianban/AppData/Roaming/bilibili/ffmpeg/ffmpeg.exe"


def load(path):
    info = subprocess.run([FF, "-hide_banner", "-i", path],
                          capture_output=True, text=True).stderr
    w = h = 0
    for line in info.splitlines():
        if "Video:" in line and "png" in line:
            seg = line.split("png")[1].split(",")[0].strip()
            if seg.startswith("rgba") or seg.startswith("rgb"):
                continue
            # 形如 "rgba(pc), 544x320"
        if ", " in line and "x" in line and "Video:" in line:
            part = line.split("Video:")[1]
            for tok in part.split(","):
                tok = tok.strip()
                if tok.count("x") == 1 and tok.replace("x", "").isdigit():
                    w, h = [int(v) for v in tok.split("x")]
                    break
    raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "rawvideo",
                          "-pix_fmt", "rgba", "-"], capture_output=True).stdout
    assert len(raw) == w * h * 4, (len(raw), w, h)
    return raw, w, h


def report_sheet(path, fw, fh, cols):
    raw, w, h = load(path)
    print("== %s  %dx%d  单帧 %dx%d  %d 列 ==" % (path, w, h, fw, fh, cols))
    rows = []
    for i in range((w // fw) * (h // fh)):
        cx = (i % cols) * fw
        cy = (i // cols) * fh
        n = 0
        sx = sy = 0.0
        x0 = y0 = 10 ** 9
        x1 = y1 = -1
        for yy in range(fh):
            base = ((cy + yy) * w + cx) * 4
            for xx in range(fw):
                a = raw[base + xx * 4 + 3]
                if a > 16:
                    n += 1
                    sx += xx
                    sy += yy
                    x0 = min(x0, xx); x1 = max(x1, xx)
                    y0 = min(y0, yy); y1 = max(y1, yy)
        if n:
            rows.append((i, n, x0, x1, y0, y1, sx / n, sy / n))
        else:
            rows.append((i, 0, 0, 0, 0, 0, 0, 0))
    for r in rows:
        i, n, x0, x1, y0, y1, gx, gy = r
        print("  帧%2d 可见 %5d px  包围盒 x %3d..%3d y %3d..%3d  重心 (%.1f, %.1f)"
              % (i, n, x0, x1, y0, y1, gx, gy))
    return raw, w, h


def fit_circle(raw, w, fw, fh, cx, cy, alpha_min=16):
    pts = []
    for yy in range(fh):
        base = ((cy + yy) * w + cx) * 4
        for xx in range(fw):
            if raw[base + xx * 4 + 3] > alpha_min:
                pts.append((xx, yy))
    n = len(pts)
    mx = sum(p[0] for p in pts) / n
    my = sum(p[1] for p in pts) / n
    Suu = Suv = Svv = Suuu = Svvv = Suvv = Svuu = 0.0
    for (x, y) in pts:
        u = x - mx
        v = y - my
        Suu += u * u; Svv += v * v; Suv += u * v
        Suuu += u * u * u; Svvv += v * v * v
        Suvv += u * v * v; Svuu += v * u * u
    # Kasa 拟合
    a = 2.0 * (Suu * Svv - Suv * Suv)
    if abs(a) < 1e-9:
        return None
    b1 = Suuu + Suvv
    b2 = Svvv + Svuu
    uc = (b1 * Svv - b2 * Suv) / a
    vc = (b2 * Suu - b1 * Suv) / a
    r = math.sqrt(uc * uc + vc * vc + (Suu + Svv) / n)
    return (mx + uc, my + vc, r, n)


print("################ 096_scythe-reap ################")
R, W, H = report_sheet(r"D:/我的项目/弹球对战/特效/sheets/melee/096_scythe-reap.png", 184, 116, 7)
print()
print("---- 帧 18 圆拟合 ----")
for fr in (12, 18, 24):
    cx = (fr % 7) * 184
    cy = (fr // 7) * 116
    res = fit_circle(R, W, 184, 116, cx, cy)
    if res:
        print("帧%2d 弧心 (%.1f, %.1f)  半径 %.1f  可见 %d px" % (fr, res[0], res[1], res[2], res[3]))

print()
print("################ impacts/075_hit-spark ################")
report_sheet(r"D:/我的项目/弹球对战/特效/sheets/impacts/075_hit-spark.png", 136, 80, 4)
