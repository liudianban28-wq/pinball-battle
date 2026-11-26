import subprocess, math, json

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
SRC = r"C:\Users\liudianban\Downloads\IMG_1793475665601.jpg"
W, H = 953, 390

raw = subprocess.run([FF, "-v", "error", "-i", SRC, "-f", "rawvideo",
                      "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
print("bytes", len(raw), "expect", W * H * 3)

# 亮度阈值：黑底上的棍子
TH = 46
pts = []
minx, miny, maxx, maxy = W, H, 0, 0
n = 0
for y in range(H):
    base = y * W * 3
    for x in range(W):
        i = base + x * 3
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        if max(r, g, b) > TH:
            n += 1
            if x < minx: minx = x
            if x > maxx: maxx = x
            if y < miny: miny = y
            if y > maxy: maxy = y
            if n % 7 == 0:
                pts.append((x, y))

print("亮像素数", n, "包围盒", (minx, miny, maxx, maxy),
      "宽", maxx - minx + 1, "高", maxy - miny + 1)

# 主轴（PCA）求棍子的倾角
N = len(pts)
mx = sum(p[0] for p in pts) / N
my = sum(p[1] for p in pts) / N
sxx = sum((p[0] - mx) ** 2 for p in pts) / N
syy = sum((p[1] - my) ** 2 for p in pts) / N
sxy = sum((p[0] - mx) * (p[1] - my) for p in pts) / N
ang = 0.5 * math.atan2(2 * sxy, sxx - syy)
print("质心", (round(mx, 1), round(my, 1)), "主轴角(度,屏幕坐标)", round(math.degrees(ang), 2))

# 沿主轴量长度，沿垂直方向量粗细
ca, sa = math.cos(ang), math.sin(ang)
us, vs = [], []
for (x, y) in pts:
    dx, dy = x - mx, y - my
    us.append(dx * ca + dy * sa)
    vs.append(-dx * sa + dy * ca)
us.sort(); vs.sort()
L = us[-1] - us[0]
T = vs[-1] - vs[0]
print("主轴长度", round(L, 1), "垂直厚度", round(T, 1))
print("建议旋转角(使其水平, ffmpeg rotate 弧度)", round(-ang, 4))

# 旋转后的包围盒（用于 crop）
# 旋转中心用图中心
cx, cy = W / 2, H / 2
corners = [(minx, miny), (maxx, miny), (maxx, maxy), (minx, maxy)]
rxs, rys = [], []
for (x, y) in corners:
    dx, dy = x - cx, y - cy
    # 旋转 -ang
    ca2, sa2 = math.cos(-ang), math.sin(-ang)
    rxs.append(cx + dx * ca2 - dy * sa2)
    rys.append(cy + dx * sa2 + dy * ca2)
print("旋转后包围盒", [round(v, 1) for v in (min(rxs), min(rys), max(rxs), max(rys))])
