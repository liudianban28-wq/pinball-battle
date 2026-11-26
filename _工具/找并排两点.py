# -*- coding: utf-8 -*-
# 在渲染图里找所有白色连通块，输出位置/尺寸 —— 不再靠眼睛猜哪块是哪个
import subprocess

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"C:\Users\liudianban\AppData\Roaming\Godot\app_userdata\弹球对战\hit_D_并排对比.png"
W, H = 540, 960

raw = subprocess.run([FF, "-v", "quiet", "-i", PNG, "-f", "rawvideo",
                      "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
assert len(raw) == W * H * 3, (len(raw), W * H * 3)

r = raw[0::3]; g = raw[1::3]; b = raw[2::3]
# 白热：三通道都高（火球和爆炸的亮部都是白的）
mask = bytearray(1 if (x > 200 and y > 200 and z > 200) else 0
                 for x, y, z in zip(r, g, b))

seen = bytearray(W * H)
out = []
for i in range(W * H):
    if not mask[i] or seen[i]:
        continue
    stack = [i]; seen[i] = 1
    n = 0; sx = sy = 0
    x0 = x1 = i % W; y0 = y1 = i // W
    while stack:
        c = stack.pop()
        n += 1
        cx, cy = c % W, c // W
        sx += cx; sy += cy
        if cx < x0: x0 = cx
        if cx > x1: x1 = cx
        if cy < y0: y0 = cy
        if cy > y1: y1 = cy
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                nx, ny = cx + dx, cy + dy
                if 0 <= nx < W and 0 <= ny < H:
                    j = ny * W + nx
                    if mask[j] and not seen[j]:
                        seen[j] = 1
                        stack.append(j)
    if n >= 8:
        out.append((n, x0, x1, y0, y1, sx / n, sy / n))

out.sort(reverse=True)
print(f"图 {W}x{H}   白块 {len(out)} 个（>=8px）")
print("面积     包围盒(宽x高)      中心")
for n, x0, x1, y0, y1, cx, cy in out:
    print(f"{n:6d}   {x1-x0+1:4d} x {y1-y0+1:<4d}   ({cx:6.1f},{cy:6.1f})   bbox x[{x0},{x1}] y[{y0},{y1}]")
