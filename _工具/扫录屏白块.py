# -*- coding: utf-8 -*-
# 逐帧扫描录屏，找「白色高亮连通块」（火球 / 爆炸白核），输出每帧最大白块的尺寸
# 输出：帧号, 面积, 包围盒宽x高, 中心x, 中心y
import subprocess, sys, math
from collections import deque

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
VID = r"C:\Users\liudianban\Videos\屏幕录制\屏幕录制 2026-10-31 192907.mp4"
W, H = 723, 695

p = subprocess.Popen([FF, "-v", "quiet", "-i", VID, "-vf", f"scale={W}:{H}",
                      "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                     stdout=subprocess.PIPE)
FS = W * H * 3

def blobs(buf, thr=205):
    """找白色连通块（8 邻域），返回 [(面积, x0,x1,y0,y1, cx,cy), ...] 按面积降序"""
    r = buf[0::3]; g = buf[1::3]; b = buf[2::3]
    mask = bytearray(x >= thr and y >= thr and z >= thr
                     for x, y, z in zip(r, g, b))
    seen = bytearray(W * H)
    out = []
    for i in range(W * H):
        if not mask[i] or seen[i]:
            continue
        q = deque([i])
        seen[i] = 1
        n = 0
        x0 = x1 = i % W
        y0 = y1 = i // W
        sx = sy = 0
        while q:
            c = q.popleft()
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
                            q.append(j)
        if n >= 25:      # 小于 25 像素的当噪点
            out.append((n, x0, x1, y0, y1, sx / n, sy / n))
    out.sort(reverse=True)
    return out

idx = 0
rows = []
while True:
    buf = p.stdout.read(FS)
    if len(buf) < FS:
        break
    idx += 1
    bs = blobs(buf)
    if bs:
        n, x0, x1, y0, y1, cx, cy = bs[0]
        # 只关心「不在边缘」的白块（焰苇光柱会顶到边上，用宽高比排除细长条）
        rows.append((idx, n, x1 - x0 + 1, y1 - y0 + 1, cx, cy, len(bs)))
p.stdout.close(); p.wait()

print(f"共 {idx} 帧，有白块 {len(rows)} 帧")
print("帧   面积  宽x高      中心          白块数")
# 只打印面积变化剧烈的帧
prev = None
for r in rows:
    f, n, w, h, cx, cy, k = r
    mark = ""
    if prev is not None:
        if n > prev[1] * 1.8:
            mark = "  <<< 突然变大"
        elif n < prev[1] * 0.55:
            mark = "  <<< 突然变小"
    if mark or (n > 400):
        print(f"{f:4d} {n:5d}  {w:3d}x{h:<3d}  ({cx:5.1f},{cy:5.1f})  {k}{mark}")
    prev = r
