import subprocess, math, sys

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
SRC = sys.argv[1]

# 取尺寸
info = subprocess.run([FF, "-hide_banner", "-i", SRC], capture_output=True).stderr.decode("utf-8", "ignore")
print(info.strip().splitlines()[-1])
import re
m = re.search(r"(\d+)x(\d+)", info)
W, H = int(m.group(1)), int(m.group(2))
print("size", W, H)

raw = subprocess.run([FF, "-v", "error", "-i", SRC, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
print("bytes", len(raw), "expect", W * H * 4)

TH = 60   # alpha 阈值
minx, miny, maxx, maxy = W, H, 0, 0
n = 0
for y in range(H):
    base = y * W * 4
    for x in range(W):
        a = raw[base + x * 4 + 3]
        if a > TH:
            n += 1
            if x < minx: minx = x
            if x > maxx: maxx = x
            if y < miny: miny = y
            if y > maxy: maxy = y
print("不透明像素", n, "包围盒", (minx, miny, maxx, maxy),
      "宽", maxx - minx + 1, "高", maxy - miny + 1)

# 杆身中段的 alpha 与颜色采样（检查杆身有没有被 colorkey 吃掉）
cy = (miny + maxy) // 2
samples = []
for fx in (0.35, 0.45, 0.5, 0.55, 0.65):
    x = int(minx + (maxx - minx) * fx)
    i = (cy * W + x) * 4
    samples.append((fx, x, cy, tuple(raw[i:i + 4])))
for s in samples:
    print("杆身采样", s)
